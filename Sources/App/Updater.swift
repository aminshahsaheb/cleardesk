import CryptoKit
import Foundation

enum UpdateOutcome {
    case upToDate(String)
    case available(UpdateManifest)
    case failed(String)
}

private struct UpdateFailure: LocalizedError {
    let message: String
    var errorDescription: String? { return message }
}

/// Swaps the app bundle after the running copy has quit, then relaunches it. Everything it does is
/// written to ~/Library/Logs/ClearDesk/update.log.
private let updateHelperScript = """
#!/bin/bash
# Arguments: <pid of running app> <new app> <installed app> <work dir>
PID="$1"
NEW="$2"
DEST="$3"
WORK="$4"

LOG="$HOME/Library/Logs/ClearDesk/update.log"
mkdir -p "$(dirname "$LOG")"
exec >>"$LOG" 2>&1
echo "=== $(date): updating $DEST"

case "$DEST" in
  *.app) ;;
  *) echo "refusing: $DEST is not an .app"; exit 1 ;;
esac
[ -d "$NEW" ] || { echo "the new app is missing"; exit 1; }

# Wait (up to ~20 s) for the running copy to quit.
for i in $(seq 1 100); do
  kill -0 "$PID" 2>/dev/null || break
  sleep 0.2
done

rm -rf "$DEST.old"
if mv "$DEST" "$DEST.old"; then
  if mv "$NEW" "$DEST"; then
    rm -rf "$DEST.old"
    echo "updated"
  else
    echo "swap failed, restoring the old app"
    mv "$DEST.old" "$DEST"
  fi
else
  echo "could not move the old app out of the way"
fi

xattr -cr "$DEST" 2>/dev/null
open "$DEST"
[ -n "$WORK" ] && rm -rf "$WORK"
exit 0
"""

/// Looks for a newer release on GitHub and installs it in place.
///
/// Protocol: every release publishes `latest.json` (see UpdateManifest) and `ClearDesk.zip`.
/// `releases/latest/download/latest.json` is a plain CDN redirect, so there is no API rate limit.
final class Updater {

    static let owner = "aminshahsaheb"
    static let repo = "cleardesk"
    static let appName = "ClearDesk"
    static let checkInterval: TimeInterval = 6 * 60 * 60

    private let session: URLSession
    private var timer: Timer?

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        session = URLSession(configuration: configuration)
    }

    // MARK: Versions

    var currentVersionText: String {
        return (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.0.0"
    }

    private var currentVersion: SemanticVersion {
        return SemanticVersion(currentVersionText) ?? SemanticVersion(major: 0, minor: 0, patch: 0)
    }

    // MARK: Scheduling

    /// Calls `action` shortly after launch and then every few hours.
    func startSchedule(_ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { action() }
        let repeating = Timer(timeInterval: Updater.checkInterval, repeats: true) { _ in action() }
        RunLoop.main.add(repeating, forMode: .common)
        timer = repeating
    }

    // MARK: Checking

    /// Reads `latest.json`. `completion` is always called on the main queue.
    func fetchLatest(completion: @escaping (UpdateOutcome) -> Void) {
        let address = "https://github.com/\(Updater.owner)/\(Updater.repo)/releases/latest/download/latest.json"
        guard let url = URL(string: address) else {
            completion(.failed("Invalid update address."))
            return
        }
        var request = URLRequest(url: url)
        request.setValue("ClearDesk/\(currentVersionText)", forHTTPHeaderField: "User-Agent")

        let current = currentVersion
        let currentText = currentVersionText
        session.dataTask(with: request) { data, response, error in
            let outcome = Updater.evaluate(data: data, response: response, error: error,
                                           current: current, currentText: currentText)
            DispatchQueue.main.async { completion(outcome) }
        }.resume()
    }

    private static func evaluate(data: Data?, response: URLResponse?, error: Error?,
                                 current: SemanticVersion, currentText: String) -> UpdateOutcome {
        if let error = error {
            Log.updater.error("Update check failed: \(error.localizedDescription, privacy: .public)")
            return .failed(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            Log.updater.notice("Update check answered HTTP \(http.statusCode)")
            if http.statusCode == 404 {
                return .failed("No release has been published yet.")
            }
            return .failed("GitHub answered with HTTP \(http.statusCode).")
        }
        guard let data = data else {
            return .failed("GitHub sent an empty answer.")
        }
        do {
            let manifest = try UpdateManifest.decode(data, owner: owner, repo: repo)
            guard manifest.isNewer(than: current) else {
                Log.updater.info("Up to date (\(currentText, privacy: .public))")
                return .upToDate(currentText)
            }
            guard manifest.isCompatible(with: ProcessInfo.processInfo.operatingSystemVersion) else {
                return .failed("Version \(manifest.version) needs a newer macOS than this Mac runs.")
            }
            Log.updater.info("Found version \(manifest.version, privacy: .public)")
            return .available(manifest)
        } catch let error as UpdateManifest.ValidationError {
            Log.updater.error("Bad manifest: \(error.description, privacy: .public)")
            return .failed(error.description)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    // MARK: Installing

    /// Downloads and verifies the update, then starts a helper that swaps the app once this process quits.
    /// `completion(nil)` means the helper is running and the caller should quit now; any other value is the
    /// reason the update failed. Always called on the main queue.
    func install(_ manifest: UpdateManifest, completion: @escaping (String?) -> Void) {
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
            finish("ClearDesk can't write to \(parentPath). Run the install command again to update.")
            return
        }
        let myID = Bundle.main.bundleIdentifier
        let myPID = ProcessInfo.processInfo.processIdentifier
        let expectedHash = manifest.sha256.lowercased()

        Log.updater.info("Downloading \(manifest.version, privacy: .public)")
        session.downloadTask(with: manifest.url) { tempURL, response, error in
            if let error = error {
                Log.updater.error("Download failed: \(error.localizedDescription, privacy: .public)")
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

                // 1. Integrity: the file must match the checksum published in latest.json.
                let data = try Data(contentsOf: zip)
                let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                guard digest == expectedHash else {
                    throw UpdateFailure(message: "The download is damaged (checksum mismatch).")
                }

                // 2. Unpack and make sure it is really ClearDesk with an intact signature.
                guard Updater.run("/usr/bin/ditto", ["-x", "-k", zip.path, extracted.path]) == 0 else {
                    throw UpdateFailure(message: "Couldn't unpack the update.")
                }
                let newApp = extracted.appendingPathComponent("\(Updater.appName).app")
                guard let bundle = Bundle(url: newApp), bundle.bundleIdentifier == myID else {
                    throw UpdateFailure(message: "The downloaded app doesn't look right.")
                }
                guard Updater.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path]) == 0 else {
                    throw UpdateFailure(message: "The downloaded app failed its signature check.")
                }

                // 3. Hand over to a helper that swaps the bundle after we quit.
                let script = work.appendingPathComponent("apply.sh")
                try updateHelperScript.write(to: script, atomically: true, encoding: .utf8)

                Preferences.recordUpdateAttempt(manifest.version)

                let helper = Process()
                helper.executableURL = URL(fileURLWithPath: "/bin/bash")
                helper.arguments = [script.path, String(myPID), newApp.path, appURL.path, work.path]
                helper.standardInput = FileHandle.nullDevice
                helper.standardOutput = FileHandle.nullDevice
                helper.standardError = FileHandle.nullDevice
                try helper.run()

                Log.updater.info("Update verified; handing over to the helper")
                finish(nil)
            } catch {
                Log.updater.error("Update failed: \(error.localizedDescription, privacy: .public)")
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
