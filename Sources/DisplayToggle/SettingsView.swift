import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// Click the field, then press a key combination. The field shows modifiers as they are held.
/// Esc or a click elsewhere cancels; Delete clears. A combo that is taken shows why, in red, and is not saved.
struct ShortcutRecorder: View {
    let action: HotKeyAction
    @ObservedObject private var center = HotKeyCenter.shared
    @StateObject private var session = RecorderSession()

    private var current: Shortcut? { center.shortcut(for: action) }

    private var fieldText: String {
        guard session.recording else { return current?.displayString ?? "Record Shortcut" }
        return session.heldModifiers == 0 ? "Type shortcut" : Shortcut.symbols(for: session.heldModifiers) + "…"
    }

    private var note: (String, Color)? {
        if let m = session.message { return (m, .red) }
        if !session.recording && center.failedActions.contains(action.id) {
            return ("Not active: already used by another app", .red)
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            HStack(spacing: 4) {
                ShortcutFieldView(text: fieldText,
                                  recording: session.recording,
                                  placeholder: session.recording || current == nil,
                                  session: session)
                    .frame(width: 140, height: 22)
                Button {
                    session.cancel()
                    center.set(nil, for: action)
                } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .help("Clear shortcut")
                    .opacity(current != nil && !session.recording ? 1 : 0)
                    .disabled(current == nil || session.recording)
            }
            if let (text, color) = note {
                Text(text).font(.caption).foregroundStyle(color)
            }
        }
        .onAppear { session.action = action }
        .onDisappear { session.cancel() }
    }
}

/// One recording at a time: key and modifier monitors, cancel on click-away or focus loss.
final class RecorderSession: ObservableObject {
    @Published private(set) var recording = false
    @Published private(set) var heldModifiers: UInt32 = 0
    @Published private(set) var message: String?

    var action: HotKeyAction = .enableAll
    weak var field: NSView?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private let center = HotKeyCenter.shared

    func toggle() { recording ? cancel() : start() }

    func start() {
        guard !recording, let field, let window = field.window else { return }
        // A menu bar app is often not the active app, and then its windows never see key events.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)

        recording = true
        message = nil
        heldModifiers = Shortcut.carbonModifiers(NSEvent.modifierFlags)
        center.setSuspended(true) // so pressing an existing hotkey records it instead of firing it

        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event) ? nil : event
        } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let field = self.field else { return event }
            let inside = event.window === field.window && field.bounds.contains(field.convert(event.locationInWindow, from: nil))
            if !inside { self.cancel() } // a click on the field itself toggles via mouseDown
            return event
        } as Any)
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in self?.cancel() })
        observers.append(nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.cancel() })
    }

    func cancel() {
        guard recording else { return }
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        recording = false
        heldModifiers = 0
        center.setSuspended(false)
    }

    /// Returns true when the event was used (and should not reach the rest of the window).
    private func handle(_ event: NSEvent) -> Bool {
        if event.type == .flagsChanged {
            heldModifiers = Shortcut.carbonModifiers(event.modifierFlags)
            return false
        }
        if event.isARepeat { return true }
        let sc = Shortcut(event: event)
        if sc.modifiers == 0 {
            switch Int(event.keyCode) {
            case kVK_Escape: message = nil; cancel(); return true
            case kVK_Delete, kVK_ForwardDelete: message = nil; center.set(nil, for: action); cancel(); return true
            default: break
            }
        }
        if let problem = center.problem(with: sc, for: action) {
            message = "\(sc.displayString): \(problem.message)" // keep recording so another combo can be tried
            return true
        }
        message = nil
        center.set(sc, for: action)
        cancel()
        return true
    }
}

/// The recorder's field: AppKit, so it can take focus and know where clicks land.
struct ShortcutFieldView: NSViewRepresentable {
    let text: String
    let recording: Bool
    let placeholder: Bool
    let session: RecorderSession

    func makeNSView(context: Context) -> ShortcutField {
        let v = ShortcutField()
        v.onClick = { [weak session] in session?.toggle() }
        session.field = v
        return v
    }

    func updateNSView(_ v: ShortcutField, context: Context) {
        v.text = text
        v.recording = recording
        v.placeholder = placeholder
        session.field = v
    }
}

final class ShortcutField: NSView {
    var text = "" { didSet { if text != oldValue { needsDisplay = true; setAccessibilityValue(text) } } }
    var recording = false { didSet { if recording != oldValue { needsDisplay = true } } }
    var placeholder = false { didSet { if placeholder != oldValue { needsDisplay = true } } }
    var onClick: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Shortcut")
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func accessibilityPerformPress() -> Bool { onClick?(); return true }

    override func draw(_ dirtyRect: NSRect) {
        let inset: CGFloat = recording ? 1.5 : 0.5
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: 6, yRadius: 6)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        (recording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = recording ? 2.5 : 1
        path.stroke()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .regular)),
            .foregroundColor: placeholder && !(recording && text != "Type shortcut")
                ? NSColor.secondaryLabelColor : NSColor.labelColor,
        ]
        let size = text.size(withAttributes: attrs)
        text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2), withAttributes: attrs)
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
        // A menu-bar-only app is usually not active; without this the window shows but gets no keys.
        NSApp.activate(ignoringOtherApps: true)
        window?.orderFrontRegardless()
        window?.makeKey()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            NSLog("DisplayToggle: settings shown (app active: \(NSApp.isActive), window key: \(self?.window?.isKeyWindow == true))")
        }
    }
}
