import AppKit
import Carbon.HIToolbox

/// A recorded keyboard shortcut.
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32 // Carbon modifier mask (cmdKey, optionKey, ...)
    var keyLabel: String

    var displayString: String { Shortcut.symbols(for: modifiers) + keyLabel }

    init(keyCode: UInt32, modifiers: UInt32, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers & ShortcutRules.modifierMask
        self.keyLabel = keyLabel
    }

    /// Builds a shortcut from a key event, whatever its modifiers (check it with ShortcutRules).
    init(event: NSEvent) {
        let label = Shortcut.specialKeys[Int(event.keyCode)]
            ?? (event.charactersIgnoringModifiers ?? "?").uppercased()
        self.init(keyCode: UInt32(event.keyCode),
                  modifiers: Shortcut.carbonModifiers(event.modifierFlags),
                  keyLabel: label)
    }

    /// Same key and modifiers (the label is only for display).
    func sameCombo(as other: Shortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    static func carbonModifiers(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    /// Modifier symbols in the standard macOS order: ⌃⌥⇧⌘.
    static func symbols(for modifiers: UInt32) -> String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s
    }

    static let specialKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20", kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ForwardDelete: "⌦",
        kVK_Delete: "⌫", kVK_Escape: "⎋",
    ]

    static let functionKeys: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]
}

/// Why a shortcut can't be saved.
enum ShortcutProblem: Equatable {
    case needsModifier
    case reservedByApps
    case usedByAction(String)
    case usedByMacOS
    case usedByOtherApp

    var message: String {
        switch self {
        case .needsModifier: return "Add ⌘, ⌃ or ⌥ (⇧ alone isn't enough)"
        case .reservedByApps: return "Reserved by apps; add ⌃ or ⌥"
        case .usedByAction(let name): return "Already used for \(name)"
        case .usedByMacOS: return "Used by macOS"
        case .usedByOtherApp: return "Already used by another app"
        }
    }
}

/// Rules a shortcut must pass before it is saved. No AppKit state, so it can be tested on its own.
enum ShortcutRules {
    static let modifierMask = UInt32(cmdKey | optionKey | controlKey | shiftKey)
    static let requiredMask = UInt32(cmdKey | optionKey | controlKey)

    /// Plain ⌘+key combos that apps use everywhere. A global hotkey would steal them from every app.
    static let reservedCommandKeys: Set<String> = ["Q", "W", "C", "V", "X", "Z", "A", "S", "N", "T", "O", "P", "F", "H", "M", ","]

    /// Problems that depend on the combo alone: modifiers and reserved app shortcuts.
    static func basicProblem(_ sc: Shortcut) -> ShortcutProblem? {
        let isFunctionKey = Shortcut.functionKeys.contains(Int(sc.keyCode))
        if sc.modifiers & requiredMask == 0 && !isFunctionKey { return .needsModifier }
        if sc.modifiers == UInt32(cmdKey) && reservedCommandKeys.contains(sc.keyLabel.uppercased()) {
            return .reservedByApps
        }
        return nil
    }

    /// Why `sc` can't be used for the action `actionID`, or nil if it can. Checks, in order: the
    /// basic rules, the action's own current shortcut (always fine), this app's other shortcuts,
    /// macOS's shortcuts, then whether another app holds it. The last two are passed in, so this
    /// can be tested without touching the system.
    static func problem(_ sc: Shortcut, forActionID actionID: String, existing: [String: Shortcut],
                        nameFor: (String) -> String,
                        systemHotKeys: () -> [(keyCode: UInt32, modifiers: UInt32)],
                        canRegister: (Shortcut) -> Bool) -> ShortcutProblem? {
        if let p = basicProblem(sc) { return p }
        if let current = existing[actionID], current.sameCombo(as: sc) { return nil }
        if let other = existing.filter({ $0.key != actionID && $0.value.sameCombo(as: sc) }).keys.sorted().first {
            return .usedByAction(nameFor(other))
        }
        if matchesSystemHotKey(sc, in: systemHotKeys()) { return .usedByMacOS }
        if !canRegister(sc) { return .usedByOtherApp }
        return nil
    }

    /// What a key pressed while recording means. Esc and Delete only count without modifiers,
    /// so ⌥⌫ and the like can still be recorded.
    enum RecorderKey: Equatable { case cancel, clear, combo }

    static func recorderKey(_ sc: Shortcut) -> RecorderKey {
        guard sc.modifiers == 0 else { return .combo }
        switch Int(sc.keyCode) {
        case kVK_Escape: return .cancel
        case kVK_Delete, kVK_ForwardDelete: return .clear
        default: return .combo
        }
    }

    /// Whether `sc` matches one of the given system hotkeys (key code, Carbon modifiers).
    static func matchesSystemHotKey(_ sc: Shortcut, in hotKeys: [(keyCode: UInt32, modifiers: UInt32)]) -> Bool {
        hotKeys.contains { $0.keyCode == sc.keyCode && $0.modifiers & modifierMask == sc.modifiers }
    }

    /// Enabled macOS shortcuts (Mission Control, Spotlight, screenshots, input sources, ...),
    /// as set in System Settings > Keyboard > Keyboard Shortcuts.
    static func systemHotKeys() -> [(keyCode: UInt32, modifiers: UInt32)] {
        var array: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&array) == noErr, let list = array?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return list.compactMap { d in
            guard (d[kHISymbolicHotKeyEnabled as String] as? Bool) == true,
                  let code = (d[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value,
                  code != 0xFFFF, // character-based entry with no key code
                  let mods = (d[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value
            else { return nil }
            return (code, mods & modifierMask)
        }
    }

    /// Tries to take the combo exclusively, then lets it go. Fails with eventHotKeyExistsErr
    /// when this app or another one already holds it exclusively.
    static func tryRegister(_ sc: Shortcut) -> OSStatus {
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x4454_5354), id: 0) // 'DTST'
        let status = RegisterEventHotKey(sc.keyCode, sc.modifiers, hkID, GetApplicationEventTarget(),
                                         OptionBits(kEventHotKeyExclusive), &ref)
        if let ref { UnregisterEventHotKey(ref) }
        return status
    }
}
