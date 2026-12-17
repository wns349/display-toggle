// Checks for DisplayKeys. Run with scripts/test-display-keys.sh (Command Line Tools have no XCTest).
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    print(ok ? "ok   \(what)" : "FAIL \(what) (line \(line))")
    if !ok { failures += 1 }
}
typealias E = DisplayKeys.Entry

// Different monitors: plain keys, nothing recorded.
var owners: [String: String] = [:]
var keys = DisplayKeys.assign([E(base: "1-2-0", uuid: "B", unit: 1), E(base: "3-4-5", uuid: "A", unit: 2)], owners: &owners)
check(keys == ["1-2-0", "3-4-5"] && owners.isEmpty, "different monitors keep their plain keys")

// Two identical monitors: lowest UUID keeps the plain key, the other gets base#UUID.
keys = DisplayKeys.assign([E(base: "1-2-0", uuid: "B", unit: 1), E(base: "1-2-0", uuid: "A", unit: 2)], owners: &owners)
check(keys == ["1-2-0#B", "1-2-0"], "identical monitors get different keys")
check(owners == ["1-2-0": "A"], "the owner of the plain key is remembered")

// Later, each one alone keeps its own key.
check(DisplayKeys.assign([E(base: "1-2-0", uuid: "B", unit: 1)], owners: &owners) == ["1-2-0#B"], "the second twin alone keeps its key")
check(DisplayKeys.assign([E(base: "1-2-0", uuid: "A", unit: 5)], owners: &owners) == ["1-2-0"], "the first twin alone keeps the plain key")

// Order of the list doesn't matter.
check(DisplayKeys.assign([E(base: "1-2-0", uuid: "A", unit: 2), E(base: "1-2-0", uuid: "B", unit: 1)], owners: &owners)
      == ["1-2-0", "1-2-0#B"], "order of discovery doesn't change keys")

// No UUIDs at all: unit numbers still keep keys apart.
var o2: [String: String] = [:]
keys = DisplayKeys.assign([E(base: "9-9-0", uuid: nil, unit: 1), E(base: "9-9-0", uuid: nil, unit: 2)], owners: &o2)
check(Set(keys).count == 2, "without UUIDs keys still differ: \(keys)")

// Nicknames
check(DisplayKeys.cleanNickname("  Left  ") == "Left", "nickname is trimmed")
check(DisplayKeys.cleanNickname("   ") == nil, "blank nickname removes it")
check(DisplayKeys.cleanNickname(String(repeating: "a", count: 30))?.count == 24, "nickname is cut to 24")
let emoji = String(repeating: "👨‍👩‍👧", count: 30)
check(DisplayKeys.cleanNickname(emoji)?.count == 24, "an emoji counts as one character")

print(failures == 0 ? "\nall passed" : "\n\(failures) failed")
exit(failures == 0 ? 0 : 1)
