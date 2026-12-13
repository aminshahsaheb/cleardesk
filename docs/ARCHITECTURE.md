# ClearDesk architecture

ClearDesk is one small AppKit app with no third-party dependencies. This page explains how it is put together, why, and where its limits are.

## Layers

```mermaid
flowchart TB
    subgraph Core["Sources/Core: pure logic, unit-tested"]
        SV[SemanticVersion]
        UM[UpdateManifest]
        SP[Spring]
        PL[Placement]
        HP[HidingPlan]
        WK[WindowManagerKeys]
        UC[URLCommand]
    end
    subgraph App["Sources/App: AppKit"]
        MAIN[main.swift] --> AD[AppDelegate]
        AD --> BV[ButtonView]
        AD --> DC[DesktopController]
        AD --> UP[Updater]
        AD --> HK[GlobalHotKey]
        AD --> PR[Preferences]
    end
    BV --> SP
    AD --> PL
    AD --> UC
    DC --> HP
    DC --> WK
    UP --> UM
    UM --> SV
```

- **Core** imports only Foundation and CoreGraphics. It holds everything that can be reasoned about without a screen: version comparison, update-manifest validation, spring physics, window placement and the choice of how to hide the icons and widgets. `bash scripts/test.sh` compiles it with `Tests/main.swift` and runs about 55 checks, on every push in CI.
- **App** holds everything that touches macOS: the window, drawing, Finder, the network, the keyboard and the user's settings. It is intentionally thin; decisions are made in Core.

| File | Responsibility |
| --- | --- |
| `main.swift` | Starts the app; exits if another copy is already running. |
| `AppDelegate.swift` | Owns the window, builds the menu, wires everything together. Two flags, `busy` (Finder restarting) and `updating`, keep operations from overlapping. |
| `ButtonView.swift` | Draws the glass orb and runs its animations. Knows nothing about Finder. |
| `DesktopController.swift` | The only code that hides or shows icons. Executes the steps `HidingPlan` chooses. |
| `Updater.swift` | Checks for, downloads, verifies and installs updates. |
| `Shell.swift` | Runs system tools with a time limit, so nothing can wait forever. |
| `GlobalHotKey.swift` | System-wide shortcut through the Carbon hot-key API (no permissions needed). |
| `Preferences.swift` | Every setting and its key. |
| `Log.swift` | `os.Logger` categories. |

## Hiding the desktop

There are two methods, and `HidingPlan` (in Core) decides which steps to run from the wanted state, the mode, and what is currently set.

**Fast mode** (macOS 14+). The window manager owns the "Show Items" settings of System Settings > Desktop & Dock. ClearDesk writes them with `defaults write` and the desktop reacts immediately. Finder is not touched: no blink, no wait, nothing to interrupt. macOS keeps one set of keys for the normal desktop and one for Stage Manager, and `WindowManagerKeys` picks the set that matches the current state (`GloballyEnabled` says whether Stage Manager is on):

| | Stage Manager off | Stage Manager on |
| --- | --- | --- |
| Icons (`true` hides) | `StandardHideDesktopIcons` | `HideDesktop` |
| Widgets (`true` hides) | `StandardHideWidgets` | `StageManagerHideWidgets` |

**Classic mode.** Finder reads `CreateDesktop` only when it starts, so ClearDesk:

1. writes `CreateDesktop` (`false` hides the icons),
2. runs `killall Finder`,
3. waits until a Finder with a new process id is running (up to 8 seconds), then a moment more for the desktop to draw.

Fast mode is used when the user wants it (menu, on by default) and the Mac runs macOS 14 or newer. Otherwise classic mode runs.

**Widgets.** With "Also Hide Desktop Widgets" on, hiding also sets the widgets key. `WidgetsPolicy` makes sure ClearDesk never overrides the user: widgets that were already hidden are left alone, and on showing only the key ClearDesk itself switched is put back. That key is the only thing ClearDesk remembers (in its own preferences); everything else is read from the system.

```mermaid
sequenceDiagram
    participant U as User
    participant B as ButtonView
    participant A as AppDelegate
    participant D as DesktopController
    participant S as macOS
    U->>B: click, or Control-Option-Command-D
    B->>A: onClick
    A->>B: isBusy = true
    A->>D: setHidden(target, fast)
    D->>D: HidingPlan.steps(...)
    alt fast mode
        D->>S: defaults write StandardHideDesktopIcons
        S-->>U: icons vanish at once
    else classic mode
        D->>S: defaults write CreateDesktop, killall Finder
        S-->>D: a new Finder process appears
    end
    D-->>A: completion(success)
    A->>B: setDesktopHidden(real state)
    B->>B: eye blinks, tint morphs
```

