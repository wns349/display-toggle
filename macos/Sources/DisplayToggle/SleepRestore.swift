import Foundation

/// Gets displays this app turned off safely through sleep.
///
/// A display that sleeps while turned off can stay black after the Mac wakes, so ours are turned
/// back on just before sleep and off again after waking. Turning them off again too early is worse:
/// for a few seconds after waking, macOS lists the built-in screen as active while it is still dark,
/// so taking the other displays away then can leave nothing lit until one is replugged. So this
/// waits until the Mac is unlocked, the displays have stopped changing, and another display that
/// stays on is really awake. Pure logic (no AppKit), tested in Tests/Unit.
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
    var minimumWait: TimeInterval = 5
    /// How long to wait, once the Mac is usable, before leaving the remaining ones on.
    var timeout: TimeInterval = 30
    /// The screens waking this soon after we turned displays on were woken by that change.
    var selfWakeWindow: TimeInterval = 5

    /// Displays to turn off again after waking.
    private(set) var pending: Set<String> = []
    private var awake = false
    private var systemSlept = false
    private var turnedOnAt: Date?
    private var usableSince: Date?
    private var stableSince: Date?
    private var lastSeen: [Seen] = []

    /// Before sleep: remember which displays to turn off again. `turnedOff` are the ones this app
    /// turned off that are off now. `system` is false when only the screens go to sleep.
    mutating func willSleep(turnedOff: Set<String>, system: Bool, at now: Date = Date()) {
        pending.formUnion(turnedOff)
        if !turnedOff.isEmpty { turnedOnAt = now }
        if system { systemSlept = true }
        awake = false
    }

    /// After waking. Returns false when turning displays on before sleep is what woke the screens:
    /// then they are left on, or the screens would never get to sleep.
    @discardableResult
    mutating func didWake(system: Bool, at now: Date = Date()) -> Bool {
        if !system, !systemSlept, !awake, let t = turnedOnAt, now.timeIntervalSince(t) < selfWakeWindow { return false }
        systemSlept = false
        turnedOnAt = nil
        awake = true
        usableSince = nil
        stableSince = nil
        lastSeen = []
        return true
    }

    /// What to do now. Call about once a second after waking, until `.done`.
    mutating func step(_ displays: [Seen], locked: Bool, at now: Date = Date()) -> Step {
        guard awake, !pending.isEmpty else { return .done }
        guard !locked, displays.contains(where: { $0.isActive && $0.isAwake }) else {
            usableSince = nil
            stableSince = nil
            return .wait
        }
        let usable = usableSince ?? now
        usableSince = usable
        if now.timeIntervalSince(usable) > timeout {
            pending.removeAll()
            return .done
        }
        let seen = displays.sorted { $0.key < $1.key }
        if stableSince == nil || seen != lastSeen {
            stableSince = now
            lastSeen = seen
        }
        guard now.timeIntervalSince(stableSince ?? now) >= settle,
              now.timeIntervalSince(usable) >= minimumWait else { return .wait }
        // Never without another lit display that stays on.
        guard displays.contains(where: { $0.isActive && $0.isAwake && !pending.contains($0.key) }) else { return .wait }
        let ready = pending.intersection(displays.filter(\.isActive).map(\.key))
        guard !ready.isEmpty else { return .wait }
        pending.subtract(ready)
        return .turnOff(ready.sorted())
    }

    /// The user changed a display by hand: don't change it behind their back after waking.
    mutating func forget(_ key: String) { pending.remove(key) }
}
