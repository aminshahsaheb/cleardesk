import Carbon.HIToolbox
import Cocoa
import QuartzCore
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {

    private static let repoURL = "https://github.com/aminshahsaheb/cleardesk"
    private static let edgeMargin: CGFloat = 12
    /// If a change to the desktop has not reported back after this long, the button is unlocked anyway.
    private static let operationTimeout: TimeInterval = 20
    /// The real desktop state is re-read at most this often when the mouse touches the button.
    private static let refreshInterval: TimeInterval = 2

    private var window: NSWindow!
    private var buttonView: ButtonView!
    private let updater = Updater()
    private let hotKey = GlobalHotKey()

    private var busy = false                 // a change to the desktop is in progress
    private var quitting = false             // the user chose Quit; finish what is running, restore, then exit
    private var operationID = 0              // identifies the current change, for the watchdog
    private var updating = false             // an update check or install is in progress
    private var userIsChecking = false       // ...and the user asked for it, so show the working light
    private var lastRefresh: TimeInterval = 0
    private var launchAtLoginEnabled = false // cached: asking the system can be slow

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildWindow()
        configureHotKey()
        refreshLaunchAtLogin()
        refreshState(force: true, animated: false)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil)

        updater.startSchedule { [weak self] in
            self?.runAutomaticUpdateCheck()
        }
        Log.app.info("ClearDesk \(self.updater.currentVersionText, privacy: .public) started")
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKey.unregister()
    }

    // MARK: Links (cleardesk://hide, cleardesk://show, cleardesk://toggle)

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let command = URLCommand.parse(url) else {
                Log.app.notice("Ignored a link that ClearDesk does not understand")
                continue
            }
            perform(command)
            return   // one command per request is enough
        }
    }

    /// Carries out a command from a link. "hide" and "show" first look at the real state, so repeating
    /// them is harmless, which is what automation needs.
    private func perform(_ command: URLCommand) {
        guard !busy, !quitting, buttonView != nil else {
            Log.app.notice("Ignored a link because ClearDesk is busy")
            return
        }
        switch command {
        case .toggle:
            toggleDesktop()
        case .hide, .show:
            let wantHidden = (command == .hide)
            DesktopController.readState { [weak self] actual in
                guard let self = self, !self.busy, !self.quitting else { return }
                if self.buttonView.desktopHidden != actual {
                    self.buttonView.setDesktopHidden(actual, animated: false)
                }
                if actual != wantHidden {
                    self.toggleDesktop()
                }
            }
        }
    }

    // MARK: Window

    private func buildWindow() {
        let side = ButtonView.side
        let size = NSSize(width: side, height: side)
        let origin = initialOrigin(for: size)

        window = NSWindow(contentRect: NSRect(origin: origin, size: size),
                          styleMask: [.borderless],
                          backing: .buffered,
                          defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        applyCapturePreference()

        buttonView = ButtonView(frame: NSRect(origin: .zero, size: size))
        buttonView.setDesktopHidden(false, animated: false)   // the real state is read right after launch
        buttonView.onClick = { [weak self] in self?.toggleDesktop() }
        buttonView.onMoved = { [weak self] in self?.finishDrag() }
        buttonView.onHoverBegan = { [weak self] in self?.refreshState() }
        buttonView.menuBuilder = { [weak self] in
            guard let self = self else { return NSMenu() }
            self.refreshState()
            self.refreshLaunchAtLogin()
            return self.buildMenu()
        }

        window.contentView = buttonView
        window.orderFrontRegardless()
        buttonView.popIn()
    }

    private func applyCapturePreference() {
        window.sharingType = Preferences.hideFromCapture ? .none : .readOnly
    }

    private var screenAreas: [NSRect] {
        return NSScreen.screens.map { $0.visibleFrame }
    }

    private func defaultOrigin(for size: NSSize) -> NSPoint {
        let area = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let inset = ButtonView.orbInset
        return NSPoint(x: area.maxX - AppDelegate.edgeMargin - ButtonView.orbDiameter - inset,
                       y: area.minY + AppDelegate.edgeMargin - inset)
    }

    /// The saved position (or the default corner), pulled fully onto a screen that exists right now.
    /// The saved value itself is left alone, so the button returns to its place when a display comes back.
    private func initialOrigin(for size: NSSize) -> NSPoint {
        let candidate = Preferences.windowOrigin ?? defaultOrigin(for: size)
        let areas = screenAreas
        guard !areas.isEmpty else { return candidate }
        let clamped = Placement.clamped(frame: NSRect(origin: candidate, size: size),
                                        inset: ButtonView.orbInset,
                                        areas: areas,
                                        margin: AppDelegate.edgeMargin)
        return NSPoint(x: clamped.x, y: clamped.y)
    }

    private func move(to origin: NSPoint, animated: Bool, completion: (() -> Void)? = nil) {
        var frame = window.frame
        frame.origin = origin
        let duration = (animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) ? 0.28 : 0.0
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(frame, display: true)
        }, completionHandler: {
            completion?()
        })
    }

    /// After a drag: keep the orb on screen and let it cling to a nearby edge.
    private func finishDrag() {
        let target = Placement.snapped(frame: window.frame,
                                       inset: ButtonView.orbInset,
                                       areas: screenAreas,
                                       margin: AppDelegate.edgeMargin,
                                       threshold: 28)
        move(to: NSPoint(x: target.x, y: target.y), animated: true) { [weak self] in
            guard let self = self else { return }
            Preferences.windowOrigin = self.window.frame.origin
        }
    }

    @objc private func screensChanged() {
        let target = Placement.clamped(frame: window.frame,
                                       inset: ButtonView.orbInset,
                                       areas: screenAreas,
                                       margin: AppDelegate.edgeMargin)
        if abs(target.x - window.frame.origin.x) > 0.5 || abs(target.y - window.frame.origin.y) > 0.5 {
            move(to: NSPoint(x: target.x, y: target.y), animated: false)
        }
    }

    @objc private func systemDidWake() {
        refreshState(force: true)
    }

    // MARK: Busy state

    /// Marks a change as started and returns its id. A watchdog unlocks the button if the change never
    /// reports back, so the button can never stay "busy" forever.
    private func beginBusy() -> Int {
        busy = true
        operationID += 1
        let id = operationID
        updateBusyIndicator()
        DispatchQueue.main.asyncAfter(deadline: .now() + AppDelegate.operationTimeout) { [weak self] in
            guard let self = self, self.busy, self.operationID == id else { return }
            Log.app.error("The desktop change did not finish in time; unlocking the button")
            self.busy = false
            self.updateBusyIndicator()
            self.continueQuitIfNeeded()
        }
        return id
    }

    private func endBusy(_ id: Int) {
        guard operationID == id else { return }
        busy = false
        updateBusyIndicator()
    }

    private func updateBusyIndicator() {
        buttonView.isBusy = busy || userIsChecking
    }

    // MARK: Desktop state

    /// Brings the button in line with what the system is really doing (for example after a change in
    /// Terminal or System Settings). The read happens in the background and is limited to every couple of
    /// seconds, so the main thread never waits for it.
    private func refreshState(force: Bool = false, animated: Bool = true) {
        guard !busy, buttonView != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if !force && now - lastRefresh < AppDelegate.refreshInterval { return }
        lastRefresh = now

        DesktopController.readState { [weak self] actual in
            guard let self = self, !self.busy else { return }
            if actual != self.buttonView.desktopHidden {
                self.buttonView.setDesktopHidden(actual, animated: animated)
            }
        }
    }

    /// Fast mode is used when the user wants it and this Mac supports it.
    private var useFastMode: Bool {
        return Preferences.fastMode && DesktopController.fastModeAvailable
    }

    private func toggleDesktop() {
        guard !busy, !quitting else { return }
        let id = beginBusy()
        let target = !buttonView.desktopHidden

        DesktopController.setHidden(target, fast: useFastMode, alsoWidgets: Preferences.hideWidgets) { [weak self] success, hiddenNow in
            guard let self = self else { return }
            if !success { Log.app.error("Changing the desktop icons failed") }
            self.buttonView.setDesktopHidden(hiddenNow, animated: true)
            self.endBusy(id)
            self.continueQuitIfNeeded()
        }
    }

    // MARK: Global shortcut

    private func configureHotKey() {
        hotKey.onPress = { [weak self] in self?.toggleDesktop() }
        if Preferences.globalShortcut {
            let ok = hotKey.register(keyCode: kVK_ANSI_D, modifiers: cmdKey | optionKey | controlKey)
            if !ok { Log.app.error("The global shortcut could not be registered") }
        } else {
            hotKey.unregister()
        }
    }

    // MARK: Launch at login (cached, because asking the system can be slow)

    private func refreshLaunchAtLogin() {
        DispatchQueue.global(qos: .utility).async {
            let enabled = SMAppService.mainApp.status == .enabled
            DispatchQueue.main.async { [weak self] in
                self?.launchAtLoginEnabled = enabled
            }
        }
    }

    // MARK: Menu

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        let title = NSMenuItem(title: "ClearDesk \(updater.currentVersionText)", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(NSMenuItem.separator())

        let toggle = menuItem(buttonView.desktopHidden ? "Show Desktop Icons" : "Hide Desktop Icons",
                              #selector(toggleFromMenu))
        if Preferences.globalShortcut {
            toggle.keyEquivalent = "d"
            toggle.keyEquivalentModifierMask = [.control, .option, .command]
        }
        menu.addItem(toggle)
        menu.addItem(NSMenuItem.separator())

        if updating {
            let checking = NSMenuItem(title: "Checking for Updates…", action: nil, keyEquivalent: "")
            checking.isEnabled = false
            menu.addItem(checking)
        } else {
            menu.addItem(menuItem("Check for Updates…", #selector(checkForUpdatesAction)))
        }
        menu.addItem(checkable("Update Automatically", #selector(toggleAutoUpdate), Preferences.autoUpdate))
        menu.addItem(checkable("Launch at Login", #selector(toggleLaunchAtLogin), launchAtLoginEnabled))
        menu.addItem(NSMenuItem.separator())

        if DesktopController.fastModeAvailable {
            menu.addItem(checkable("Fast Mode (no Finder restart)", #selector(toggleFastMode), Preferences.fastMode))
            menu.addItem(checkable("Also Hide Desktop Widgets", #selector(toggleWidgets), Preferences.hideWidgets))
        } else {
            let unavailable = NSMenuItem(title: "Fast Mode unavailable (needs macOS 14)",
                                         action: nil,
                                         keyEquivalent: "")
            unavailable.isEnabled = false
            menu.addItem(unavailable)
        }
        menu.addItem(checkable("Keyboard Shortcut ⌃⌥⌘D", #selector(toggleShortcut), Preferences.globalShortcut))
        menu.addItem(checkable("Try to Hide from Screen Capture", #selector(toggleCaptureVisibility),
                               Preferences.hideFromCapture))
        menu.addItem(menuItem("Reset Button Position", #selector(resetPosition)))
        menu.addItem(NSMenuItem.separator())

        menu.addItem(menuItem("Copy Diagnostics", #selector(copyDiagnostics)))
        menu.addItem(menuItem("ClearDesk on GitHub", #selector(openRepository)))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem("Quit ClearDesk", #selector(quitApp)))
        return menu
    }

    private func menuItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func checkable(_ title: String, _ action: Selector, _ isOn: Bool) -> NSMenuItem {
        let item = menuItem(title, action)
        item.state = isOn ? .on : .off
        return item
    }

    @objc private func toggleFromMenu() { toggleDesktop() }

    @objc private func checkForUpdatesAction() {
        checkForUpdates(userInitiated: true)
    }

    @objc private func toggleAutoUpdate() {
        Preferences.autoUpdate = !Preferences.autoUpdate
    }

    @objc private func toggleFastMode() {
        Preferences.fastMode = !Preferences.fastMode
    }

    @objc private func toggleWidgets() {
        Preferences.hideWidgets = !Preferences.hideWidgets
    }

    @objc private func toggleShortcut() {
        Preferences.globalShortcut = !Preferences.globalShortcut
        configureHotKey()
    }

    @objc private func toggleCaptureVisibility() {
        Preferences.hideFromCapture = !Preferences.hideFromCapture
        applyCapturePreference()
    }

    @objc private func resetPosition() {
        Preferences.windowOrigin = nil
        move(to: defaultOrigin(for: window.frame.size), animated: true)
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
            refreshLaunchAtLogin()
        } catch {
            showAlert("Couldn't change “Launch at Login”", error.localizedDescription)
        }
    }

    @objc private func openRepository() {
        if let url = URL(string: AppDelegate.repoURL) {
            NSWorkspace.shared.open(url)
        }
    }

    /// Puts a short report on the clipboard, to paste into a bug report.
    @objc private func copyDiagnostics() {
        DesktopController.diagnosticLines { [weak self] lines in
            guard let self = self else { return }
            var report = [
                "ClearDesk \(self.updater.currentVersionText)",
                "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
                "Fast Mode setting: \(Preferences.fastMode), available: \(DesktopController.fastModeAvailable)",
                "Also hide widgets setting: \(Preferences.hideWidgets)",
                "Widgets key hidden by ClearDesk: \(Preferences.widgetsKeyHiddenByUs ?? "none")",
                "Shortcut: \(Preferences.globalShortcut), hide from capture: \(Preferences.hideFromCapture), auto update: \(Preferences.autoUpdate)",
                "Button shows hidden: \(self.buttonView.desktopHidden), busy: \(self.busy)"
            ]
            report.append(contentsOf: lines)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(report.joined(separator: "\n"), forType: .string)
        }
    }

    /// Quitting brings the desktop icons back first, so they never stay hidden without the button.
    /// If a change is still running, it is allowed to finish first, so the restore sees the real state.
    @objc private func quitApp() {
        guard !quitting else { return }
        quitting = true
        // Whatever happens, do not get stuck on the way out.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2 * AppDelegate.operationTimeout) {
            NSApp.terminate(nil)
        }
        continueQuitIfNeeded()
    }

    /// Called whenever a change ends: carries on with a pending Quit.
    private func continueQuitIfNeeded() {
        guard quitting, !busy else { return }
        guard buttonView.desktopHidden else {
            NSApp.terminate(nil)
            return
        }
        _ = beginBusy()
        DesktopController.setHidden(false, fast: false, alsoWidgets: false) { _, _ in
            NSApp.terminate(nil)
        }
    }

    // MARK: Updates

    private func runAutomaticUpdateCheck() {
        guard Preferences.autoUpdate, !busy else { return }
        checkForUpdates(userInitiated: false)
    }

    private func finishUpdateCheck() {
        updating = false
        userIsChecking = false
        updateBusyIndicator()
    }

    private func checkForUpdates(userInitiated: Bool) {
        guard !updating else { return }
        updating = true
        userIsChecking = userInitiated      // the working light shows that something is happening
        updateBusyIndicator()

        updater.fetchLatest { [weak self] outcome in
            guard let self = self else { return }
            switch outcome {
            case .upToDate(let version):
                self.finishUpdateCheck()
                if userInitiated {
                    self.showAlert("You're up to date", "ClearDesk \(version) is the latest version.")
                }

            case .failed(let message):
                self.finishUpdateCheck()
                if userInitiated {
                    self.showAlert("Couldn't check for updates", message)
                }

            case .available(let manifest):
                if userInitiated {
                    self.userIsChecking = false
                    self.updateBusyIndicator()
                    let alert = NSAlert()
                    alert.messageText = "ClearDesk \(manifest.version) is available"
                    alert.informativeText = "You have \(self.updater.currentVersionText). ClearDesk will restart to finish the update."
                    alert.addButton(withTitle: "Update & Restart")
                    alert.addButton(withTitle: "Later")
                    if self.present(alert) != .alertFirstButtonReturn {
                        self.finishUpdateCheck()
                        return
                    }
                    self.userIsChecking = true
                    self.updateBusyIndicator()
                } else if Preferences.recentlyAttemptedUpdate(manifest.version) {
                    self.finishUpdateCheck()
                    return
                }
                self.installUpdate(manifest, userInitiated: userInitiated)
            }
        }
    }

    private func installUpdate(_ manifest: UpdateManifest, userInitiated: Bool) {
        updater.install(manifest) { [weak self] errorMessage in
            guard let self = self else { return }
            if let errorMessage = errorMessage {
                self.finishUpdateCheck()
                if userInitiated {
                    self.showAlert("Update failed", errorMessage)
                }
            } else {
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: Alerts

    /// Shows an alert in front of everything. ClearDesk has no Dock icon and is often not the active app, so a
    /// plain `runModal()` can open the alert behind other windows. The orb would then look frozen, because
    /// a modal alert blocks it. A floating, centered, key window cannot be missed.
    private func present(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        alert.layout()
        let alertWindow = alert.window
        alertWindow.level = .floating
        alertWindow.center()
        alertWindow.makeKeyAndOrderFront(nil)
        return alert.runModal()
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        _ = present(alert)
    }
}
