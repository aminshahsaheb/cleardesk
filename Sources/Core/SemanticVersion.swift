import Foundation

/// A tolerant semantic version: `1.2.3`, `v1.2`, `1.0.0-beta.2`.
/// Missing numbers count as 0. A version with a pre-release suffix sorts before the same version without one.
struct SemanticVersion: Comparable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int
    let prerelease: String?

    init(major: Int, minor: Int, patch: Int, prerelease: String? = nil) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    init?(_ text: String) {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        guard !trimmed.isEmpty else { return nil }

        // Drop build metadata ("+abc"), split off a pre-release ("-beta.1").
        let withoutBuild = trimmed.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false)[0]
        let parts = withoutBuild.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let core = parts[0]
        let pre: String? = parts.count > 1 && !parts[1].isEmpty ? String(parts[1]) : nil

        let numbers = core.split(separator: ".", omittingEmptySubsequences: false)
        guard numbers.count >= 1, numbers.count <= 3 else { return nil }
        var values: [Int] = []
        for piece in numbers {
            guard let value = Int(piece), value >= 0 else { return nil }
            values.append(value)
        }
        while values.count < 3 { values.append(0) }

        self.init(major: values[0], minor: values[1], patch: values[2], prerelease: pre)
    }

    var description: String {
        let base = "\(major).\(minor).\(patch)"
        if let pre = prerelease { return base + "-" + pre }
        return base
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (nil, _):
            return false            // a release is newer than its pre-release
        case (_, nil):
            return true
        case let (a?, b?):
            return a.compare(b, options: .numeric) == .orderedAscending
        }
    }

    static func == (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        return lhs.major == rhs.major && lhs.minor == rhs.minor
            && lhs.patch == rhs.patch && lhs.prerelease == rhs.prerelease
    }
}
