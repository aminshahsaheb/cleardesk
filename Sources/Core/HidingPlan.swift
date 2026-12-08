import Foundation

/// One change that hides or shows the desktop icons.
enum HidingStep: Equatable {
    /// The "Show items on desktop" setting of Stage Manager (macOS 14+). It takes effect immediately and
    /// Finder is not touched.
    case windowManager(hidden: Bool)
    /// Finder's `CreateDesktop` preference. Finder reads it only at launch, so this needs a Finder restart.
    case finder(hidden: Bool)
}

/// Decides which steps are needed to reach the wanted state, given what is currently set.
/// Pure logic, so every combination can be unit-tested.
enum HidingPlan {

    /// - Parameters:
    ///   - wantHidden: the state the user asked for.
    ///   - fastMode: use the instant method when hiding (needs macOS 14+ and Stage Manager off).
    ///   - finderHidden: Finder's `CreateDesktop` is currently false.
    ///   - windowManagerHidden: `StandardHideDesktopIcons` is currently true.
    static func steps(wantHidden: Bool,
                      fastMode: Bool,
                      finderHidden: Bool,
                      windowManagerHidden: Bool) -> [HidingStep] {
        var steps: [HidingStep] = []

        if wantHidden {
            if fastMode {
                if !windowManagerHidden {
                    steps.append(.windowManager(hidden: true))
                }
            } else {
                // Classic method. Hide through Finder first, so the icons never flash back.
                if !finderHidden {
                    steps.append(.finder(hidden: true))
                }
                if windowManagerHidden {
                    steps.append(.windowManager(hidden: false))
                }
            }
        } else {
            // Showing always undoes whichever methods are active, whatever mode is selected now.
            if windowManagerHidden {
                steps.append(.windowManager(hidden: false))
            }
            if finderHidden {
                steps.append(.finder(hidden: false))
            }
        }
        return steps
    }
}
