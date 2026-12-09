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
