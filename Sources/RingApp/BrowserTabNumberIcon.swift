import AppKit
import RingCore

/// Draws the numbered disc used by the browser-tab second ring. The currently active tab gets
/// an accent-filled disc so it stands out even before the pointer reaches it.
@MainActor
enum BrowserTabNumberIcon {
    static func image(number: Int,
                      isActive: Bool,
                      isDark: Bool,
                      side: CGFloat = 64) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let theme = RingMaterialTheme.resolved(isDark: isDark)
            let diameter = min(rect.width, rect.height)
            let discRect = NSRect(x: rect.midX - diameter / 2,
                                  y: rect.midY - diameter / 2,
                                  width: diameter,
                                  height: diameter).insetBy(dx: 1.5, dy: 1.5)
            let disc = NSBezierPath(ovalIn: discRect)

            if isActive {
                NSColor.controlAccentColor.setFill()
                disc.fill()
                theme.subArcInnerHighlight.setStroke()
                disc.lineWidth = 1.5
                disc.stroke()
            } else {
                theme.bandMid.setFill()
                disc.fill()
                theme.bezel.setStroke()
                disc.lineWidth = 1.5
                disc.stroke()
                let innerHighlight = NSBezierPath(ovalIn: discRect.insetBy(dx: 2.5, dy: 2.5))
                theme.subArcInnerHighlight.setStroke()
                innerHighlight.lineWidth = 1
                innerHighlight.stroke()
            }

            let text = "\(number)" as NSString
            let fontSize: CGFloat = number >= 10 ? diameter * 0.40 : diameter * 0.47
            let font = NSFont.systemFont(ofSize: fontSize, weight: isActive ? .bold : .semibold)
            let textColor: NSColor
            if isActive {
                textColor = .white
            } else {
                textColor = isDark ? NSColor.white.withAlphaComponent(0.92)
                    : NSColor(srgbRed: 0.25, green: 0.23, blue: 0.20, alpha: 1)
            }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: textColor
            ]
            let textSize = text.size(withAttributes: attributes)
            let textRect = NSRect(x: rect.midX - textSize.width / 2,
                                  y: rect.midY - textSize.height / 2,
                                  width: textSize.width,
                                  height: textSize.height)
            text.draw(in: textRect, withAttributes: attributes)
            return true
        }
    }

    /// Disc with a plus sign for the final "New Tab" selection button.
    static func newTabImage(isDark: Bool, side: CGFloat = 64) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let theme = RingMaterialTheme.resolved(isDark: isDark)
            let diameter = min(rect.width, rect.height)
            let discRect = NSRect(x: rect.midX - diameter / 2,
                                  y: rect.midY - diameter / 2,
                                  width: diameter,
                                  height: diameter).insetBy(dx: 1.5, dy: 1.5)
            let disc = NSBezierPath(ovalIn: discRect)
            theme.bandMid.setFill()
            disc.fill()
            theme.bezel.setStroke()
            disc.lineWidth = 1.5
            disc.stroke()
            let innerHighlight = NSBezierPath(ovalIn: discRect.insetBy(dx: 2.5, dy: 2.5))
            theme.subArcInnerHighlight.setStroke()
            innerHighlight.lineWidth = 1
            innerHighlight.stroke()

            let arm = diameter * 0.20
            let plus = NSBezierPath()
            plus.lineWidth = max(3, diameter * 0.065)
            plus.lineCapStyle = .round
            plus.move(to: NSPoint(x: rect.midX - arm, y: rect.midY))
            plus.line(to: NSPoint(x: rect.midX + arm, y: rect.midY))
            plus.move(to: NSPoint(x: rect.midX, y: rect.midY - arm))
            plus.line(to: NSPoint(x: rect.midX, y: rect.midY + arm))
            (isDark ? NSColor.white.withAlphaComponent(0.92) : NSColor.controlAccentColor).setStroke()
            plus.stroke()
            return true
        }
    }
}
