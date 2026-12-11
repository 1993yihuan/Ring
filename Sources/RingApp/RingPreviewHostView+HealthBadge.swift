import AppKit
import RingCore

extension RingPreviewHostView {
    static let brokenBadgeLayerName = "broken_badge"

    static func makeBrokenBadgeLayer(iconSize: CGFloat, isDark: Bool, scale: CGFloat) -> CALayer {
        let diameter: CGFloat = iconSize >= 50 ? 14.5 : 13.5
        let badge = CAShapeLayer()
        badge.name = brokenBadgeLayerName
        badge.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        badge.position = CGPoint(x: iconSize - diameter * 0.45, y: iconSize - diameter * 0.45)
        badge.contentsScale = scale
        badge.zPosition = 20

        let circleRect = CGRect(x: 0.75, y: 0.75, width: diameter - 1.5, height: diameter - 1.5)
        badge.path = CGPath(ellipseIn: circleRect, transform: nil)
        badge.fillColor = (isDark
            ? NSColor(srgbRed: 0.98, green: 0.57, blue: 0.24, alpha: 1.0)
            : NSColor(srgbRed: 0.95, green: 0.52, blue: 0.08, alpha: 1.0)).cgColor
        badge.strokeColor = (isDark
            ? NSColor(srgbRed: 0.16, green: 0.16, blue: 0.18, alpha: 0.96)
            : NSColor.white.withAlphaComponent(0.96)).cgColor
        badge.lineWidth = 1.5

        // Vector exclamation mark in flipped (y-down) coordinates so it stays crisp at all scales.
        let glyph = CAShapeLayer()
        glyph.frame = CGRect(origin: .zero, size: CGSize(width: diameter, height: diameter))
        glyph.contentsScale = scale
        let cx = diameter / 2
        let stemWidth: CGFloat = 1.7
        let stemRect = CGRect(x: cx - stemWidth / 2, y: diameter * 0.24, width: stemWidth, height: diameter * 0.34)
        let dotDiameter: CGFloat = 1.9
        let dotRect = CGRect(x: cx - dotDiameter / 2, y: diameter * 0.67, width: dotDiameter, height: dotDiameter)

        let glyphPath = CGMutablePath()
        glyphPath.addRoundedRect(in: stemRect, cornerWidth: stemWidth / 2, cornerHeight: stemWidth / 2)
        glyphPath.addEllipse(in: dotRect)
        glyph.path = glyphPath
        glyph.fillColor = NSColor.white.cgColor
        badge.addSublayer(glyph)

        return badge
    }

    var brokenBadgeCountForTesting: Int {
        guard let sublayers = slotsContainerLayer.sublayers else { return 0 }
        return sublayers.reduce(0) { count, slotLayer in
            let hasBadge = slotLayer.sublayers?.contains(where: { $0.name == Self.brokenBadgeLayerName }) ?? false
            return count + (hasBadge ? 1 : 0)
        }
    }
}
