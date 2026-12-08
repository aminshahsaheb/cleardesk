import Foundation

/// `latest.json`, published as a release asset next to `ClearDesk.zip`:
///
///     {
///       "version": "1.1.0",
///       "url": "https://github.com/<owner>/<repo>/releases/download/v1.1.0/ClearDesk.zip",
///       "sha256": "<64 hex characters>",
///       "minimumSystemVersion": "13.0"
///     }
struct UpdateManifest: Decodable, Equatable {
    let version: String
    let url: URL
    let sha256: String
    let minimumSystemVersion: String?

    enum ValidationError: Error, Equatable, CustomStringConvertible {
        case malformed
        case badVersion(String)
        case badHash
        case untrustedURL(String)

        var description: String {
            switch self {
            case .malformed: return "The update information is malformed."
            case .badVersion(let v): return "The update has an invalid version (\(v))."
            case .badHash: return "The update has an invalid checksum."
            case .untrustedURL(let u): return "The update points somewhere unexpected (\(u))."
            }
        }
    }

    /// Decodes and validates a manifest. `owner` and `repo` restrict where the download may come from.
    static func decode(_ data: Data, owner: String, repo: String) throws -> UpdateManifest {
        let manifest: UpdateManifest
        do {
            manifest = try JSONDecoder().decode(UpdateManifest.self, from: data)
        } catch {
            throw ValidationError.malformed
        }
        guard SemanticVersion(manifest.version) != nil else {
            throw ValidationError.badVersion(manifest.version)
        }
        let hash = manifest.sha256.lowercased()
        let isHex = hash.count == 64 && hash.allSatisfy { $0.isHexDigit }
        guard isHex else { throw ValidationError.badHash }

        let prefix = "/\(owner)/\(repo)/releases/download/"
        guard manifest.url.scheme == "https",
              manifest.url.host == "github.com",
              manifest.url.path.hasPrefix(prefix) else {
            throw ValidationError.untrustedURL(manifest.url.absoluteString)
        }
        return manifest
    }

    var parsedVersion: SemanticVersion? { return SemanticVersion(version) }

    func isNewer(than current: SemanticVersion) -> Bool {
        guard let mine = parsedVersion else { return false }
        return mine > current
    }

    /// False when the update needs a newer macOS than the one running.
    func isCompatible(with system: OperatingSystemVersion) -> Bool {
        guard let text = minimumSystemVersion, let required = SemanticVersion(text) else { return true }
        let running = SemanticVersion(major: system.majorVersion, minor: system.minorVersion, patch: system.patchVersion)
        return running >= required
    }
}
