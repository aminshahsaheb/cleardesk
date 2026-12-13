import CoreGraphics
import Foundation

// Minimal dependency-free test runner for the pure logic in Sources/Core.
// Run with:  bash scripts/test.sh

var failures = 0
var checks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition() {
        failures += 1
        print("FAIL  line \(line): \(message)")
    }
}

func version(_ text: String) -> SemanticVersion {
    guard let v = SemanticVersion(text) else {
        print("FAIL  could not parse version \(text)")
        failures += 1
        return SemanticVersion(major: 0, minor: 0, patch: 0)
    }
    return v
}

// MARK: SemanticVersion

check(version("1.2.3") < version("1.10.0"), "1.2.3 < 1.10.0 (numeric, not textual)")
check(version("v1.0.1") == version("1.0.1"), "leading v is ignored")
check(version("1.1") == version("1.1.0"), "missing patch counts as 0")
check(version("2") > version("1.99.99"), "major wins")
check(version("1.0.0-beta.2") < version("1.0.0"), "pre-release sorts before the release")
check(version("1.0.0-beta.2") < version("1.0.0-beta.10"), "pre-release numbers compare numerically")
check(version("0.0.0-dev") < version("0.0.1"), "dev builds are older than any release")
check(version("1.0.0+build5") == version("1.0.0"), "build metadata is ignored")
check(SemanticVersion("") == nil, "empty string is rejected")
check(SemanticVersion("abc") == nil, "non-numeric is rejected")
check(SemanticVersion("1.2.3.4") == nil, "four components are rejected")
check(SemanticVersion("-1.0.0") == nil, "negative numbers are rejected")
check(version("1.2.3").description == "1.2.3", "description round-trips")

// MARK: UpdateManifest

let goodHash = String(repeating: "ab", count: 32)

func manifestJSON(version: String = "1.1.0",
                  url: String = "https://github.com/aminshahsaheb/cleardesk/releases/download/v1.1.0/ClearDesk.zip",
                  sha: String = goodHash,
                  minimum: String? = "13.0") -> Data {
    var json = "{\"version\":\"\(version)\",\"url\":\"\(url)\",\"sha256\":\"\(sha)\""
    if let minimum = minimum { json += ",\"minimumSystemVersion\":\"\(minimum)\"" }
    json += "}"
    return Data(json.utf8)
}

func decode(_ data: Data) -> UpdateManifest? {
    return try? UpdateManifest.decode(data, owner: "aminshahsaheb", repo: "cleardesk")
}

check(decode(manifestJSON()) != nil, "a valid manifest decodes")
check(decode(manifestJSON(version: "banana")) == nil, "bad version is rejected")
check(decode(manifestJSON(sha: "1234")) == nil, "short checksum is rejected")
check(decode(manifestJSON(sha: String(repeating: "zz", count: 32))) == nil, "non-hex checksum is rejected")
check(decode(manifestJSON(url: "http://github.com/aminshahsaheb/cleardesk/releases/download/v1/ClearDesk.zip")) == nil,
      "plain http is rejected")
check(decode(manifestJSON(url: "https://evil.example.com/aminshahsaheb/cleardesk/releases/download/v1/ClearDesk.zip")) == nil,
      "other hosts are rejected")
check(decode(manifestJSON(url: "https://github.com/someone-else/cleardesk/releases/download/v1/ClearDesk.zip")) == nil,
      "other repositories are rejected")
check(decode(Data("not json".utf8)) == nil, "garbage is rejected")

if let manifest = decode(manifestJSON()) {
    check(manifest.isNewer(than: version("1.0.1")), "1.1.0 is newer than 1.0.1")
    check(!manifest.isNewer(than: version("1.1.0")), "1.1.0 is not newer than itself")
    check(!manifest.isNewer(than: version("2.0.0")), "1.1.0 is not newer than 2.0.0")
    check(manifest.isCompatible(with: OperatingSystemVersion(majorVersion: 14, minorVersion: 2, patchVersion: 0)),
          "macOS 14.2 satisfies a 13.0 minimum")
    check(!manifest.isCompatible(with: OperatingSystemVersion(majorVersion: 12, minorVersion: 6, patchVersion: 0)),
          "macOS 12.6 does not satisfy a 13.0 minimum")
}
if let open = decode(manifestJSON(minimum: nil)) {
    check(open.isCompatible(with: OperatingSystemVersion(majorVersion: 10, minorVersion: 15, patchVersion: 0)),
          "no minimum means any macOS is fine")
}

// MARK: Spring

var settling = Spring(value: 0, target: 1)
var peak = 0.0
for _ in 0..<600 {
    settling.step(1.0 / 60.0)
    peak = max(peak, settling.value)
}
check(settling.isSettled && settling.value == 1, "the spring settles exactly on its target")
check(peak > 1.01, "the default spring overshoots a little (jelly feel)")
check(peak < 1.5, "the default spring does not overshoot wildly")

var coarse = Spring(value: 0, target: 1)
var fine = Spring(value: 0, target: 1)
for _ in 0..<12 { coarse.step(1.0 / 30.0) }
for _ in 0..<24 { fine.step(1.0 / 60.0) }
check(abs(coarse.value - fine.value) < 0.01, "result is independent of the frame rate")

var snapped = Spring(value: 0.3, target: 1)
snapped.snap()
check(snapped.value == 1 && snapped.velocity == 0, "snap() jumps to the target")

// MARK: Placement

let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
let inset: CGFloat = 20
let size = CGSize(width: 96, height: 96)

