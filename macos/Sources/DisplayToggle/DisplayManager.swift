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
    private let seenAloneKey = "displaySeenAlone"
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
        // A display asleep while turned off can stay black after waking: turn ours back on first,
        // and off again once the Mac is awake and its displays have settled (see SleepRestore).
        for (name, system) in [(NSWorkspace.willSleepNotification, true), (NSWorkspace.screensDidSleepNotification, false)] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.prepareForSleep(system: system) }
        }
        for (name, system) in [(NSWorkspace.didWakeNotification, true), (NSWorkspace.screensDidWakeNotification, false),
                               (NSWorkspace.sessionDidBecomeActiveNotification, false)] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.afterWake(system: system) }
        }
    }

    // MARK: - Sleep

    /// Displays this app turned off (by key), so only those are turned back on around sleep.
    private var turnedOffKeys: Set<String> = []
    private var sleepRestore = SleepRestore()
    /// Between the Mac or its screens going to sleep and waking.
    private var asleep = false
    /// Counts wakes, so only the latest one's checks keep running.
    private var wakeCount = 0

    private func prepareForSleep(system: Bool) {
        refresh()
        asleep = true
        let off = displays.filter { turnedOffKeys.contains($0.key) && !$0.isActive }
        NSLog("DisplayToggle: \(system ? "Mac" : "screens") going to sleep; turning \(off.count) display(s) back on")
        sleepRestore.willSleep(turnedOff: Set(off.map(\.key)), system: system)
        apply(off.map(\.id), enabled: true)
    }

    private func afterWake(system: Bool) {
        asleep = false
        let count = sleepRestore.didWake(system: system)
        refresh()
        if count {
            // Any of ours still off (the change before sleep didn't take): turn it on first. That makes
            // macOS set up its displays again, as a replug would.
            apply(displays.filter { sleepRestore.pending.contains($0.key) && !$0.isActive }.map(\.id), enabled: true)
        }
        NSLog("DisplayToggle: awake; \(sleepRestore.pending.count) display(s) to turn off again; \(stateForLog)")
        wakeCount += 1
        checkAfterWake(wakeCount, started: Date())
    }

    /// Once a second: macOS brings displays back one by one after waking and doesn't always report
    /// each change. Goes on for 15 seconds, or for as long as displays wait to be turned off again.
    private func checkAfterWake(_ wake: Int, started: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, wake == self.wakeCount, !self.asleep else { return }
            self.refresh()
            let seen = self.displays.map { SleepRestore.Seen(key: $0.key, isActive: $0.isActive, isAwake: !$0.isAsleep) }
            switch self.sleepRestore.step(seen, locked: Self.screenIsLocked()) {
            case .wait: break
            case .turnOff(let keys): self.turnOffAgain(keys)
            case .done: if Date().timeIntervalSince(started) > 15 { return }
            }
            self.checkAfterWake(wake, started: started)
        }
    }

    private func turnOffAgain(_ keys: [String]) {
        NSLog("DisplayToggle: turning \(keys.count) display(s) off again; \(stateForLog)")
        let ids = displays.filter { keys.contains($0.key) && $0.isActive }.map(\.id)
        guard apply(ids, enabled: false) else { return }
        turnedOffKeys.formUnion(keys)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.restoreIfDark() }
    }

    private static func screenIsLocked() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// For Console: which displays are on and awake, without names.
    private var stateForLog: String {
        displays.map { "\($0.isBuiltin ? "built-in" : "external") \($0.isActive ? "on" : "off")\($0.isAsleep ? " asleep" : "")" }
            .joined(separator: ", ")
    }

    // MARK: - No screen left

    private var darkCheckPending = false

    /// Whether displays we turned off are the only ones left (say, the last lit one was unplugged).
    private var isDark: Bool {
        !asleep && !displays.contains { $0.isActive && !$0.isAsleep }
            && displays.contains { turnedOffKeys.contains($0.key) && !$0.isActive }
    }

    /// Turns our displays back on when no screen is lit, so the Mac never needs a replug to be used.
    private func restoreIfDark() {
        refresh()
        guard isDark else { return }
        NSLog("DisplayToggle: no screen is on; turning ours back on; \(stateForLog)")
        let off = displays.filter { turnedOffKeys.contains($0.key) && !$0.isActive }
        off.forEach { sleepRestore.forget($0.key) }
        apply(off.map(\.id), enabled: true)
    }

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
        let entries = ids.map {
            DisplayKeys.Entry(base: Self.baseKey($0), uuid: Self.uuid($0), unit: CGDisplayUnitNumber($0))
        }
        let alone = UserDefaults.standard.dictionary(forKey: seenAloneKey) as? [String: String] ?? [:]
        let keys = DisplayKeys.assign(entries, owners: &owners, seenAlone: alone)
        let nowAlone = alone.merging(DisplayKeys.alone(entries)) { $1 }
        if nowAlone != alone { UserDefaults.standard.set(nowAlone, forKey: seenAloneKey) }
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
        let online = Self.list(online: true)
        // With hardware mirroring only the main display of the set is "active", but the others are on too.
        let active = Set(Self.list(online: false)).union(online.filter { CGDisplayMirrorsDisplay($0) != 0 })
        var names = UserDefaults.standard.dictionary(forKey: namesKey) as? [String: String] ?? [:]
        var screenNames: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                screenNames[CGDirectDisplayID(num.uint32Value)] = screen.localizedName
            }
        }
        var result: [Display] = []
        for (id, key) in zip(online, stableKeys(online)) {
            let builtin = CGDisplayIsBuiltin(id) != 0
            if let n = screenNames[id] { names[key] = n }
            let name = names[key] ?? (builtin ? "Built-in Display" : "Display \(id)")
            let mode = CGDisplayCopyDisplayMode(id)
            result.append(Display(
                id: id, key: key, name: name, nickname: nicknames[key], isBuiltin: builtin, isActive: active.contains(id),
                width: mode?.width ?? Int(CGDisplayBounds(id).width),
                height: mode?.height ?? Int(CGDisplayBounds(id).height),
                isAsleep: CGDisplayIsAsleep(id) != 0
            ))
        }
        UserDefaults.standard.set(names, forKey: namesKey)
        result = Display.sorted(result)
        lastDisplayGuard.prune(active: active)
        // One that was unplugged, or that macOS turned on by itself (a replug), is no longer ours to manage.
        turnedOffKeys = turnedOffKeys.filter { key in
            result.contains { $0.key == key && (!$0.isActive || lastDisplayGuard.turningOff[$0.id] != nil) }
        }
        if result != displays { displays = result }
        HotKeyCenter.shared.knownDisplaysChanged(result)
        if isDark && !darkCheckPending {
            // Look again in a moment: there can be no active display for an instant while macOS switches.
            darkCheckPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.restoreIfDark()
                self?.darkCheckPending = false
            }
        }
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
        // A display that is on but asleep (dark) doesn't count as one that stays on.
        lastDisplayGuard.canDisable(d.id, active: displays.filter { $0.isActive && (!$0.isAsleep || $0.id == d.id) }.map(\.id))
    }

    /// Turns a display on or off at the user's request (panel, shortcut, Settings).
    @discardableResult
    func setEnabled(_ id: CGDirectDisplayID, _ enabled: Bool) -> Bool {
        guard configureEnabled != nil else {
            fail("This macOS version does not offer the display on/off call.")
            return false
        }
        if !enabled { refresh() } // decide on the latest state, not the one last shown
        if !enabled, let d = displays.first(where: { $0.id == id }), !canDisable(d) {
            fail("Refused: that would leave no active display.")
            NSSound.beep()
            return false
        }
        let ok = apply([id], enabled: enabled)
        if ok, let key = displays.first(where: { $0.id == id })?.key {
            if enabled { turnedOffKeys.remove(key) } else { turnedOffKeys.insert(key) }
            sleepRestore.forget(key)
        }
        return ok
    }

    /// The display change itself, as one step, for the session only (a logout, restart or replug undoes it).
    @discardableResult
    private func apply(_ ids: [CGDirectDisplayID], enabled: Bool) -> Bool {
        if applyTogether(ids, enabled: enabled) { return true }
        // When turning several on, one that fails must not keep the others dark.
        guard enabled, ids.count > 1 else { return false }
        return ids.map { applyTogether([$0], enabled: true) }.contains(true)
    }

    private func applyTogether(_ ids: [CGDirectDisplayID], enabled: Bool) -> Bool {
        guard let fn = configureEnabled, !ids.isEmpty else { return false }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else {
            fail("Could not start the display change.")
            return false
        }
        for id in ids {
            let err = fn(config, id, enabled)
            guard err == .success else {
                CGCancelDisplayConfiguration(config)
                fail("Display call failed (error \(err.rawValue)).")
                return false
            }
        }
        let ok = CGCompleteDisplayConfiguration(config, .forSession) == .success
        if ok {
            for id in ids { if enabled { lastDisplayGuard.markOn(id) } else { lastDisplayGuard.markTurningOff(id) } }
            lastError = nil
        } else {
            fail("Could not apply the display change.")
        }
        scheduleRefresh()
        return ok
    }

    private var errorCount = 0

    /// Shows an error for a while; an old one shouldn't still be there the next time the panel opens.
    private func fail(_ message: String) {
        NSLog("DisplayToggle: \(message)")
        lastError = message
        errorCount += 1
        let n = errorCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            if let self, n == self.errorCount { self.lastError = nil }
        }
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
