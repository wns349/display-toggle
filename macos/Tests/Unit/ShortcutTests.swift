import Carbon.HIToolbox
import Foundation

let cmd = UInt32(cmdKey), opt = UInt32(optionKey), ctrl = UInt32(controlKey), shift = UInt32(shiftKey)
func sc(_ key: Int, _ mods: UInt32, _ label: String) -> Shortcut { Shortcut(keyCode: UInt32(key), modifiers: mods, keyLabel: label) }

func shortcutTests() {
    suite("Shortcut") {
        checkEqual(Shortcut(keyCode: 0, modifiers: cmd | 0x20000, keyLabel: "A").modifiers, cmd, "fn and other bits are dropped")
        checkEqual(sc(kVK_ANSI_D, ctrl | opt | shift | cmd, "D").displayString, "⌃⌥⇧⌘D", "symbols in macOS order")
        checkEqual(sc(kVK_F5, 0, "F5").displayString, "F5", "no modifiers: just the key")
        check(sc(kVK_ANSI_D, opt, "D").sameCombo(as: sc(kVK_ANSI_D, opt, "d")), "sameCombo ignores the label")
        check(!sc(kVK_ANSI_D, opt, "D").sameCombo(as: sc(kVK_ANSI_D, cmd, "D")), "different modifiers aren't the same combo")
        check(!sc(kVK_ANSI_D, opt, "D").sameCombo(as: sc(kVK_ANSI_E, opt, "D")), "different keys aren't the same combo")

        let saved = sc(kVK_ANSI_K, ctrl | opt, "K")
        let data = try? JSONEncoder().encode(["toggle:x": saved])
        let back = data.flatMap { try? JSONDecoder().decode([String: Shortcut].self, from: $0) }
        checkEqual(back?["toggle:x"], saved, "saved shortcuts read back unchanged")
        let old = #"{"toggle:x":{"keyCode":40,"modifiers":6144,"keyLabel":"K"}}"#.data(using: .utf8)!
        checkEqual((try? JSONDecoder().decode([String: Shortcut].self, from: old))?["toggle:x"]?.displayString, "⌃⌥K",
                   "the stored format stays readable")
        check(Shortcut.functionKeys.count == 20, "F1 to F20 count as function keys")
        checkEqual(Shortcut.latinLabel(keyCode: kVK_ANSI_Q, typed: "ㅂ"), "Q", "Korean ㅂ is the Q key")
        checkEqual(Shortcut.latinLabel(keyCode: kVK_ANSI_C, typed: "С"), "C", "Russian С is the C key")
        checkEqual(Shortcut.latinLabel(keyCode: kVK_ANSI_Q, typed: "A"), "A", "a Latin layout's own letter is kept (French AZERTY)")
        checkEqual(Shortcut.latinLabel(keyCode: kVK_ANSI_Semicolon, typed: "Ö"), "Ö", "accented Latin letters are kept")
        checkEqual(Shortcut.latinLabel(keyCode: kVK_ANSI_A, typed: "Ạ"), "Ạ", "Vietnamese letters are Latin too")
        checkEqual(Shortcut.specialKeys[kVK_Space], "Space", "Space has a readable label")
    }
}

