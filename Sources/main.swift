import Cocoa

// ClearDesk — entry point.
// Only one copy may run at a time.
let bundleID = Bundle.main.bundleIdentifier ?? "io.github.aminshahsaheb.cleardesk"
let myPID = ProcessInfo.processInfo.processIdentifier
let otherCopies = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    .filter { $0.processIdentifier != myPID }
if !otherCopies.isEmpty {
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
