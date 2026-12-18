import Foundation

func lastDisplayGuardTests() {
    suite("LastDisplayGuard") {
        var g = LastDisplayGuard<Int>()
        check(g.canDisable(1, active: [1, 2]), "one of two active displays can be turned off")
        check(!g.canDisable(1, active: [1]), "the only active display can't")
        check(!g.canDisable(3, active: [1, 2]), "a display that isn't active can't be turned off")
        check(!g.canDisable(1, active: []), "nothing to turn off when nothing is active")

        let t0 = Date()
        g.markTurningOff(1, at: t0)
        check(!g.canDisable(2, active: [1, 2]), "two quick shortcuts can't turn off both of the last two")
        check(!g.canDisable(1, active: [1, 2]), "a display already turning off can't be turned off again")
        check(g.canDisable(2, active: [1, 2, 3]), "with a third display on, the second can still go")

        g.prune(active: [1, 2], now: t0.addingTimeInterval(1))
        check(!g.canDisable(2, active: [1, 2]), "still counted as off a second later while macOS catches up")

        g.prune(active: [2], now: t0.addingTimeInterval(1.5))
        check(g.turningOff.isEmpty, "forgotten once macOS stops listing it as active")
        check(!g.canDisable(2, active: [2]), "and the last display stays protected")

        var h = LastDisplayGuard<Int>()
        h.markTurningOff(1, at: t0)
        h.prune(active: [1, 2], now: t0.addingTimeInterval(5))
        check(h.turningOff.isEmpty, "a change that never went through is forgotten after the window")
        check(h.canDisable(2, active: [1, 2]), "so the other display can be turned off again")

        var k = LastDisplayGuard<Int>()
        k.markTurningOff(1, at: t0)
        k.markOn(1)
        check(k.canDisable(2, active: [1, 2]), "turning a display back on clears its mark")

        var w = LastDisplayGuard<Int>(window: 0.5)
        w.markTurningOff(1, at: t0)
        w.prune(active: [1, 2], now: t0.addingTimeInterval(0.4))
        check(!w.turningOff.isEmpty, "a custom window is respected (inside it)")
        w.prune(active: [1, 2], now: t0.addingTimeInterval(0.6))
        check(w.turningOff.isEmpty, "a custom window is respected (after it)")
    }
}
