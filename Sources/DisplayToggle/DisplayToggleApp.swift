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
            MenuContent(manager: manager, hotkeys: hotkeys)
        } label: {
            Image(systemName: manager.hasDisabled ? "display" : "display.2")
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuContent: View {
    @ObservedObject var manager: DisplayManager
    @ObservedObject var hotkeys: HotKeyCenter

    var body: some View {
        if !manager.isSupported {
            Text("Display on/off is not supported on this macOS version")
        }
        ForEach(manager.displays) { d in
            Toggle(d.label, isOn: Binding(
                get: { d.isActive },
                set: { manager.setEnabled(d.id, $0) }
            ))
            .disabled(!manager.isSupported || (d.isActive && !manager.canDisable(d)))
            .modifier(ShortcutHint(shortcut: hotkeys.shortcut(for: .toggle(displayKey: d.key))))
        }
        Divider()
        Button("Enable All Displays") { manager.enableAll() }
            .disabled(!manager.hasDisabled)
            .modifier(ShortcutHint(shortcut: hotkeys.shortcut(for: .enableAll)))
        if let err = manager.lastError {
            Text(err)
        }
        Divider()
        Button("Settings…") { SettingsWindowController.shared.show() }
            .keyboardShortcut(",")
        Button("Quit Display Toggle") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

/// Shows the user's global shortcut next to a menu item (display only; the hotkey itself is global).
struct ShortcutHint: ViewModifier {
    let shortcut: Shortcut?

    func body(content: Content) -> some View {
        if let shortcut, let ks = keyboardShortcut(shortcut) {
            content.keyboardShortcut(ks)
        } else {
            content
        }
    }

    private func keyboardShortcut(_ s: Shortcut) -> KeyboardShortcut? {
        // Only simple single-character keys can be shown by SwiftUI menus.
        guard s.keyLabel.count == 1, let ch = s.keyLabel.lowercased().first else { return nil }
        var mods: EventModifiers = []
        if s.modifiers & 256 != 0 { mods.insert(.command) }   // cmdKey
        if s.modifiers & 512 != 0 { mods.insert(.shift) }     // shiftKey
        if s.modifiers & 2048 != 0 { mods.insert(.option) }   // optionKey
        if s.modifiers & 4096 != 0 { mods.insert(.control) }  // controlKey
        return KeyboardShortcut(KeyEquivalent(ch), modifiers: mods)
    }
}
