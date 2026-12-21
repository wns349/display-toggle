# Display Toggle for Windows

A small, free tray app that turns a monitor **off as if it were unplugged**, without touching the cable,
and back on with one click or a keyboard shortcut. Same features as the [macOS version](../macos/):

- Tray panel with an on/off switch for each display, plus **Turn All On**, **Settings…** and **Quit**.
- A global keyboard shortcut for each display, set right in its row in Settings. The recorder shows the
  keys as you hold them and refuses combos that are taken (by Windows, another app, another display,
  or common app shortcuts like Ctrl+C). The ⓧ in the field clears it.
- Nicknames: double-click a display's name in Settings (up to 24 characters).
- Launch at login.
- Safe by design:
  - It never turns off your last active display, even if two shortcuts are pressed at once.
  - A turned-off display comes back after a restart, sign-out or replug, and when you quit the app.
    If the app is force-killed, the display comes back the next time the app starts.

Light and dark mode follow Windows. Windows 10 and 11, x64 and Arm64. No admin rights needed.

> **Status:** available on the [Microsoft Store](https://apps.microsoft.com/detail/9p807n5xrtsq). Tested automatically (unit tests, and a
> start-up check on a Windows build machine) and by hand in a Windows VM with virtual monitors.

## Install

**Recommended:** get it from the [Microsoft Store](https://apps.microsoft.com/detail/9p807n5xrtsq). It installs without warnings, updates
itself, and **Launch at login** appears in Task Manager › Startup apps.

**Or** download `DisplayToggle-…-Windows-x64.exe` (or `-arm64` for Windows on Arm) from the
[latest release](https://github.com/wns349/display-toggle/releases/latest) and run it. Each `.exe` is
self-contained: no installer, no .NET install needed. Windows SmartScreen may warn because the file isn't
signed: choose **More info → Run anyway**. Put the `.exe` somewhere permanent before turning on
**Launch at login**.

Opening the app again while it's running shows Settings.

## How it works

Windows has a public API for this: Display Toggle reads the layout with `QueryDisplayConfig` and removes
or re-adds one monitor's path with `SetDisplayConfig`, the same thing Windows Settings does for
"Disconnect this display". It applies changes **without saving them to Windows' display database**, so
a restart, sign-out or replug puts back the layout you set in Windows Settings. When it turns a display
back on, it puts back the layout from before (positions, main display, mirroring), unless you rearranged
your displays in between.

Displays are identified by Windows' device path for the monitor on its connector, so two identical
monitors keep separate shortcuts and nicknames. Moving a monitor to another port makes it a new display.

Shortcuts use `RegisterHotKey`. Some combos are taken in ways no app can detect (for example keys an app
only handles while it's in front); if a shortcut does nothing, pick another.

The Microsoft Store package is built from [`packaging/`](packaging/STORE.md). Settings are kept in `%APPDATA%\DisplayToggle\settings.json`; launch at login uses the per-user `Run` key. (The Store version keeps settings in its own private copy of that folder, and launches through its startup task.) If `settings.json` can't be read, it is kept as `settings.json.bad`. Unexpected errors are logged to `errors.log` in the same folder instead of closing the app.

## Build and test

Needs the [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0).

```powershell
cd windows
dotnet test tests/DisplayToggle.Core.Tests          # unit tests (also run on macOS/Linux)
dotnet run --project src/DisplayToggle              # run the tray app
dotnet publish src/DisplayToggle -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -o out
```

The unit tests cover everything that doesn't need a screen: the last-display guard (including two quick
shortcuts), turning displays off and on through a fake display backend, restoring after a crash,
shortcut rules and conflicts, nicknames and the settings file.

### Checking on a real PC or a VM

`displaytest.exe` (built next to the app) runs the real display calls:

```
displaytest list            the displays Windows sees
displaytest test            turns the second display off for 8 seconds, then back on; ends with RESULT: PASS/FAIL
displaytest guard           tries to turn off every display at once; only one may go off
displaytest restore         recovery: puts back the layout saved in Windows Settings
```

In VirtualBox: shut the VM down, set **Settings → Display → Monitor Count** to 2 and
**Graphics Controller** to VBoxSVGA, start it, install Guest Additions, then turn on the second screen
from the VM window's **View → Virtual Screen 2** menu.

## Project layout

```
src/DisplayToggle.Core       rules with no Windows calls: display list, guard, shortcuts, nicknames, settings
src/DisplayToggle.Platform   Windows display API (QueryDisplayConfig / SetDisplayConfig)
src/DisplayToggle            the tray app (WinForms): panel, Settings, shortcut recorder, icons
src/DisplayTest              displaytest.exe
tests/DisplayToggle.Core.Tests
```
