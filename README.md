<p align="center">
  <img src="assets/banner.png" alt="ClearDesk: one click, a clean desktop" width="100%">
</p>

<p align="center">
  <a href="https://github.com/aminshahsaheb/cleardesk/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/aminshahsaheb/cleardesk/ci.yml?branch=main&style=flat-square&label=CI"></a>
  <a href="https://github.com/aminshahsaheb/cleardesk/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/aminshahsaheb/cleardesk?style=flat-square"></a>
  <img alt="Platform: macOS 13+" src="https://img.shields.io/badge/macOS-13%2B-blue?style=flat-square">
  <img alt="Apple Silicon and Intel" src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-8A4FF5?style=flat-square">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-green?style=flat-square"></a>
</p>

**ClearDesk** is a tiny floating glass button for macOS. Click it and every icon and file on your desktop disappears. Click it again and they all come back. Perfect for screen sharing, recordings, screenshots, or just a moment of calm.

- **One click, or one shortcut.** Hide or show the whole desktop with the button or with <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>D</kbd>.
- **Instant.** On macOS 14 and newer the icons vanish immediately, with no Finder restart, with or without Stage Manager.
- **Widgets too, if you like.** Turn on *Also Hide Desktop Widgets* and they are hidden with the icons and come back as you had them.
- **Liquid glass.** A translucent, tinted orb with a bright rim and a springy, jelly-like feel.
- **Always within reach.** It floats above every window and every Space, clings to the screen edge, and you can drag it anywhere.
- **Tries to stay out of recordings.** The button asks macOS to leave it out of screenshots and screen sharing. macOS does not guarantee that, so test it with your recording tool.
- **Updates itself.** Installed copies pick up new releases automatically, verified by checksum.
- **Small and private.** No account, no tracking, no network use except checking GitHub for updates.

<p align="center">
  <img src="assets/button-states.png" alt="The two button states" width="360">
</p>

## Design

The button is drawn natively with Core Graphics and behaves like a drop of liquid:

- **Glass:** tinted translucent body, rim light, a specular highlight and a caustic glow on the far edge. Blue-violet when your icons are visible, amber-pink when they are hidden.
- **Jelly:** hover and press use a damped spring, so the orb overshoots slightly and settles.
- **Stretch:** drag it and it elongates along the motion, then wobbles back into a circle and clings to a nearby edge.
- **Ripple:** every click sends out a ring.
- **Blink:** toggling makes the eye blink while the tint morphs to the new state.
- **Working light:** while Finder restarts, a small light orbits the rim.

All motion is time-based, so it feels the same on 60 Hz and 120 Hz displays, and it switches off when *Reduce motion* is enabled in System Settings. The button also works with VoiceOver.

## Install

Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/aminshahsaheb/cleardesk/main/install.sh | bash
```

That downloads the latest release, checks its checksum, installs `ClearDesk.app` into `/Applications` and opens it. A glass button appears at the bottom-right of your screen.

> **Why Terminal?** ClearDesk is not notarized by Apple (that needs a paid developer account). Installing through the command above avoids the "unidentified developer" warning that appears when you download an app through a browser.

### With Homebrew

```bash
brew tap aminshahsaheb/tap
brew trust aminshahsaheb/tap
brew install --cask cleardesk
```

`brew trust` is needed because the cask runs one command after installing: it clears macOS's quarantine flag from `ClearDesk.app`, which is what the installer above does as well. You can read it in the [tap](https://github.com/aminshahsaheb/homebrew-tap). ClearDesk updates itself, so `brew upgrade` does not touch it.

To install a specific version with the installer: `CLEARDESK_VERSION=v1.1.0 bash install.sh` after downloading `install.sh`.

If you prefer to download `ClearDesk.zip` from the [Releases](https://github.com/aminshahsaheb/cleardesk/releases/latest) page yourself, macOS will block the first launch. Unzip it, move it to Applications, then run:

```bash
xattr -dr com.apple.quarantine /Applications/ClearDesk.app
```

## Use

| Action | What it does |
| --- | --- |
| **Click** | Hide the desktop icons (blue button), or show them again (orange button) |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>D</kbd> | The same, from anywhere |
| **Drag** | Move the button; it clings to nearby edges and its position is remembered |
| **Right-click** | Open the menu |

The right-click menu has:

- **Hide / Show Desktop Icons**
- **Check for Updates…** to look for a new version right now
- **Update Automatically** to turn automatic updates on or off
- **Launch at Login** to start ClearDesk with your Mac
- **Fast Mode (no Finder restart)** to choose the instant method (macOS 14+)
- **Also Hide Desktop Widgets** to hide widgets together with the icons (off by default)
- **Keyboard Shortcut ⌃⌥⌘D** to turn the shortcut on or off
- **Try to Hide from Screen Capture** to ask macOS to keep the button out of captures (best effort)
- **Reset Button Position**, **Copy Diagnostics**, **ClearDesk on GitHub** and **Quit ClearDesk**

Quitting from the menu always brings your desktop icons back first.

## Automation

ClearDesk understands three links, so other tools can drive it:

| Link | What it does |
| --- | --- |
| `cleardesk://hide` | Hides the desktop icons; does nothing if they are already hidden |
| `cleardesk://show` | Shows them; does nothing if they are already visible |
| `cleardesk://toggle` | Switches to the other state |

