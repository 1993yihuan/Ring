import AppKit
import CoreText
import QuartzCore
import RingCore

/// Shared renderer and top-right layout helper for app notification badges across both
/// `RingView` (main ring) and `RingSubArcView` (folder outer arc).
/// Both views use `isFlipped = false` (AppKit bottom-left origin), so top-right is `(iconSize, iconSize)`.
@MainActor
enum RingBadgeOverlay {
    static let layerName = "ring_slot_badge"

    struct LayoutSpec: Equatable {
        let size: CGSize
        let position: CGPoint
        let text: String?
        let isDot: Bool
        let fontSize: CGFloat
        let borderWidth: CGFloat
    }

    private struct CacheKey: Hashable {
        let badge: SlotBadge
        let iconTenths: Int
        let isDark: Bool
        let scaleTenths: Int
    }

    private static var cachedImages: [CacheKey: CGImage] = [:]
    private static let badgeRed = NSColor(srgbRed: 1.0, green: 59.0 / 255.0, blue: 48.0 / 255.0, alpha: 1.0)

    static func layoutSpec(for badge: SlotBadge, iconSize: CGFloat) -> LayoutSpec {
        guard iconSize > 0 else {
            return LayoutSpec(size: .zero, position: .zero, text: nil, isDot: true, fontSize: 0, borderWidth: 0)
        }

        if let text = badge.displayText {
            let height = max(11.5, min(16.5, iconSize * 0.40))
            let fontSize = height * 0.67
            let borderWidth = max(1.0, min(1.5, height * 0.095))
            let width: CGFloat
            if text.count <= 1 {
                width = height
            } else {
                let font = badgeFont(size: fontSize)
                let inkWidth = measuredInkBounds(text, font: font).width
                let horizontalPadding = height * 0.36
                width = max(height, ceil(inkWidth + horizontalPadding * 2))
            }
            let size = CGSize(width: width, height: height)
            let position = CGPoint(x: iconSize - size.width * 0.34,
                                   y: iconSize - size.height * 0.36)
            return LayoutSpec(size: size,
                              position: position,
                              text: text,
                              isDot: false,
                              fontSize: fontSize,
                              borderWidth: borderWidth)
        }

        let diameter = max(7.5, min(10.5, iconSize * 0.25))
        let borderWidth = max(1.0, min(1.35, diameter * 0.14))
        let size = CGSize(width: diameter, height: diameter)
        let position = CGPoint(x: iconSize - diameter * 0.34,
                               y: iconSize - diameter * 0.36)
        return LayoutSpec(size: size,
                          position: position,
                          text: nil,
                          isDot: true,
                          fontSize: 0,
                          borderWidth: borderWidth)
    }

    static func makeBadgeLayer() -> CALayer {
        let layer = CALayer()
        layer.name = layerName
        layer.zPosition = 20
        layer.isHidden = true
        return layer
    }

    static func apply(badge: SlotBadge?,
                      to badgeLayer: CALayer,
                      iconSize: CGFloat,
                      isDark: Bool,
                      scale: CGFloat,
                      hiddenByHoverReturn: Bool) {
        badgeLayer.name = layerName
        badgeLayer.zPosition = 20

        guard let badge, iconSize > 0 else {
            badgeLayer.contents = nil
            badgeLayer.shadowPath = nil
            badgeLayer.isHidden = true
            return
        }

        let effectiveScale = max(scale, 1)
        let spec = layoutSpec(for: badge, iconSize: iconSize)
        let badgeBounds = CGRect(origin: .zero, size: spec.size)
        badgeLayer.contents = cgImage(for: badge, spec: spec, iconSize: iconSize, isDark: isDark, scale: effectiveScale)
        badgeLayer.contentsScale = effectiveScale
        badgeLayer.bounds = badgeBounds
        badgeLayer.position = spec.position
        badgeLayer.shadowColor = NSColor.black.cgColor
        badgeLayer.shadowOpacity = isDark ? 0.42 : 0.24
        badgeLayer.shadowRadius = max(1.2, spec.size.height * 0.13)
        badgeLayer.shadowOffset = CGSize(width: 0, height: -max(0.6, spec.size.height * 0.06))
        badgeLayer.shadowPath = CGPath(roundedRect: badgeBounds,
                                       cornerWidth: badgeBounds.height / 2,
                                       cornerHeight: badgeBounds.height / 2,
                                       transform: nil)
        badgeLayer.isHidden = hiddenByHoverReturn
    }

    private static func badgeFont(size: CGFloat) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold)
    }

    private static func measuredInkBounds(_ text: String, font: NSFont) -> CGRect {
        let attr = NSAttributedString(string: text, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attr)
        return CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    }

    private static func cgImage(for badge: SlotBadge,
                                spec: LayoutSpec,
                                iconSize: CGFloat,
                                isDark: Bool,
                                scale: CGFloat) -> CGImage? {
        let key = CacheKey(
            badge: badge,
            iconTenths: Int((iconSize * 10).rounded()),
            isDark: isDark,
            scaleTenths: Int((scale * 10).rounded())
        )
        if let cached = cachedImages[key] {
            return cached
        }

        let image = renderBadgeImage(spec: spec, isDark: isDark)
        var proposedRect = CGRect(origin: .zero, size: spec.size)
        guard let cg = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else {
            return nil
        }
        if cachedImages.count >= 128 {
            cachedImages.removeAll(keepingCapacity: true)
        }
        cachedImages[key] = cg
        return cg
    }

    private static func renderBadgeImage(spec: LayoutSpec, isDark: Bool) -> NSImage {
        NSImage(size: spec.size, flipped: false) { rect in
            let inset = spec.borderWidth / 2
            let pillRect = rect.insetBy(dx: inset, dy: inset)
            let radius = pillRect.height / 2
            let path = NSBezierPath(roundedRect: pillRect, xRadius: radius, yRadius: radius)

            badgeRed.setFill()
            path.fill()

            let borderColor = isDark
                ? NSColor(srgbRed: 0.14, green: 0.14, blue: 0.15, alpha: 0.92)
                : NSColor.white.withAlphaComponent(0.95)
            borderColor.setStroke()
            path.lineWidth = spec.borderWidth
            path.stroke()

            if let text = spec.text, !text.isEmpty {
                let font = badgeFont(size: spec.fontSize)
                let attr = NSAttributedString(string: text, attributes: [
                    .font: font,
                    .foregroundColor: NSColor.white
                ])
                let line = CTLineCreateWithAttributedString(attr)
                let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                let drawX = rect.midX - ink.midX
                let drawY = rect.midY - ink.midY
                if let context = NSGraphicsContext.current?.cgContext {
                    context.saveGState()
                    context.textMatrix = .identity
                    context.textPosition = CGPoint(x: drawX, y: drawY)
                    CTLineDraw(line, context)
                    context.restoreGState()
                }
            }
            return true
        }
    }
}
