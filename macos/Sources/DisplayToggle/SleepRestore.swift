import Foundation

/// A display that goes to sleep while turned off can stay black after the Mac wakes, until it's
/// replugged. So displays this app turned off are turned back on just before sleep, and off again
/// once they have reconnected after waking. Pure logic (no AppKit), tested in Tests/Unit.
struct SleepRestore {
    /// How long after waking to wait for those displays to come back before giving up on them.
    var timeout: TimeInterval = 20
    /// Displays to turn off again after waking.
    private(set) var pending: Set<String> = []
    private var wokeAt: Date?

    init(timeout: TimeInterval = 20) { self.timeout = timeout }

    /// Before sleep: remember which displays to turn off again. `turnedOff` are the ones this app
    /// turned off that are off now.
    mutating func willSleep(turnedOff: Set<String>) {
        pending.formUnion(turnedOff)
        wokeAt = nil
    }

    mutating func didWake(at now: Date = Date()) {
        if !pending.isEmpty { wokeAt = now }
    }

    /// Displays to turn off now: remembered ones that are back and on. Each is returned once.
    /// Nothing is returned before waking, and everything is forgotten once `timeout` has passed.
    mutating func due(active: Set<String>, now: Date = Date()) -> [String] {
        guard let wokeAt else { return [] }
        if now.timeIntervalSince(wokeAt) > timeout { pending.removeAll(); self.wokeAt = nil; return [] }
        let ready = pending.intersection(active)
        pending.subtract(ready)
        if pending.isEmpty { self.wokeAt = nil }
        return ready.sorted()
    }

    /// The user changed a display by hand: don't change it behind their back after waking.
    mutating func forget(_ key: String) { pending.remove(key) }
}
