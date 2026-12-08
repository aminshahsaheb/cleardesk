import AppKit

/// Hides and shows the desktop icons through Finder's `CreateDesktop` preference.
///
/// Finder only reads that preference at launch, so a change means restarting Finder. This type does
/// that off the main thread, one change at a time, and waits until the new Finder is really running.
enum DesktopController {

    private static let finderID = "com.apple.finder"
    private static let queue = DispatchQueue(label: "io.github.aminshahsaheb.cleardesk.finder",
                                             qos: .userInitiated)

    // MARK: Reading (cheap, in-process, safe on the main thread)

    /// True when Finder is currently set to not draw the desktop icons.
    static func isHidden() -> Bool {
        let domain = finderID as CFString
        let key = "CreateDesktop" as CFString
        CFPreferencesAppSynchronize(domain)
        guard let value = CFPreferencesCopyAppValue(key, domain) else { return false }
        if let number = value as? NSNumber {
            return !number.boolValue
        }
        if let text = value as? String {
            return ["0", "false", "no"].contains(text.lowercased())
        }
        return false
    }

    // MARK: Changing

    /// Hides (`true`) or shows (`false`) the icons. `completion` runs on the main queue once Finder is
    /// back; its argument is false if the preference could not be written.
    static func setHidden(_ hidden: Bool, completion: @escaping (Bool) -> Void) {
        queue.async {
            let success = apply(hidden)
            DispatchQueue.main.async { completion(success) }
        }
    }

    private static func apply(_ hidden: Bool) -> Bool {
        // CreateDesktop = false means "do not draw icons".
        let value = hidden ? "false" : "true"
        let writeStatus = run("/usr/bin/defaults", ["write", finderID, "CreateDesktop", "-bool", value])
        guard writeStatus == 0 else {
            Log.desktop.error("defaults write failed with status \(writeStatus)")
            return false
        }

        let before = finderPIDs()
        let killStatus = run("/usr/bin/killall", ["Finder"])
        if killStatus != 0 {
            Log.desktop.notice("killall Finder exited with status \(killStatus)")
        }
        waitForNewFinder(replacing: before)
        let state = hidden ? "hidden" : "shown"
        Log.desktop.info("Desktop icons are now \(state, privacy: .public)")
        return true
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
