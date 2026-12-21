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
    /// The screens went to sleep and macOS hasn't said they woke. It lists a dark screen as active, and
    /// not always as asleep, so this is checked as well.
    private var screensAsleep = false
    /// Counts sleeps and wakes, so work planned after an earlier one stops.
    private var powerEvents = 0

    private func prepareForSleep(system: Bool) {
        refresh()
        asleep = true
        powerEvents += 1
        screensAsleep = true
        // Including one just turned off that macOS still lists as active.
        let off = displays.filter { turnedOffKeys.contains($0.key) && (!$0.isActive || lastDisplayGuard.turningOff[$0.id] != nil) }
        NSLog("DisplayToggle: \(system ? "Mac" : "screens") going to sleep; turning \(off.count) display(s) back on")
        sleepRestore.willSleep(turnedOff: Set(off.map(\.key)), system: system)
        apply(off.map(\.id), enabled: true, wait: true) // macOS holds off sleep until this returns
    }

    private func afterWake(system: Bool) {
        if !system { screensAsleep = false }
        guard sleepRestore.didWake(system: system) else {
            NSLog("DisplayToggle: screens woke while the Mac was going to sleep")
            // If it stays awake for 10 seconds (this timer stops during sleep), it isn't going to sleep after all.
            let event = powerEvents
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                if let self, event == self.powerEvents { self.afterWake(system: true) }
            }
            return
        }
        asleep = false
        powerEvents += 1
        let event = powerEvents
        // macOS doesn't always say that the screens woke.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            if let self, event == self.powerEvents { self.screensAsleep = false }
        }
        refresh()
        NSLog("DisplayToggle: \(system ? "Mac" : "screens") awake; \(sleepRestore.pending.count) display(s) to turn off again; \(stateForLog)")
        // Any of ours still off (the change before sleep didn't take): turn it on first. That makes
        // macOS set up its displays again, as a replug would.
        apply(displays.filter { sleepRestore.pending.contains($0.key) && !$0.isActive }.map(\.id), enabled: true)
        checkAfterWake(event, started: Date())
    }

    /// When a key was last pressed or the mouse last moved.
    private static func lastInput() -> Date {
        guard let any = CGEventType(rawValue: ~0) else { return Date() }
        return Date(timeIntervalSinceNow: -CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: any))
    }

    /// Twice a second: macOS brings displays back one by one after waking and doesn't always report
    /// each change. Goes on for 15 seconds, or for as long as displays wait to be turned off again.
    private func checkAfterWake(_ event: Int, started: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, event == self.powerEvents, !self.asleep else { return }
            self.refresh()
            let before = self.sleepRestore.waitingFor
            let seen = self.displays.map { 
                SleepRestore.Seen(key: $0.key, isActive: $0.isActive && self.lastDisplayGuard.turningOff[$0.id] == nil,
                                  isAwake: !$0.isAsleep)
            }
            switch self.sleepRestore.step(seen, screensOn: !self.screensAsleep, locked: Self.screenIsLocked(),
                                          lastInput: Self.lastInput()) {
            case .wait:
                if self.sleepRestore.waitingFor != before { NSLog("DisplayToggle: waiting for \(self.sleepRestore.waitingFor)") }
            case .turnOff(let keys): self.turnOffAgain(keys)
            case .done: if Date().timeIntervalSince(started) > 15 { return }
            }
            self.checkAfterWake(event, started: started)
        }
    }

    private func turnOffAgain(_ keys: [String]) {
        NSLog("DisplayToggle: turning \(keys.count) display(s) off again; \(stateForLog)")
        let ids = displays.filter { keys.contains($0.key) && $0.isActive }.map(\.id)
        apply(ids, enabled: false) { [weak self] in self?.sleepRestore.retry(keys) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.restoreIfDark() }
    }

    private static func screenIsLocked() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// For Console: which displays are on and awake, without names.
    private var stateForLog: String {
        displays.map { "\($0.isBuiltin ? "built-in" : "external") \(CGDisplayVendorNumber($0.id))-\(CGDisplayModelNumber($0.id)) \($0.isActive ? "on" : "off")\($0.isAsleep ? " asleep" : "")" }
            .joined(separator: ", ")
    }

    // MARK: - No screen left

    private var darkCheckPending = false

    /// Whether no screen is lit but one could be turned on (say, the last lit one was unplugged).
    private var isDark: Bool {
        !asleep && !displays.contains { $0.isActive && !$0.isAsleep }
            && displays.contains { !$0.isActive }
    }

    /// Turns displays back on when no screen is lit, so the Mac never needs a replug to be used.
    private func restoreIfDark() {
        refresh()
        guard isDark, turnOnsRunning == 0 else { return }
        NSLog("DisplayToggle: no screen is on; turning the others back on; \(stateForLog)")
        apply(displays.filter { !$0.isActive }.map(\.id), enabled: true)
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

    /// While no real display is ready (all unplugged, or just after waking), macOS lists a made-up one, on
    /// and awake: vendor 'unkn', model 'virt'. It must never count as a screen someone can see.
    private static func isPlaceholder(_ id: CGDirectDisplayID) -> Bool {
        CGDisplayVendorNumber(id) == 0x756E_6B6E && CGDisplayModelNumber(id) == 0x7669_7274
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
        let nowAlone = alone.merging(DisplayKeys.alone(entries)) { first, _ in first }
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
        let online = Self.list(online: true).filter { !Self.isPlaceholder($0) }
        // With hardware mirroring only the main display of the set is "active", but the others are on too.
        let active = Set(Self.list(online: false)).union(online.filter { CGDisplayMirrorsDisplay($0) != 0 })
        let savedNames = UserDefaults.standard.dictionary(forKey: namesKey) as? [String: String] ?? [:]
        var names = savedNames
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
        if names != savedNames { UserDefaults.standard.set(names, forKey: namesKey) }
        result = Display.sorted(result)
        lastDisplayGuard.prune(active: active)
        // One that came back on by itself (a replug) is no longer ours to manage. One that is only missing
        // still is: monitors can drop off the list for a moment, above all around sleep.
        for d in result where d.isActive && lastDisplayGuard.turningOff[d.id] == nil { turnedOffKeys.remove(d.key) }
        if result != displays { displays = result }
        if !switching.isEmpty {
            switching = switching.filter { key, on in result.contains { $0.key == key && $0.isActive != on } }
        }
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

    /// Displays being switched from the panel or Settings: key -> the state asked for. The switch shows
    /// it at once; macOS takes up to a second to get there.
    @Published private(set) var switching: [String: Bool] = [:]

    /// What a display's switch shows.
    func shownOn(_ d: Display) -> Bool { switching[d.key] ?? d.isActive }

    /// A click on a display's switch: shows the new state at once, then makes the change.
    func switchByHand(_ d: Display, _ on: Bool) {
        guard switching[d.key] == nil else { return }
        switching[d.key] = on
        guard setEnabled(d.id, on) else {
            switching[d.key] = nil
            return
        }
        // refresh() ends it once macOS lists the new state; if that never happens, show what is true.
        let change = changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            if let self, self.latestChange[d.id] == change { self.switching[d.key] = nil }
        }
    }

    /// Whether this display may be turned off right now (never leave zero active displays).
    func canDisable(_ d: Display) -> Bool {
        // A display that is on but asleep (dark) doesn't count as one that stays on.
        lastDisplayGuard.canDisable(d.id, active: displays.filter { $0.isActive && (!$0.isAsleep || $0.id == d.id) }.map(\.id))
    }

    /// Turns a display on or off at the user's request (panel, shortcut, Settings). Returns false when
    /// refused; the change itself goes on in the background.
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
        if let key = displays.first(where: { $0.id == id })?.key { sleepRestore.forget(key) }
        apply([id], enabled: enabled)
        return true
    }

    /// Counts changes, and the latest one for each display, so an old one ending late doesn't undo a newer one.
    private var changeCount = 0
    private var latestChange: [CGDirectDisplayID: Int] = [:]
    /// Turn-ons macOS is still working on.
    private var turnOnsRunning = 0

    /// Changes displays, all in one step, for the session only (a logout, restart or replug undoes it).
    ///
    /// Turning a display off takes macOS about half a second, but the call then waits 10 seconds before
    /// it returns (seen on macOS 15, in any kind of process). So it runs in the background, and refresh()
    /// notices the new state when macOS reports it. Each change gets its own thread: turning a display
    /// back on works at once, even while an earlier turn-off still waits.
    ///
    /// With `wait`, returns only when it is done: for turning displays on before sleep or quitting.
    /// `failed` is called on the main thread if macOS refused all of it.
    private func apply(_ ids: [CGDirectDisplayID], enabled: Bool, wait: Bool = false, failed: (() -> Void)? = nil) {
        guard let fn = configureEnabled, !ids.isEmpty else { return }
        changeCount += 1
        let change = changeCount
        // Recorded before it starts, so the last-display check already counts it.
        for id in ids {
            latestChange[id] = change
            if enabled {
                lastDisplayGuard.markOn(id) // it stays in turnedOffKeys until refresh() sees it on
            } else {
                lastDisplayGuard.markTurningOff(id)
                if let key = displays.first(where: { $0.id == id })?.key { turnedOffKeys.insert(key) }
            }
        }
        if enabled { turnOnsRunning += 1 }
        lastError = nil

        let done = { (errors: [CGDirectDisplayID: String]) in
            if enabled { self.turnOnsRunning -= 1 }
            for id in errors.keys where self.latestChange[id] == change {
                // refresh() then sees that it is still on, and no longer ours.
                if !enabled { self.lastDisplayGuard.markOn(id) }
                if let key = self.displays.first(where: { $0.id == id })?.key { self.switching[key] = nil }
            }
            if let message = errors.values.first { self.fail(message) }
            if errors.count == ids.count { failed?() }
            self.scheduleRefresh()
        }
        if wait {
            done(Self.configure(fn, ids, enabled: enabled))
        } else {
            DispatchQueue.global(qos: .userInitiated).async {
                let errors = Self.configure(fn, ids, enabled: enabled)
                DispatchQueue.main.async { done(errors) }
            }
            // macOS reports the change; look anyway, in case it doesn't.
            for delay in [1.0, 2.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.refresh() }
            }
        }
    }

    /// The macOS calls. Runs on any thread and touches no state. Returns what went wrong, by display.
    private static func configure(_ fn: ConfigureEnabledFn, _ ids: [CGDirectDisplayID], enabled: Bool) -> [CGDirectDisplayID: String] {
        guard let error = configureTogether(fn, ids, enabled: enabled) else { return [:] }
        var errors = Dictionary(uniqueKeysWithValues: ids.map { ($0, error) })
        // When turning several on, one that fails must not keep the others dark.
        if enabled && ids.count > 1 {
            for id in ids { errors[id] = configureTogether(fn, [id], enabled: true) }
        }
        return errors
    }

    private static func configureTogether(_ fn: ConfigureEnabledFn, _ ids: [CGDirectDisplayID], enabled: Bool) -> String? {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return "Could not start the display change." }
        for id in ids {
            let err = fn(config, id, enabled)
            guard err == .success else {
                CGCancelDisplayConfiguration(config)
                return "Display call failed (error \(err.rawValue))."
            }
        }
        return CGCompleteDisplayConfiguration(config, .forSession) == .success ? nil : "Could not apply the display change."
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

    /// Turns every display on. With `wait` (when quitting), returns only when that is done.
    func enableAll(wait: Bool = true) {
        sleepRestore.forgetAll()
        refresh()
        // Including one just turned off that macOS still lists as active.
        apply(displays.filter { !$0.isActive || lastDisplayGuard.turningOff[$0.id] != nil }.map(\.id), enabled: true, wait: wait)
    }

    var hasDisabled: Bool { displays.contains { !$0.isActive } }
}
