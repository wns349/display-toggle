import Foundation

/// Pure rules for display keys and nicknames (no AppKit, so Tests/DisplayKeys can compile them alone).
enum DisplayKeys {
    /// One connected display, as the key rules see it.
    struct Entry {
        /// vendor-model-serial from the EDID.
        let base: String
        /// macOS's UUID for the display (CGDisplayCreateUUIDFromDisplayID), if it has one.
        let uuid: String?
        /// CGDisplayUnitNumber: last resort when even the UUIDs match.
        let unit: UInt32
    }

    /// Stable keys for the displays connected now, in the same order.
    ///
    /// A display keeps its plain `base` key unless another display with the same base has been
    /// seen at the same time. The first time that happens, the display with the lowest UUID keeps
    /// the plain key (so settings saved before keep working for one of them) and is recorded in
    /// `owners`; any other display with that base gets `base#UUID`, now and from then on, even when
    /// it is connected alone. Displays that never share a base are never touched.
    static func assign(_ entries: [Entry], owners: inout [String: String]) -> [String] {
        let counts = Dictionary(grouping: entries, by: \.base).mapValues(\.count)
        for (base, n) in counts where n > 1 && owners[base] == nil {
            let uuids = entries.filter { $0.base == base }.compactMap(\.uuid).sorted()
            if let first = uuids.first { owners[base] = first }
        }
        var keys = entries.map { e -> String in
            guard let owner = owners[e.base], let uuid = e.uuid, uuid != owner else {
                // Plain key: the owner, an unshared base, or no UUID to tell displays apart.
                return e.base
            }
            return "\(e.base)#\(uuid)"
        }
        // If keys still clash (no UUIDs, or identical ones), add the unit number to all but the first.
        var seen: Set<String> = []
        for i in keys.indices {
            if seen.contains(keys[i]) { keys[i] += "@\(entries[i].unit)" }
            seen.insert(keys[i])
        }
        return keys
    }

    static let maxNicknameLength = 24

    /// Trimmed, at most `maxNicknameLength` characters (grapheme clusters, so an emoji is one);
    /// nil when nothing is left.
    static func cleanNickname(_ raw: String) -> String? {
        let s = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNicknameLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }
}
