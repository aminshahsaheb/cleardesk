import Cocoa
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {

    private static let repoURL = "https://github.com/aminshahsaheb/cleardesk"
    private static let originKey = "buttonWindowOrigin"

    private var window: NSWindow!
    private var buttonView: ButtonView!
    private let updater = Updater()

    private var busy = false        // Finder is restarting after a toggle
    private var updating = false    // an update check / install is in progress

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildWindow()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil)

        updater.startSchedule { [weak self] in
            self?.runAutomaticUpdateCheck()
        }
    }

    // MARK: Window

    private func buildWindow() {
        let side = ButtonView.side
        let size = NSSize(width: side, height: side)
        let origin = savedOrigin(for: size) ?? defaultOrigin(for: size)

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

        buttonView = ButtonView(frame: NSRect(origin: .zero, size: size))
        buttonView.setDesktopHidden(DesktopController.isHidden(), animated: false)
        buttonView.onClick = { [weak self] in self?.toggleDesktop() }
        buttonView.onMoved = { [weak self] in self?.saveOrigin() }
        buttonView.menuBuilder = { [weak self] in
            return self?.buildMenu() ?? NSMenu()
        }

        window.contentView = buttonView
        window.orderFrontRegardless()
    }

    private func defaultOrigin(for size: NSSize) -> NSPoint {
        let area = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        return NSPoint(x: area.maxX - size.width - 12, y: area.minY + 12)
    }

    private func savedOrigin(for size: NSSize) -> NSPoint? {
        guard let text = UserDefaults.standard.string(forKey: AppDelegate.originKey) else { return nil }
        let point = NSPointFromString(text)
        let frame = NSRect(origin: point, size: size)
        let onScreen = NSScreen.screens.contains { $0.visibleFrame.intersects(frame) }
        return onScreen ? point : nil
    }

    private func saveOrigin() {
        UserDefaults.standard.set(NSStringFromPoint(window.frame.origin), forKey: AppDelegate.originKey)
    }

    @objc private func screensChanged() {
        let frame = window.frame
        let onScreen = NSScreen.screens.contains { $0.visibleFrame.intersects(frame) }
        if !onScreen {
            window.setFrameOrigin(defaultOrigin(for: frame.size))
        }
    }

    // MARK: Toggle

    private func toggleDesktop() {
        guard !busy else { return }
        busy = true
        buttonView.isBusy = true
        let target = !buttonView.desktopHidden

        DispatchQueue.global(qos: .userInitiated).async {
            DesktopController.setHidden(target)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.buttonView.setDesktopHidden(target, animated: true)
                self.buttonView.isBusy = false
                self.busy = false
            }
        }
    }

    // MARK: Menu

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        let title = NSMenuItem(title: "ClearDesk \(updater.currentVersion)", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(NSMenuItem.separator())

        menu.addItem(menuItem("Check for Updates…", #selector(checkForUpdatesAction)))

        let auto = menuItem("Update Automatically", #selector(toggleAutoUpdate))
        auto.state = updater.autoUpdateEnabled ? .on : .off
        menu.addItem(auto)

        let login = menuItem("Launch at Login", #selector(toggleLaunchAtLogin))
        login.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        menu.addItem(login)

        menu.addItem(NSMenuItem.separator())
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

    @objc private func checkForUpdatesAction() {
        checkForUpdates(userInitiated: true)
    }

    @objc private func toggleAutoUpdate() {
        updater.autoUpdateEnabled = !updater.autoUpdateEnabled
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            showAlert("Couldn't change “Launch at Login”", error.localizedDescription)
        }
    }

    @objc private func openRepository() {
        if let url = URL(string: AppDelegate.repoURL) {
            NSWorkspace.shared.open(url)
        }
    }

    /// Quitting brings the desktop icons back first, so they never stay hidden without the button.
    @objc private func quitApp() {
        guard buttonView.desktopHidden else {
            NSApp.terminate(nil)
            return
        }
        busy = true
        buttonView.isBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            DesktopController.setHidden(false)
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: Updates

    private func runAutomaticUpdateCheck() {
        guard updater.autoUpdateEnabled, !busy else { return }
        checkForUpdates(userInitiated: false)
    }

    private func checkForUpdates(userInitiated: Bool) {
        guard !updating else { return }
        updating = true

        updater.fetchLatest { [weak self] outcome in
            guard let self = self else { return }
            switch outcome {
            case .upToDate(let version):
                self.updating = false
                if userInitiated {
                    self.showAlert("You're up to date", "ClearDesk \(version) is the latest version.")
                }

            case .failed(let message):
                self.updating = false
                if userInitiated {
                    self.showAlert("Couldn't check for updates", message)
                }

            case .available(let version, let url):
                if userInitiated {
                    NSApp.activate(ignoringOtherApps: true)
                    let alert = NSAlert()
                    alert.messageText = "ClearDesk \(version) is available"
                    alert.informativeText = "You have \(self.updater.currentVersion). ClearDesk will restart to finish the update."
                    alert.addButton(withTitle: "Update & Restart")
                    alert.addButton(withTitle: "Later")
                    if alert.runModal() != .alertFirstButtonReturn {
                        self.updating = false
                        return
                    }
                } else if self.updater.recentlyAttempted(version) {
                    self.updating = false
                    return
                }
                self.installUpdate(version: version, url: url, userInitiated: userInitiated)
            }
        }
    }

    private func installUpdate(version: String, url: URL, userInitiated: Bool) {
        updater.install(from: url, version: version) { [weak self] errorMessage in
            guard let self = self else { return }
            if let errorMessage = errorMessage {
                self.updating = false
                if userInitiated {
                    self.showAlert("Update failed", errorMessage)
                }
            } else {
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: Helpers

    private func showAlert(_ title: String, _ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
