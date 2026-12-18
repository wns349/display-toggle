import CoreGraphics
import Foundation

private func d(_ id: CGDirectDisplayID, _ name: String, key: String? = nil, nickname: String? = nil,
               builtin: Bool = false, active: Bool = true, w: Int = 2560, h: Int = 1440) -> Display {
    Display(id: id, key: key ?? "k\(id)", name: name, nickname: nickname, isBuiltin: builtin, isActive: active, width: w, height: h)
}

func displayTests() {
    suite("Display") {
        checkEqual(d(1, "Color LCD", builtin: true).modelName, "Color LCD (built-in)", "built-in display is marked")
        checkEqual(d(1, "Built-in Retina Display", builtin: true).modelName, "Built-in Retina Display",
                   "not marked twice when macOS already says built-in")
        checkEqual(d(2, "DELL S2725QC").modelName, "DELL S2725QC", "external display keeps its name")
        checkEqual(d(2, "DELL S2725QC").displayName, "DELL S2725QC", "no nickname: the model name is shown")
        checkEqual(d(2, "DELL S2725QC", nickname: "Left").displayName, "Left", "a nickname replaces the model name")
        checkEqual(d(2, "DELL", w: 3840, h: 2160).resolution, "3840×2160", "resolution without thousands separators")
        checkEqual(d(2, "DELL", nickname: "Left").label, "Left — 2560×1440", "label of an active display")
        checkEqual(d(2, "DELL", active: false).label, "DELL — off", "label of a display that's off")
    }
    suite("Display.sorted") {
        let list = [d(3, "Zeta"), d(4, "Alpha", key: "b"), d(1, "Color LCD", builtin: true), d(5, "Alpha", key: "a", nickname: "Zzz")]
        checkEqual(Display.sorted(list).map(\.id), [1, 5, 4, 3], "built-in first, then by model name, then by key")
        let renamed = list.map { $0.id == 4 ? d(4, "Alpha", key: "b", nickname: "Aaa") : $0 }
        checkEqual(Display.sorted(renamed).map(\.id), [1, 5, 4, 3], "a nickname doesn't move a row")
        checkEqual(Display.sorted([]).map(\.id), [], "empty list")
    }
}
