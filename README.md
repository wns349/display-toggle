<p align="center"><img src="docs/icon.png" width="128" alt="Display Toggle icon"></p>

# Display Toggle

Turn an external monitor **off as if it were unplugged**, without touching the cable, from the menu bar or with a keyboard shortcut. Windows move to your other screens, and the monitor comes back with one click, or by itself after a restart, a replug, or quitting the app. It never turns off your last screen.

<p align="center"><img src="docs/settings.png" width="420" alt="Settings window"></p>

## Platforms

| Platform | Status | Folder |
| --- | --- | --- |
| macOS 13+ (Intel and Apple Silicon) | Available | [`macos/`](macos/) |
| Windows 10/11 (x64 and Arm64) | Available | [`windows/`](windows/) |

**Download:** Windows from the [Microsoft Store](https://apps.microsoft.com/detail/9p807n5xrtsq); Mac (`.dmg`) or a plain Windows `.exe` from the [latest release](https://github.com/wns349/display-toggle/releases/latest). The Mac app isn't notarized by Apple, so macOS asks you to allow it once: see [first launch](macos/README.md#first-launch-apple-could-not-verify). See [macos/README.md](macos/README.md) and [windows/README.md](windows/README.md) for details and build steps.

### Windows

Windows does this with a public API (`SetDisplayConfig`), so it's a separate small tray app with the same features. It has been tested in a virtual machine; reports from anyone with a Windows PC and two real screens are welcome.

## Repository layout

```
macos/     Swift menu bar app (see macos/README.md)
windows/   C# tray app (see windows/README.md)
docs/      screenshots and icon used by the READMEs
LICENSE    MIT
```

## License

MIT. See [LICENSE](LICENSE).
