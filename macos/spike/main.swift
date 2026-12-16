// Spike: can we disable/re-enable an external display via the private
// CGSConfigureDisplayEnabled call on this Mac?
//
// Build:  swiftc -O main.swift -o displaytest
// Usage:  ./displaytest list
//         ./displaytest test <displayID> [seconds]   (disables, waits, re-enables)
//         ./displaytest enable <displayID>           (manual recovery)
//
// Changes are applied with .forSession scope, so logout/reboot/replug also restores.

import CoreGraphics
import Foundation

typealias ConfigureEnabledFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError

func loadConfigureEnabled() -> ConfigureEnabledFn? {
    let candidates = [
        "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
    ]
    for path in candidates {
        guard let handle = dlopen(path, RTLD_LAZY) else { continue }
        for name in ["CGSConfigureDisplayEnabled", "SLSConfigureDisplayEnabled"] {
            if let sym = dlsym(handle, name) {
                print("found \(name) in \(path)")
                return unsafeBitCast(sym, to: ConfigureEnabledFn.self)
            }
        }
    }
    return nil
}

func displays(_ online: Bool) -> [CGDirectDisplayID] {
    var count: UInt32 = 0
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    let err = online ? CGGetOnlineDisplayList(32, &ids, &count) : CGGetActiveDisplayList(32, &ids, &count)
    guard err == .success else { return [] }
    return Array(ids.prefix(Int(count)))
}

func describe(_ id: CGDirectDisplayID) -> String {
    let b = CGDisplayBounds(id)
    return "id=\(id) builtin=\(CGDisplayIsBuiltin(id) != 0) main=\(CGDisplayIsMain(id) != 0) " +
        "vendor=\(CGDisplayVendorNumber(id)) model=\(CGDisplayModelNumber(id)) serial=\(CGDisplaySerialNumber(id)) " +
        "bounds=\(Int(b.width))x\(Int(b.height))@\(Int(b.origin.x)),\(Int(b.origin.y))"
}

func printState(_ label: String) {
    print("--- \(label)")
    print("online: \(displays(true))  active: \(displays(false))")
    for id in displays(true) { print("  " + describe(id)) }
}

func setEnabled(_ fn: ConfigureEnabledFn, _ id: CGDirectDisplayID, _ enabled: Bool) -> Bool {
    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success else { print("begin failed"); return false }
    let e = fn(config, id, enabled)
    if e != .success {
        print("CGSConfigureDisplayEnabled(\(id), \(enabled)) error \(e.rawValue)")
        CGCancelDisplayConfiguration(config)
        return false
    }
    let c = CGCompleteDisplayConfiguration(config, .forSession)
    print("complete(enabled=\(enabled)) -> \(c.rawValue)")
    return c == .success
}

let args = CommandLine.arguments
guard args.count >= 2 else { print("usage: displaytest list | test <id> [sec] | enable <id>"); exit(1) }
let info = ProcessInfo.processInfo
print("macOS \(info.operatingSystemVersionString)")
#if arch(arm64)
print("arch arm64")
#else
print("arch x86_64")
#endif

switch args[1] {
case "list":
    printState("displays")
case "test", "enable":
    guard args.count >= 3, let id = UInt32(args[2]) else { print("need display id"); exit(1) }
    guard let fn = loadConfigureEnabled() else { print("FAIL: private symbol not found"); exit(2) }
    if args[1] == "enable" { _ = setEnabled(fn, id, true); Thread.sleep(forTimeInterval: 2); printState("after enable"); exit(0) }
    if CGDisplayIsBuiltin(id) != 0 { print("refusing: built-in display"); exit(1) }
    if displays(false).filter({ $0 != id }).isEmpty { print("refusing: it is the only active display"); exit(1) }
    let secs = args.count >= 4 ? Double(args[3]) ?? 8 : 8
    printState("before")
    guard setEnabled(fn, id, false) else { print("RESULT: disable FAILED"); exit(3) }
    Thread.sleep(forTimeInterval: 2)
    printState("after disable")
    let gone = !displays(false).contains(id)
    print(gone ? "display no longer active: disable WORKED" : "display still active: disable did NOT take effect")
    Thread.sleep(forTimeInterval: max(0, secs - 2))
    let ok = setEnabled(fn, id, true)
    Thread.sleep(forTimeInterval: 3)
    printState("after re-enable")
    let back = displays(false).contains(id)
    print("RESULT: disable=\(gone ? "ok" : "fail") reenable=\(ok && back ? "ok" : "fail")")
default:
    print("unknown command")
}
