# Security

## Reporting a problem

Please do not open a public issue for a security problem. Use GitHub's private reporting instead:
**Security tab > Report a vulnerability** on this repository.

## How updates are trusted

ClearDesk updates itself from this repository's GitHub Releases. In short:

1. It reads `latest.json` from the newest release (HTTPS, from `github.com`).
2. The manifest may only point to a download inside `github.com/aminshahsaheb/cleardesk/releases/download/`. Anything else is rejected.
3. The downloaded zip must match the SHA-256 in the manifest, must contain an app with the same bundle identifier, and must pass `codesign --verify`.
4. Only then is the installed app swapped. If anything fails, the current version keeps running.

What this protects against: damaged downloads, wrong files, and a manifest that points off-site.
What it does not protect against: someone who gains write access to this GitHub repository could publish a malicious release. Keep two-factor authentication on for the account that owns the repository.

ClearDesk is signed ad hoc and is not notarized by Apple, which needs a paid developer account.

## What ClearDesk touches on your Mac

- It sets "Show items on desktop" preferences of the window manager (`com.apple.WindowManager`: `StandardHideDesktopIcons` and `StandardHideWidgets`, or `HideDesktop` and `StageManagerHideWidgets` while Stage Manager is on) to hide or show desktop icons and widgets instantly. In classic mode it sets Finder's `CreateDesktop` preference instead and restarts Finder.
- It stores its own settings in `~/Library/Preferences/io.github.aminshahsaheb.cleardesk.plist`.
- It writes an update log to `~/Library/Logs/ClearDesk/update.log`.
- Its only network traffic is the update check and download from GitHub.
