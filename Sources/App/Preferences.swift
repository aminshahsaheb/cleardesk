import AppKit

/// Every user setting in one place, so the keys can never drift apart.
enum Preferences {

    private enum Key {
        static let autoUpdate = "autoUpdateEnabled"
        static let fastMode = "fastModeEnabled"
        static let hideWidgets = "alsoHideWidgets"
        static let widgetsKeyHiddenByUs = "widgetsKeyHiddenByClearDesk"
        static let globalShortcut = "globalShortcutEnabled"
        static let hideFromCapture = "hideFromScreenCapture"
        static let windowOrigin = "buttonWindowOrigin"
        static let attemptVersion = "lastUpdateAttemptVersion"
        static let attemptDate = "lastUpdateAttemptDate"
    }

    private static var defaults: UserDefaults { return UserDefaults.standard }

    private static func bool(_ key: String, default fallback: Bool) -> Bool {
        return (defaults.object(forKey: key) as? Bool) ?? fallback
    }

    /// Install new versions automatically (on by default).
    static var autoUpdate: Bool {
        get { return bool(Key.autoUpdate, default: true) }
        set { defaults.set(newValue, forKey: Key.autoUpdate) }
    }

    /// Use the instant method to hide the icons when this Mac supports it (on by default).
    static var fastMode: Bool {
        get { return bool(Key.fastMode, default: true) }
        set { defaults.set(newValue, forKey: Key.fastMode) }
    }

    /// Also hide the desktop widgets (macOS 14+) together with the icons (off by default: changing the
    /// widget setting can make macOS rearrange them, so this is the user's choice).
    static var hideWidgets: Bool {
        get { return bool(Key.hideWidgets, default: false) }
        set { defaults.set(newValue, forKey: Key.hideWidgets) }
    }

    /// The widgets key ClearDesk set to "hidden", so that showing can put exactly that back.
    static var widgetsKeyHiddenByUs: String? {
        get { return defaults.string(forKey: Key.widgetsKeyHiddenByUs) }
        set {
            if let key = newValue {
                defaults.set(key, forKey: Key.widgetsKeyHiddenByUs)
            } else {
                defaults.removeObject(forKey: Key.widgetsKeyHiddenByUs)
            }
        }
    }

    /// Global keyboard shortcut Control-Option-Command-D (on by default).
    static var globalShortcut: Bool {
        get { return bool(Key.globalShortcut, default: true) }
        set { defaults.set(newValue, forKey: Key.globalShortcut) }
    }

    /// Ask macOS to leave the button out of screenshots and screen sharing (on by default).
    static var hideFromCapture: Bool {
        get { return bool(Key.hideFromCapture, default: true) }
        set { defaults.set(newValue, forKey: Key.hideFromCapture) }
    }

    /// Where the user left the button.
    static var windowOrigin: NSPoint? {
        get {
            guard let text = defaults.string(forKey: Key.windowOrigin) else { return nil }
            return NSPointFromString(text)
        }
        set {
            if let point = newValue {
                defaults.set(NSStringFromPoint(point), forKey: Key.windowOrigin)
            } else {
                defaults.removeObject(forKey: Key.windowOrigin)
            }
        }
    }

    // MARK: Update attempts (guards against a restart loop if installing ever fails)

    static func recordUpdateAttempt(_ version: String) {
        defaults.set(version, forKey: Key.attemptVersion)
        defaults.set(Date(), forKey: Key.attemptDate)
        defaults.synchronize()
    }

    /// True if this version was already attempted in the last 24 hours.
    static func recentlyAttemptedUpdate(_ version: String) -> Bool {
        guard defaults.string(forKey: Key.attemptVersion) == version,
              let date = defaults.object(forKey: Key.attemptDate) as? Date else { return false }
        return Date().timeIntervalSince(date) < 24 * 60 * 60
    }
}
