import CoreGraphics
import Foundation

public struct RingSubArcItemGeometry: Equatable, Sendable {
    public let index: Int
    public let angleRadians: CGFloat
    public let center: CGPoint
    public let sectorStartAngleRadians: CGFloat
    public let sectorEndAngleRadians: CGFloat
    public let sectorCenterAngleRadians: CGFloat
    public let sectorHalfAngleRadians: CGFloat

    public init(index: Int,
                angleRadians: CGFloat,
                center: CGPoint,
                sectorStartAngleRadians: CGFloat,
                sectorEndAngleRadians: CGFloat) {
        self.index = index
        self.angleRadians = angleRadians
        self.center = center
        self.sectorStartAngleRadians = sectorStartAngleRadians
        self.sectorEndAngleRadians = sectorEndAngleRadians
        self.sectorCenterAngleRadians = (sectorStartAngleRadians + sectorEndAngleRadians) / 2
        self.sectorHalfAngleRadians = (sectorEndAngleRadians - sectorStartAngleRadians) / 2
    }
}

public struct RingSubArcGeometry: Equatable, Sendable {
    public let ringCenter: CGPoint
    public let unit: CGFloat
    public let parentSlotIndex: Int
    public let parentAngleRadians: CGFloat
    public let arcCenterAngleRadians: CGFloat
    public let clampedDeltaAngleRadians: CGFloat
    public let stepRadians: CGFloat
    public let halfSpanRadians: CGFloat
    public let innerRadius: CGFloat
    public let iconRadius: CGFloat
    public let outerRadius: CGFloat
    public let childIconSize: CGFloat
    public let cornerRadius: CGFloat
    public let items: [RingSubArcItemGeometry]

    public init(ringCenter: CGPoint,
                unit: CGFloat,
                parentSlotIndex: Int,
                parentAngleRadians: CGFloat,
                arcCenterAngleRadians: CGFloat,
                clampedDeltaAngleRadians: CGFloat,
                stepRadians: CGFloat,
                halfSpanRadians: CGFloat,
                innerRadius: CGFloat,
                iconRadius: CGFloat,
                outerRadius: CGFloat,
                childIconSize: CGFloat,
                cornerRadius: CGFloat,
                items: [RingSubArcItemGeometry]) {
        self.ringCenter = ringCenter
        self.unit = unit
        self.parentSlotIndex = parentSlotIndex
        self.parentAngleRadians = parentAngleRadians
        self.arcCenterAngleRadians = arcCenterAngleRadians
        self.clampedDeltaAngleRadians = clampedDeltaAngleRadians
        self.stepRadians = stepRadians
        self.halfSpanRadians = halfSpanRadians
        self.innerRadius = innerRadius
        self.iconRadius = iconRadius
        self.outerRadius = outerRadius
        self.childIconSize = childIconSize
        self.cornerRadius = cornerRadius
        self.items = items
    }

    /// Bounding rectangle containing the concentric outer arc in screen coordinates.
    public func boundingRect(margin: CGFloat = 0) -> CGRect {
        let expansion = outerRadius + margin
        return CGRect(x: ringCenter.x - expansion,
                      y: ringCenter.y - expansion,
                      width: expansion * 2,
                      height: expansion * 2)
    }

    /// Builds a closed CGPath for the concentric outer-arc plate using the main ring's filleted sector geometry.
    public func platePath() -> CGPath {
        RingPresentation.selectionSectorPath(centre: ringCenter,
                                             direction: CGPoint(x: cos(arcCenterAngleRadians),
                                                                y: sin(arcCenterAngleRadians)),
                                             innerRadius: innerRadius,
                                             outerRadius: outerRadius,
                                             halfAngle: halfSpanRadians,
                                             cornerRadius: cornerRadius)
    }

    /// Builds a closed CGPath highlighting a specific child item sector in the outer arc.
    public func itemSectorPath(at index: Int) -> CGPath? {
        guard items.indices.contains(index) else { return nil }
        let item = items[index]
        return RingPresentation.selectionSectorPath(centre: ringCenter,
                                                    direction: CGPoint(x: cos(item.sectorCenterAngleRadians),
                                                                       y: sin(item.sectorCenterAngleRadians)),
                                                    innerRadius: innerRadius,
                                                    outerRadius: outerRadius,
                                                    halfAngle: item.sectorHalfAngleRadians,
                                                    cornerRadius: cornerRadius)
    }
}

public enum RingSubArcLayout {
    public static let subGap: CGFloat = 10
    public static let subInnerRadiusBase: CGFloat = RingPresentation.outerRadius + subGap
    public static let subIconRadiusBase: CGFloat = 222
    public static let subOuterRadiusBase: CGFloat = 262
    public static let childIconSizeBase: CGFloat = 56
    public static let stepDegrees: CGFloat = 26
    public static let minimumSpanDegrees: CGFloat = 34
    public static let cornerRadiusBase: CGFloat = RingPresentation.selectionCornerRadius

