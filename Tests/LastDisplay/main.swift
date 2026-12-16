// Turns off every active display back-to-back, as two quick shortcuts would, and checks that
// the last-display guard leaves one on. Changes real displays for about two seconds, then turns all back on.
import AppKit

let m = DisplayManager.shared
m.refresh()
let before = m.displays.filter(\.isActive)
guard before.count >= 2 else { print("skip: needs at least two displays on"); exit(0) }
print("on before: " + before.map(\.displayName).joined(separator: ", "))

// Whatever happens, turn everything back on at exit.
atexit { DisplayManager.shared.enableAll() }

for d in before { m.toggle(key: d.key) } // no delay between them
RunLoop.main.run(until: Date().addingTimeInterval(2))
m.refresh()
let after = m.displays.filter(\.isActive)
print("on after:  " + after.map(\.displayName).joined(separator: ", "))

m.enableAll()
RunLoop.main.run(until: Date().addingTimeInterval(2))
m.refresh()
let restored = m.displays.filter(\.isActive).count
print("on at end: \(restored) of \(m.displays.count)")

let ok = after.count == 1 && restored == before.count
print(ok ? "ok   only one display turned off; all back on" : "FAIL")
exit(ok ? 0 : 1)
