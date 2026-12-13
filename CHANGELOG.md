# Changelog

All notable changes to ClearDesk are listed here.
The format follows [Keep a Changelog](https://keepachangelog.com/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.5.0] - 2026-12-14

### Added
- **Links for automation:** `cleardesk://hide`, `cleardesk://show` and `cleardesk://toggle`. Use them from Shortcuts (the "Open URLs" action), Terminal (`open "cleardesk://hide"`), Raycast, Alfred, Keyboard Maestro and similar tools. `hide` and `show` check the real state first, so running them twice is harmless. Nothing else can be sent through a link, and ClearDesk never answers.

## [1.4.0] - 2026-12-13

### Fixed
- **Quit while a change is running** could close ClearDesk without restoring the icons, if that change then finished in the background. Quit now waits for the running change, restores the icons if needed, and only then exits.
- **Classic mode now checks that Finder really came back.** If it does not, ClearDesk starts Finder itself, and if the restart did not happen at all it reports the change as failed instead of pretending it worked.
- The start position is pulled fully onto a display that exists, instead of only needing to touch one. The saved position is kept, so the button returns to its place when a display comes back.

### Changed
- **Updates are now transactional.** The old copy is kept until the new one has started and stayed up for a few seconds. If it does not, the old copy is put back and started, so a faulty release cannot leave an installed app dead.
- The unpacked app's version must match the version announced in `latest.json`.
- "Hide from Screen Recordings" is now called **Try to Hide from Screen Capture**, and the README no longer promises it. It is best effort: recent macOS versions and some capture tools ignore it.

### Removed
- The sound that played when copying diagnostics.

### Added
- Tests for the update helper script (`Tests/update_helper_test.py`), run by `scripts/test.sh` and in CI.

## [1.3.1] - 2026-12-10

### Fixed
- **The button could freeze after "Check for Updates".** The result dialog could open behind other windows, and a modal dialog blocks the button, so it looked stuck. Dialogs now open in front, centered, and are always visible.
- **No feedback while checking for updates.** A slow network meant up to 20 silent seconds. The working light now orbits the button while it checks, and the menu says "Checking for Updates…".
- **The main thread no longer waits on the system.** Reading the desktop settings, asking about Launch at Login and running tools all happen in the background, so hovering the button or opening its menu can never make it stutter. The desktop state is re-read at most every 2 seconds.
- **No more stuck "busy" button.** Every `defaults` and `killall` call has a time limit, and a watchdog unlocks the button if a change ever fails to report back. Quitting can no longer hang either.
- The update helper now stops an old copy that refuses to quit, so a stuck copy cannot block the new one from starting.
- Downloads are limited to 2 minutes; unpacking and signature checks have time limits.

### Changed
- **"Also Hide Desktop Widgets" is now off by default.** Changing the widget setting can make macOS rearrange widgets, so it is your choice. Widgets that ClearDesk hid under 1.3.0 are still restored when you show the desktop.

### Added
- **Copy Diagnostics** in the menu copies a short report (versions, settings and the state of the system preferences) to the clipboard, to paste into a bug report.

## [1.3.0] - 2026-12-09

### Added
- **Stage Manager support.** Fast Mode now also works with Stage Manager on: ClearDesk uses the "In Stage Manager" setting then, and the normal "On Desktop" setting otherwise.
- **Also Hide Desktop Widgets** (macOS 14+, on by default): desktop widgets are hidden together with the icons. ClearDesk only un-hides widgets it hid itself, so a choice you made in System Settings is never overridden.
- Installation through Homebrew from a personal tap (see the README).

### Changed
- Fast Mode is available on every Mac with macOS 14 or newer; it no longer depends on Stage Manager being off.

## [1.2.0] - 2026-12-08

### Added
- **Fast Mode**: on macOS 14 and newer (with Stage Manager off), the desktop icons are now hidden and shown instantly through the "Show items on desktop" setting. Finder is no longer restarted, so there is no blink, no wait, and no risk of interrupting a file copy. It is on by default and can be turned off in the menu.
- Icons hidden or shown in System Settings (Desktop & Dock) are picked up by the button as well.

### Changed
- Classic mode (restarting Finder) is still used on macOS 13, with Stage Manager on, or when Fast Mode is off.
- Showing the icons always undoes whichever method hid them, including icons hidden by an older ClearDesk.
- The choice of method lives in `Core/HidingPlan` and is covered by unit tests.

## [1.1.0] - 2026-12-08

### Added
- Global keyboard shortcut Control-Option-Command-D to hide or show the desktop (can be turned off in the menu).
- "Hide from Screen Recordings" option, on by default, so the button stays out of screenshots and screen sharing where macOS allows it.
- The button clings to a nearby screen edge after you drag it, and can never be lost off-screen. New "Reset Button Position" menu item.
- The button pops in on launch, checks the real desktop state when you hover it or open the menu, and follows changes made elsewhere (for example in Terminal).
- VoiceOver support, and "Reduce motion" is respected.
- `docs/ARCHITECTURE.md`, `SECURITY.md`, and a unit test suite (`make test`).

### Changed
- ClearDesk now waits until Finder is really back before it re-enables the button, so a quick double click can no longer fight a restarting Finder.
- Updates are described by a small `latest.json` file on each release and verified with a SHA-256 checksum. Checking no longer uses the GitHub API, so it has no rate limit.
- Animations are time-based, so they feel identical on 60 Hz and 120 Hz displays.
- Only the glass orb itself reacts to the mouse; the transparent margin around it no longer lights up or captures clicks.
- The installer verifies the download against its checksum and can install a specific version.
- The code is split into a tested `Core` layer and the macOS `App` layer; settings and logging each live in one place.

### Security
- Updates may only be downloaded from this repository's releases, and must match the published checksum, bundle identifier and code signature.
- The update helper refuses to touch anything that is not an `.app` and logs to `~/Library/Logs/ClearDesk/update.log`.

## [1.0.1] - 2026-12-07

### Added
- Liquid-glass look: tinted translucent orb with rim light, specular highlight and caustic glow.
- Jelly spring animations, drag stretch, click ripple, eye blink on toggle and a working light while Finder restarts.

## [1.0.0] - 2026-12-07

### Added
- Floating round button that hides and shows all desktop icons with one click.
- Right-click menu: check for updates, automatic updates, launch at login, quit.
- Automatic updates from GitHub Releases (checked at launch and every 6 hours).
- Universal build (Apple Silicon and Intel), macOS 13 or newer.
- One-line installer and uninstaller.
