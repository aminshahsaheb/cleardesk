import Foundation

enum UpdateOutcome {
    case upToDate(String)
    case available(version: String, url: URL)
    case failed(String)
}

private struct UpdateFailure: LocalizedError {
    let message: String
    var errorDescription: String? { return message }
}

/// Helper script that swaps the app bundle after the running copy has quit, then relaunches it.
private let updateHelperScript = """
#!/bin/bash
# Arguments: <pid of running app> <new app> <installed app> <work dir>
PID="$1"
NEW="$2"
DEST="$3"
WORK="$4"

# Wait (up to ~20 s) for the running copy to quit.
for i in $(seq 1 100); do
  kill -0 "$PID" 2>/dev/null || break
  sleep 0.2
done

if mv "$DEST" "$DEST.old"; then
  if mv "$NEW" "$DEST"; then
    rm -rf "$DEST.old"
  else
    mv "$DEST.old" "$DEST"
  fi
fi

xattr -cr "$DEST" 2>/dev/null
open "$DEST"
rm -rf "$WORK"
"""

/// Checks GitHub Releases for a newer version and installs it in place.
final class Updater {

    static let owner = "aminshahsaheb"
    static let repo = "cleardesk"
    static let appName = "ClearDesk"
    static let assetName = "ClearDesk.zip"
    static let checkInterval: TimeInterval = 6 * 60 * 60

    private static let autoUpdateKey = "autoUpdateEnabled"
    private static let attemptVersionKey = "lastUpdateAttemptVersion"
    private static let attemptDateKey = "lastUpdateAttemptDate"

    private var timer: Timer?

    // MARK: Settings

    var currentVersion: String {
        return (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.0.0"
    }

    var autoUpdateEnabled: Bool {
        get { return (UserDefaults.standard.object(forKey: Updater.autoUpdateKey) as? Bool) ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Updater.autoUpdateKey) }
    }

    /// True if an automatic install of this version was already tried in the last 24 hours
    /// (prevents a restart loop if the swap ever fails).
    func recentlyAttempted(_ version: String) -> Bool {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: Updater.attemptVersionKey) == version,
              let date = defaults.object(forKey: Updater.attemptDateKey) as? Date else { return false }
        return Date().timeIntervalSince(date) < 24 * 60 * 60
    }

    private static func markAttempt(_ version: String) {
        let defaults = UserDefaults.standard
        defaults.set(version, forKey: attemptVersionKey)
        defaults.set(Date(), forKey: attemptDateKey)
        defaults.synchronize()
    }

    // MARK: Scheduling

    /// Calls `action` shortly after launch and then every few hours.
    func startSchedule(_ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { action() }
        let t = Timer(timeInterval: Updater.checkInterval, repeats: true) { _ in action() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Checking

    /// Asks GitHub for the latest release. `completion` is always called on the main queue.
    func fetchLatest(completion: @escaping (UpdateOutcome) -> Void) {
        guard let url = URL(string: "https://api.github.com/repos/\(Updater.owner)/\(Updater.repo)/releases/latest") else {
            completion(.failed("Invalid update URL."))
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ClearDesk/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let current = currentVersion
        URLSession.shared.dataTask(with: request) { data, response, error in
            let outcome = Updater.parse(data: data, response: response, error: error, current: current)
            DispatchQueue.main.async { completion(outcome) }
        }.resume()
    }

    private static func parse(data: Data?, response: URLResponse?, error: Error?, current: String) -> UpdateOutcome {
        if let error = error {
            return .failed(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            if http.statusCode == 404 {
                return .failed("No release has been published yet.")
            }
            return .failed("GitHub answered with HTTP \(http.statusCode).")
        }
        guard let data = data,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tag = json["tag_name"] as? String else {
            return .failed("Unexpected answer from GitHub.")
        }
        let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard isNewer(latest, than: current) else {
            return .upToDate(current)
        }
        guard let assets = json["assets"] as? [[String: Any]],
              let asset = assets.first(where: { ($0["name"] as? String) == Updater.assetName }),
              let link = asset["browser_download_url"] as? String,
              let url = URL(string: link) else {
            return .failed("Release \(latest) has no \(Updater.assetName) file.")
        }
        return .available(version: latest, url: url)
    }

    // MARK: Versions

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = components(a)
        let y = components(b)
        for i in 0..<max(x.count, y.count) {
            let left = i < x.count ? x[i] : 0
            let right = i < y.count ? y[i] : 0
            if left != right { return left > right }
        }
        return false
    }

    private static func components(_ version: String) -> [Int] {
        return version.split(separator: ".").map { part in
            Int(part.prefix(while: { ch in ch.isNumber })) ?? 0
        }
    }

    // MARK: Installing

    /// Downloads and verifies the update, then starts a helper that swaps the app after this process quits.
    /// `completion(nil)` means the helper is running and the caller should quit the app now.
    /// `completion(message)` means the update failed. Always called on the main queue.
    func install(from url: URL, version: String, completion: @escaping (String?) -> Void) {
        func finish(_ message: String?) {
            DispatchQueue.main.async { completion(message) }
        }

        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app" else {
            finish("ClearDesk isn't running from an .app bundle.")
            return
        }
        let parentPath = appURL.deletingLastPathComponent().path
        guard FileManager.default.isWritableFile(atPath: parentPath) else {
            finish("ClearDesk can't write to \(parentPath). Re-run the install command to update.")
            return
        }
        let myID = Bundle.main.bundleIdentifier
        let myPID = ProcessInfo.processInfo.processIdentifier

        URLSession.shared.downloadTask(with: url) { tempURL, response, error in
            if let error = error {
                finish(error.localizedDescription)
                return
            }
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                finish("Download failed (HTTP \(http.statusCode)).")
                return
            }
            guard let tempURL = tempURL else {
                finish("Download failed.")
                return
            }

            let fm = FileManager.default
            let work = fm.temporaryDirectory.appendingPathComponent("ClearDesk-update-\(UUID().uuidString)")
            do {
                let extracted = work.appendingPathComponent("out")
                try fm.createDirectory(at: extracted, withIntermediateDirectories: true)
                let zip = work.appendingPathComponent("update.zip")
                try fm.moveItem(at: tempURL, to: zip)

                guard Updater.run("/usr/bin/ditto", ["-x", "-k", zip.path, extracted.path]) == 0 else {
                    throw UpdateFailure(message: "Couldn't unpack the update.")
                }
                let newApp = extracted.appendingPathComponent("\(Updater.appName).app")
                guard let bundle = Bundle(url: newApp), bundle.bundleIdentifier == myID else {
                    throw UpdateFailure(message: "The downloaded app doesn't look right.")
                }
                guard Updater.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path]) == 0 else {
                    throw UpdateFailure(message: "The downloaded app failed its integrity check.")
                }

                let script = work.appendingPathComponent("apply.sh")
                try updateHelperScript.write(to: script, atomically: true, encoding: .utf8)

                Updater.markAttempt(version)

                let helper = Process()
                helper.executableURL = URL(fileURLWithPath: "/bin/bash")
                helper.arguments = [script.path, String(myPID), newApp.path, appURL.path, work.path]
                helper.standardInput = FileHandle.nullDevice
                helper.standardOutput = FileHandle.nullDevice
                helper.standardError = FileHandle.nullDevice
                try helper.run()

                finish(nil)
            } catch {
                try? fm.removeItem(at: work)
                finish(error.localizedDescription)
            }
        }.resume()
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
            return -1
        }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
