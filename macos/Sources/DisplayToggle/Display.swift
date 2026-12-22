import CoreGraphics
import Foundation

/// One display that macOS currently sees as connected ("online").
struct Display: Identifiable, Equatable {
    let id: CGDirectDisplayID
    /// Stable across reboots and replugs: vendor-model-serial, plus macOS's display UUID
    /// for a second identical monitor (see DisplayKeys.assign).
    let key: String
    /// The name macOS gives the monitor (its model).
    let name: String
    /// The user's own name for it, if they gave one.
    let nickname: String?
    let isBuiltin: Bool
    let isActive: Bool
    let width: Int
    let height: Int
    /// On, but dark: asleep, or not awake yet after the Mac woke.
    var isAsleep = false

    /// Model name, marked "(built-in)" unless macOS already says so.
    var modelName: String {
        isBuiltin && !name.localizedCaseInsensitiveContains("built-in") ? name + " (built-in)" : name
    }

    /// What to call the display everywhere: the nickname, else the model name.
    var displayName: String { nickname ?? modelName }

    var resolution: String { "\(String(width))×\(String(height))" }

    var label: String {
        isActive ? "\(displayName) — \(resolution)" : "\(displayName) — off"
    }
}

extension Display {
    /// Order for the panel and Settings: built-in first, then by model name (not nickname, so
    /// renaming doesn't move rows), then by key so identical monitors keep their order.
    static func sorted(_ displays: [Display]) -> [Display] {
        displays.sorted { ($0.isBuiltin ? 0 : 1, $0.name, $0.key) < ($1.isBuiltin ? 0 : 1, $1.name, $1.key) }
    }
}
