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
  - If the last lit screen is unplugged, the displays you turned off come back on.
  - Around sleep, turned-off displays are turned back on, and go off again about 5 seconds after waking, or a second after you unlock the Mac if that is later, once another screen is really lit. Until then they show a picture.

## Requirements

- macOS 13 Ventura or later, on Intel or Apple Silicon (universal binary).

## Install

**Download:** get `DisplayToggle-…-macOS.dmg` from the [latest release](https://github.com/wns349/display-toggle/releases/latest), open it, and drag **Display Toggle** into Applications. Nothing else is installed; to remove it, drag it to the Trash.

### First launch: "Apple could not verify…"

The app is free and open source but not notarized by Apple (that needs a paid Apple Developer account), so macOS blocks it the first time you open it. To allow it, once:

1. Open **Display Toggle** from Applications. When the warning appears, click **Done** (not Move to Trash).
2. Open **System Settings › Privacy & Security** and scroll down to **Security**. Next to "Display Toggle was blocked…", click **Open Anyway**.
3. Confirm with your password or Touch ID, then click **Open Anyway** again.

On macOS 14 and earlier you can instead right-click (Control-click) the app in Applications, choose **Open**, then **Open** again. (macOS 15 removed that shortcut, so use the steps above.)

After that it opens normally. Once it's running, open the app again (from Finder, Launchpad or Spotlight) to show Settings.

### Or build it yourself

Only the Xcode Command Line Tools are needed, not Xcode:

```bash
xcode-select --install   # if you don't have the tools yet
git clone https://github.com/wns349/display-toggle.git
cd display-toggle/macos
./scripts/install.sh      # builds, copies to /Applications, and opens it
```

`scripts/install.sh` also updates an existing copy. To only build, run `./scripts/build-app.sh`; the app lands in `build/DisplayToggle.app`. An app you build yourself isn't blocked by the warning above.

## How it works

macOS has no public API for disabling a connected display. Display Toggle uses `CGSConfigureDisplayEnabled`, a private CoreGraphics/SkyLight function. It looks the function up at runtime and applies the change inside a standard `CGBeginDisplayConfiguration` / `CGCompleteDisplayConfiguration` transaction with **session scope**, so macOS undoes it by itself on logout, reboot or replug.

**Caveat:** private APIs can change or disappear in any macOS update. If the function is missing, the menu says so and nothing else happens. The app can't be distributed on the Mac App Store for the same reason.

Shortcuts use Carbon `RegisterEventHotKey`, so no Accessibility permission is needed.

To set one, click the field in Settings and press the combination; the keys you hold show as you press them. A shortcut needs ⌘, ⌃ or ⌥ (F-keys can be used alone). The recorder refuses, with a short note, combinations that are already used by another Display Toggle shortcut, by macOS (System Settings › Keyboard › Keyboard Shortcuts), by another app that registered it as a global hotkey, or that are common app shortcuts such as ⌘Q or ⌘C. Some apps claim keys in ways that can't be detected (menu shortcuts inside an app, or tools that watch the keyboard directly); if a shortcut does nothing, pick another.

## Tests

```bash
scripts/test.sh              # unit tests: display keys, nicknames, last-display guard, display order,
                             # shortcut rules and recorder keys (no displays touched, no permissions)
scripts/test-shortcuts.sh    # live checks: macOS's shortcut list and real hotkey registration
scripts/test-last-display.sh # real displays: two quick turn-offs leave one on (about 2 s, then all back on)
```

The unit tests are a plain executable because Command Line Tools have no XCTest. CI runs them and builds the app on every change.

## Project layout

```
Sources/DisplayToggle/
  DisplayToggleApp.swift   menu bar app and panel; one copy at a time
  DisplayManager.swift     enumerate displays, turn them on/off, nicknames
  Display.swift            a display as the UI shows it, and the row order
  DisplayKeys.swift        stable display keys, nickname rules
  LastDisplayGuard.swift   never turn off the last display, even with quick repeated shortcuts
  SleepRestore.swift       turn our displays back on before sleep and off again after waking
  HotKeys.swift            global shortcuts
  HotKeyAction.swift       what a shortcut does, as saved in preferences
  ShortcutRules.swift      which shortcuts are allowed, and what Esc/Delete do while recording
  SettingsView.swift       settings window and shortcut recorder
Tests/Unit/                unit tests (scripts/test.sh)
Tests/ShortcutRules/       live-system shortcut checks (scripts/test-shortcuts.sh)
Tests/LastDisplay/         real-display guard check (scripts/test-last-display.sh)
scripts/build-app.sh       builds build/DisplayToggle.app
spike/                     original command-line feasibility test
```

## License

MIT. See [LICENSE](../LICENSE).
