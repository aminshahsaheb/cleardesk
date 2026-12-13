import AppKit

/// Hides and shows the desktop icons (and, optionally, the desktop widgets).
///
/// Two methods exist for the icons; `HidingPlan` (in Core) decides which steps run:
/// * **Fast mode** (macOS 14+): the "Show items on desktop" setting of the window manager. It takes effect
///   immediately and Finder is not touched. macOS keeps one key for the normal desktop and another for
///   Stage Manager (`WindowManagerKeys`); ClearDesk uses whichever matches the current state.
/// * **Classic mode**: Finder's `CreateDesktop` preference. Finder reads it only at launch, so this restarts
///   Finder and waits until the new Finder is really running.
///
/// The preferences themselves are the source of truth. The only thing ClearDesk remembers is which widgets
/// key it switched, so that showing can put back exactly that and never override the user's own choice.
///
/// **The main thread never waits on this type.** Everything that reads or writes system preferences or
/// starts a tool runs on a background queue and reports back on the main queue.
enum DesktopController {

    private static let finderID = "com.apple.finder"
    private static let windowManagerID = "com.apple.WindowManager"

    /// Changes run one at a time.
    private static let writeQueue = DispatchQueue(label: "io.github.aminshahsaheb.cleardesk.desktop.write",
                                                  qos: .userInitiated)
    /// Reads never wait behind a change that is in progress.
    private static let readQueue = DispatchQueue(label: "io.github.aminshahsaheb.cleardesk.desktop.read",
                                                 qos: .userInitiated)

