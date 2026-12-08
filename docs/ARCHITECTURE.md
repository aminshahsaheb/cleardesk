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
    UP --> UM
    UM --> SV
```

- **Core** imports only Foundation and CoreGraphics. It holds everything that can be reasoned about without a screen: version comparison, update-manifest validation, spring physics and window placement. `bash scripts/test.sh` compiles it with `Tests/main.swift` and runs about 40 checks, on every push in CI.
- **App** holds everything that touches macOS: the window, drawing, Finder, the network, the keyboard and the user's settings. It is intentionally thin; decisions are made in Core.

| File | Responsibility |
| --- | --- |
| `main.swift` | Starts the app; exits if another copy is already running. |
| `AppDelegate.swift` | Owns the window, builds the menu, wires everything together. Two flags, `busy` (Finder restarting) and `updating`, keep operations from overlapping. |
| `ButtonView.swift` | Draws the glass orb and runs its animations. Knows nothing about Finder. |
| `DesktopController.swift` | The only code that hides or shows icons. |
| `Updater.swift` | Checks for, downloads, verifies and installs updates. |
| `GlobalHotKey.swift` | System-wide shortcut through the Carbon hot-key API (no permissions needed). |
| `Preferences.swift` | Every setting and its key. |
| `Log.swift` | `os.Logger` categories. |

## Hiding the desktop

Finder draws the desktop icons and reads the `CreateDesktop` preference only when it starts. So ClearDesk:

1. writes `CreateDesktop` (`false` hides the icons),
2. runs `killall Finder`,
3. waits until a Finder with a new process id is running (up to 8 seconds), then a moment more for the desktop to draw.

```mermaid
sequenceDiagram
    participant U as User
    participant B as ButtonView
    participant A as AppDelegate
    participant D as DesktopController
    participant F as Finder
    U->>B: click, or Control-Option-Command-D
    B->>A: onClick
    A->>B: isBusy = true (a light orbits the rim)
    A->>D: setHidden(target)
    D->>D: defaults write CreateDesktop
    D->>F: killall Finder
    F-->>D: a new Finder process appears
    D-->>A: completion(success)
    A->>B: setDesktopHidden(real state)
    B->>B: eye blinks, tint morphs
```

Work happens on a private serial queue, so two toggles can never overlap, and the button shows the state that Finder really has rather than the one that was requested.

**State is never stored by ClearDesk.** The preference itself is the truth. That is why the state survives quitting, crashes and restarts, and why the button re-reads it when you hover it, open the menu, or wake the Mac. If you change it in Terminal, the button catches up.

### Why not cover the desktop with a window instead?

An overlay showing the wallpaper would avoid restarting Finder, but it cannot match the wallpaper exactly: dynamic and video wallpapers, scaling modes, and per-display differences all show up as a visible seam. Restarting Finder is exact and robust, at a cost (below).

### Known costs

- Finder blinks for about a second, and Finder windows reappear after it restarts.
- A file copy running in Finder at that moment is interrupted. ClearDesk cannot detect that.
- If ClearDesk crashes while the icons are hidden, they stay hidden until it starts again, or until you run `defaults write com.apple.finder CreateDesktop -bool true; killall Finder`. Quitting from the menu always restores them first.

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
- If a swap fails, the helper restores the old app. The updater also remembers the version it last tried and will not retry it automatically for 24 hours, so a broken update can never cause a restart loop.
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
- "Hide from Screen Recordings" sets `sharingType = .none`. macOS decides whether capture tools honor it, and recent versions can ignore it for some tools.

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

- On macOS 14 and newer, Stage Manager's "Show items on desktop" setting (`com.apple.WindowManager`) might allow hiding icons instantly without restarting Finder. It needs testing before it can be relied on.
- Notarization, if a developer account becomes available.
- A Homebrew cask.
