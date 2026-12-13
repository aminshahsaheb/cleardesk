import Foundation

/// The commands ClearDesk accepts through its `cleardesk://` links, for Shortcuts ("Open URLs"), Terminal
/// (`open "cleardesk://hide"`), Raycast, Alfred and similar tools.
///
/// Only these three words are understood. A link cannot carry anything else: no paths, no queries, and
/// ClearDesk never sends anything back.
enum URLCommand: Equatable {
    /// Hide the desktop icons; does nothing if they are already hidden.
    case hide
    /// Show the desktop icons; does nothing if they are already visible.
    case show
    /// Switch to the other state.
    case toggle

    static func parse(_ url: URL) -> URLCommand? {
        guard url.scheme?.lowercased() == "cleardesk" else { return nil }
        guard url.path.isEmpty || url.path == "/" else { return nil }
        guard url.query == nil, url.fragment == nil else { return nil }

        switch url.host?.lowercased() {
        case "hide": return .hide
        case "show": return .show
        case "toggle": return .toggle
        default: return nil
        }
    }
}
