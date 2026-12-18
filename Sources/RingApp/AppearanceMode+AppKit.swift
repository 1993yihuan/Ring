import AppKit
import RingCore

extension AppearanceMode {
    /// Maps the configured appearance mode to `NSApp.appearance`.
    /// `.system` returns `nil` so AppKit tracks the macOS system appearance automatically.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system:
            return nil
        case .light:
            return NSAppearance(named: .aqua)
        case .dark:
            return NSAppearance(named: .darkAqua)
        }
    }
}

extension NSAppearance {
    /// Whether this effective appearance resolves to macOS dark mode.
    var ringIsDark: Bool {
        bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}

/// Cached system-level dark-mode state updated via `AppleInterfaceThemeChangedNotification`
/// and application activation, eliminating repeated `UserDefaults.globalDomain` reads on hot paths.
@MainActor
final class SystemAppearanceCache {
    static let shared = SystemAppearanceCache()

    private(set) var isDark: Bool
    private let globalDomainProvider: () -> [String: Any]?
    private var hasRegisteredObserver = false

    init(
        observeNotifications: Bool = true,
        globalDomainProvider: @escaping () -> [String: Any]? = {
            UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        }
    ) {
        self.globalDomainProvider = globalDomainProvider
        self.isDark = SystemAppearance.currentIsDark(globalDomainProvider: globalDomainProvider)
        if observeNotifications {
            DistributedNotificationCenter.default().addObserver(
                self,
                selector: #selector(interfaceThemeDidChange),
                name: SystemAppearance.interfaceThemeChangedNotification,
                object: nil
            )
            hasRegisteredObserver = true
        }
    }

    deinit {
        if hasRegisteredObserver {
            DistributedNotificationCenter.default().removeObserver(
                self,
                name: SystemAppearance.interfaceThemeChangedNotification,
                object: nil
            )
        }
    }

    @discardableResult
    func refresh() -> Bool {
        let updated = SystemAppearance.currentIsDark(globalDomainProvider: globalDomainProvider)
        isDark = updated
        return updated
    }

    @objc private func interfaceThemeDidChange() {
        refresh()
    }
}
