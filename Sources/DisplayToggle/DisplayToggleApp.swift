import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = DisplayManager.shared
        HotKeyCenter.shared.start()
    }

    /// Opening the app again (Finder, Launchpad, Spotlight) shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Never leave a monitor dark with no app around to turn it back on.
        DisplayManager.shared.enableAll()
    }
}

@main
struct DisplayToggleApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var manager = DisplayManager.shared
    @ObservedObject private var hotkeys = HotKeyCenter.shared

    var body: some Scene {
        MenuBarExtra {
            DisplayPanel(manager: manager)
        } label: {
            Image(systemName: manager.hasDisabled ? "display" : "display.2")
        }
        .menuBarExtraStyle(.window)
    }
}

/// Control Center–style panel: one switch per display, then a few menu-like actions.
struct DisplayPanel: View {
    @ObservedObject var manager: DisplayManager

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Displays")
                .font(.headline)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 6)

            if !manager.isSupported {
                Text("Turning displays off isn't supported on this macOS version.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 14).padding(.bottom, 6)
            }

            ForEach(manager.displays) { d in
                DisplayRow(display: d, manager: manager)
            }

            if let err = manager.lastError {
                Text(err)
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 14).padding(.top, 4)
            }

            Divider().padding(.vertical, 6).padding(.horizontal, 14)

            PanelButton("Turn All On") { manager.enableAll() }
                .disabled(!manager.hasDisabled)
            PanelButton("Settings…") {
                NSApp.keyWindow?.close() // dismiss this panel
                SettingsWindowController.shared.show()
            }
            PanelButton("Quit Display Toggle") { NSApp.terminate(nil) }
                .padding(.bottom, 6)
        }
        .frame(width: 280)
    }
}

struct DisplayRow: View {
    let display: Display
    @ObservedObject var manager: DisplayManager

    private var locked: Bool { display.isActive && !manager.canDisable(display) }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: display.isBuiltin ? "laptopcomputer" : "display")
                .font(.system(size: 15))
                .frame(width: 22)
                .foregroundStyle(display.isActive ? .primary : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(display.name).lineLimit(1)
                Text(display.isActive ? display.resolution : "Off")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { display.isActive }, set: { manager.setEnabled(display.id, $0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!manager.isSupported || locked)
                .help(locked ? "Can't turn off your only display" : (display.isActive ? "Turn off" : "Turn on"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
}

/// Full-width, menu-item-like button with a hover highlight.
struct PanelButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(hovering && isEnabled ? Color.primary.opacity(0.1) : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isEnabled ? .primary : .tertiary)
        .padding(.horizontal, 6)
        .onHover { hovering = $0 }
    }
}
