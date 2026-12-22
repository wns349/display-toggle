import Foundation

private typealias E = DisplayKeys.Entry

func displayKeysTests() {
    suite("DisplayKeys.assign") {
        var owners: [String: String] = [:]
        var keys = DisplayKeys.assign([E(base: "1-2-0", uuid: "B", unit: 1), E(base: "3-4-5", uuid: "A", unit: 2)], owners: &owners)
        checkEqual(keys, ["1-2-0", "3-4-5"], "different monitors keep their plain keys")
        check(owners.isEmpty, "nothing is recorded for different monitors")

        keys = DisplayKeys.assign([E(base: "1-2-0", uuid: "B", unit: 1), E(base: "1-2-0", uuid: "A", unit: 2)], owners: &owners)
        checkEqual(keys, ["1-2-0#B", "1-2-0"], "identical monitors get different keys; lowest UUID keeps the plain key")
        checkEqual(owners, ["1-2-0": "A"], "the owner of the plain key is remembered")

        checkEqual(DisplayKeys.assign([E(base: "1-2-0", uuid: "B", unit: 1)], owners: &owners), ["1-2-0#B"],
                   "the second twin alone keeps its own key")
        checkEqual(DisplayKeys.assign([E(base: "1-2-0", uuid: "A", unit: 5)], owners: &owners), ["1-2-0"],
                   "the first twin alone keeps the plain key, whatever its unit number")
        checkEqual(DisplayKeys.assign([E(base: "1-2-0", uuid: "A", unit: 2), E(base: "1-2-0", uuid: "B", unit: 1)], owners: &owners),
                   ["1-2-0", "1-2-0#B"], "order of discovery doesn't change keys")

        // A third identical monitor arrives later: the owner stays the same.
        keys = DisplayKeys.assign([E(base: "1-2-0", uuid: "0", unit: 3), E(base: "1-2-0", uuid: "A", unit: 2)], owners: &owners)
        checkEqual(keys, ["1-2-0#0", "1-2-0"], "a later twin never takes over the plain key")
        checkEqual(owners, ["1-2-0": "A"], "the recorded owner doesn't change")

        var o2: [String: String] = [:]
        keys = DisplayKeys.assign([E(base: "9-9-0", uuid: nil, unit: 1), E(base: "9-9-0", uuid: nil, unit: 2)], owners: &o2)
        checkEqual(keys, ["9-9-0", "9-9-0@2"], "without UUIDs the unit number keeps keys apart")
        check(o2.isEmpty, "no owner is recorded without UUIDs")

        var o3: [String: String] = [:]
        keys = DisplayKeys.assign([E(base: "7-7-0", uuid: "S", unit: 1), E(base: "7-7-0", uuid: "S", unit: 4)], owners: &o3)
        checkEqual(Set(keys).count, 2, "identical UUIDs still give distinct keys")

        var o5: [String: String] = [:]
        let old = DisplayKeys.alone([E(base: "5-5-0", uuid: "M", unit: 1), E(base: "6-6-0", uuid: nil, unit: 2)])
        checkEqual(old, ["5-5-0": "M"], "a monitor connected without a twin is remembered by its UUID")
        keys = DisplayKeys.assign([E(base: "5-5-0", uuid: "A", unit: 2), E(base: "5-5-0", uuid: "M", unit: 1)], owners: &o5, seenAlone: old)
        checkEqual(keys, ["5-5-0#A", "5-5-0"], "a new twin with a lower UUID doesn't take over its nickname and shortcut")
        checkEqual(DisplayKeys.alone([E(base: "5-5-0", uuid: "A", unit: 2), E(base: "5-5-0", uuid: "M", unit: 1)]), [:], "twins together aren't alone")

        var o4: [String: String] = [:]
        checkEqual(DisplayKeys.assign([], owners: &o4), [], "no displays, no keys")
    }
}

func nicknameTests() {
    suite("DisplayKeys.cleanNickname") {
        checkEqual(DisplayKeys.cleanNickname("  Left  "), "Left", "trimmed")
        checkEqual(DisplayKeys.cleanNickname("   "), nil, "blank removes the nickname")
        checkEqual(DisplayKeys.cleanNickname(""), nil, "empty removes the nickname")
        checkEqual(DisplayKeys.cleanNickname("\nDesk\t"), "Desk", "newlines and tabs are trimmed")
        checkEqual(DisplayKeys.cleanNickname(String(repeating: "a", count: 30))?.count, 24, "cut to 24 characters")
        checkEqual(DisplayKeys.cleanNickname(String(repeating: "a", count: 24))?.count, 24, "exactly 24 is kept whole")
        checkEqual(DisplayKeys.cleanNickname(String(repeating: "👨‍👩‍👧", count: 30))?.count, 24, "an emoji counts as one character")
        checkEqual(DisplayKeys.cleanNickname(String(repeating: "a", count: 23) + " b"), String(repeating: "a", count: 23),
                   "no trailing space left after cutting")
        checkEqual(DisplayKeys.cleanNickname("왼쪽 모니터"), "왼쪽 모니터", "non-Latin text is kept")
    }
}