    /// Resolves the usable screen bounds (`visibleFrame`) for outer-arc clamping.
    /// Prefers the recorded `activeVisibleFrame`; when absent, matches the screen containing
    /// `ringCenter` via `RingLayout.frameContains` before falling back to `fallbackVisibleFrame`.
    public static func resolveVisibleFrame(ringCenter: CGPoint,
                                           activeVisibleFrame: CGRect?,
                                           screens: [(frame: CGRect, visibleFrame: CGRect)],
                                           fallbackVisibleFrame: CGRect? = nil) -> CGRect? {
        if let activeVisibleFrame, !activeVisibleFrame.isNull, !activeVisibleFrame.isEmpty {
            return activeVisibleFrame
        }
        if let matched = screens.first(where: { RingLayout.frameContains($0.frame, ringCenter) }) {
            return matched.visibleFrame
        }
        return fallbackVisibleFrame ?? screens.first?.visibleFrame
    }

    /// Computes symmetric outer-arc geometry around `parentSlotIndex` sharing `ringCenter` and `unit`.
    /// When the outer arc would cross outside `visibleFrame`, rotates the sub-arc around the fixed
    /// `ringCenter` by the minimum angle needed to keep all items inside `visibleFrame`.
    public static func computeLayout(ringCenter: CGPoint,
                                     unit: CGFloat,
                                     parentSlotIndex: Int,
                                     visibleSlotCount: Int,
                                     itemCount: Int,
                                     visibleFrame: CGRect?) -> RingSubArcGeometry? {
        guard visibleSlotCount > 0,
              parentSlotIndex >= 0,
              parentSlotIndex < visibleSlotCount,
              itemCount > 0 else {
            return nil
        }

        let clampedCount = min(itemCount, SlotFolder.maxItemCount)
        let parentOffset = RingLayout.slotOffset(parentSlotIndex, count: visibleSlotCount)
        let parentAngle = atan2(parentOffset.y, parentOffset.x)

        let stepRadians = stepDegrees * .pi / 180
        let edgePaddingRadians = (minimumSpanDegrees / 2) * .pi / 180
        let halfSpanRadians = CGFloat(clampedCount - 1) * stepRadians / 2 + edgePaddingRadians

        let innerRadius = subInnerRadiusBase * unit
        let iconRadius = subIconRadiusBase * unit
        let outerRadius = subOuterRadiusBase * unit
        let childIconSize = childIconSizeBase * unit
        let cornerRadius = cornerRadiusBase * unit

        let (arcCenterAngle, deltaAngle) = resolveArcCenterAngle(ringCenter: ringCenter,
                                                                 parentAngle: parentAngle,
                                                                 innerRadius: innerRadius,
                                                                 outerRadius: outerRadius,
                                                                 halfSpanRadians: halfSpanRadians,
                                                                 visibleFrame: visibleFrame)

        let items: [RingSubArcItemGeometry] = (0..<clampedCount).map { index in
            let offsetFromCenter = (CGFloat(clampedCount - 1) / 2 - CGFloat(index)) * stepRadians
            let rawItemAngle = arcCenterAngle + offsetFromCenter
            let angle = normalizeRadians(rawItemAngle)
            let center = CGPoint(x: ringCenter.x + cos(angle) * iconRadius,
                                 y: ringCenter.y + sin(angle) * iconRadius)

            let sectorStart: CGFloat
            let sectorEnd: CGFloat
            if clampedCount == 1 {
                sectorStart = arcCenterAngle - halfSpanRadians
                sectorEnd = arcCenterAngle + halfSpanRadians
            } else if index == 0 {
                sectorStart = rawItemAngle - stepRadians / 2
                sectorEnd = arcCenterAngle + halfSpanRadians
            } else if index == clampedCount - 1 {
                sectorStart = arcCenterAngle - halfSpanRadians
                sectorEnd = rawItemAngle + stepRadians / 2
            } else {
                sectorStart = rawItemAngle - stepRadians / 2
                sectorEnd = rawItemAngle + stepRadians / 2
            }

            return RingSubArcItemGeometry(index: index,
                                          angleRadians: angle,
                                          center: center,
                                          sectorStartAngleRadians: sectorStart,
                                          sectorEndAngleRadians: sectorEnd)
        }

        return RingSubArcGeometry(ringCenter: ringCenter,
                                  unit: unit,
                                  parentSlotIndex: parentSlotIndex,
                                  parentAngleRadians: parentAngle,
                                  arcCenterAngleRadians: arcCenterAngle,
                                  clampedDeltaAngleRadians: deltaAngle,
                                  stepRadians: stepRadians,
                                  halfSpanRadians: halfSpanRadians,
                                  innerRadius: innerRadius,
                                  iconRadius: iconRadius,
                                  outerRadius: outerRadius,
                                  childIconSize: childIconSize,
                                  cornerRadius: cornerRadius,
                                  items: items)
    }