    /// The instant method and the widgets option need macOS 14 or newer. Cheap; safe on any thread.
    static var fastModeAvailable: Bool {
        let version = OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0)
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(version)
    }

    // MARK: Reading (asynchronous)

    /// Reads whether the icons are hidden. `completion` runs on the main queue.
    static func readState(completion: @escaping (Bool) -> Void) {
        readQueue.async {
            let hidden = isHiddenBlocking()
            DispatchQueue.main.async { completion(hidden) }
        }
    }

    /// Facts about the desktop settings, for the "Copy Diagnostics" menu item. `completion` runs on the main queue.
    static func diagnosticLines(completion: @escaping ([String]) -> Void) {
        readQueue.async {
            let keys = currentKeys()
            var lines: [String] = []
            lines.append("Stage Manager on: \(stageManagerEnabled())")
            lines.append("Finder CreateDesktop: \(describe(readValue("CreateDesktop", domain: finderID)))")
            for key in ["StandardHideDesktopIcons", "HideDesktop", "StandardHideWidgets", "StageManagerHideWidgets"] {
                lines.append("WindowManager \(key): \(describe(readValue(key, domain: windowManagerID)))")
            }
            lines.append("Keys in use: icons=\(keys.icons), widgets=\(keys.widgets)")
            lines.append("Icons hidden (effective): \(isHiddenBlocking())")
            DispatchQueue.main.async { completion(lines) }
        }
    }

    // MARK: Changing (asynchronous)

    /// Hides (`true`) or shows (`false`) the icons. `completion` runs on the main queue once everything is
    /// done. `success` is false if a preference could not be written; `hiddenNow` is the state the system
    /// really has afterwards.
    static func setHidden(_ hidden: Bool,
                          fast: Bool,
                          alsoWidgets: Bool,
                          completion: @escaping (_ success: Bool, _ hiddenNow: Bool) -> Void) {
        writeQueue.async {
            let success = apply(hidden, fast: fast, alsoWidgets: alsoWidgets)
            let hiddenNow = isHiddenBlocking()
            DispatchQueue.main.async { completion(success, hiddenNow) }
        }
    }

    // MARK: Blocking helpers (background queues only)

    private static func isHiddenBlocking() -> Bool {
        return finderHidden() || windowManagerHidden(using: currentKeys())
    }

    private static func stageManagerEnabled() -> Bool {
        guard let value = readValue("GloballyEnabled", domain: windowManagerID) else { return false }
        return truthy(value)
    }

    private static func currentKeys() -> WindowManagerKeys {
        return WindowManagerKeys.forStageManager(stageManagerEnabled())
    }

    /// Finder's `CreateDesktop` is false: Finder does not draw the icons.
    private static func finderHidden() -> Bool {
        guard let value = readValue("CreateDesktop", domain: finderID) else { return false }
        return !truthy(value)
    }

    /// The window manager's "hide icons" key (for the current Stage Manager state) is true.
    private static func windowManagerHidden(using keys: WindowManagerKeys) -> Bool {
        guard let value = readValue(keys.icons, domain: windowManagerID) else { return false }
        return truthy(value)
    }

    private static func readValue(_ key: String, domain: String) -> Any? {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue(key as CFString, domain as CFString)
    }

    private static func truthy(_ value: Any) -> Bool {
        if let number = value as? NSNumber {
            return number.boolValue
        }
        if let text = value as? String {
            return ["1", "true", "yes"].contains(text.lowercased())
        }
        return false
    }

    private static func describe(_ value: Any?) -> String {
        guard let value = value else { return "not set" }
        if let number = value as? NSNumber {
            return number.boolValue ? "true" : "false"
        }
        return "\(value)"
    }

    private static func apply(_ hidden: Bool, fast: Bool, alsoWidgets: Bool) -> Bool {
        let keys = currentKeys()
        let steps = HidingPlan.steps(wantHidden: hidden,
                                     fastMode: fast,
                                     finderHidden: finderHidden(),
                                     windowManagerHidden: windowManagerHidden(using: keys))
        let verb = hidden ? "hide" : "show"
        Log.desktop.info("Plan: \(steps.count) step(s) to \(verb, privacy: .public) the icons")

        var success = true
        for step in steps {
            switch step {
            case .windowManager(let value):
                if writeBool(value, key: keys.icons, domain: windowManagerID) {
                    Thread.sleep(forTimeInterval: 0.15)   // let the desktop redraw
                } else {
                    success = false
                }
            case .finder(let value):
                if !applyFinder(hidden: value) { success = false }
            }
        }

        if fastModeAvailable && !applyWidgets(hidden: hidden, enabled: alsoWidgets, keys: keys) {
            success = false
        }
        return success
    }

    private static func applyFinder(hidden: Bool) -> Bool {
        // CreateDesktop = false means "do not draw icons".
        guard writeBool(!hidden, key: "CreateDesktop", domain: finderID) else { return false }

        let before = finderPIDs()
        let killStatus = Shell.run("/usr/bin/killall", ["Finder"])
        if killStatus != 0 {
            Log.desktop.notice("killall Finder exited with status \(killStatus)")
        }
        if waitForNewFinder(replacing: before) {
            return true
        }

        // Finder did not come back by itself.
        if finderPIDs().isEmpty {
            Log.desktop.error("Finder did not come back; starting it")
            Shell.run("/usr/bin/open", ["-a", "Finder"], timeout: 10)
            return waitForFinderRunning(timeout: 6)
        }
        Log.desktop.error("Finder was not restarted, so the change has not taken effect")
        return false
    }

    /// Hides the widgets together with the icons, and later puts back only what ClearDesk itself hid.
    private static func applyWidgets(hidden: Bool, enabled: Bool, keys: WindowManagerKeys) -> Bool {
        var currentlyHidden = false
        if let value = readValue(keys.widgets, domain: windowManagerID) {
            currentlyHidden = truthy(value)
        }
        let savedKey = Preferences.widgetsKeyHiddenByUs
        let action = WidgetsPolicy.action(wantHidden: hidden,
                                          enabled: enabled,
                                          widgetsCurrentlyHidden: currentlyHidden,
                                          hiddenByClearDesk: savedKey != nil)
        switch action {
        case .leaveAlone:
            return true
        case .hide:
            guard writeBool(true, key: keys.widgets, domain: windowManagerID) else { return false }
            Preferences.widgetsKeyHiddenByUs = keys.widgets
            Thread.sleep(forTimeInterval: 0.15)
            return true
        case .restore:
            let key = savedKey ?? keys.widgets
            guard writeBool(false, key: key, domain: windowManagerID) else { return false }
            Preferences.widgetsKeyHiddenByUs = nil
            Thread.sleep(forTimeInterval: 0.15)
            return true
        }
    }

    private static func writeBool(_ value: Bool, key: String, domain: String) -> Bool {
        let status = Shell.run("/usr/bin/defaults", ["write", domain, key, "-bool", value ? "true" : "false"])
        if status != 0 {
            Log.desktop.error("defaults write \(domain, privacy: .public) \(key, privacy: .public) failed with status \(status)")
        }
        return status == 0
    }

    /// Waits (up to 8 s) until a Finder with a different process id is running, then a moment more so the
    /// desktop has finished drawing. Returns false if that did not happen in time.
    private static func waitForNewFinder(replacing old: Set<pid_t>) -> Bool {
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            let current = finderPIDs()
            if !current.isEmpty && current.isDisjoint(with: old) {
                Thread.sleep(forTimeInterval: 0.4)
                return true
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    private static func waitForFinderRunning(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !finderPIDs().isEmpty {
                Thread.sleep(forTimeInterval: 0.4)
                return true
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    private static func finderPIDs() -> Set<pid_t> {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: finderID)
        return Set(apps.map { $0.processIdentifier })
    }
}
