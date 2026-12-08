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
enum DesktopController {

    private static let finderID = "com.apple.finder"
    private static let windowManagerID = "com.apple.WindowManager"
    private static let queue = DispatchQueue(label: "io.github.aminshahsaheb.cleardesk.desktop",
                                             qos: .userInitiated)

    // MARK: Reading (cheap, in-process, safe on the main thread)

    /// True when the icons are hidden by either method.
    static func isHidden() -> Bool {
        return finderHidden() || windowManagerHidden(using: currentKeys())
    }

    /// The instant method and the widgets option need macOS 14 or newer.
    static var fastModeAvailable: Bool {
        let version = OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0)
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(version)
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

    // MARK: Changing

    /// Hides (`true`) or shows (`false`) the icons. `completion` runs on the main queue once everything is
    /// done; its argument is false if a preference could not be written.
    static func setHidden(_ hidden: Bool, fast: Bool, alsoWidgets: Bool, completion: @escaping (Bool) -> Void) {
        queue.async {
            let success = apply(hidden, fast: fast, alsoWidgets: alsoWidgets)
            DispatchQueue.main.async { completion(success) }
        }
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
        let killStatus = run("/usr/bin/killall", ["Finder"])
        if killStatus != 0 {
            Log.desktop.notice("killall Finder exited with status \(killStatus)")
        }
        waitForNewFinder(replacing: before)
        return true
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
        let status = run("/usr/bin/defaults", ["write", domain, key, "-bool", value ? "true" : "false"])
        if status != 0 {
            Log.desktop.error("defaults write \(domain, privacy: .public) \(key, privacy: .public) failed with status \(status)")
        }
        return status == 0
    }

    /// Waits (up to 8 s) until a Finder with a different process id is running, then a moment more so
    /// the desktop has finished drawing.
    private static func waitForNewFinder(replacing old: Set<pid_t>) {
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            let current = finderPIDs()
            if !current.isEmpty && current.isDisjoint(with: old) { break }
            Thread.sleep(forTimeInterval: 0.1)
        }
        Thread.sleep(forTimeInterval: 0.4)
    }

    private static func finderPIDs() -> Set<pid_t> {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: finderID)
        return Set(apps.map { $0.processIdentifier })
    }

    @discardableResult
    private static func run(_ path: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            Log.desktop.error("Could not start \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return -1
        }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
