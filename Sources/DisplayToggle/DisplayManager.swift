import AppKit
import CoreGraphics
import Foundation

/// One display that macOS currently sees as connected ("online").
struct Display: Identifiable, Equatable {
    let id: CGDirectDisplayID
    /// Stable across reboots and replugs: vendor-model-serial.
    let key: String
    let name: String
    let isBuiltin: Bool
    let isActive: Bool
    let width: Int
    let height: Int

    /// Name, marked "(built-in)" unless macOS already says so.
    var displayName: String {
        isBuiltin && !name.localizedCaseInsensitiveContains("built-in") ? name + " (built-in)" : name
    }

    var resolution: String { "\(String(width))×\(String(height))" }

    var label: String {
        isActive ? "\(displayName) — \(resolution)" : "\(displayName) — off"
    }
}

/// Disables/enables displays through the private `CGSConfigureDisplayEnabled` call.
///
/// Changes are applied with `.forSession` scope, so a logout, reboot or replug
/// always brings a disabled display back. Nothing is persisted between launches.
final class DisplayManager: ObservableObject {
    static let shared = DisplayManager()

    @Published private(set) var displays: [Display] = []
    @Published private(set) var lastError: String?

    private typealias ConfigureEnabledFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError
    private let configureEnabled: ConfigureEnabledFn?
    private let namesKey = "displayNames"
    private var refreshPending = false
    /// Displays just turned off that macOS may still list as active for a moment.
    /// Counted as off, so two quick shortcuts can't turn off both of the last two displays.
    private var turningOff: [CGDirectDisplayID: Date] = [:]

    var isSupported: Bool { configureEnabled != nil }

    private init() {
        configureEnabled = DisplayManager.loadConfigureEnabled()
        refresh()
        let me = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRegisterReconfigurationCallback({ _, flags, userInfo in
            guard let userInfo, !flags.contains(.beginConfigurationFlag) else { return }
            let manager = Unmanaged<DisplayManager>.fromOpaque(userInfo).takeUnretainedValue()
            manager.scheduleRefresh()
        }, me)
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.scheduleRefresh() }
    }

    private static func loadConfigureEnabled() -> ConfigureEnabledFn? {
        let paths = [
            "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
            "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
        ]
        for path in paths {
            guard let handle = dlopen(path, RTLD_LAZY) else { continue }
            for name in ["CGSConfigureDisplayEnabled", "SLSConfigureDisplayEnabled"] {
                if let sym = dlsym(handle, name) {
                    return unsafeBitCast(sym, to: ConfigureEnabledFn.self)
                }
            }
        }
        return nil
    }

    // MARK: - Enumeration

    private static func list(online: Bool) -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        let err = online ? CGGetOnlineDisplayList(32, &ids, &count) : CGGetActiveDisplayList(32, &ids, &count)
        guard err == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    static func stableKey(_ id: CGDirectDisplayID) -> String {
        "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
    }

    private func scheduleRefresh() {
        DispatchQueue.main.async {
            guard !self.refreshPending else { return }
            self.refreshPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                self.refreshPending = false
                self.refresh()
            }
        }
    }

    func refresh() {
        let active = Set(Self.list(online: false))
        var names = UserDefaults.standard.dictionary(forKey: namesKey) as? [String: String] ?? [:]
        var screenNames: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                screenNames[CGDirectDisplayID(num.uint32Value)] = screen.localizedName
            }
        }
        var result: [Display] = []
        for id in Self.list(online: true) {
            let key = Self.stableKey(id)
            let builtin = CGDisplayIsBuiltin(id) != 0
            if let n = screenNames[id] { names[key] = n }
            let name = names[key] ?? (builtin ? "Built-in Display" : "Display \(id)")
            let mode = CGDisplayCopyDisplayMode(id)
            result.append(Display(
                id: id, key: key, name: name, isBuiltin: builtin, isActive: active.contains(id),
                width: mode?.width ?? Int(CGDisplayBounds(id).width),
                height: mode?.height ?? Int(CGDisplayBounds(id).height)
            ))
        }
        UserDefaults.standard.set(names, forKey: namesKey)
        // Built-in first, then by name.
        result.sort { ($0.isBuiltin ? 0 : 1, $0.name) < ($1.isBuiltin ? 0 : 1, $1.name) }
        let now = Date()
        turningOff = turningOff.filter { id, since in
            active.contains(id) && now.timeIntervalSince(since) < 5
        }
        if result != displays { displays = result }
        HotKeyCenter.shared.knownDisplaysChanged(result)
    }

    /// Display names remembered from earlier sessions (for hotkeys of unplugged displays).
    var rememberedNames: [String: String] {
        UserDefaults.standard.dictionary(forKey: namesKey) as? [String: String] ?? [:]
    }

    // MARK: - Actions

    /// Whether this display may be turned off right now (never leave zero active displays).
    func canDisable(_ d: Display) -> Bool {
        d.isActive && turningOff[d.id] == nil
            && displays.contains { $0.isActive && $0.id != d.id && turningOff[$0.id] == nil }
    }

    @discardableResult
    func setEnabled(_ id: CGDirectDisplayID, _ enabled: Bool) -> Bool {
        guard let fn = configureEnabled else {
            lastError = "This macOS version does not offer the display on/off call."
            return false
        }
        if !enabled, let d = displays.first(where: { $0.id == id }), !canDisable(d) {
            lastError = "Refused: that would leave no active display."
            NSSound.beep()
            return false
        }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return false }
        let err = fn(config, id, enabled)
        guard err == .success else {
            CGCancelDisplayConfiguration(config)
            lastError = "Display call failed (error \(err.rawValue))."
            return false
        }
        let ok = CGCompleteDisplayConfiguration(config, .forSession) == .success
        if ok { turningOff[id] = enabled ? nil : Date() }
        lastError = ok ? nil : "Could not apply the display change."
        scheduleRefresh()
        return ok
    }

    func toggle(_ d: Display) {
        setEnabled(d.id, !d.isActive)
    }

    func toggle(key: String) {
        refresh()
        guard let d = displays.first(where: { $0.key == key }) else { NSSound.beep(); return }
        toggle(d)
    }

    func enableAll() {
        refresh()
        for d in displays where !d.isActive { setEnabled(d.id, true) }
    }

    var hasDisabled: Bool { displays.contains { !$0.isActive } }
}