    public static func shortestSignedAngle(from start: CGFloat, to end: CGFloat) -> CGFloat {
        var diff = (end - start).truncatingRemainder(dividingBy: 2 * .pi)
        if diff > .pi { diff -= 2 * .pi }
        if diff < -.pi { diff += 2 * .pi }
        return diff
    }

    public static func normalizeRadians(_ angle: CGFloat) -> CGFloat {
        shortestSignedAngle(from: 0, to: angle)
    }

    private static func resolveArcCenterAngle(ringCenter: CGPoint,
                                              parentAngle: CGFloat,
                                              innerRadius: CGFloat,
                                              outerRadius: CGFloat,
                                              halfSpanRadians: CGFloat,
                                              visibleFrame: CGRect?) -> (CGFloat, CGFloat) {
        guard let visibleFrame, !visibleFrame.isNull, !visibleFrame.isEmpty else {
            return (parentAngle, 0)
        }

        if fitsArc(centerAngle: parentAngle,
                   ringCenter: ringCenter,
                   innerRadius: innerRadius,
                   outerRadius: outerRadius,
                   halfSpanRadians: halfSpanRadians,
                   visibleFrame: visibleFrame) {
            return (parentAngle, 0)
        }

        let interiorAngle = atan2(visibleFrame.midY - ringCenter.y,
                                  visibleFrame.midX - ringCenter.x)
        let preferredSign: CGFloat = shortestSignedAngle(from: parentAngle, to: interiorAngle) >= 0 ? 1 : -1
        let step = 0.5 * .pi / 180

        var bestFallbackAngle = parentAngle
        var bestFallbackDelta: CGFloat = 0
        var smallestOverflow = CGFloat.greatestFiniteMagnitude

        for magnitudeIndex in 1...360 {
            let magnitude = CGFloat(magnitudeIndex) * step
            for sign in [preferredSign, -preferredSign] {
                let delta = sign * magnitude
                let candidate = normalizeRadians(parentAngle + delta)
                if fitsArc(centerAngle: candidate,
                           ringCenter: ringCenter,
                           innerRadius: innerRadius,
                           outerRadius: outerRadius,
                           halfSpanRadians: halfSpanRadians,
                           visibleFrame: visibleFrame) {
                    return (candidate, delta)
                }

                let overflow = maxOverflow(centerAngle: candidate,
                                           ringCenter: ringCenter,
                                           innerRadius: innerRadius,
                                           outerRadius: outerRadius,
                                           halfSpanRadians: halfSpanRadians,
                                           visibleFrame: visibleFrame)
                if overflow < smallestOverflow {
                    smallestOverflow = overflow
                    bestFallbackAngle = candidate
                    bestFallbackDelta = delta
                }
            }
        }

        return (bestFallbackAngle, bestFallbackDelta)
    }

    private static func fitsArc(centerAngle: CGFloat,
                                ringCenter: CGPoint,
                                innerRadius: CGFloat,
                                outerRadius: CGFloat,
                                halfSpanRadians: CGFloat,
                                visibleFrame: CGRect) -> Bool {
        maxOverflow(centerAngle: centerAngle,
                    ringCenter: ringCenter,
                    innerRadius: innerRadius,
                    outerRadius: outerRadius,
                    halfSpanRadians: halfSpanRadians,
                    visibleFrame: visibleFrame) <= 0
    }

    private static func maxOverflow(centerAngle: CGFloat,
                                    ringCenter: CGPoint,
                                    innerRadius: CGFloat,
                                    outerRadius: CGFloat,
                                    halfSpanRadians: CGFloat,
                                    visibleFrame: CGRect) -> CGFloat {
        let sampleCount = 16
        var worst: CGFloat = 0
        for stepIndex in 0...sampleCount {
            let t = CGFloat(stepIndex) / CGFloat(sampleCount)
            let theta = centerAngle - halfSpanRadians + t * (2 * halfSpanRadians)
            let cosTheta = cos(theta)
            let sinTheta = sin(theta)
            for radius in [outerRadius, innerRadius] {
                let point = CGPoint(x: ringCenter.x + cosTheta * radius,
                                    y: ringCenter.y + sinTheta * radius)
                let dx = max(visibleFrame.minX - point.x, point.x - visibleFrame.maxX, 0)
                let dy = max(visibleFrame.minY - point.y, point.y - visibleFrame.maxY, 0)
                worst = max(worst, max(dx, dy))
            }
        }
        return worst
    }
}
