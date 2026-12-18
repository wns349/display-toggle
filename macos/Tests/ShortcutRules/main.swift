// Live-system checks for ShortcutRules: macOS's own shortcut list and real hotkey registration,
// including one held by another process. Run with scripts/test-shortcuts.sh. The pure rules are in Tests/Unit.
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
