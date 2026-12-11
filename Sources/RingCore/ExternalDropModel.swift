import CoreGraphics
import Foundation

/// Pure normalized representation of an item dropped onto the settings ring preview
/// from Finder, a web browser, or a URL text drag.
public enum ExternalDropItem: Equatable, Sendable {
    case fileURL(URL)
    case webURL(normalizedURLString: String, displayName: String, isWebPage: Bool)
}

/// Pure validation, normalization, and self-exclusion logic for external drop payloads.
public enum ExternalDropParser {
    public static func isSelfApplication(
        url: URL,
        candidateBundleIdentifier: String?,
        ownBundleIdentifier: String?,
        ownBundlePath: String?
    ) -> Bool {
        if let ownID = normalizedNonEmpty(ownBundleIdentifier),
           let candidateID = normalizedNonEmpty(candidateBundleIdentifier),
           ownID.caseInsensitiveCompare(candidateID) == .orderedSame {
            return true
        }
        if let ownPath = normalizedNonEmpty(ownBundlePath) {
            let standardizedOwn = URL(fileURLWithPath: ownPath).standardizedFileURL.path
            let standardizedCandidate = url.standardizedFileURL.path
            if standardizedOwn == standardizedCandidate {
                return true
            }
        }
        return false
    }

    public static func parseFileURL(
        _ url: URL,
        candidateBundleIdentifier: String? = nil,
        ownBundleIdentifier: String? = nil,
        ownBundlePath: String? = nil
    ) -> ExternalDropItem? {
        guard url.isFileURL else { return nil }
        let standardized = url.standardizedFileURL
        guard !standardized.path.isEmpty else { return nil }
        if isSelfApplication(
            url: standardized,
            candidateBundleIdentifier: candidateBundleIdentifier,
            ownBundleIdentifier: ownBundleIdentifier,
            ownBundlePath: ownBundlePath
        ) {
            return nil
        }
        return .fileURL(standardized)
    }

    public static func parseURLString(_ rawInput: String, title: String? = nil) -> ExternalDropItem? {
        guard case .valid(let normalized, let isWebPage) = WebURLValidator.validate(rawInput) else {
            return nil
        }
        let cleanedTitle = normalizedNonEmpty(title)
        let displayName = WebURLValidator.defaultDisplayName(for: normalized, pageTitle: cleanedTitle)
        return .webURL(normalizedURLString: normalized, displayName: displayName, isWebPage: isWebPage)
    }

    /// Only backfill the page `<title>` from async metadata when the slot still holds
    /// the domain/URL fallback name rather than an explicit title from `public.url-name`.
    public static func shouldBackfillPageTitle(currentDisplayName: String, urlString: String) -> Bool {
        currentDisplayName == WebURLValidator.defaultDisplayName(for: urlString)
    }

    private static func normalizedNonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

/// Pure ring-band hit tester for external drag-and-drop targeting in the settings preview.
public enum ExternalDropGeometry {
    public static func targetSlotIndex(
        at localPoint: CGPoint,
        boundsSize: CGSize,
        ringDiameter: CGFloat,
        holeDiameter: CGFloat,
        slotRadiusPercent: CGFloat,
        slotCount: Int,
        isFlipped: Bool = true
    ) -> Int? {
        guard slotCount > 0,
              boundsSize.width > 0,
              boundsSize.height > 0,
              ringDiameter > holeDiameter,
              localPoint.x.isFinite,
              localPoint.y.isFinite else {
            return nil
        }

        let cx = boundsSize.width / 2
        let cy = boundsSize.height / 2
        let slotRadius = ringDiameter * slotRadiusPercent
        let hitSide: CGFloat = slotCount >= 7 ? 44.0 : 52.0

        // 1. Exact slot icon frame match takes precedence.
        for index in 0..<slotCount {
            let angleDeg = (360.0 / Double(slotCount)) * Double(index) - 90.0
            let rad = angleDeg * .pi / 180.0
            let dySign: CGFloat = isFlipped ? 1.0 : -1.0
            let slotCenter = CGPoint(
                x: cx + slotRadius * CGFloat(cos(rad)),
                y: cy + dySign * slotRadius * CGFloat(sin(rad))
            )
            let rect = CGRect(
                x: slotCenter.x - hitSide / 2,
                y: slotCenter.y - hitSide / 2,
                width: hitSide,
                height: hitSide
            )
            if rect.contains(localPoint) {
                return index
            }
        }

        // 2. Fallback to sector angle inside the ring band (excluding center hole and exterior).
        let dx = localPoint.x - cx
        let dy = isFlipped ? (localPoint.y - cy) : (cy - localPoint.y)
        let distance = hypot(dx, dy)
        let innerRadius = holeDiameter / 2
        let outerRadius = ringDiameter / 2
        guard distance >= innerRadius, distance <= outerRadius else {
            return nil
        }

        let clockwiseFromTop = atan2(dx, -dy)
        let normalizedAngle = clockwiseFromTop >= 0 ? clockwiseFromTop : (clockwiseFromTop + 2 * .pi)
        let step = (2 * .pi) / CGFloat(slotCount)
        let rawIndex = Int(floor((normalizedAngle + step / 2) / step)) % slotCount
        return rawIndex
    }
}
