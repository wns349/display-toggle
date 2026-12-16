import AppKit
import Carbon.HIToolbox

/// A recorded keyboard shortcut.
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32 // Carbon modifier mask (cmdKey, optionKey, ...)
    var keyLabel: String

    var displayString: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + keyLabel
    }

    init(keyCode: UInt32, modifiers: UInt32, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    /// Builds a shortcut from a key event; nil if it has no ⌘/⌃/⌥ modifier.
    init?(event: NSEvent) {
        let f = event.modifierFlags
        var m: UInt32 = 0
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        let isFunctionKey = Shortcut.specialKeys[Int(event.keyCode)]?.hasPrefix("F") == true
        guard m & UInt32(cmdKey | optionKey | controlKey) != 0 || isFunctionKey else { return nil }
        let label = Shortcut.specialKeys[Int(event.keyCode)]
            ?? (event.charactersIgnoringModifiers ?? "?").uppercased()
        self.init(keyCode: UInt32(event.keyCode), modifiers: m, keyLabel: label)
    }

    static let specialKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19", kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ForwardDelete: "⌦",
    ]
}

/// What a shortcut does.
enum HotKeyAction: Hashable {
    case enableAll
    case toggle(displayKey: String)

    var id: String {
        switch self {
        case .enableAll: return "enableAll"
        case .toggle(let key): return "toggle:\(key)"
        }
    }

    init?(id: String) {
        if id == "enableAll" { self = .enableAll }
        else if id.hasPrefix("toggle:") { self = .toggle(displayKey: String(id.dropFirst(7))) }
        else { return nil }
    }
}

/// Registers global hotkeys with Carbon's RegisterEventHotKey (no Accessibility permission needed).
final class HotKeyCenter: ObservableObject {
    static let shared = HotKeyCenter()

    @Published private(set) var shortcuts: [String: Shortcut] = [:]
    /// Displays ever seen (stable key -> name), so shortcuts can be set for unplugged ones too.
    @Published private(set) var knownDisplays: [String: String] = [:]

    private let storageKey = "shortcuts"
    private let knownKey = "knownExternalDisplays"
    private var registered: [UInt32: (EventHotKeyRef, String)] = [:]
    private var nextID: UInt32 = 1
    private var handlerInstalled = false
    private var suspended = false

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([String: Shortcut].self, from: data) {
            shortcuts = saved
        }
        knownDisplays = UserDefaults.standard.dictionary(forKey: knownKey) as? [String: String] ?? [:]
    }

    func start() {
        installHandler()
        registerAll()
    }

    func shortcut(for action: HotKeyAction) -> Shortcut? { shortcuts[action.id] }

    func set(_ shortcut: Shortcut?, for action: HotKeyAction) {
        // One shortcut per key combination: drop it from any other action.
        if let shortcut {
            for (k, v) in shortcuts where v.keyCode == shortcut.keyCode && v.modifiers == shortcut.modifiers {
                shortcuts[k] = nil
            }
        }
        shortcuts[action.id] = shortcut
        if let data = try? JSONEncoder().encode(shortcuts) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
        registerAll()
    }

    /// Pause hotkeys while the recorder is listening, so pressing one records it instead of firing it.
    func setSuspended(_ value: Bool) {
        suspended = value
        registerAll()
    }

    func knownDisplaysChanged(_ displays: [Display]) {
        var changed = false
        for d in displays where !d.isBuiltin && knownDisplays[d.key] != d.name {
            knownDisplays[d.key] = d.name
            changed = true
        }
        if changed { UserDefaults.standard.set(knownDisplays, forKey: knownKey) }
    }

    func forget(displayKey: String) {
        knownDisplays[displayKey] = nil
        UserDefaults.standard.set(knownDisplays, forKey: knownKey)
        set(nil, for: .toggle(displayKey: displayKey))
    }

    // MARK: - Carbon

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hkID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            guard status == noErr else { return status }
            HotKeyCenter.shared.fire(hkID.id)
            return noErr
        }, 1, &spec, nil, nil)
    }

    private func registerAll() {
        for (_, (ref, _)) in registered { UnregisterEventHotKey(ref) }
        registered.removeAll()
        guard !suspended else { return }
        for (actionID, sc) in shortcuts {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: OSType(0x4454_4F47), id: nextID) // 'DTOG'
            let status = RegisterEventHotKey(sc.keyCode, sc.modifiers, hkID, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                registered[nextID] = (ref, actionID)
            } else {
                NSLog("DisplayToggle: could not register \(sc.displayString) (status \(status)); it may be taken by another app")
            }
            nextID &+= 1
        }
    }

    private func fire(_ id: UInt32) {
        guard let (_, actionID) = registered[id], let action = HotKeyAction(id: actionID) else { return }
        DispatchQueue.main.async {
            switch action {
            case .enableAll: DisplayManager.shared.enableAll()
            case .toggle(let key): DisplayManager.shared.toggle(key: key)
            }
        }
    }
}