func shortcutRulesTests() {
    suite("ShortcutRules.basicProblem") {
        checkEqual(ShortcutRules.basicProblem(sc(kVK_ANSI_A, 0, "A")), .needsModifier, "A alone needs a modifier")
        checkEqual(ShortcutRules.basicProblem(sc(kVK_ANSI_A, shift, "A")), .needsModifier, "⇧A: Shift alone isn't enough")
        checkEqual(ShortcutRules.basicProblem(sc(kVK_ANSI_A, opt, "A")), nil, "⌥A is fine")
        checkEqual(ShortcutRules.basicProblem(sc(kVK_ANSI_A, ctrl | shift, "A")), nil, "⌃⇧A is fine")
        checkEqual(ShortcutRules.basicProblem(sc(kVK_F5, 0, "F5")), nil, "F5 alone is fine")
        checkEqual(ShortcutRules.basicProblem(sc(kVK_F13, shift, "F13")), nil, "⇧F13 is fine")
        checkEqual(ShortcutRules.basicProblem(sc(kVK_Space, 0, "Space")), .needsModifier, "Space alone needs a modifier")
        for (k, l) in [(kVK_ANSI_Q, "Q"), (kVK_ANSI_W, "W"), (kVK_ANSI_C, "C"), (kVK_ANSI_V, "V"), (kVK_ANSI_M, "M"), (kVK_ANSI_Comma, ",")] {
            checkEqual(ShortcutRules.basicProblem(sc(k, cmd, l)), .reservedByApps, "⌘\(l) is reserved by apps")
        }
        checkEqual(ShortcutRules.basicProblem(sc(kVK_ANSI_Q, cmd, "q")), .reservedByApps, "reserved check ignores label case")
        checkEqual(ShortcutRules.basicProblem(sc(kVK_ANSI_Q, cmd, "ㅂ")), .reservedByApps, "⌘ㅂ is ⌘Q")
        checkEqual(ShortcutRules.basicProblem(sc(kVK_ANSI_C, cmd, "ㅊ")), .reservedByApps, "⌘ㅊ is ⌘C")
        checkEqual(ShortcutRules.basicProblem(sc(kVK_ANSI_Q, cmd | opt, "Q")), nil, "⌥⌘Q is fine")
        checkEqual(ShortcutRules.basicProblem(sc(kVK_ANSI_Q, cmd | shift, "Q")), nil, "⇧⌘Q passes the basic rules")
        checkEqual(ShortcutRules.basicProblem(sc(kVK_ANSI_J, cmd, "J")), nil, "⌘J isn't on the reserved list")
    }
    suite("ShortcutRules.matchesSystemHotKey") {
        let system: [(keyCode: UInt32, modifiers: UInt32)] = [(UInt32(kVK_Space), cmd), (UInt32(kVK_UpArrow), ctrl | 0x20000)]
        check(ShortcutRules.matchesSystemHotKey(sc(kVK_Space, cmd, "Space"), in: system), "⌘Space matches")
        check(ShortcutRules.matchesSystemHotKey(sc(kVK_UpArrow, ctrl, "↑"), in: system), "⌃↑ matches despite the fn bit")
        check(!ShortcutRules.matchesSystemHotKey(sc(kVK_Space, cmd | opt, "Space"), in: system), "⌥⌘Space doesn't match ⌘Space")
        check(!ShortcutRules.matchesSystemHotKey(sc(kVK_Space, cmd, "Space"), in: []), "nothing matches an empty list")
    }
    suite("ShortcutProblem.message") {
        checkEqual(ShortcutProblem.usedByAction("Toggle DELL").message, "Already used for Toggle DELL", "names the other action")
        check(!ShortcutProblem.needsModifier.message.isEmpty && !ShortcutProblem.usedByMacOS.message.isEmpty
              && !ShortcutProblem.usedByOtherApp.message.isEmpty && !ShortcutProblem.reservedByApps.message.isEmpty,
              "every problem has a message")
    }
}

