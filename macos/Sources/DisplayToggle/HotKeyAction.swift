import Foundation

/// What a shortcut does.
enum HotKeyAction: Hashable {
    case toggle(displayKey: String)

    var id: String {
        switch self {
        case .toggle(let key): return "toggle:\(key)"
        }
    }

    init?(id: String) {
        if id.hasPrefix("toggle:") { self = .toggle(displayKey: String(id.dropFirst(7))) }
        else { return nil }
    }
}

extension HotKeyAction {
    /// Saved shortcuts minus those for actions that no longer exist (such as the old
    /// "enable all displays" shortcut).
    static func known(_ saved: [String: Shortcut]) -> [String: Shortcut] {
        saved.filter { HotKeyAction(id: $0.key) != nil }
    }
}
