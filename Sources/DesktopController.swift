import Foundation

/// Hides and shows the desktop icons by toggling Finder's `CreateDesktop` preference.
enum DesktopController {

    /// True when the desktop icons are currently hidden.
    static func isHidden() -> Bool {
        let output = run("/usr/bin/defaults", ["read", "com.apple.finder", "CreateDesktop"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return output == "0" || output == "false"
    }

    /// Hides (`true`) or shows (`false`) the desktop icons. Restarts Finder, so call it off the main thread.
    static func setHidden(_ hidden: Bool) {
        _ = run("/usr/bin/defaults",
                ["write", "com.apple.finder", "CreateDesktop", "-bool", hidden ? "false" : "true"])
        _ = run("/usr/bin/killall", ["Finder"])
    }

    private static func run(_ path: String, _ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return ""
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
}
