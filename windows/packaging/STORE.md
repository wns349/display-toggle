# Publishing to the Microsoft Store

The Store version is an MSIX package. Microsoft signs it, so Windows installs it without the
"Windows protected your PC" (SmartScreen) warning that the plain `.exe` shows, and keeps it updated.

## What's in this folder

| File | What it is |
| --- | --- |
| `AppxManifest.xml` | Package manifest template (name, icons, launch-at-login startup task) |
| `Assets/` | Store and Start menu icons, made from the app icon |
| `build-msix.ps1` | Builds `DisplayToggle_<version>.msixbundle` (x64 + ARM64) |
| `Install.cmd`, `Install-TestPackage.ps1` | Install the self-signed test build on a PC (double-click `Install.cmd`) |

CI builds a self-signed test bundle on every push (artifact **DisplayToggle-store-test-package**).

## Try the Store version before submitting

1. Download the **DisplayToggle-store-test-package** artifact from the latest Windows run and unzip it.
2. Double-click `Install.cmd` and accept the admin prompt
   (it trusts the test certificate, then installs).
3. Open **Display Toggle** from the Start menu. Check the tray panel, a shortcut, and that
   **Launch at login** turns on (it also appears in Task Manager > Startup apps).

## One-time setup

1. Create a free individual developer account at https://storedeveloper.microsoft.com
   (ID verification can take a few days).
2. In Partner Center: **Apps and games > New product > MSIX or PWA app**, reserve the name **Display Toggle**.
3. Open **Product management > Product identity** and copy three values into the repository's
   Actions variables (GitHub > Settings > Secrets and variables > Actions > **Variables**). They are not secret.

   | Variable | Partner Center field | Looks like |
   | --- | --- | --- |
   | `STORE_IDENTITY_NAME` | Package/Identity/Name | `12345JunsungLim.DisplayToggle` |
   | `STORE_PUBLISHER` | Package/Identity/Publisher | `CN=XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX` |
   | `STORE_PUBLISHER_DISPLAY_NAME` | Package/Properties/PublisherDisplayName | `Junsung Lim` |

4. Re-run the Windows workflow. It now also uploads **DisplayToggle-store-upload**, the bundle to submit.

## Each submission

Partner Center > Display Toggle > **Start submission**:

- **Pricing and availability:** Free; all markets.
- **Properties:** Category **Utilities + tools**. Privacy policy URL:
  `https://github.com/wns349/display-toggle/blob/main/PRIVACY.md`. Website: `https://github.com/wns349/display-toggle`.
- **Age ratings:** complete the questionnaire (no user interaction, no data sharing → rated 3+/Everyone).
- **Packages:** upload the `.msixbundle` from **DisplayToggle-store-upload**.
- **Store listings (English):** paste the text below and add screenshots.
- **Submission options > Restricted capabilities:** the package uses `runFullTrust`. Explanation to paste:
  > Display Toggle is a desktop (Win32) system tray app. It needs full trust to turn displays on and off
  > with the Windows display configuration API (SetDisplayConfig) and to register the global keyboard
  > shortcuts the user sets (RegisterHotKey).

Certification usually takes 1 to 3 business days.

For an update, raise `<Version>` in `windows/Directory.Build.props`, let CI build, and upload the new bundle.

## Store listing text

**Product name:** Display Toggle

**Short description** (shown at the top):
> Turn external monitors off and on from the system tray, as if you unplugged them.

**Description:**
> Display Toggle turns an external monitor off and back on without unplugging the cable. When a display
> is off, Windows treats it as disconnected: your windows move to the screens that are still on, and the
> mouse can't wander onto it.
>
> • A switch for each display in the system tray
> • Keyboard shortcuts you choose, one per display
> • Nicknames to tell identical monitors apart
> • Never turns off your last display
> • Everything comes back on when you quit, sign out, restart or replug the monitor
>
> It's small, free and open source, with no ads, accounts or data collection.

**What's new in this version:** First release.

**Features** (one per line):
> Turn any display off or on from the system tray
> Set a keyboard shortcut for each display
> Give monitors nicknames
> Your last display always stays on
> Displays come back on when you quit or restart

**Search terms** (up to 7): monitor, display, turn off monitor, external monitor, disable display, multi monitor, second screen

**Copyright:** © 2026 Junsung Lim. MIT License.

## Screenshots

At least one, 1366×768 or larger (PNG). Good ones:

1. The tray panel open over the taskbar, with one display switched off.
2. The Settings window with display names, shortcuts and switches.

Set the VM's resolution to 1920×1080 first, then use **Win+Shift+S** or the Snipping Tool.
