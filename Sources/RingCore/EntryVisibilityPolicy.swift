import Foundation

/// Pure-logic anti-lockout policy ensuring at least one user-facing entry point
/// (Dock icon or menu bar status item) always remains enabled.
public enum EntryVisibilityPolicy {
    public struct State: Sendable, Equatable {
        public var showDockIcon: Bool
        public var showMenuBarIcon: Bool

        public init(showDockIcon: Bool, showMenuBarIcon: Bool) {
            self.showDockIcon = showDockIcon
            self.showMenuBarIcon = showMenuBarIcon
        }
    }

    /// Normalizes a persisted or incoming visibility pair. If both entry points are disabled,
    /// preserves the user's intent to hide the Dock icon and restores the menu bar icon.
    public static func normalized(showDockIcon: Bool, showMenuBarIcon: Bool) -> State {
        if !showDockIcon && !showMenuBarIcon {
            return State(showDockIcon: false, showMenuBarIcon: true)
        }
        return State(showDockIcon: showDockIcon, showMenuBarIcon: showMenuBarIcon)
    }

    /// Returns whether the "Show Dock Icon" toggle should be disabled because the Dock icon
    /// is the sole remaining visible entry point.
    public static func isDockToggleDisabled(showDockIcon: Bool, showMenuBarIcon: Bool) -> Bool {
        showDockIcon && !showMenuBarIcon
    }

    /// Returns whether the "Show Menu Bar Icon" toggle should be disabled because the menu bar
    /// icon is the sole remaining visible entry point.
    public static func isMenuBarToggleDisabled(showDockIcon: Bool, showMenuBarIcon: Bool) -> Bool {
        showMenuBarIcon && !showDockIcon
    }

    /// Resolves an interactive toggle change for `showDockIcon`, refusing to turn off the last entry.
    public static func togglingDockIcon(to target: Bool, current: State) -> State {
        if !target && !current.showMenuBarIcon {
            return normalized(showDockIcon: current.showDockIcon, showMenuBarIcon: current.showMenuBarIcon)
        }
        return normalized(showDockIcon: target, showMenuBarIcon: current.showMenuBarIcon)
    }

    /// Resolves an interactive toggle change for `showMenuBarIcon`, refusing to turn off the last entry.
    public static func togglingMenuBarIcon(to target: Bool, current: State) -> State {
        if !target && !current.showDockIcon {
            return normalized(showDockIcon: current.showDockIcon, showMenuBarIcon: current.showMenuBarIcon)
        }
        return normalized(showDockIcon: current.showDockIcon, showMenuBarIcon: target)
    }
}
