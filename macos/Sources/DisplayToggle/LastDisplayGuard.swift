import Foundation

/// Keeps at least one display on. macOS can take a moment to report a display as off, so a
/// display just turned off counts as off for a few seconds: two quick shortcuts can't turn off
/// both of the last two displays. Pure logic (no AppKit), tested in Tests/Unit.
struct LastDisplayGuard<ID: Hashable> {
    /// How long a display just turned off counts as off while macOS still lists it as active.
    var window: TimeInterval = 5
    private(set) var turningOff: [ID: Date] = [:]

    init(window: TimeInterval = 5) { self.window = window }

    /// Whether `id` may be turned off, given the displays macOS lists as active.
    func canDisable(_ id: ID, active: [ID]) -> Bool {
        active.contains(id) && turningOff[id] == nil
            && active.contains { $0 != id && turningOff[$0] == nil }
    }

    mutating func markTurningOff(_ id: ID, at now: Date = Date()) { turningOff[id] = now }

    mutating func markOn(_ id: ID) { turningOff[id] = nil }

    /// Forgets displays macOS no longer lists as active (the change went through) and marks
    /// older than `window` (it never did).
    mutating func prune(active: Set<ID>, now: Date = Date()) {
        turningOff = turningOff.filter { id, since in active.contains(id) && now.timeIntervalSince(since) < window }
    }
}
