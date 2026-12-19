import Foundation

func sleepRestoreTests() {
    suite("SleepRestore") {
        let t0 = Date()
        var r = SleepRestore()
        r.willSleep(turnedOff: ["dell", "lg"])
        checkEqual(r.due(active: ["dell", "lg"], now: t0), [], "nothing is turned off again before waking")

        r.didWake(at: t0)
        checkEqual(r.due(active: ["builtin"], now: t0.addingTimeInterval(1)), [], "waits while the displays reconnect")
        checkEqual(r.due(active: ["builtin", "dell"], now: t0.addingTimeInterval(3)), ["dell"], "turns a display off again once it's back")
        checkEqual(r.due(active: ["builtin", "dell"], now: t0.addingTimeInterval(4)), [], "and only once")
        checkEqual(r.due(active: ["builtin", "dell", "lg"], now: t0.addingTimeInterval(6)), ["lg"], "the second one when it arrives")
        check(r.pending.isEmpty, "nothing left to do")

        var late = SleepRestore(timeout: 20)
        late.willSleep(turnedOff: ["dell"])
        late.didWake(at: t0)
        checkEqual(late.due(active: ["dell"], now: t0.addingTimeInterval(21)), [], "a display that comes back too late is left on")
        check(late.pending.isEmpty, "and forgotten")
        late.didWake(at: t0.addingTimeInterval(30))
        checkEqual(late.due(active: ["dell"], now: t0.addingTimeInterval(31)), [], "a later wake doesn't bring it back")

        var byHand = SleepRestore()
        byHand.willSleep(turnedOff: ["dell", "lg"])
        byHand.forget("dell")
        byHand.didWake(at: t0)
        checkEqual(byHand.due(active: ["dell", "lg"], now: t0.addingTimeInterval(1)), ["lg"], "a display changed by hand is left alone")

        var twice = SleepRestore()
        twice.willSleep(turnedOff: ["dell"])
        twice.willSleep(turnedOff: [])  // screens sleep again before the Mac wakes: dell is on by then
        twice.didWake(at: t0)
        checkEqual(twice.due(active: ["dell"], now: t0.addingTimeInterval(1)), ["dell"], "a second sleep notice doesn't lose it")

        var none = SleepRestore()
        none.didWake(at: t0)
        checkEqual(none.due(active: ["dell"], now: t0), [], "nothing to do when nothing was turned off")
        none.willSleep(turnedOff: [])
        none.didWake(at: t0)
        checkEqual(none.due(active: ["dell"], now: t0), [], "an empty sleep notice changes nothing")
    }
}