Work happens on a private serial queue, so two toggles can never overlap, and the button shows the state the system really has rather than the one that was requested.

**ClearDesk does not store whether the icons are hidden.** The system preferences are the truth: the icons are hidden if either says so. That is why the state survives quitting, crashes and restarts, why a change made in System Settings or Terminal is picked up (the button re-reads it when you hover it, open the menu, or wake the Mac), and why **showing** always undoes whichever method hid the icons, even one used by an older version.

### Why not cover the desktop with a window instead?

An overlay showing the wallpaper cannot match the wallpaper exactly: dynamic and video wallpapers, scaling modes and per-display differences all show up as a visible seam. Both preference-based methods are exact.

### Known costs

- Classic mode: Finder blinks for about a second, Finder windows reappear after the restart, and a file copy running in Finder at that moment is interrupted. ClearDesk cannot detect that. After the restart it checks that a new Finder is really running, and starts Finder itself if it is not, so the Mac is never left without one.
- Fast mode relies on system preferences that Apple could change in a future macOS. If it ever stops working, **Fast Mode** can be switched off in the menu to fall back to classic mode.
- If ClearDesk crashes while the icons are hidden, they stay hidden until it starts again, or until you restore them yourself: `defaults write com.apple.WindowManager StandardHideDesktopIcons -bool false` (or `HideDesktop` with Stage Manager on) and `defaults write com.apple.finder CreateDesktop -bool true; killall Finder`. Quitting from the menu always restores them first.

## Staying responsive

The button must never freeze, so a few rules are enforced:

- **The main thread never waits on anything outside the process.** Reading system preferences, asking `SMAppService` about Launch at Login, running `defaults` or `killall`, and the network all happen on background queues and report back on the main queue. Reads and writes use separate queues, so a read never waits behind a change.
- **Every tool has a time limit** (`Shell.run`): it is stopped if it does not finish.
- **A watchdog unlocks the button** if a change to the desktop does not report back within 20 seconds, and quitting has the same safety net.
- **Quit waits for a running change.** Choosing Quit while a change is still in progress lets it finish first, then restores the icons if they ended up hidden, and only then exits (with a hard limit). Otherwise a change that is still running could finish after the app is gone and leave the icons hidden.
- **Refreshing is throttled.** Touching the button re-reads the real desktop state at most every 2 seconds, in the background.
- **Dialogs cannot hide.** ClearDesk has no Dock icon and is often not the active app, and a modal dialog blocks the button. So dialogs are laid out, centered and put in a floating key window before they run. Checking for updates shows the working light while it waits.
- **Copy Diagnostics** (menu) puts the versions, the settings and the relevant system preferences on the clipboard, so a problem can be understood without guessing.

## Automation

`URLCommand` (Core) parses `cleardesk://hide|show|toggle`; `AppDelegate.application(_:open:)` carries the command out. `hide` and `show` read the real state first and only toggle when it differs, so repeating them is harmless. Anything else (other schemes, unknown words, paths, queries) is ignored. The scheme is registered in `Info.plist` (`CFBundleURLTypes`).

Why links and not App Intents: App Intents reach Shortcuts through metadata that Xcode generates at build time, and ClearDesk is built with plain `swiftc`, so the actions would never show up. Shortcuts' "Open URLs" action works with a link and needs nothing extra. If the project ever moves to an Xcode project, App Intents can be revisited.

## Updates

```mermaid
sequenceDiagram
    participant A as ClearDesk
    participant G as GitHub Releases
    participant H as Helper script
    A->>G: GET releases/latest/download/latest.json
    G-->>A: version, url, sha256, minimumSystemVersion
    A->>A: validate manifest, compare versions, check macOS
    A->>G: GET ClearDesk.zip
    A->>A: SHA-256, bundle id, codesign --verify
    A->>H: start with the PIDs and paths
    A->>A: quit
    H->>H: wait for exit, swap bundle, keep a rollback copy
    H->>A: open the new app
    H->>H: new app up for a few seconds? delete the backup, otherwise roll back
```

Every release publishes three files: `ClearDesk.zip`, `ClearDesk.zip.sha256` (for the installer) and `latest.json`:

