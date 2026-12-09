import Foundation

/// User-selectable appearance mode controlling Ring's windows, settings UI, and launcher ring.
public enum AppearanceMode: String, Codable, Sendable, Equatable, CaseIterable {
    case system
    case light
    case dark

    /// Localized title displayed in the General settings segmented capsule.
    public var displayName: String {
        switch self {
        case .system:
            return "跟随系统"
        case .light:
            return "浅色"
        case .dark:
            return "深色"
        }
    }
}

/// Pure helper for inspecting macOS system-level light/dark appearance independently
/// of any per-app `NSApp.appearance` override.
public enum SystemAppearance {
    public static let interfaceThemeChangedNotification = Notification.Name("AppleInterfaceThemeChangedNotification")

    public static func isDark(appleInterfaceStyle: String?) -> Bool {
        appleInterfaceStyle?.caseInsensitiveCompare("Dark") == .orderedSame
    }

    public static func currentIsDark(
        globalDomainProvider: () -> [String: Any]? = {
            UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        }
    ) -> Bool {
        let style = globalDomainProvider()?["AppleInterfaceStyle"] as? String
        return isDark(appleInterfaceStyle: style)
    }
}
