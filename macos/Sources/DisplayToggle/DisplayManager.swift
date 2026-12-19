import AppKit
import CoreGraphics
import Foundation

/// Disables/enables displays through the private `CGSConfigureDisplayEnabled` call.
///
/// Changes are applied with `.forSession` scope, so a logout, reboot or replug
/// always brings a disabled display back. Nothing is persisted between launches.
final class DisplayManager: ObservableObject {
    static let shared = DisplayManager()

    @Published private(set) var displays: [Display] = []
    @Published private(set) var lastError: String?

    private typealias ConfigureEnabledFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError
    private let configureEnabled: ConfigureEnabledFn?
    private let namesKey = "displayNames"
    private let ownersKey = "displayKeyOwners"
    private let nicknamesKey = "displayNicknames"
    /// Display key -> nickname.
    @Published private(set) var nicknames: [String: String] = [:]
    private var refreshPending = false
    /// Counts displays just turned off as off, so two quick shortcuts can't turn off the last two.
    private var lastDisplayGuard = LastDisplayGuard<CGDirectDisplayID>()

    var isSupported: Bool { configureEnabled != nil }

    private init() {
        configureEnabled = DisplayManager.loadConfigureEnabled()
        let saved = UserDefaults.standard.dictionary(forKey: nicknamesKey) as? [String: String] ?? [:]
        nicknames = saved.compactMapValues(DisplayKeys.cleanNickname) // also cuts values saved over the limit
        if nicknames != saved { UserDefaults.standard.set(nicknames, forKey: nicknamesKey) }
        refresh()
        let me = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRegisterReconfigurationCallback({ _, flags, userInfo in
            guard let userInfo, !flags.contains(.beginConfigurationFlag) else { return }
            let manager = Unmanaged<DisplayManager>.fromOpaque(userInfo).takeUnretainedValue()
            manager.scheduleRefresh()
        }, me)
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.scheduleRefresh() }
        let workspace = NSWorkspace.shared.notificationCenter
        // A display asleep while turned off can stay black after waking: turn ours back on first.
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.prepareForSleep() }
        }
        // After waking, macOS brings displays back one by one and doesn't always report each
        // change. Look again a few times as they settle, and turn ours off again once they're back.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refreshAfterWake() }
        }
    }

    /// Displays this app turned off (by key), so only those are turned back on around sleep.
    private var turnedOffKeys: Set<String> = []
    private var sleepRestore = SleepRestore()

    private func prepareForSleep() {
        refresh()
        let off = turnedOffKeys.filter { key in displays.contains { $0.key == key && !$0.isActive } }
        guard !off.isEmpty else { return }
        sleepRestore.willSleep(turnedOff: off)
        for d in displays where off.contains(d.key) { apply(d.id, enabled: true) }
    }

    /// Refreshes now and again over the next few seconds, while displays reconnect after waking.
    private func refreshAfterWake() {
        sleepRestore.didWake()
        for delay in Self.wakeRefreshDelays {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                self.refresh()
                let active = Set(self.displays.filter(\.isActive).map(\.key))
                for key in self.sleepRestore.due(active: active) {
                    if let d = self.displays.first(where: { $0.key == key }) { self.setEnabled(d.id, false) }
                }
            }
        }
    }

    static let wakeRefreshDelays: [TimeInterval] = [0, 1, 3, 6, 10, 15]

    private static func loadConfigureEnabled() -> ConfigureEnabledFn? {
        let paths = [
            "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
            "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
        ]
        for path in paths {
            guard let handle = dlopen(path, RTLD_LAZY) else { continue }
            for name in ["CGSConfigureDisplayEnabled", "SLSConfigureDisplayEnabled"] {
                if let sym = dlsym(handle, name) {
                    return unsafeBitCast(sym, to: ConfigureEnabledFn.self)
                }
            }
        }
        return nil
    }

    // MARK: - Enumeration

    private static func list(online: Bool) -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        let err = online ? CGGetOnlineDisplayList(32, &ids, &count) : CGGetActiveDisplayList(32, &ids, &count)
        guard err == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    /// vendor-model-serial from the EDID. Two identical monitors can share it (same or zero serial).
    static func baseKey(_ id: CGDirectDisplayID) -> String {
        "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
    }

    static func uuid(_ id: CGDirectDisplayID) -> String? {
        guard let u = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, u) as String?
    }

    /// Stable keys for these online displays, distinct even for identical monitors.
    private func stableKeys(_ ids: [CGDirectDisplayID]) -> [String] {
        var owners = UserDefaults.standard.dictionary(forKey: ownersKey) as? [String: String] ?? [:]
        let before = owners
        let keys = DisplayKeys.assign(ids.map {
            DisplayKeys.Entry(base: Self.baseKey($0), uuid: Self.uuid($0), unit: CGDisplayUnitNumber($0))
        }, owners: &owners)
        if owners != before { UserDefaults.standard.set(owners, forKey: ownersKey) }
        return keys
    }

    private func scheduleRefresh() {
        DispatchQueue.main.async {
            guard !self.refreshPending else { return }
            self.refreshPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                self.refreshPending = false
                self.refresh()
            }
        }
    }

    func refresh() {
        let active = Set(Self.list(online: false))
        var names = UserDefaults.standard.dictionary(forKey: namesKey) as? [String: String] ?? [:]
        var screenNames: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                screenNames[CGDirectDisplayID(num.uint32Value)] = screen.localizedName
            }
        }
        var result: [Display] = []
        let online = Self.list(online: true)
        for (id, key) in zip(online, stableKeys(online)) {
            let builtin = CGDisplayIsBuiltin(id) != 0
            if let n = screenNames[id] { names[key] = n }
            let name = names[key] ?? (builtin ? "Built-in Display" : "Display \(id)")
            let mode = CGDisplayCopyDisplayMode(id)
            result.append(Display(
                id: id, key: key, name: name, nickname: nicknames[key], isBuiltin: builtin, isActive: active.contains(id),
                width: mode?.width ?? Int(CGDisplayBounds(id).width),
                height: mode?.height ?? Int(CGDisplayBounds(id).height)
            ))
        }
        UserDefaults.standard.set(names, forKey: namesKey)
        result = Display.sorted(result)
        lastDisplayGuard.prune(active: active)
        if result != displays { displays = result }
        HotKeyCenter.shared.knownDisplaysChanged(result)
    }

    // MARK: - Nicknames

    func nickname(for key: String) -> String? { nicknames[key] }

    /// Saves a nickname (trimmed, cut to DisplayKeys.maxNicknameLength); empty removes it.
    func setNickname(_ raw: String?, for key: String) {
        let clean = raw.flatMap(DisplayKeys.cleanNickname)
        guard nicknames[key] != clean else { return }
        nicknames[key] = clean
        UserDefaults.standard.set(nicknames, forKey: nicknamesKey)
        refresh()
    }

    // MARK: - Actions

    /// Whether this display may be turned off right now (never leave zero active displays).
    func canDisable(_ d: Display) -> Bool {
        lastDisplayGuard.canDisable(d.id, active: displays.filter(\.isActive).map(\.id))
    }

    /// Turns a display on or off at the user's request (panel, shortcut, Settings).
    @discardableResult
    func setEnabled(_ id: CGDirectDisplayID, _ enabled: Bool) -> Bool {
        guard configureEnabled != nil else {
            lastError = "This macOS version does not offer the display on/off call."
            return false
        }
        if !enabled, let d = displays.first(where: { $0.id == id }), !canDisable(d) {
            lastError = "Refused: that would leave no active display."
            NSSound.beep()
            return false
        }
        let ok = apply(id, enabled: enabled)
        if ok, let key = displays.first(where: { $0.id == id })?.key {
            if enabled { turnedOffKeys.remove(key) } else { turnedOffKeys.insert(key) }
            sleepRestore.forget(key)
        }
        return ok
    }

    /// The display change itself, for the session only (a logout, restart or replug undoes it).
    @discardableResult
    private func apply(_ id: CGDirectDisplayID, enabled: Bool) -> Bool {
        guard let fn = configureEnabled else { return false }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return false }
        let err = fn(config, id, enabled)
        guard err == .success else {
            CGCancelDisplayConfiguration(config)
            lastError = "Display call failed (error \(err.rawValue))."
            return false
        }
        let ok = CGCompleteDisplayConfiguration(config, .forSession) == .success
        if ok { if enabled { lastDisplayGuard.markOn(id) } else { lastDisplayGuard.markTurningOff(id) } }
        lastError = ok ? nil : "Could not apply the display change."
        scheduleRefresh()
        return ok
    }

    func toggle(_ d: Display) {
        setEnabled(d.id, !d.isActive)
    }

    func toggle(key: String) {
        refresh()
        guard let d = displays.first(where: { $0.key == key }) else { NSSound.beep(); return }
        toggle(d)
    }

    func enableAll() {
        refresh()
        for d in displays where !d.isActive { setEnabled(d.id, true) }
    }

    var hasDisabled: Bool { displays.contains { !$0.isActive } }
}
