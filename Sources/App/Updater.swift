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

/// Swaps the app bundle after the running copy has quit, then relaunches it. The old copy is kept until the
/// new one has started and stayed up for a few seconds; if it does not, the old copy is put back. Everything
/// it does is written to ~/Library/Logs/ClearDesk/update.log.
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

NAME="$(basename "$DEST" .app)"

finish() {
  xattr -cr "$DEST" 2>/dev/null
  open "$DEST"
  [ -n "$WORK" ] && rm -rf "$WORK"
  exit 0
}

# Wait (up to ~20 s) for the running copy to quit.
for i in $(seq 1 100); do
  kill -0 "$PID" 2>/dev/null || break
  sleep 0.2
done

# If the old copy is still alive (for example stuck), stop it, so the new one can start.
if kill -0 "$PID" 2>/dev/null; then
  echo "the old app did not quit; stopping it"
  kill "$PID" 2>/dev/null
  sleep 1
  kill -9 "$PID" 2>/dev/null
fi

rm -rf "$DEST.old"
if ! mv "$DEST" "$DEST.old"; then
  echo "could not move the old app out of the way"
  finish
fi
if ! mv "$NEW" "$DEST"; then
  echo "swap failed, restoring the old app"
  mv "$DEST.old" "$DEST"
  finish
fi

xattr -cr "$DEST" 2>/dev/null
open "$DEST"

# Keep the old copy until the new one has started and stayed up.
STARTED=0
for i in $(seq 1 40); do
  if pgrep -x "$NAME" >/dev/null 2>&1; then
    STARTED=1
    break
  fi
  sleep 0.5
done
if [ "$STARTED" = 1 ]; then
  sleep 6
  if pgrep -x "$NAME" >/dev/null 2>&1; then
    echo "the new version is running; removing the backup"
    rm -rf "$DEST.old"
    [ -n "$WORK" ] && rm -rf "$WORK"
    exit 0
  fi
fi

echo "the new version did not start or did not stay up; rolling back"
pkill -x "$NAME" 2>/dev/null
rm -rf "$DEST"
mv "$DEST.old" "$DEST"
finish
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
        configuration.timeoutIntervalForResource = 120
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
                guard Shell.run("/usr/bin/ditto", ["-x", "-k", zip.path, extracted.path], timeout: 60) == 0 else {
                    throw UpdateFailure(message: "Couldn't unpack the update.")
                }
                let newApp = extracted.appendingPathComponent("\(Updater.appName).app")
                guard let bundle = Bundle(url: newApp), bundle.bundleIdentifier == myID else {
                    throw UpdateFailure(message: "The downloaded app doesn't look right.")
                }
                let unpackedVersion = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
                    .flatMap { SemanticVersion($0) }
                guard let unpacked = unpackedVersion, unpacked == manifest.parsedVersion else {
                    throw UpdateFailure(message: "The downloaded app is not the version the update announced.")
                }
                guard Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path], timeout: 30) == 0 else {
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
}
