import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var signalSources: [DispatchSourceSignal] = []

    func applicationWillFinishLaunching(_ notification: Notification) {
        // One copy at a time. A second copy (say, one in Downloads and one in Applications) would
        // turn displays back on behind the first one's back and fight it for the shortcuts, so it
        // asks the running copy to show Settings and leaves without touching any display.
        if SingleInstance.anotherIsRunning() {
            SingleInstance.askRunningCopyToShowSettings()
            // Unless that copy was just quitting (say, during an update): then take over.
            let deadline = Date().addingTimeInterval(3)
            while SingleInstance.anotherIsRunning() {
                if Date() > deadline { exit(0) }
                RunLoop.current.run(until: Date().addingTimeInterval(0.1)) // lets the list of running apps update
            }
        }
        SingleInstance.listen { SettingsWindowController.shared.show() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A display left off by a crash or force-quit of an earlier run comes back now.
        DisplayManager.shared.enableAll()
        HotKeyCenter.shared.start()
        installSignalHandlers()
    }

    /// `kill`, Ctrl-C and terminal hangups would skip applicationWillTerminate,
    /// so restore displays on those signals too, then exit.
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                DisplayManager.shared.enableAll()
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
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

/// Keeps one copy of the app running per user.
enum SingleInstance {
    private static let showSettings = Notification.Name("io.github.displaytoggle.showSettings")

    /// Whether an earlier copy is running. Only earlier ones count, so of two copies opened at the
    /// same moment one stays.
    static func anotherIsRunning() -> Bool {
        let me = NSRunningApplication.current
        guard let id = Bundle.main.bundleIdentifier else { return false } // a bare `swift run` binary
        return NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .contains { $0.processIdentifier != me.processIdentifier && !$0.isTerminated && isEarlier($0, than: me) }
    }

    private static func isEarlier(_ a: NSRunningApplication, than b: NSRunningApplication) -> Bool {
        if let x = a.launchDate, let y = b.launchDate, x != y { return x < y }
        return a.processIdentifier < b.processIdentifier
    }

    static func askRunningCopyToShowSettings() {
        DistributedNotificationCenter.default().postNotificationName(
            showSettings, object: nil, userInfo: nil, deliverImmediately: true)
    }

    static func listen(_ handler: @escaping () -> Void) {
        DistributedNotificationCenter.default().addObserver(
            forName: showSettings, object: nil, queue: .main) { _ in handler() }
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
            Image(nsImage: MenuBarIcon.image(on: !manager.hasDisabled))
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

            PanelButton("Turn All On") { manager.enableAll(wait: false) }
                .disabled(!manager.hasDisabled)
            PanelButton("Settings…") {
                NSApp.keyWindow?.close() // dismiss this panel
                // Next turn of the run loop, so closing the panel can't take focus back from Settings.
                DispatchQueue.main.async { SettingsWindowController.shared.show() }
            }
            PanelButton("Quit Display Toggle") { NSApp.terminate(nil) }
                .padding(.bottom, 6)
        }
        .frame(width: 280)
        .onAppear { manager.refresh() }
    }
}

struct DisplayRow: View {
    let display: Display
    @ObservedObject var manager: DisplayManager

    private var locked: Bool { display.isActive && !manager.canDisable(display) }

    /// "2560×1440" or "Off", after the model name when the title is a nickname.
    private var subtitle: String {
        let state = manager.switching[display.key].map { $0 ? "Turning on…" : "Turning off…" }
            ?? (display.isActive ? display.resolution : "Off")
        return display.nickname == nil ? state : "\(display.modelName) · \(state)"
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: display.isBuiltin ? "laptopcomputer" : "display")
                .font(.system(size: 15))
                .frame(width: 22)
                .foregroundStyle(display.isActive ? .primary : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(display.displayName).lineLimit(1).truncationMode(.tail)
                Text(subtitle).lineLimit(1).truncationMode(.middle)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { manager.shownOn(display) }, set: { manager.switchByHand(display, $0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!manager.isSupported || locked || manager.switching[display.key] != nil)
                .help(locked ? "Can't turn off your only display"
                      : "\(display.isActive ? "Turn off" : "Turn on") \(display.displayName)")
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

/// Menu bar icon matching the app icon: a monitor with a switch, drawn as a
/// template image so macOS tints it for light/dark menu bars.
/// The knob sits right when every display is on, left when one is off.
enum MenuBarIcon {
    private static var cache: [Bool: NSImage] = [:]

    static func image(on: Bool) -> NSImage {
        if let img = cache[on] { return img }
        let img = NSImage(size: NSSize(width: 20, height: 16), flipped: true) { _ in
            NSColor.black.set()
            // Screen outline
            let screen = NSBezierPath(roundedRect: NSRect(x: 1.75, y: 1.75, width: 16.5, height: 10.5), xRadius: 2, yRadius: 2)
            screen.lineWidth = 1.5
            screen.stroke()
            // Stand
            NSBezierPath(rect: NSRect(x: 9.25, y: 12.5, width: 1.5, height: 2)).fill()
            NSBezierPath(roundedRect: NSRect(x: 6.5, y: 14, width: 7, height: 1.5), xRadius: 0.75, yRadius: 0.75).fill()
            // Switch. On: filled pill, knob cut out on the right. Off: outlined pill, filled knob on the left.
            let pill = NSRect(x: 5.5, y: 4.75, width: 9, height: 4.5)
            let d: CGFloat = 3
            if on {
                let path = NSBezierPath(roundedRect: pill, xRadius: 2.25, yRadius: 2.25)
                path.append(NSBezierPath(ovalIn: NSRect(x: pill.maxX - d - 0.75, y: pill.minY + 0.75, width: d, height: d)))
                path.windingRule = .evenOdd
                path.fill()
            } else {
                let outline = NSBezierPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), xRadius: 1.75, yRadius: 1.75)
                outline.lineWidth = 1
                outline.stroke()
                NSBezierPath(ovalIn: NSRect(x: pill.minX + 0.75, y: pill.minY + 0.75, width: d, height: d)).fill()
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = on ? "Display Toggle" : "Display Toggle (a display is off)"
        cache[on] = img
        return img
    }
}
