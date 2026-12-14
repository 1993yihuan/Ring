import AppKit
import CoreText
import RingCore

/// Small view covering only the centre hole + shadow margin so hover text updates never
/// clear or re-upload the entire ring panel backing store.
final class RingCenterView: NSView {
    /// The centre copy sits in the see-through hole, so it carries the website's colours over
    /// whatever the desktop shows through. Nothing behind it is drawn.
    private enum Palette {
        static let label = NSColor(srgbRed: 0x4A / 255, green: 0x47 / 255, blue: 0x44 / 255, alpha: 1)
        static let action = NSColor(srgbRed: 0x6E / 255, green: 0x68 / 255, blue: 0x62 / 255, alpha: 1)
        static let labelDark = NSColor.white.withAlphaComponent(0.94)
        static let actionDark = NSColor.white.withAlphaComponent(0.66)
    }

    private var unit: CGFloat = 0
    private var textWidth: CGFloat = 0
    private var isDarkAppearance: Bool = false

    private var titleLargeFont: NSFont?
    private var titleSmallFont: NSFont?
    private var actionFont: NSFont?
    private var cachedShadow: NSShadow?
    private let paragraphStyle: NSMutableParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    var text: RingCenterText? {
        didSet {
            guard oldValue != text else { return }
            needsDisplay = true
        }
    }

    override var isFlipped: Bool { false }

    func configure(unit: CGFloat, textWidth: CGFloat, isDark: Bool) {
        let styleChanged = self.unit != unit || self.isDarkAppearance != isDark
        self.unit = unit
        self.textWidth = textWidth
        self.isDarkAppearance = isDark
        guard styleChanged else { return }

        titleLargeFont = nil
        titleSmallFont = nil
        actionFont = nil
        cachedShadow = nil

        if text != nil {
            needsDisplay = true
        }
    }

    private func ensureStyles() {
        guard titleLargeFont == nil, unit > 0 else { return }
        titleLargeFont = NSFont.systemFont(ofSize: RingPresentation.labelSize * unit, weight: .medium)
        titleSmallFont = NSFont.systemFont(ofSize: (RingPresentation.labelSize - 2.5) * unit, weight: .medium)
        actionFont = NSFont.systemFont(ofSize: 11.5 * unit, weight: .regular)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(isDarkAppearance ? 0.55 : 0.28)
        shadow.shadowBlurRadius = 2.5 * unit
        shadow.shadowOffset = NSSize(width: 0, height: -0.5 * unit)
        cachedShadow = shadow
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill()
        guard let text, unit > 0 else { return }
        guard text.title != nil || text.action != nil else { return }
        ensureStyles()

        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let width = textWidth
        var inkBottom = centre.y
        if let title = text.title,
           let large = titleLargeFont,
           let small = titleSmallFont {
            let font = title.size(withAttributes: [.font: large]).width <= width ? large : small
            let ink = inkBounds(title, font: font)
            drawCentred(title,
                        font: font,
                        color: isDarkAppearance ? Palette.labelDark : Palette.label,
                        in: lineRect(ink: ink, font: font,
                                     inkCentreY: centre.y,
                                     centreX: centre.x, width: width))
            inkBottom = centre.y - ink.height / 2
        }
        if let action = text.action, let font = actionFont {
            let ink = inkBounds(action, font: font)
            drawCentred(action,
                        font: font,
                        color: isDarkAppearance ? Palette.actionDark : Palette.action,
                        in: lineRect(ink: ink, font: font,
                                     inkCentreY: inkBottom - 2 * unit - ink.height / 2,
                                     centreX: centre.x, width: width))
        }
    }

    private func inkBounds(_ text: String, font: NSFont) -> CGRect {
        let attributed = NSAttributedString(string: text, attributes: [.font: font])
        return CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(attributed), .useGlyphPathBounds)
    }

    private func lineRect(ink: CGRect,
                          font: NSFont,
                          inkCentreY: CGFloat,
                          centreX: CGFloat,
                          width: CGFloat) -> NSRect {
        let baseline = inkCentreY - ink.midY
        return NSRect(x: centreX - width / 2,
                      y: baseline + font.descender,
                      width: width,
                      height: font.ascender - font.descender)
    }

    private func drawCentred(_ text: String, font: NSFont, color: NSColor, in rect: NSRect) {
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle
        ]
        if let cachedShadow {
            attrs[.shadow] = cachedShadow
        }
        (text as NSString).draw(in: rect, withAttributes: attrs)
    }
}
