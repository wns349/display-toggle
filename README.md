<p align="center"><img src="docs/icon.png" width="128" alt="Display Toggle icon"></p>

# Display Toggle

A small, free macOS menu bar app that turns an external monitor **off as if it were unplugged**, without touching the cable. Windows move to your other screens, and the monitor drops out of the desktop arrangement. Turn it back on with one click or a keyboard shortcut.

<p align="center"><img src="docs/settings.png" width="420" alt="Settings window"></p>

## Features

- Menu bar list of your displays: click one to turn it off or on.
- **Enable All Displays** in one click.
- Global keyboard shortcuts you choose: one per external display, plus one for "enable all".
- Launch at login.
- Safe by design:
  - It never turns off your last active display.
  - A turned-off display comes back on after a restart, logout or replug, and when you quit the app. Nothing is saved between runs.

## Requirements

- macOS 13 Ventura or later, on Intel or Apple Silicon (universal binary).

## Install

Build it yourself (only the Xcode Command Line Tools are needed, not Xcode):

```bash
xcode-select --install   # if you don't have the tools yet
git clone https://github.com/wns349/display-toggle.git
cd display-toggle
./scripts/install.sh      # builds, copies to /Applications, and opens it
```

`scripts/install.sh` also updates an existing copy. To only build, run `./scripts/build-app.sh`; the app lands in `build/DisplayToggle.app`.

The app is ad-hoc signed, not notarized. If macOS blocks it the first time, right-click the app, choose **Open**, then confirm. Once it's running, open the app again (from Finder, Launchpad or Spotlight) to show Settings.

## How it works

macOS has no public API for disabling a connected display. Display Toggle uses `CGSConfigureDisplayEnabled`, a private CoreGraphics/SkyLight function. It looks the function up at runtime and applies the change inside a standard `CGBeginDisplayConfiguration` / `CGCompleteDisplayConfiguration` transaction with **session scope**, so macOS undoes it by itself on logout, reboot or replug.

**Caveat:** private APIs can change or disappear in any macOS update. If the function is missing, the menu says so and nothing else happens. The app can't be distributed on the Mac App Store for the same reason.

Shortcuts use Carbon `RegisterEventHotKey`, so no Accessibility permission is needed.

## Project layout

```
Sources/DisplayToggle/
  DisplayToggleApp.swift   menu bar app and menu
  DisplayManager.swift     enumerate displays, turn them on/off
  HotKeys.swift            global shortcuts
  SettingsView.swift       settings window and shortcut recorder
scripts/build-app.sh       builds build/DisplayToggle.app
scripts/install.sh         builds and installs to /Applications
scripts/make-icon.swift    draws Resources/AppIcon-1024.png
spike/                     original command-line feasibility test
```

## License

MIT. See [LICENSE](LICENSE).
