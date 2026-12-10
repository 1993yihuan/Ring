import Foundation

/// Sidebar sections for launcher configuration and updates.
public enum SettingsSection: String, CaseIterable, Identifiable, Sendable {
    case ring
    case triggers
    case general
    case about

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ring: return RingLocalization.text(.sectionRing)
        case .triggers: return RingLocalization.text(.sectionTriggers)
        case .general: return RingLocalization.text(.sectionGeneral)
        case .about: return RingLocalization.text(.sectionAbout)
        }
    }

    public var symbolName: String {
        switch self {
        case .ring: return "circle.dashed"
        case .triggers: return "keyboard"
        case .general: return "gearshape"
        case .about: return "info.circle"
        }
    }
}
