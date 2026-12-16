// Checks for ShortcutRules. Run with scripts/test-shortcuts.sh (Command Line Tools have no XCTest).
import Carbon.HIToolbox
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    print(ok ? "ok   \(what)" : "FAIL \(what) (line \(line))")
    if !ok { failures += 1 }
}

let cmd = UInt32(cmdKey), opt = UInt32(optionKey), ctrl = UInt32(controlKey), shift = UInt32(shiftKey)
func sc(_ key: Int, _ mods: UInt32, _ label: String) -> Shortcut { Shortcut(keyCode: UInt32(key), modifiers: mods, keyLabel: label) }

// Child mode: hold a combo exclusively, as another app would, until killed.
if CommandLine.arguments.dropFirst().first == "hold" {
    var ref: EventHotKeyRef?
    let s = RegisterEventHotKey(UInt32(kVK_ANSI_J), ctrl | opt | cmd | shift, EventHotKeyID(signature: 1, id: 1),
                                GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
    print(s == noErr ? "held" : "hold failed \(s)"); fflush(stdout)
    sleep(30); exit(0)
}

// Modifiers
check(ShortcutRules.basicProblem(sc(kVK_ANSI_A, 0, "A")) == .needsModifier, "A alone needs a modifier")
check(ShortcutRules.basicProblem(sc(kVK_ANSI_A, shift, "A")) == .needsModifier, "⇧A: Shift alone is not enough")
check(ShortcutRules.basicProblem(sc(kVK_ANSI_A, opt, "A")) == nil, "⌥A is fine")
check(ShortcutRules.basicProblem(sc(kVK_ANSI_A, ctrl | shift, "A")) == nil, "⌃⇧A is fine")
check(ShortcutRules.basicProblem(sc(kVK_F5, 0, "F5")) == nil, "F5 alone is fine")
check(ShortcutRules.basicProblem(sc(kVK_F13, shift, "F13")) == nil, "⇧F13 is fine")
check(ShortcutRules.basicProblem(sc(kVK_Space, 0, "Space")) == .needsModifier, "Space alone needs a modifier")

// Reserved app shortcuts
for (k, l) in [(kVK_ANSI_Q, "Q"), (kVK_ANSI_W, "W"), (kVK_ANSI_C, "C"), (kVK_ANSI_M, "M"), (kVK_ANSI_Comma, ",")] {
    check(ShortcutRules.basicProblem(sc(k, cmd, l)) == .reservedByApps, "⌘\(l) is reserved")
}
check(ShortcutRules.basicProblem(sc(kVK_ANSI_Q, cmd | opt, "Q")) == nil, "⌥⌘Q is fine")
check(ShortcutRules.basicProblem(sc(kVK_ANSI_Q, cmd | ctrl, "Q")) == nil, "⌃⌘Q passes the basic rules")
check(ShortcutRules.basicProblem(sc(kVK_ANSI_J, cmd, "J")) == nil, "⌘J is not on the reserved list")

// Modifier mask and display
check(Shortcut(keyCode: 0, modifiers: cmd | 0x20000, keyLabel: "A").modifiers == cmd, "fn/other bits are dropped")
check(sc(kVK_ANSI_D, ctrl | opt | shift | cmd, "D").displayString == "⌃⌥⇧⌘D", "symbols in macOS order")
check(sc(kVK_ANSI_D, opt, "D").sameCombo(as: sc(kVK_ANSI_D, opt, "d")), "sameCombo ignores the label")

// System hotkeys (synthetic list; CopySymbolicHotKeys reports extra bits such as 0x20000 on arrows)
let system: [(keyCode: UInt32, modifiers: UInt32)] = [(UInt32(kVK_Space), cmd), (UInt32(kVK_UpArrow), ctrl | 0x20000)]
check(ShortcutRules.matchesSystemHotKey(sc(kVK_Space, cmd, "Space"), in: system), "⌘Space matches a system hotkey")
check(ShortcutRules.matchesSystemHotKey(sc(kVK_UpArrow, ctrl, "↑"), in: system), "⌃↑ matches despite the fn bit")
check(!ShortcutRules.matchesSystemHotKey(sc(kVK_Space, cmd | opt, "Space"), in: system), "⌥⌘Space does not match ⌘Space")

// Live system list
let live = ShortcutRules.systemHotKeys()
print("info this Mac has \(live.count) enabled system shortcuts")
check(live.allSatisfy { $0.keyCode != 0xFFFF && $0.modifiers & ~ShortcutRules.modifierMask == 0 }, "live list is clean")

// Registration
let free = sc(kVK_ANSI_K, ctrl | opt | cmd | shift, "K")
check(ShortcutRules.tryRegister(free) == noErr, "a free combo registers")
check(ShortcutRules.tryRegister(free) == noErr, "and is released afterwards")

var ref: EventHotKeyRef?
_ = RegisterEventHotKey(free.keyCode, free.modifiers, EventHotKeyID(signature: 1, id: 2), GetApplicationEventTarget(),
                        OptionBits(kEventHotKeyExclusive), &ref)
check(ShortcutRules.tryRegister(free) == OSStatus(eventHotKeyExistsErr), "a combo held in this process is detected")
if let ref { UnregisterEventHotKey(ref) }

let child = Process()
child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
child.arguments = ["hold"]
let pipe = Pipe()
child.standardOutput = pipe
try! child.run()
let line = String(data: pipe.fileHandleForReading.availableData, encoding: .utf8) ?? ""
check(line.hasPrefix("held"), "child process holds ⌃⌥⇧⌘J")
check(ShortcutRules.tryRegister(sc(kVK_ANSI_J, ctrl | opt | cmd | shift, "J")) == OSStatus(eventHotKeyExistsErr),
      "a combo held by another process is detected")
child.terminate(); child.waitUntilExit()
check(ShortcutRules.tryRegister(sc(kVK_ANSI_J, ctrl | opt | cmd | shift, "J")) == noErr, "free again once that process exits")

print(failures == 0 ? "\nall passed" : "\n\(failures) failed")
exit(failures == 0 ? 0 : 1)
