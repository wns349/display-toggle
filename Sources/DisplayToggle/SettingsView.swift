import AppKit
import ServiceManagement
import SwiftUI

/// Click, then press a key combination. Esc cancels, Delete clears.
struct ShortcutRecorder: View {
    let action: HotKeyAction
    @ObservedObject private var center = HotKeyCenter.shared
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 4) {
            Button(action: toggleRecording) {
                Text(recording ? "Press keys…" : (center.shortcut(for: action)?.displayString ?? "Record Shortcut"))
                    .frame(minWidth: 120)
            }
            if center.shortcut(for: action) != nil && !recording {
                Button {
                    center.set(nil, for: action)
                } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .help("Clear shortcut")
            }
        }
        .onDisappear(perform: stop)
    }

    private func toggleRecording() {
        recording ? stop() : start()
    }

    private func start() {
        recording = true
        center.setSuspended(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch Int(event.keyCode) {
            case 53: stop() // Esc
            case 51, 117: center.set(nil, for: action); stop() // Delete
            default:
                if let sc = Shortcut(event: event) {
                    center.set(sc, for: action)
                    stop()
                } else {
                    NSSound.beep() // needs ⌘, ⌃ or ⌥ (or an F-key)
                }
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { center.setSuspended(false) }
        recording = false
    }
}

struct SettingsView: View {
    @ObservedObject private var manager = DisplayManager.shared
    @ObservedObject private var center = HotKeyCenter.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    private var externalKeys: [String] {
        center.knownDisplays.keys.sorted { (center.knownDisplays[$0] ?? "") < (center.knownDisplays[$1] ?? "") }
    }

    var body: some View {
        Form {
            Section("Displays") {
                ForEach(manager.displays) { d in
                    Toggle(isOn: Binding(get: { d.isActive }, set: { manager.setEnabled(d.id, $0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.displayName)
                            Text(d.isActive ? "On · \(d.resolution)" : "Off")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                    .disabled(!manager.isSupported || (d.isActive && !manager.canDisable(d)))
                }
                if let err = manager.lastError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
            }
            Section("Shortcuts") {
                LabeledContent("Enable all displays") { ShortcutRecorder(action: .enableAll) }
                ForEach(externalKeys, id: \.self) { key in
                    LabeledContent {
                        HStack {
                            if !manager.displays.contains(where: { $0.key == key }) {
                                Button("Forget") { center.forget(displayKey: key) }
                                    .buttonStyle(.borderless)
                                    .help("Not connected now. Remove it from this list.")
                            }
                            ShortcutRecorder(action: .toggle(displayKey: key))
                        }
                    } label: {
                        Text("Toggle \(center.knownDisplays[key] ?? key)")
                    }
                }
                if externalKeys.isEmpty {
                    Text("Connect an external display to set a shortcut for it.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .toggleStyle(.switch)
                    .onChange(of: launchAtLogin) { setLaunchAtLogin($0) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("General")
            } footer: {
                Text("Turned-off displays come back on after a restart, logout or replug, and when you quit Display Toggle.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("About") {
                LabeledContent("Display Toggle", value: "Version \(appVersion)")
                LabeledContent("Source code") {
                    Link("GitHub", destination: URL(string: "https://github.com/wns349/display-toggle")!)
                }
            }
        }
        .formStyle(.grouped)
        .tint(Color(red: 0x2F / 255, green: 0x6F / 255, blue: 0xEB / 255))
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Could not change: \(error.localizedDescription). Move the app to /Applications and try again."
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

/// Plain AppKit window so it works from a menu-bar-only (LSUIElement) app.
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "Display Toggle Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
