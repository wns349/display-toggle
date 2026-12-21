import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// Click the field, then press a key combination. The field shows modifiers as they are held.
/// Esc or a click elsewhere cancels; Delete (while recording) or the ⓧ in the field clears. A combo that is taken is not saved; the row shows why.
struct ShortcutRecorder: View {
    let action: HotKeyAction
    @ObservedObject var session: RecorderSession
    @ObservedObject private var center = HotKeyCenter.shared

    private var current: Shortcut? { center.shortcut(for: action) }

    private var fieldText: String {
        guard session.recording else { return current?.displayString ?? "Add shortcut" }
        return session.heldModifiers == 0 ? "Type shortcut" : Shortcut.symbols(for: session.heldModifiers) + "…"
    }

    var body: some View {
        ShortcutFieldView(text: fieldText,
                          recording: session.recording,
                          placeholder: session.recording || current == nil,
                          showsClear: !session.recording && current != nil,
                          tip: current == nil
                              ? "Click, then press a key combination"
                              : "Click, then press a new combination. Esc cancels.",
                          session: session)
            .frame(width: 110, height: 22)
    }
}

/// One recording at a time: key and modifier monitors, cancel on click-away or focus loss.
final class RecorderSession: ObservableObject {
    @Published private(set) var recording = false
    @Published private(set) var heldModifiers: UInt32 = 0
    @Published private(set) var message: String?

    var action: HotKeyAction = .toggle(displayKey: "")
    weak var field: NSView?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private let center = HotKeyCenter.shared

    func toggle() { recording ? cancel() : start() }

    /// Removes the shortcut without starting a recording.
    func clear() {
        cancel()
        message = nil
        center.set(nil, for: action)
    }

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
        switch ShortcutRules.recorderKey(sc) {
        case .cancel: message = nil; cancel(); return true
        case .clear: message = nil; center.set(nil, for: action); cancel(); return true
        case .combo: break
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
    let showsClear: Bool
    let tip: String
    let session: RecorderSession

    func makeNSView(context: Context) -> ShortcutField {
        let v = ShortcutField()
        v.onClick = { [weak session] in session?.toggle() }
        v.onClear = { [weak session] in session?.clear() }
        session.field = v
        return v
    }

    func updateNSView(_ v: ShortcutField, context: Context) {
        v.text = text
        v.recording = recording
        v.placeholder = placeholder
        v.showsClear = showsClear
        v.tip = tip
        session.field = v
    }
}

final class ShortcutField: NSView {
    var text = "" { didSet { if text != oldValue { needsDisplay = true; setAccessibilityValue(text) } } }
    var recording = false { didSet { if recording != oldValue { needsDisplay = true } } }
    var placeholder = false { didSet { if placeholder != oldValue { needsDisplay = true } } }
    var showsClear = false {
        didSet {
            guard showsClear != oldValue else { return }
            needsDisplay = true
            updateToolTips()
            setAccessibilityCustomActions(showsClear
                ? [NSAccessibilityCustomAction(name: "Clear shortcut") { [weak self] in self?.onClear?(); return true }]
                : nil)
        }
    }
    var tip = "" { didSet { if tip != oldValue { updateToolTips() } } }
    var onClick: (() -> Void)?
    var onClear: (() -> Void)?

    /// The ⓧ at the right edge, inside the field. The field keeps its width whether or not it shows.
    private static let clearWidth: CGFloat = 20
    private var clearRect: NSRect {
        NSRect(x: bounds.maxX - Self.clearWidth, y: bounds.minY, width: Self.clearWidth, height: bounds.height)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Shortcut")
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if showsClear && clearRect.contains(convert(event.locationInWindow, from: nil)) {
            onClear?()
        } else {
            onClick?()
        }
    }
    override func accessibilityPerformPress() -> Bool { onClick?(); return true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateToolTips()
    }

    private func updateToolTips() {
        removeAllToolTips()
        if showsClear {
            addToolTip(clearRect, owner: self, userData: nil)
            addToolTip(NSRect(x: 0, y: 0, width: bounds.width - Self.clearWidth, height: bounds.height), owner: self, userData: nil)
        } else {
            addToolTip(bounds, owner: self, userData: nil)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let inset: CGFloat = recording ? 1.5 : 0.5
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: 6, yRadius: 6)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        (recording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = recording ? 2.5 : 1
        path.stroke()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .small)),
            .foregroundColor: placeholder && !(recording && text != "Type shortcut")
                ? NSColor.secondaryLabelColor : NSColor.labelColor,
        ]
        let size = text.size(withAttributes: attrs)
        let textWidth = showsClear ? bounds.width - Self.clearWidth + 4 : bounds.width
        text.draw(at: NSPoint(x: (textWidth - size.width) / 2, y: (bounds.height - size.height) / 2), withAttributes: attrs)

        if showsClear,
           let symbol = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear shortcut")?
               .withSymbolConfiguration(.init(pointSize: 11, weight: .regular)
                   .applying(.init(paletteColors: [.secondaryLabelColor]))) {
            let s = symbol.size
            let r = clearRect
            symbol.draw(in: NSRect(x: r.midX - s.width / 2 - 2, y: r.midY - s.height / 2, width: s.width, height: s.height))
        }
    }
}

extension ShortcutField: NSViewToolTipOwner {
    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        showsClear && clearRect.contains(point) ? "Clear shortcut" : tip
    }
}

/// The row's title: the nickname, else the model name. Double-click it, or click the pencil that
/// shows on hover, to rename inline. Return saves, Esc cancels, a click elsewhere saves; empty removes the nickname.
struct DisplayNameEditor: View {
    let key: String
    let title: String
    @ObservedObject private var manager = DisplayManager.shared
    @State private var editing = false
    @State private var text = ""
    @State private var hovering = false
    @State private var cancelled = false
    @FocusState private var focused: Bool

