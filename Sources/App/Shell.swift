import Foundation

/// Runs system tools without ever waiting for them forever.
enum Shell {

    /// Runs `path` with `arguments` and waits for it, but never longer than `timeout` seconds.
    /// Returns the exit status, -1 if the tool could not be started, or -2 if it had to be stopped.
    @discardableResult
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 10) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }

        do {
            try process.run()
        } catch {
            Log.app.error("Could not start \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return -1
        }

        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            Log.app.error("\(path, privacy: .public) did not finish within \(timeout) s and was stopped")
            return -2
        }
        return process.terminationStatus
    }
}
