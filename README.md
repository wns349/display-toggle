<p align="center"><img src="docs/icon.png" width="128" alt="Display Toggle icon"></p>

# Display Toggle

Turn an external monitor **off as if it were unplugged**, without touching the cable, from the menu bar or with a keyboard shortcut. Windows move to your other screens, and the monitor comes back with one click, or by itself after a restart, a replug, or quitting the app. It never turns off your last screen.

<p align="center"><img src="docs/settings.png" width="420" alt="Settings window"></p>

## Platforms

| Platform | Status | Folder |
| --- | --- | --- |
| macOS 13+ (Intel and Apple Silicon) | Available | [`macos/`](macos/) |
| Windows 10/11 | Planned | `windows/` (not started) |

See [macos/README.md](macos/README.md) for install and build steps.

### Windows (planned)

Windows can do this with a public API (`SetDisplayConfig` / `QueryDisplayConfig`), so it will be a separate small native tray app with the same behaviour: a switch per monitor, a shortcut per monitor, and never turning off the last screen. Contributions are welcome, especially from anyone who can test on a Windows PC with two monitors.

## Repository layout

```
macos/     Swift menu bar app (see macos/README.md)
docs/      screenshots and icon used by the READMEs
LICENSE    MIT
```

## License

MIT. See [LICENSE](LICENSE).
