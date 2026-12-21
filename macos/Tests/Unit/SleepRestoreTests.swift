import Foundation

private func seen(_ key: String, on: Bool = true, awake: Bool = true) -> SleepRestore.Seen {
    SleepRestore.Seen(key: key, isActive: on, isAwake: awake)
}

/// Steps once a second from `from` to `to`; returns the turn-offs, with the second each happened.
/// Someone is using the Mac unless `input` says when they last did.
private func run(_ r: inout SleepRestore, _ t0: Date, _ from: Int, _ to: Int, _ displays: [SleepRestore.Seen],
                 screensOn: Bool = true, locked: Bool = false, input: Date? = nil) -> [String] {
    var out: [String] = []
    for s in from...to {
        let now = t0.addingTimeInterval(TimeInterval(s))
        if case .turnOff(let keys) = r.step(displays, screensOn: screensOn, locked: locked, lastInput: input ?? now, at: now) {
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
        checkEqual(run(&r, t0, 0, 20, all), [], "nothing is turned off again before waking")
        r.didWake(system: true)
        checkEqual(run(&r, t0, 21, 25, all), [], "nothing is turned off in the first seconds after waking")
        checkEqual(run(&r, t0, 26, 32, all), ["26:dell,lg"], "then all go off together, once")
        check(r.pending.isEmpty, "nothing left to do")

        var failed = slept(["dell"])
        failed.didWake(system: true)
        checkEqual(run(&failed, t0, 0, 5, all), ["5:dell"], "a turn-off")
        failed.retry(["dell"])
        checkEqual(run(&failed, t0, 6, 6, all), ["6:dell"], "that failed is tried again")
        failed.retry(["dell"])
        checkEqual(run(&failed, t0, 7, 8, all).count, 1, "and again")
    }

    suite("SleepRestore: a dark built-in screen never ends up alone") {
        var r = slept(["dell", "lg"])
        r.didWake(system: true)
        let dark = [seen("builtin", awake: false), seen("dell"), seen("lg")]
        checkEqual(run(&r, t0, 0, 20, dark), [], "the built-in is listed as active but still asleep: the others stay on")
        checkEqual(run(&r, t0, 21, 26, all), ["24:dell,lg"], "once it's awake and settled, they go off")

        var never = slept(["dell", "lg"])
        never.didWake(system: true)
        checkEqual(run(&never, t0, 0, 40, dark), [], "if it never wakes, they are left on")
        check(never.pending.isEmpty, "for good")

        var black = slept(["dell"])
        black.didWake(system: true)
        checkEqual(run(&black, t0, 0, 60, [seen("builtin", awake: false), seen("dell", awake: false)]), [], "nothing happens while every screen is asleep")
        checkEqual(run(&black, t0, 61, 72, [seen("builtin"), seen("dell")]), ["66:dell"], "the wait starts when a screen is usable")

        var unsaid = slept(["dell"])
        unsaid.didWake(system: true)
        checkEqual(run(&unsaid, t0, 0, 60, all, screensOn: false), [], "nothing happens until macOS says the screens woke")
    }

    suite("SleepRestore: displays that come back slowly") {
        var r = slept(["dell"])
        r.didWake(system: true)
        checkEqual(run(&r, t0, 0, 9, [seen("dell")]), [], "the turned-off one back first: it waits for another display")
        checkEqual(run(&r, t0, 10, 15, [seen("dell"), seen("lg")]), ["13:dell"], "and goes off once the other is back")

        var one = slept(["dell", "lg"])
        one.didWake(system: true)
        checkEqual(run(&one, t0, 0, 9, [seen("builtin"), seen("dell")]), ["5:dell"], "one is back")
        checkEqual(run(&one, t0, 10, 16, [seen("builtin"), seen("dell", on: false), seen("lg")]), ["13:lg"], "the second follows when it arrives")

        var gone = slept(["dell"])
        gone.didWake(system: true)
        checkEqual(run(&gone, t0, 0, 31, [seen("builtin")]), [], "unplugged during sleep: nothing to turn off")
        check(gone.pending.isEmpty, "and it's forgotten by the time the wait ends")
        gone.willSleep(turnedOff: [], system: true, at: t0.addingTimeInterval(5000))
        gone.didWake(system: true)
        checkEqual(run(&gone, t0.addingTimeInterval(9000), 0, 31, [seen("builtin"), seen("dell")]), [],
                   "so after a replug, a later sleep doesn't turn it off")
    }

    suite("SleepRestore: lock screen, changes by hand, repeated notices") {
        var r = slept(["dell"])
        r.didWake(system: true)
        checkEqual(run(&r, t0, 0, 100, all, locked: true), [], "nothing changes at the lock screen, however long")
        checkEqual(run(&r, t0, 101, 112, all), ["102:dell"], "it goes off a second after unlocking: the displays settled meanwhile")

        var fast = slept(["dell"])
        fast.didWake(system: true)
        checkEqual(run(&fast, t0, 0, 1, all, locked: true), [], "a quick unlock")
        checkEqual(run(&fast, t0, 2, 10, all), ["5:dell"], "still leaves the displays 5 seconds")

        var late = slept(["dell"])
        late.didWake(system: true)
        let dark = [seen("builtin", awake: false), seen("dell")]
        checkEqual(run(&late, t0, 0, 20, dark, locked: true), [], "built-in still dark at the lock screen")
        checkEqual(run(&late, t0, 21, 30, all), ["24:dell"], "so unlocking doesn't cut the wait for it short")

        var byHand = slept(["dell", "lg"])
        byHand.forget("dell")
        byHand.didWake(system: true)
        checkEqual(run(&byHand, t0, 0, 10, all), ["5:lg"], "a display changed by hand is left alone")

        var allOn = slept(["dell", "lg"])
        allOn.didWake(system: true)
        allOn.forgetAll()
        checkEqual(run(&allOn, t0, 0, 10, all), [], "Turn All On while waiting keeps them on")

        var none = SleepRestore()
        none.willSleep(turnedOff: [], system: true, at: t0)
        none.didWake(system: true)
        checkEqual(none.step(all, screensOn: true, locked: false, lastInput: t0, at: t0), .done, "nothing to do when nothing was turned off")
    }

    suite("SleepRestore: turning displays on wakes the screens") {
        var r = SleepRestore()
        r.willSleep(turnedOff: ["dell"], system: false, at: t0)
        check(r.didWake(system: false), "the screens wake")
        checkEqual(run(&r, t0, 1, 60, all, input: t0.addingTimeInterval(-300)), [],
                   "with nobody there, the display stays on and the screens can sleep again")
        r.willSleep(turnedOff: [], system: false, at: t0.addingTimeInterval(600))
        r.didWake(system: false)
        checkEqual(run(&r, t0, 700, 710, all, input: t0.addingTimeInterval(699)), ["705:dell"], "it goes off again when someone is back")

        var click = SleepRestore()
        click.willSleep(turnedOff: ["dell"], system: false, at: t0)
        click.didWake(system: false)
        checkEqual(run(&click, t0, 1, 20, all, input: t0.addingTimeInterval(1)), [], "the click that sent it to sleep isn't someone back")
    }

    suite("SleepRestore: the screens wake while the Mac goes to sleep") {
        var r = SleepRestore()
        r.willSleep(turnedOff: ["dell"], system: false, at: t0)
        r.willSleep(turnedOff: [], system: true, at: t0.addingTimeInterval(1)) // dell is on by then
        check(!r.didWake(system: false), "that isn't the Mac's wake")
        checkEqual(run(&r, t0, 2, 30, all), [], "so nothing is turned off")
        check(r.didWake(system: true), "the Mac's own wake counts")
        checkEqual(run(&r, t0, 3600, 3610, all), ["3605:dell"], "and nothing was lost")

        var gap = slept(["dell"])
        gap.didWake(system: true)
        checkEqual(run(&gap, t0, 0, 4, all), [], "waiting when the Mac sleeps again, without a notice")
        var stall = slept(["dell"])
        stall.didWake(system: true)
        checkEqual(run(&stall, t0, 0, 1, all), [], "waiting when the app is held up for 5 seconds")
        checkEqual(run(&stall, t0, 6, 10, all), ["6:dell"], "that time counts")
        checkEqual(run(&gap, t0, 5000, 5010, all), ["5005:dell"], "the wait starts over")
    }
}