```json
{
  "version": "1.1.0",
  "url": "https://github.com/aminshahsaheb/cleardesk/releases/download/v1.1.0/ClearDesk.zip",
  "sha256": "<64 hex characters>",
  "minimumSystemVersion": "13.0"
}
```

Design notes:

- `releases/latest/download/latest.json` is a CDN redirect, not an API call, so there is no rate limit. (Versions 1.0.x used the API and keep working: they read the release's tag and `ClearDesk.zip`.)
- The manifest is validated strictly: semantic version, 64 hex characters, `https`, host `github.com`, and a path inside this repository's releases. Anything else is rejected.
- The old copy is kept until the new one has started and stayed up for a few seconds. If it never starts, or is gone after that, the helper puts the old copy back and starts it, so a release that crashes at launch cannot leave an installed app dead. The helper is tested with stand-ins for the system tools (`Tests/update_helper_test.py`).
- If the old copy refuses to quit, the helper stops it; if a swap fails, it restores the old app.
- After unpacking, the new app's version must equal the version in the manifest, besides matching the bundle identifier and passing `codesign --verify`. The updater also remembers the version it last tried and will not retry it automatically for 24 hours, so a broken update can never cause a restart loop.
- The helper logs to `~/Library/Logs/ClearDesk/update.log`.
- The update flow quits without bringing icons back, so your hidden or shown state carries over.

See [SECURITY.md](../SECURITY.md) for the trust model.

## Animation

The orb is a single `NSView` drawn with Core Graphics. A timer runs only while something is moving and stops itself when everything has settled, so an idle ClearDesk uses no CPU.

- Motion is time-based. `Spring` integrates in fixed 1/240 s sub-steps, so 60 Hz and 120 Hz produce the same result, and the timer follows the display's refresh rate.
- Jelly scale, the drag stretch and the pop-in are under-damped springs. Colour morph and hover glow are exponential smoothing. The blink and ripple are fixed-duration.
- With macOS "Reduce motion" on, springs snap, and the ripple, blink and stretch are skipped.
- Only the circle reacts to the mouse; the transparent margin around it is ignored.

## Window behaviour

- A borderless, transparent, floating window on all Spaces, also over full-screen apps.
- After a drag, `Placement.snapped` pulls the orb to 12 pt from a nearby edge and keeps it on screen; the position is saved. If displays change, `Placement.clamped` brings it back.
- "Try to Hide from Screen Capture" sets `sharingType = .none`. This is best effort only: Apple no longer documents it as a way to keep a window out of captures, and recent macOS versions and some capture tools ignore it, so ClearDesk never promises it.
- On launch the saved position is pulled fully onto a display that exists right now, but the saved value itself is not overwritten, so the button returns to its place when a display comes back. The same holds when displays change while running.

## Build and release

```mermaid
flowchart LR
    T[git tag vX.Y.Z] --> R[Release workflow]
    R --> C[CHANGELOG has notes?]
    C --> TS[unit tests]
    TS --> B[universal build and ad-hoc signing]
    B --> M[latest.json and checksum]
    M --> P[GitHub Release]
    P --> U[installed copies update themselves]
```

- `scripts/build.sh` compiles for `arm64` and `x86_64` separately and joins them with `lipo`. The minimum macOS version is read from `Resources/Info.plist`, the single source of truth, and is also published in `latest.json`.
- CI (`ci.yml`) runs ShellCheck, the unit tests and a full build on every push and pull request.
- A release cannot be published without a matching section in `CHANGELOG.md`; that section becomes the release notes.

## Decisions

| Decision | Reason |
| --- | --- |
| Ad-hoc signing, no notarization | Notarization needs a paid Apple Developer account. The installer and the updater avoid the quarantine flag, so Gatekeeper does not interfere. |
| Core Graphics instead of `NSVisualEffectView` | The blur would need view masks and layer transforms that conflict with the stretch and squash animation. The tinted glass look is drawn directly and works the same on every macOS version. |
| `Timer` instead of `CADisplayLink` | `CADisplayLink` on macOS needs macOS 14; ClearDesk supports 13. |
| Carbon hot key | The only global shortcut API that needs no accessibility permission. |
| No Sparkle | The update need is small, and a dependency-free updater is easier to audit. The trade-off is that updates are not signed with an EdDSA key; the checksum guards integrity, and repository security guards authenticity. |

## Ideas for later

- Auto-updating the Homebrew cask from the release workflow.
- Notarization, if a developer account becomes available.