func shortcutProblemTests() {
    suite("ShortcutRules.problem") {
        let mine = sc(kVK_ANSI_K, ctrl | opt, "K")
        let theirs = sc(kVK_ANSI_L, ctrl | opt, "L")
        let existing = ["toggle:a": mine, "toggle:b": theirs]
        let names = { (id: String) in id == "toggle:b" ? "Toggle Right" : "Toggle Left" }
        var systemAsked = 0, registerAsked = 0
        func check_(_ s: Shortcut, for id: String, system: [(keyCode: UInt32, modifiers: UInt32)] = [], free: Bool = true) -> ShortcutProblem? {
            ShortcutRules.problem(s, forActionID: id, existing: existing, nameFor: names,
                                  systemHotKeys: { systemAsked += 1; return system },
                                  canRegister: { _ in registerAsked += 1; return free })
        }

        checkEqual(check_(sc(kVK_ANSI_M, ctrl | opt, "M"), for: "toggle:a"), nil, "a free combo is accepted")
        checkEqual(check_(sc(kVK_ANSI_M, 0, "M"), for: "toggle:a"), .needsModifier, "basic rules come first")
        checkEqual(check_(mine, for: "toggle:a", free: false), nil, "an action's own shortcut is always fine (this app holds it)")
        checkEqual(check_(theirs, for: "toggle:a"), .usedByAction("Toggle Right"), "another action's shortcut is refused, by name")
        checkEqual(check_(theirs, for: "toggle:new"), .usedByAction("Toggle Right"), "also for a display without a shortcut yet")
        let combo = sc(kVK_ANSI_M, ctrl | opt, "M")
        checkEqual(check_(combo, for: "toggle:a", system: [(combo.keyCode, combo.modifiers)]), .usedByMacOS, "a macOS shortcut is refused")
        checkEqual(check_(combo, for: "toggle:a", free: false), .usedByOtherApp, "a combo another app holds is refused")
        checkEqual(check_(combo, for: "toggle:a", system: [(combo.keyCode, combo.modifiers)], free: false), .usedByMacOS,
                   "macOS is named before another app")

        systemAsked = 0; registerAsked = 0
        _ = check_(sc(kVK_ANSI_M, 0, "M"), for: "toggle:a")
        _ = check_(theirs, for: "toggle:a")
        check(systemAsked == 0 && registerAsked == 0, "the system isn't asked when a cheaper rule already refuses")

        let twice = ["toggle:z": theirs, "toggle:b": theirs]
        checkEqual(ShortcutRules.problem(theirs, forActionID: "toggle:a", existing: twice, nameFor: { $0 },
                                         systemHotKeys: { [] }, canRegister: { _ in true }),
                   .usedByAction("toggle:b"), "the same action is named every time")
    }
}

func recorderKeyTests() {
    suite("ShortcutRules.recorderKey") {
        checkEqual(ShortcutRules.recorderKey(sc(kVK_Escape, 0, "⎋")), .cancel, "Esc cancels recording")
        checkEqual(ShortcutRules.recorderKey(sc(kVK_Delete, 0, "⌫")), .clear, "Delete clears the shortcut")
        checkEqual(ShortcutRules.recorderKey(sc(kVK_ForwardDelete, 0, "⌦")), .clear, "Forward Delete clears it too")
        checkEqual(ShortcutRules.recorderKey(sc(kVK_Delete, opt, "⌫")), .combo, "⌥⌫ is recorded, not a clear")
        checkEqual(ShortcutRules.recorderKey(sc(kVK_Escape, cmd, "⎋")), .combo, "⌘⎋ is recorded, not a cancel")
        checkEqual(ShortcutRules.recorderKey(sc(kVK_ANSI_K, ctrl, "K")), .combo, "any other key is a combo to check")
    }
}

func hotKeyActionTests() {
    suite("HotKeyAction") {
        checkEqual(HotKeyAction.toggle(displayKey: "1-2-0").id, "toggle:1-2-0", "id of a toggle action")
        checkEqual(HotKeyAction(id: "toggle:1-2-0#B"), .toggle(displayKey: "1-2-0#B"), "id reads back, key with # included")
        checkEqual(HotKeyAction(id: "toggle:a:b"), .toggle(displayKey: "a:b"), "a key containing ':' survives")
        checkEqual(HotKeyAction(id: "enableAll"), nil, "the removed 'enable all' action is unknown")
        checkEqual(HotKeyAction(id: ""), nil, "empty id is unknown")
        let saved = ["toggle:x": sc(kVK_ANSI_K, ctrl, "K"), "enableAll": sc(kVK_ANSI_E, ctrl, "E")]
        checkEqual(Set(HotKeyAction.known(saved).keys), ["toggle:x"], "shortcuts of removed actions are dropped on load")
    }
}
