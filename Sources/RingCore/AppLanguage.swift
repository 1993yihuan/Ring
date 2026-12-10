import Foundation

/// Resolved runtime UI language used by the localization engine.
public enum ResolvedLanguage: String, Codable, Sendable, Equatable, CaseIterable {
    case zhHans = "zh-Hans"
    case en
}

/// User-facing interface language preference persisted in `LauncherConfiguration`.
public enum AppLanguage: String, Codable, Sendable, Equatable, CaseIterable {
    case system
    case zhHans = "zh-Hans"
    case en

    /// Native or localized display name shown in General Settings.
    /// `.zhHans` and `.en` intentionally stay in their own scripts so users can always
    /// recognize and switch back after changing languages.
    public var displayName: String {
        switch self {
        case .system:
            return RingLocalization.text(.languageSystem)
        case .zhHans:
            return "简体中文"
        case .en:
            return "English"
        }
    }

    public func resolved(preferredLanguages: [String] = Locale.preferredLanguages) -> ResolvedLanguage {
        switch self {
        case .zhHans:
            return .zhHans
        case .en:
            return .en
        case .system:
            if let primary = preferredLanguages.first?.lowercased(), primary.hasPrefix("zh") {
                return .zhHans
            }
            return .en
        }
    }
}