From Terminal: `open "cleardesk://hide"`.

In the **Shortcuts** app, add the **Open URLs** action with one of the links. For example, a shortcut that first runs `cleardesk://hide` and then opens your presentation app gives you a one-tap "get ready to present".

Raycast, Alfred and Keyboard Maestro can open the same links. The links carry no data in or out: only these three words work, and ClearDesk never replies.

## How automatic updates work

1. About 10 seconds after launch, and then every 6 hours, ClearDesk reads `latest.json` from the newest release of this repository.
2. If the version is newer and your macOS is new enough, it downloads `ClearDesk.zip` and checks the SHA-256, the bundle identifier and the code signature.
3. It quits, swaps in the new app and reopens itself. Your hidden or shown state is kept.

Turn this off any time with **Update Automatically** in the menu. If an automatic install ever fails, ClearDesk keeps running the current version, will not retry the same update for 24 hours, and writes details to `~/Library/Logs/ClearDesk/update.log`. You can always re-run the install command. The full trust model is in [SECURITY.md](SECURITY.md).

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/aminshahsaheb/cleardesk/main/uninstall.sh | bash
```

This removes the app and restores your desktop icons. If you had enabled **Launch at Login**, switch it off first in the ClearDesk menu, or remove ClearDesk under *System Settings > General > Login Items*.

## Troubleshooting

**My desktop icons are still hidden and ClearDesk is not running.** Run:

```bash
defaults write com.apple.finder CreateDesktop -bool true; killall Finder
```

**The Finder blinks when I click.** That means ClearDesk is in classic mode, which hides the desktop by restarting Finder (about a second). Classic mode is used on macOS 13 or when Fast Mode is off in the menu. In classic mode, avoid toggling while Finder is copying files, because the restart interrupts the copy.

**I click and nothing happens.** Open the menu and turn **Fast Mode** off to use the classic method, then tell us your macOS version in an issue.

**The button still shows up in my recording.** *Try to Hide from Screen Capture* only asks macOS to exclude the button, and recent macOS versions and some capture tools ignore the request. Treat it as a bonus, not a promise: move the button off the recorded area, or use the keyboard shortcut and keep the button out of view.

**The keyboard shortcut does nothing.** Another app may already use ⌃⌥⌘D. Quit that app, or turn the shortcut off in the menu.

**macOS asks whether ClearDesk may modify apps.** This can happen during an automatic update on recent macOS versions. Allow it, or re-run the install command to update.

**Something else is wrong.** Choose **Copy Diagnostics** in the menu and paste the result into an issue. To watch the live log while you reproduce it:

```bash
log stream --predicate 'subsystem == "io.github.aminshahsaheb.cleardesk"' --level debug
```

## Build from source

You need the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/aminshahsaheb/cleardesk.git
cd cleardesk
make test           # unit tests for the pure logic
make install        # builds for this Mac and installs into ~/Applications
```

Other commands:

```bash
bash scripts/build.sh 1.2.3   # universal build + build/ClearDesk.zip
make clean
```

### Project layout

```
Sources/Core/         Pure logic, unit-tested (Foundation only)
  SemanticVersion.swift   version parsing and comparison
  UpdateManifest.swift    validation of latest.json
  Spring.swift            frame-rate independent spring physics
  Placement.swift         keeping the orb on screen, edge snapping
  HidingPlan.swift        which steps hide or show the icons
  WindowManagerKeys.swift preference keys per Stage Manager state, widgets policy
  URLCommand.swift        cleardesk:// links for automation
Sources/App/          The macOS app (AppKit)
  main.swift              entry point
  AppDelegate.swift       window, menu, toggle and update flow
  ButtonView.swift        the animated glass orb
  DesktopController.swift hides / shows the desktop (fast and classic modes)
  Updater.swift           GitHub Releases updater
  GlobalHotKey.swift      system-wide shortcut
  Preferences.swift       all settings
  Log.swift               logging
Tests/main.swift      Dependency-free test runner
Resources/Info.plist
assets/               app icon, banner, button images
scripts/              build, test, icon, manifest and release-notes scripts
docs/ARCHITECTURE.md  how it all fits together
install.sh            one-line installer
uninstall.sh          uninstaller
.github/workflows/    CI (lint, test, build) and release automation
```

How the pieces fit together, and why, is explained in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Releasing a new version

Maintainers only:

1. Move the notes from **Unreleased** to a new `## [X.Y.Z] - date` section in `CHANGELOG.md` and commit to `main`. The release is refused without it, and that section becomes the release notes.
2. Tag and push:

   ```bash
   git tag vX.Y.Z
   git push origin vX.Y.Z
   ```

3. The **Release** workflow runs the tests, builds the universal app and publishes `ClearDesk.zip`, its checksum and `latest.json`. Every installed copy updates itself within a few hours.

## Contributing

Issues and pull requests are welcome. Please open an issue first for larger changes, and run `make test` before you send a pull request.

## Acknowledgements

The glass look was inspired by Apple's Liquid Glass and by [Glisse](https://github.com/0kzh/glisse) (MIT), a Liquid Glass implementation for the web. ClearDesk shares no code with it; everything here is drawn from scratch in Swift.

## License

[MIT](LICENSE) © 2026 Amin Shahsaheb