    var body: some View {
        if editing {
            TextField("Nickname", text: $text, prompt: Text("Nickname"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 200)
                .focused($focused)
                .onChange(of: text) { new in
                    // Stop at the limit while typing (grapheme clusters: an emoji counts as one).
                    if new.count > DisplayKeys.maxNicknameLength {
                        text = String(new.prefix(DisplayKeys.maxNicknameLength))
                    }
                }
                .onSubmit { finish(save: true) }
                .onExitCommand { finish(save: false) }
                .onChange(of: focused) { f in if !f { finish(save: !cancelled) } }
                .onAppear { DispatchQueue.main.async { focused = true } }
        } else {
            HStack(spacing: 4) {
                Text(title).lineLimit(1).truncationMode(.tail)
                    .onTapGesture(count: 2, perform: begin)
                    .help("Double-click to rename")
                Button(action: begin) {
                    Image(systemName: "pencil").font(.caption)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .opacity(hovering ? 1 : 0)
                .help("Rename")
                .accessibilityLabel("Rename \(title)")
            }
            .onHover { hovering = $0 }
        }
    }

    private func begin() {
        text = manager.nickname(for: key) ?? ""
        cancelled = false
        editing = true
    }

    private func finish(save: Bool) {
        guard editing else { return }
        cancelled = !save
        if save { manager.setNickname(text, for: key) }
        editing = false
    }
}

/// One display in Settings: name and state, its shortcut, and its switch, on one line.
/// Unplugged displays that have been seen before stay listed, so their shortcut can be kept or forgotten.
struct DisplaySettingsRow: View {
    let key: String
    /// The monitor's model name (not the nickname).
    let modelName: String
    let display: Display?
    @ObservedObject private var manager = DisplayManager.shared
    @ObservedObject private var center = HotKeyCenter.shared
    @StateObject private var session = RecorderSession()

    private var action: HotKeyAction { .toggle(displayKey: key) }
    private var locked: Bool { display.map { $0.isActive && !manager.canDisable($0) } ?? false }
    private var nickname: String? { manager.nicknames[key] }
    private var title: String { nickname ?? modelName }

    /// "On · 2560×1440", after the model name when the title is a nickname.
    private var status: String {
        let state: String
        if let on = manager.switching[key] { state = on ? "Turning on…" : "Turning off…" }
        else if let display { state = display.isActive ? "On · \(display.resolution)" : "Off" } else { state = "Not connected" }
        return nickname == nil ? state : "\(modelName) · \(state)"
    }

    private var note: String? {
        if let m = session.message { return m }
        if !session.recording && center.failedActions.contains(action.id) {
            return "Shortcut not active: already used by another app"
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    DisplayNameEditor(key: key, title: title)
                    HStack(spacing: 3) {
                        Text(status).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                        if display == nil {
                            Button { center.forget(displayKey: key) } label: {
                                Image(systemName: "xmark.circle.fill").font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .help("Forget this display, its nickname and its shortcut")
                        }
                    }
                }
                Spacer(minLength: 8)
                ShortcutRecorder(action: action, session: session)
                Toggle("", isOn: Binding(get: { display.map(manager.shownOn) ?? false },
                                         set: { on in if let display { manager.switchByHand(display, on) } }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(display == nil || !manager.isSupported || locked || manager.switching[key] != nil)
                    .help(display == nil ? "\(title) is not connected"
                          : locked ? "Can't turn off your only display"
                          : "\(display!.isActive ? "Turn off" : "Turn on") \(title)")
            }
            if let note {
                Text(note).font(.caption).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .onAppear { session.action = action }
        .onDisappear { session.cancel() }
    }
}

struct SettingsView: View {
    @ObservedObject private var manager = DisplayManager.shared
    @ObservedObject private var center = HotKeyCenter.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    /// Known displays that are not connected now, by name.
    private var unpluggedKeys: [String] {
        let connected = Set(manager.displays.map(\.key))
        return center.knownDisplays.keys
            .filter { !connected.contains($0) }
            .sorted { (center.knownDisplays[$0] ?? "", $0) < (center.knownDisplays[$1] ?? "", $1) }
    }

    var body: some View {
        Form {
            Section("Displays") {
                // By key, not display id: a row's shortcut field belongs to one key for good.
                ForEach(manager.displays, id: \.key) { d in
                    DisplaySettingsRow(key: d.key, modelName: d.modelName, display: d)
                }
                ForEach(unpluggedKeys, id: \.self) { key in
                    DisplaySettingsRow(key: key, modelName: center.knownDisplays[key] ?? key, display: nil)
                }
                if let err = manager.lastError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
            }
            Section {
                Toggle("Launch at login", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                    .toggleStyle(.switch)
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
        // As tall as its content, until many remembered displays would push it off a small screen; then it scrolls.
        .frame(width: 460, height: rowCount > 7 ? 640 : nil)
        .fixedSize(horizontal: false, vertical: rowCount <= 7)
        // The window is kept between openings, and the setting can change in System Settings meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            let on = SMAppService.mainApp.status == .enabled
            if on != launchAtLogin { launchAtLogin = on; loginError = nil }
        }
    }

    private var rowCount: Int { manager.displays.count + unpluggedKeys.count }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = on && SMAppService.mainApp.status == .requiresApproval
                ? "Allow Display Toggle in System Settings › General › Login Items." : nil
        } catch {
            loginError = "Could not change: \(error.localizedDescription). Move the app to /Applications and try again."
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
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
