# Display Toggle for macOS

A small, free macOS menu bar app that turns an external monitor **off as if it were unplugged**, without touching the cable. Windows move to your other screens, and the monitor drops out of the desktop arrangement. Turn it back on with one click or a keyboard shortcut.

## Features

- Menu bar panel with an on/off switch for each display, plus **Turn All On**.
- A global keyboard shortcut you choose for each display, set right in its row in Settings.
- An optional nickname for each display (double-click its name in Settings), to tell identical monitors apart.
- Launch at login.
- Safe by design:
  - It never turns off your last active display, even if two shortcuts are pressed at once.
  - A turned-off display comes back on after a restart, logout or replug, and when you quit the app. Nothing is saved between runs.

## Requirements

- macOS 13 Ventura or later, on Intel or Apple Silicon (universal binary).

## Install

Build it yourself (only the Xcode Command Line Tools are needed, not Xcode):

```bash
xcode-select --install   # if you don't have the tools yet
git clone https://github.com/wns349/display-toggle.git
cd display-toggle/macos
./scripts/install.sh      # builds, copies to /Applications, and opens it
```

`scripts/install.sh` also updates an existing copy. To only build, run `./scripts/build-app.sh`; the app lands in `build/DisplayToggle.app`.

The app is ad-hoc signed, not notarized. If macOS blocks it the first time, right-click the app, choose **Open**, then confirm. Once it's running, open the app again (from Finder, Launchpad or Spotlight) to show Settings.

## How it works

macOS has no public API for disabling a connected display. Display Toggle uses `CGSConfigureDisplayEnabled`, a private CoreGraphics/SkyLight function. It looks the function up at runtime and applies the change inside a standard `CGBeginDisplayConfiguration` / `CGCompleteDisplayConfiguration` transaction with **session scope**, so macOS undoes it by itself on logout, reboot or replug.

**Caveat:** private APIs can change or disappear in any macOS update. If the function is missing, the menu says so and nothing else happens. The app can't be distributed on the Mac App Store for the same reason.

Shortcuts use Carbon `RegisterEventHotKey`, so no Accessibility permission is needed.

To set one, click the field in Settings and press the combination; the keys you hold show as you press them. A shortcut needs ⌘, ⌃ or ⌥ (F-keys can be used alone). The recorder refuses, with a short note, combinations that are already used by another Display Toggle shortcut, by macOS (System Settings › Keyboard › Keyboard Shortcuts), by another app that registered it as a global hotkey, or that are common app shortcuts such as ⌘Q or ⌘C. Some apps claim keys in ways that can't be detected (menu shortcuts inside an app, or tools that watch the keyboard directly); if a shortcut does nothing, pick another. Run the recorder's rule checks with `scripts/test-shortcuts.sh`.

## Project layout

```
Sources/DisplayToggle/
  DisplayToggleApp.swift   menu bar app and menu
  DisplayManager.swift     enumerate displays, turn them on/off, nicknames
  DisplayKeys.swift        stable display keys, nickname rules (tested by scripts/test-display-keys.sh)
  HotKeys.swift            global shortcuts
  ShortcutRules.swift      which shortcuts are allowed (tested by scripts/test-shortcuts.sh)
  SettingsView.swift       settings window and shortcut recorder
scripts/build-app.sh       builds build/DisplayToggle.app
scripts/install.sh         builds and installs to /Applications
scripts/make-icon.swift    draws Resources/AppIcon-1024.png
spike/                     original command-line feasibility test
```

## License

MIT. See [LICENSE](../LICENSE).
