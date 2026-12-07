<p align="center">
  <img src="assets/banner.png" alt="ClearDesk: one click, a clean desktop" width="100%">
</p>

<p align="center">
  <a href="https://github.com/aminshahsaheb/cleardesk/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/aminshahsaheb/cleardesk?style=flat-square"></a>
  <img alt="Platform: macOS 13+" src="https://img.shields.io/badge/macOS-13%2B-blue?style=flat-square">
  <img alt="Apple Silicon and Intel" src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-8A4FF5?style=flat-square">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-green?style=flat-square"></a>
</p>

**ClearDesk** is a tiny floating glass button for macOS. Click it and every icon and file on your desktop disappears. Click it again and they all come back. Perfect for screen sharing, recordings, screenshots, or just a moment of calm.

- **One click.** Hide or show the whole desktop.
- **Liquid glass.** A translucent, tinted orb with a bright rim and a springy, jelly-like feel.
- **Always within reach.** The button floats above every window and every Space, and you can drag it anywhere.
- **Updates itself.** Installed copies pick up new releases automatically.
- **Small and private.** No account, no tracking, no network use except checking GitHub for updates.

<p align="center">
  <img src="assets/button-states.png" alt="The two button states" width="360">
</p>

## Design

The button is drawn natively with Core Graphics and behaves like a drop of liquid:

- **Glass:** tinted translucent body, rim light, a specular highlight and a caustic glow on the far edge. Blue-violet when your icons are visible, amber-pink when they are hidden.
- **Jelly:** hover and press use a damped spring, so the orb overshoots slightly and settles.
- **Stretch:** drag it and it elongates along the motion, then wobbles back into a circle.
- **Ripple:** every click sends out a ring.
- **Blink:** toggling makes the eye blink while the tint morphs to the new state.
- **Working light:** while Finder restarts, a small light orbits the rim.

## Install

Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/aminshahsaheb/cleardesk/main/install.sh | bash
```

That downloads the latest release, installs `ClearDesk.app` into `/Applications` and opens it. A round button appears at the bottom-right of your screen.

> **Why Terminal?** ClearDesk is not notarized by Apple (that needs a paid developer account). Installing through the command above avoids the "unidentified developer" warning that appears when you download an app through a browser.

If you prefer to download `ClearDesk.zip` from the [Releases](https://github.com/aminshahsaheb/cleardesk/releases/latest) page yourself, macOS will block the first launch. Unzip it, move it to Applications, then run:

```bash
xattr -dr com.apple.quarantine /Applications/ClearDesk.app
```

## Use

| Action | What it does |
| --- | --- |
| **Click** | Hide the desktop icons (blue button), or show them again (orange button) |
| **Drag** | Move the button anywhere; its position is remembered |
| **Right-click** | Open the menu |

The right-click menu has:

- **Check for Updates…** to look for a new version right now
- **Update Automatically** to turn automatic updates on or off
- **Launch at Login** to start ClearDesk with your Mac
- **ClearDesk on GitHub** and **Quit ClearDesk**

Quitting from the menu always brings your desktop icons back first.

## How automatic updates work

1. About 10 seconds after launch, and then every 6 hours, ClearDesk asks GitHub for the latest release of this repository.
2. If the version is newer, it downloads `ClearDesk.zip`, checks that the bundle identifier matches and that the code signature is intact.
3. It quits, swaps in the new app and reopens itself. Your hidden or shown state is kept.

Turn this off any time with **Update Automatically** in the menu. If an automatic install ever fails, ClearDesk will not retry the same version for 24 hours, and you can always re-run the install command.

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

**The Finder blinks when I click.** That is expected. Hiding the desktop works by restarting Finder, which takes about a second.

**macOS asks whether ClearDesk may modify apps.** This can happen during an automatic update on recent macOS versions. Allow it, or re-run the install command to update.

## Build from source

You need the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/aminshahsaheb/cleardesk.git
cd cleardesk
make install        # builds for this Mac and installs into ~/Applications
```

Other commands:

```bash
bash scripts/build.sh 1.2.3   # universal build + build/ClearDesk.zip
make clean
```

### Project layout

```
Sources/            Swift source (AppKit, no dependencies)
  main.swift          entry point
  AppDelegate.swift   window, menu, toggle and update flow
  ButtonView.swift    the animated round button
  DesktopController.swift   hides / shows the desktop via Finder
  Updater.swift       GitHub Releases updater
Resources/Info.plist
assets/             app icon, banner, button images
scripts/            build.sh, make-icns.sh
install.sh          one-line installer
uninstall.sh        uninstaller
.github/workflows/  CI build and release automation
```

## Releasing a new version

Maintainers only:

1. Add the changes to `CHANGELOG.md` and commit them to `main`.
2. Tag and push:

   ```bash
   git tag v1.0.1
   git push origin v1.0.1
   ```

3. The **Release** workflow builds the universal app and publishes `ClearDesk.zip` on the Releases page. Every installed copy updates itself within a few hours.

## Contributing

Issues and pull requests are welcome. Please open an issue first for larger changes.

## Acknowledgements

The glass look was inspired by Apple's Liquid Glass and by [Glisse](https://github.com/0kzh/glisse) (MIT), a Liquid Glass implementation for the web. ClearDesk shares no code with it; everything here is drawn from scratch in Swift.

## License

[MIT](LICENSE) © 2026 Amin Shahsaheb
