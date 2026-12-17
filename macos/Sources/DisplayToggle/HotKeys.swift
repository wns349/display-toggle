import AppKit
import Carbon.HIToolbox

/// What a shortcut does.
enum HotKeyAction: Hashable {
    case toggle(displayKey: String)

    var id: String {
        switch self {
        case .toggle(let key): return "toggle:\(key)"
        }
    }

    init?(id: String) {
        if id.hasPrefix("toggle:") { self = .toggle(displayKey: String(id.dropFirst(7))) }
        else { return nil }
    }
}

/// Registers global hotkeys with Carbon's RegisterEventHotKey (no Accessibility permission needed).
final class HotKeyCenter: ObservableObject {
    static let shared = HotKeyCenter()

    @Published private(set) var shortcuts: [String: Shortcut] = [:]
    /// Displays ever seen, built-in included (stable key -> model name), so shortcuts can be set for unplugged ones too.
    @Published private(set) var knownDisplays: [String: String] = [:]
    /// Actions whose shortcut could not be registered (another app took it first).
    @Published private(set) var failedActions: Set<String> = []

    private let storageKey = "shortcuts"
    private let knownKey = "knownExternalDisplays"
    private var registered: [UInt32: (EventHotKeyRef, String)] = [:]
    private var nextID: UInt32 = 1
    private var handlerInstalled = false
    private var suspended = false

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([String: Shortcut].self, from: data) {
            // Drop actions that no longer exist (such as the old "enable all displays" shortcut).
            shortcuts = saved.filter { HotKeyAction(id: $0.key) != nil }
            if shortcuts.count != saved.count { save() }
        }
        knownDisplays = UserDefaults.standard.dictionary(forKey: knownKey) as? [String: String] ?? [:]
    }

    func start() {
        installHandler()
        registerAll()
    }

    func shortcut(for action: HotKeyAction) -> Shortcut? { shortcuts[action.id] }

    /// Display name of an action, as the Settings window shows it.
    func name(forActionID id: String) -> String {
        switch HotKeyAction(id: id) {
        case .toggle(let key): return "Toggle \(displayName(forKey: key))"
        case nil: return id
        }
    }

    /// Nickname, else the remembered model name, of a display that may be unplugged.
    func displayName(forKey key: String) -> String {
        DisplayManager.shared.nickname(for: key) ?? knownDisplays[key] ?? key
    }

    /// Why `shortcut` can't be used for `action`, or nil if it can. Call while recording
    /// (hotkeys suspended), so this app's own registrations don't count as another app's.
    func problem(with shortcut: Shortcut, for action: HotKeyAction) -> ShortcutProblem? {
        if let p = ShortcutRules.basicProblem(shortcut) { return p }
        if let current = shortcuts[action.id], current.sameCombo(as: shortcut) { return nil }
        if let (otherID, _) = shortcuts.first(where: { $0.key != action.id && $0.value.sameCombo(as: shortcut) }) {
            return .usedByAction(name(forActionID: otherID))
        }
        if ShortcutRules.matchesSystemHotKey(shortcut, in: ShortcutRules.systemHotKeys()) { return .usedByMacOS }
        if ShortcutRules.tryRegister(shortcut) != noErr { return .usedByOtherApp }
        return nil
    }

    func set(_ shortcut: Shortcut?, for action: HotKeyAction) {
        shortcuts[action.id] = shortcut
        save()
        registerAll()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(shortcuts) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    /// Pause hotkeys while the recorder is listening, so pressing one records it instead of firing it.
    func setSuspended(_ value: Bool) {
        suspended = value
        registerAll()
    }

    func knownDisplaysChanged(_ displays: [Display]) {
        var changed = false
        for d in displays where knownDisplays[d.key] != d.modelName {
            knownDisplays[d.key] = d.modelName
            changed = true
        }
        if changed { UserDefaults.standard.set(knownDisplays, forKey: knownKey) }
    }

    func forget(displayKey: String) {
        knownDisplays[displayKey] = nil
        UserDefaults.standard.set(knownDisplays, forKey: knownKey)
        DisplayManager.shared.setNickname(nil, for: displayKey)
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
        var failed: Set<String> = []
        for (actionID, sc) in shortcuts {
            let (status, ref) = register(sc, id: nextID)
            if status == noErr, let ref {
                registered[nextID] = (ref, actionID)
            } else {
                failed.insert(actionID)
                NSLog("DisplayToggle: could not register \(sc.displayString) (status \(status)); it may be taken by another app")
            }
            nextID &+= 1
        }
        if failed != failedActions { failedActions = failed }
    }

    /// Registers one shortcut exclusively, so another app can't take the same combo while we hold it.
    private func register(_ sc: Shortcut, id: UInt32) -> (OSStatus, EventHotKeyRef?) {
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x4454_4F47), id: id) // 'DTOG'
        let status = RegisterEventHotKey(sc.keyCode, sc.modifiers, hkID, GetApplicationEventTarget(),
                                         OptionBits(kEventHotKeyExclusive), &ref)
        return (status, ref)
    }

    private func fire(_ id: UInt32) {
        guard let (_, actionID) = registered[id], let action = HotKeyAction(id: actionID) else { return }
        DispatchQueue.main.async {
            switch action {
            case .toggle(let key): DisplayManager.shared.toggle(key: key)
            }
        }
    }
}
