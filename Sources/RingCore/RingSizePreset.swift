import CoreGraphics
import Foundation

/// User-selectable size presets for the runtime launcher ring.
/// Every preset scales the shared 400×400 website canvas proportionally via `RingMetrics.scale`.
public enum RingSizePreset: String, Codable, Sendable, Equatable, CaseIterable {
    case compact
    case standard
    case spacious

    /// Canvas scale factor relative to the 400×400 website coordinate system.
    public var scale: CGFloat {
        switch self {
        case .compact:
            return 0.425
        case .standard:
            return RingPresentation.defaultScale
        case .spacious:
            return 0.6
        }
    }

    /// Localized preset name displayed in settings and feedback toasts.
    public var displayName: String {
        switch self {
        case .compact:
            return RingLocalization.text(.ringSizeCompact)
        case .standard:
            return RingLocalization.text(.ringSizeStandard)
        case .spacious:
            return RingLocalization.text(.ringSizeSpacious)
        }
    }

    /// Approximate outer plate diameter in macOS points on an unconstrained display.
    public var plateDiameterPoints: Int {
        Int((RingPresentation.outerRadius * 2 * scale).rounded())
    }
}
