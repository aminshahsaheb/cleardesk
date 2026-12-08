import Foundation

/// The `com.apple.WindowManager` preference keys that control what is drawn on the desktop.
/// macOS keeps one set for the normal desktop and another for when Stage Manager is on
/// (System Settings > Desktop & Dock > "Show Items: On Desktop / In Stage Manager").
struct WindowManagerKeys: Equatable {
    /// `true` hides the desktop icons.
    let icons: String
    /// `true` hides the desktop widgets (macOS 14+).
    let widgets: String

    static func forStageManager(_ stageManagerOn: Bool) -> WindowManagerKeys {
        if stageManagerOn {
            return WindowManagerKeys(icons: "HideDesktop", widgets: "StageManagerHideWidgets")
        }
        return WindowManagerKeys(icons: "StandardHideDesktopIcons", widgets: "StandardHideWidgets")
    }
}

/// Decides what to do with the desktop widgets when the icons are hidden or shown.
///
/// ClearDesk only ever un-hides widgets that it hid itself, so it never overrides a choice the user made
/// in System Settings.
enum WidgetsPolicy {

    enum Action: Equatable {
        case hide
        case restore
        case leaveAlone
    }

    static func action(wantHidden: Bool,
                       enabled: Bool,
                       widgetsCurrentlyHidden: Bool,
                       hiddenByClearDesk: Bool) -> Action {
        if wantHidden {
            return (enabled && !widgetsCurrentlyHidden) ? .hide : .leaveAlone
        }
        return hiddenByClearDesk ? .restore : .leaveAlone
    }
}
