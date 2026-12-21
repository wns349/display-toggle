import Foundation

/// Gets displays this app turned off safely through sleep.
///
/// A display that sleeps while turned off can stay black after the Mac wakes, so ours are turned
/// back on just before sleep and off again after waking. Turning them off again too early is worse:
/// for a few seconds after waking, macOS lists the built-in screen as active while it is still dark,
/// so taking the other displays away then can leave nothing lit until one is replugged. So this
/// waits until someone is using the unlocked Mac, the displays have stopped changing, and another
/// display that stays on is really awake. Pure logic (no AppKit), tested in Tests/Unit.
struct SleepRestore {
    /// A connected display, as seen after waking.
    struct Seen: Equatable {
        let key: String
        let isActive: Bool
        let isAwake: Bool
    }

    enum Step: Equatable {
        /// Not yet: look again in a moment.
        case wait
        /// Turn these off now. Each is returned once.
        case turnOff([String])
        /// Nothing (left) to do.
        case done
    }

    /// The displays must stay unchanged this long before any is turned off.
    var settle: TimeInterval = 3
    /// Least time between a usable screen and the first turn-off.
    var minimumWait: TimeInterval = 8
    /// How long to wait, once the Mac is usable, before leaving the remaining ones on.
    var timeout: TimeInterval = 30
    /// Checks further apart than this mean the Mac slept in between: start waiting again.
    var longestGap: TimeInterval = 4
    /// Input this soon after the screens went to sleep is what sent them there (a click on Sleep).
    var inputMargin: TimeInterval = 2

    /// Displays to turn off again after waking.
    private(set) var pending: Set<String> = []
    private var awake = false
    private var systemSlept = false
    private var sleptAt: Date?
    private var lastStep: Date?
    private var usableSince: Date?
    private var stableSince: Date?
    private var lastSeen: [Seen] = []

    /// Before sleep: remember which displays to turn off again. `turnedOff` are the ones this app
    /// turned off that are off now. `system` is false when only the screens go to sleep.
    mutating func willSleep(turnedOff: Set<String>, system: Bool, at now: Date = Date()) {
        pending.formUnion(turnedOff)
        if awake || sleptAt == nil { sleptAt = now }
        if system { systemSlept = true }
        awake = false
    }

    /// After waking. Returns false for the screens waking while the Mac itself is going to sleep, which
    /// turning displays on can cause: the Mac's own wake counts then. `system` is false when only the screens wake.
    @discardableResult
    mutating func didWake(system: Bool) -> Bool {
        if !system && systemSlept { return false }
        systemSlept = false
        awake = true
        lastStep = nil
        usableSince = nil
        stableSince = nil
        lastSeen = []
        return true
    }

    /// What to do now. Call about once a second after waking, until `.done`. `usable` is false while the
    /// Mac is locked or its screens are asleep. Nothing happens until there is input after the sleep:
    /// turning displays on can itself wake the screens, and with nobody there they should go back to sleep.
    mutating func step(_ displays: [Seen], usable: Bool, lastInput: Date, at now: Date = Date()) -> Step {
        guard awake, !pending.isEmpty else { return .done }
        if let last = lastStep, now.timeIntervalSince(last) > longestGap { usableSince = nil }
        lastStep = now
        let someoneIsThere = sleptAt.map { lastInput.timeIntervalSince($0) > inputMargin } ?? true
        guard usable, someoneIsThere, displays.contains(where: { $0.isActive && $0.isAwake }) else {
            usableSince = nil
            stableSince = nil
            return .wait
        }
        if usableSince == nil { stableSince = nil }
        let since = usableSince ?? now
        usableSince = since
        if now.timeIntervalSince(since) > timeout {
            pending.removeAll()
            return .done
        }
        let seen = displays.sorted { $0.key < $1.key }
        if stableSince == nil || seen != lastSeen {
            stableSince = now
            lastSeen = seen
        }
        guard now.timeIntervalSince(stableSince ?? now) >= settle,
              now.timeIntervalSince(since) >= minimumWait else { return .wait }
        // Never without another lit display that stays on.
        guard displays.contains(where: { $0.isActive && $0.isAwake && !pending.contains($0.key) }) else { return .wait }
        let ready = pending.intersection(displays.filter(\.isActive).map(\.key))
        guard !ready.isEmpty else { return .wait }
        pending.subtract(ready)
        return .turnOff(ready.sorted())
    }

    /// The user changed a display by hand: don't change it behind their back after waking.
    mutating func forget(_ key: String) { pending.remove(key) }
    mutating func forgetAll() { pending.removeAll() }

    /// Turning these off failed: try again on a later step, within the same time limit.
    mutating func retry(_ keys: [String]) { pending.formUnion(keys) }
}
