import Foundation

private func seen(_ key: String, on: Bool = true, awake: Bool = true) -> SleepRestore.Seen {
    SleepRestore.Seen(key: key, isActive: on, isAwake: awake)
}

/// Steps once a second from `from` to `to`; returns the turn-offs, with the second each happened.
private func run(_ r: inout SleepRestore, _ t0: Date, _ from: Int, _ to: Int, _ displays: [SleepRestore.Seen],
                 locked: Bool = false) -> [String] {
    var out: [String] = []
    for s in from...to {
        if case .turnOff(let keys) = r.step(displays, locked: locked, at: t0.addingTimeInterval(TimeInterval(s))) {
            out.append("\(s):" + keys.joined(separator: ","))
        }
    }
    return out
}

func sleepRestoreTests() {
    let t0 = Date()
    let all = [seen("builtin"), seen("dell"), seen("lg")]

    func slept(_ keys: Set<String>) -> SleepRestore {
        var r = SleepRestore()
        r.willSleep(turnedOff: keys, system: true, at: t0.addingTimeInterval(-3600))
        return r
    }

    suite("SleepRestore: normal wake") {
        var r = slept(["dell", "lg"])
        checkEqual(r.step(all, locked: false, at: t0), .done, "nothing is turned off again before waking")
        r.didWake(system: true, at: t0)
        checkEqual(run(&r, t0, 0, 4, all), [], "nothing is turned off in the first seconds after waking")
        checkEqual(run(&r, t0, 5, 10, all), ["5:dell,lg"], "then all go off together, once")
        check(r.pending.isEmpty, "nothing left to do")
        checkEqual(r.step(all, locked: false, at: t0.addingTimeInterval(11)), .done, "and it stops looking")
    }

    suite("SleepRestore: a dark built-in screen never ends up alone") {
        var r = slept(["dell", "lg"])
        r.didWake(system: true, at: t0)
        let dark = [seen("builtin", awake: false), seen("dell"), seen("lg")]
        checkEqual(run(&r, t0, 0, 20, dark), [], "the built-in is listed as active but still asleep: the others stay on")
        checkEqual(run(&r, t0, 21, 26, all), ["24:dell,lg"], "once it's awake and settled, they go off")

        var never = slept(["dell", "lg"])
        never.didWake(system: true, at: t0)
        checkEqual(run(&never, t0, 0, 40, dark), [], "if it never wakes, they are left on")
        check(never.pending.isEmpty, "for good")

        var black = slept(["dell"])
        black.didWake(system: true, at: t0)
        checkEqual(run(&black, t0, 0, 60, [seen("builtin", awake: false), seen("dell", awake: false)]), [], "nothing happens while every screen is asleep")
        checkEqual(run(&black, t0, 61, 70, [seen("builtin"), seen("dell")]), ["66:dell"], "the wait starts when a screen is usable")
    }

    suite("SleepRestore: displays that come back slowly") {
        var r = slept(["dell"])
        r.didWake(system: true, at: t0)
        checkEqual(run(&r, t0, 0, 9, [seen("dell")]), [], "the turned-off one back first: it waits for another display")
        checkEqual(run(&r, t0, 10, 15, [seen("dell"), seen("lg")]), ["13:dell"], "and goes off once the other is back")

        var one = slept(["dell", "lg"])
        one.didWake(system: true, at: t0)
        checkEqual(run(&one, t0, 0, 6, [seen("builtin"), seen("dell")]), ["5:dell"], "one is back")
        checkEqual(run(&one, t0, 7, 14, [seen("builtin"), seen("dell", on: false), seen("lg")]), ["10:lg"], "the second follows when it arrives")

        var gone = slept(["dell"])
        gone.didWake(system: true, at: t0)
        checkEqual(run(&gone, t0, 0, 31, [seen("builtin")]), [], "unplugged during sleep: nothing to turn off")
        check(gone.pending.isEmpty, "and it's forgotten by the time the wait ends")
        gone.willSleep(turnedOff: [], system: true, at: t0.addingTimeInterval(5000))
        gone.didWake(system: true, at: t0.addingTimeInterval(9000))
        checkEqual(run(&gone, t0.addingTimeInterval(9000), 0, 31, [seen("builtin"), seen("dell")]), [],
                   "so after a replug, a later sleep doesn't turn it off")
    }

    suite("SleepRestore: lock screen, changes by hand, repeated notices") {
        var r = slept(["dell"])
        r.didWake(system: true, at: t0)
        checkEqual(run(&r, t0, 0, 100, all, locked: true), [], "nothing changes at the lock screen, however long")
        checkEqual(run(&r, t0, 101, 108, all), ["106:dell"], "it goes off after unlocking")

        var byHand = slept(["dell", "lg"])
        byHand.forget("dell")
        byHand.didWake(system: true, at: t0)
        checkEqual(run(&byHand, t0, 0, 8, all), ["5:lg"], "a display changed by hand is left alone")

        var twice = SleepRestore()
        twice.willSleep(turnedOff: ["dell"], system: false, at: t0.addingTimeInterval(-60))
        twice.willSleep(turnedOff: [], system: true, at: t0.addingTimeInterval(-59)) // dell is on by then
        check(twice.didWake(system: false, at: t0.addingTimeInterval(-57)), "a quick wake after real sleep counts")
        checkEqual(run(&twice, t0, 0, 8, all), ["5:dell"], "a second sleep notice doesn't lose it")

        var none = SleepRestore()
        none.willSleep(turnedOff: [], system: true, at: t0)
        none.didWake(system: true, at: t0)
        checkEqual(none.step(all, locked: false, at: t0), .done, "nothing to do when nothing was turned off")
    }

    suite("SleepRestore: turning displays on wakes the screens") {
        var r = SleepRestore()
        r.willSleep(turnedOff: ["dell"], system: false, at: t0)
        check(!r.didWake(system: false, at: t0.addingTimeInterval(1)), "a wake we caused is ignored")
        checkEqual(run(&r, t0, 1, 20, all), [], "so the display stays on and the screens can sleep again")
        r.willSleep(turnedOff: [], system: false, at: t0.addingTimeInterval(600))
        check(r.didWake(system: false, at: t0.addingTimeInterval(700)), "the user's wake counts")
        checkEqual(run(&r, t0, 700, 710, all), ["705:dell"], "and then it goes off again")
    }
}