let nearRight = CGRect(origin: CGPoint(x: 1000 - 96 - 1, y: 300), size: size)
let snapOrigin = Placement.snapped(frame: nearRight, inset: inset, areas: [screen], margin: 12, threshold: 24)
check(abs((snapOrigin.x + inset + 56) - (1000 - 12)) < 0.001, "orb snaps to 12 pt from the right edge")
check(abs(snapOrigin.y - 300) < 0.001, "orb keeps its height when only one edge is close")

let middle = CGRect(origin: CGPoint(x: 400, y: 300), size: size)
let stay = Placement.snapped(frame: middle, inset: inset, areas: [screen], margin: 12, threshold: 24)
check(stay == middle.origin, "orb in the middle of the screen does not move")

let offScreen = CGRect(origin: CGPoint(x: 5000, y: -500), size: size)
let pulled = Placement.clamped(frame: offScreen, inset: inset, areas: [screen], margin: 12)
let pulledOrb = CGRect(x: pulled.x + inset, y: pulled.y + inset, width: 56, height: 56)
check(screen.contains(pulledOrb), "an orb dropped off-screen is pulled back inside")

let second = CGRect(x: 1000, y: 0, width: 1000, height: 800)
let onSecond = CGRect(origin: CGPoint(x: 1400, y: 300), size: size)
check(Placement.bestArea(for: onSecond, in: [screen, second]) == second, "the display with most overlap wins")
check(Placement.bestArea(for: onSecond, in: []) == nil, "no displays means no area")

// MARK: HidingPlan

func plan(hide: Bool, fast: Bool, finder: Bool = false, windowManager: Bool = false) -> [HidingStep] {
    return HidingPlan.steps(wantHidden: hide, fastMode: fast, finderHidden: finder, windowManagerHidden: windowManager)
}

check(plan(hide: true, fast: true) == [.windowManager(hidden: true)], "fast hide uses only the instant method")
check(plan(hide: true, fast: true, windowManager: true) == [], "fast hide does nothing when already hidden that way")
check(plan(hide: true, fast: false) == [.finder(hidden: true)], "classic hide restarts Finder")
check(plan(hide: true, fast: false, finder: true) == [], "classic hide does nothing when already hidden that way")
check(plan(hide: true, fast: false, windowManager: true) == [.finder(hidden: true), .windowManager(hidden: false)],
      "classic hide switches over from the instant method, Finder first")
check(plan(hide: false, fast: true, windowManager: true) == [.windowManager(hidden: false)],
      "showing after a fast hide is instant")
check(plan(hide: false, fast: true, finder: true) == [.finder(hidden: false)],
      "showing icons hidden by an older version restores Finder")
check(plan(hide: false, fast: false, finder: true, windowManager: true)
        == [.windowManager(hidden: false), .finder(hidden: false)],
      "showing undoes both methods")
check(plan(hide: false, fast: true) == [], "showing an already visible desktop does nothing")
check(plan(hide: false, fast: false, windowManager: true) == [.windowManager(hidden: false)],
      "showing works the same in classic mode")

// MARK: WindowManagerKeys and WidgetsPolicy

check(WindowManagerKeys.forStageManager(false)
        == WindowManagerKeys(icons: "StandardHideDesktopIcons", widgets: "StandardHideWidgets"),
      "normal desktop uses the Standard keys")
check(WindowManagerKeys.forStageManager(true)
        == WindowManagerKeys(icons: "HideDesktop", widgets: "StageManagerHideWidgets"),
      "Stage Manager uses its own keys")

func widgets(hide: Bool, enabled: Bool = true, hidden: Bool = false, byUs: Bool = false) -> WidgetsPolicy.Action {
    return WidgetsPolicy.action(wantHidden: hide, enabled: enabled, widgetsCurrentlyHidden: hidden, hiddenByClearDesk: byUs)
}

check(widgets(hide: true) == .hide, "visible widgets are hidden together with the icons")
check(widgets(hide: true, hidden: true) == .leaveAlone, "widgets the user already hid are left alone")
check(widgets(hide: true, enabled: false) == .leaveAlone, "nothing happens when the widgets option is off")
check(widgets(hide: false, byUs: true) == .restore, "widgets ClearDesk hid are restored")
check(widgets(hide: false) == .leaveAlone, "widgets the user hid are never un-hidden")
check(widgets(hide: false, enabled: false, byUs: true) == .restore,
      "turning the option off while hidden still restores what ClearDesk hid")

// MARK: URLCommand

func command(_ text: String) -> URLCommand? {
    guard let url = URL(string: text) else { return nil }
    return URLCommand.parse(url)
}

check(command("cleardesk://hide") == .hide, "cleardesk://hide hides")
check(command("cleardesk://show") == .show, "cleardesk://show shows")
check(command("cleardesk://toggle") == .toggle, "cleardesk://toggle toggles")
check(command("CLEARDESK://Hide") == .hide, "scheme and command are not case sensitive")
check(command("cleardesk://hide/") == .hide, "a trailing slash is fine")
check(command("cleardesk://dance") == nil, "unknown commands are ignored")
check(command("cleardesk://hide/everything") == nil, "extra path parts are rejected")
check(command("cleardesk://hide?now=1") == nil, "queries are rejected")
check(command("cleardesk://hide#x") == nil, "fragments are rejected")
check(command("https://hide") == nil, "other schemes are rejected")
check(command("cleardesk:hide") == nil, "a link without a host is rejected")

// MARK: Result

print("\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
