import AppKit
import CoreText
import QuartzCore
import RingCore

/// Small view covering only the centre hole + shadow margin so hover text updates never
/// clear or re-upload the entire ring panel backing store.
/// Renders each unique `(text, unit, width, isDark, scale)` state once into a bounded LRU
/// `CGImage` bitmap cache and swaps `layer?.contents` directly under `CATransaction`.
final class RingCenterView: NSView {
    /// The centre copy sits in the see-through hole, so it carries the website's colours over
    /// whatever the desktop shows through. Nothing behind it is drawn.
    private enum Palette {
        static let label = NSColor(srgbRed: 0x4A / 255, green: 0x47 / 255, blue: 0x44 / 255, alpha: 1)
        static let action = NSColor(srgbRed: 0x6E / 255, green: 0x68 / 255, blue: 0x62 / 255, alpha: 1)
        static let labelDark = NSColor.white.withAlphaComponent(0.94)
        static let actionDark = NSColor.white.withAlphaComponent(0.66)
    }

    private struct BitmapCacheKey: Hashable {
        let title: String?
        let action: String?
        let unitMilli: Int
        let textWidthMilli: Int
        let isDark: Bool
        let pixelWidth: Int
        let pixelHeight: Int
        let scaleMilli: Int
    }

    private struct StyleCache {
        let unitMilli: Int
        let isDark: Bool
        let titleLargeFont: NSFont
        let titleSmallFont: NSFont
        let actionFont: NSFont
        let shadow: NSShadow
    }

    private static let maxBitmapCacheEntries = 64
    private static var bitmapCache: [BitmapCacheKey: CGImage] = [:]
    private static var bitmapLRUOrder: [BitmapCacheKey] = []

    private var unit: CGFloat = 0
    private var textWidth: CGFloat = 0
    private var isDarkAppearance: Bool = false
    private var currentRenderedKey: BitmapCacheKey?
    private var styleCache: StyleCache?

    private let paragraphStyle: NSMutableParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    var text: RingCenterText? {
        didSet {
            guard oldValue != text else { return }
            applyCenterBitmap()
        }
    }

    override var isFlipped: Bool { false }
    override var wantsUpdateLayer: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        buildLayer()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildLayer()
    }

    private func buildLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.isGeometryFlipped = false
        layer?.contentsGravity = .resize
        CATransaction.commit()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = bounds.size != newSize
        super.setFrameSize(newSize)
        if changed, text != nil {
            applyCenterBitmap()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if text != nil {
            applyCenterBitmap()
        }
    }

    func configure(unit: CGFloat, textWidth: CGFloat, isDark: Bool) {
        let changed = self.unit != unit || self.textWidth != textWidth || self.isDarkAppearance != isDark
        self.unit = unit
        self.textWidth = textWidth
        self.isDarkAppearance = isDark
        guard changed else { return }

        if text != nil {
            applyCenterBitmap()
        }
    }

    func prewarm(texts: [RingCenterText],
                 unit: CGFloat,
                 textWidth: CGFloat,
                 boundsSize: CGSize,
                 isDark: Bool,
                 scale: CGFloat) {
        guard unit > 0, textWidth > 0, boundsSize.width > 0, boundsSize.height > 0 else { return }
        let effectiveScale = max(scale, 1)
        let pixelWidth = max(1, Int((boundsSize.width * effectiveScale).rounded()))
        let pixelHeight = max(1, Int((boundsSize.height * effectiveScale).rounded()))
        let unitMilli = Int((unit * 1000).rounded())
        let widthMilli = Int((textWidth * 1000).rounded())
        let scaleMilli = Int((effectiveScale * 1000).rounded())

        for item in texts {
            guard item.title != nil || item.action != nil else { continue }
            let key = BitmapCacheKey(
                title: item.title,
                action: item.action,
                unitMilli: unitMilli,
                textWidthMilli: widthMilli,
                isDark: isDark,
                pixelWidth: pixelWidth,
                pixelHeight: pixelHeight,
                scaleMilli: scaleMilli
            )
            _ = resolveBitmap(for: key, text: item, unit: unit, textWidth: textWidth, isDark: isDark, boundsSize: boundsSize)
        }
    }

    static func clearBitmapCacheForTesting() {
        bitmapCache.removeAll()
        bitmapLRUOrder.removeAll()
    }

    static var cachedBitmapCountForTesting: Int {
        bitmapCache.count
    }

    private func applyCenterBitmap() {
        guard let text,
              text.title != nil || text.action != nil,
              unit > 0,
              textWidth > 0,
              bounds.width > 0,
              bounds.height > 0 else {
            if currentRenderedKey != nil || layer?.contents != nil {
                currentRenderedKey = nil
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer?.contents = nil
                CATransaction.commit()
            }
            return
        }

        let effectiveScale = max(window?.backingScaleFactor ?? 2, 1)
        let pixelWidth = max(1, Int((bounds.width * effectiveScale).rounded()))
        let pixelHeight = max(1, Int((bounds.height * effectiveScale).rounded()))
        let key = BitmapCacheKey(
            title: text.title,
            action: text.action,
            unitMilli: Int((unit * 1000).rounded()),
            textWidthMilli: Int((textWidth * 1000).rounded()),
            isDark: isDarkAppearance,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            scaleMilli: Int((effectiveScale * 1000).rounded())
        )
        guard key != currentRenderedKey || layer?.contents == nil else { return }

        let cgImage = resolveBitmap(
            for: key,
            text: text,
            unit: unit,
            textWidth: textWidth,
            isDark: isDarkAppearance,
            boundsSize: bounds.size
        )
        currentRenderedKey = key
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = cgImage
        layer?.contentsScale = effectiveScale
        CATransaction.commit()
    }

    private func resolveBitmap(for key: BitmapCacheKey,
                               text: RingCenterText,
                               unit: CGFloat,
                               textWidth: CGFloat,
                               isDark: Bool,
                               boundsSize: CGSize) -> CGImage? {
        if let cached = Self.cachedBitmap(for: key) {
            return cached
        }
        guard let rendered = renderBitmap(
            text: text,
            unit: unit,
            textWidth: textWidth,
            isDark: isDark,
            boundsSize: boundsSize,
            pixelWidth: key.pixelWidth,
            pixelHeight: key.pixelHeight
        ) else {
            return nil
        }
        Self.storeBitmap(rendered, for: key)
        return rendered
    }

    private static func cachedBitmap(for key: BitmapCacheKey) -> CGImage? {
        guard let image = bitmapCache[key] else { return nil }
        if bitmapLRUOrder.last != key, let idx = bitmapLRUOrder.firstIndex(of: key) {
            bitmapLRUOrder.remove(at: idx)
            bitmapLRUOrder.append(key)
        }
        return image
    }

    private static func storeBitmap(_ image: CGImage, for key: BitmapCacheKey) {
        if let idx = bitmapLRUOrder.firstIndex(of: key) {
            bitmapLRUOrder.remove(at: idx)
        } else if bitmapLRUOrder.count >= maxBitmapCacheEntries {
            let evicted = bitmapLRUOrder.removeFirst()
            bitmapCache.removeValue(forKey: evicted)
        }
        bitmapLRUOrder.append(key)
        bitmapCache[key] = image
    }

    private func styles(unit: CGFloat, isDark: Bool) -> StyleCache {
        let unitMilli = Int((unit * 1000).rounded())
        if let existing = styleCache, existing.unitMilli == unitMilli, existing.isDark == isDark {
            return existing
        }
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(isDark ? 0.55 : 0.28)
        shadow.shadowBlurRadius = 2.5 * unit
        shadow.shadowOffset = NSSize(width: 0, height: -0.5 * unit)
        let built = StyleCache(
            unitMilli: unitMilli,
            isDark: isDark,
            titleLargeFont: NSFont.systemFont(ofSize: RingPresentation.labelSize * unit, weight: .medium),
            titleSmallFont: NSFont.systemFont(ofSize: (RingPresentation.labelSize - 2.5) * unit, weight: .medium),
            actionFont: NSFont.systemFont(ofSize: 11.5 * unit, weight: .regular),
            shadow: shadow
        )
        styleCache = built
        return built
    }

    private func renderBitmap(text: RingCenterText,
                              unit: CGFloat,
                              textWidth: CGFloat,
                              isDark: Bool,
                              boundsSize: CGSize,
                              pixelWidth: Int,
                              pixelHeight: Int) -> CGImage? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = boundsSize
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }

        let resolvedStyles = styles(unit: unit, isDark: isDark)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context

        let centre = CGPoint(x: boundsSize.width / 2, y: boundsSize.height / 2)
        var inkBottom = centre.y
        if let title = text.title {
            let font = title.size(withAttributes: [.font: resolvedStyles.titleLargeFont]).width <= textWidth
                ? resolvedStyles.titleLargeFont
                : resolvedStyles.titleSmallFont
            let ink = inkBounds(title, font: font)
            drawCentred(title,
                        font: font,
                        color: isDark ? Palette.labelDark : Palette.label,
                        shadow: resolvedStyles.shadow,
                        in: lineRect(ink: ink, font: font,
                                     inkCentreY: centre.y,
                                     centreX: centre.x, width: textWidth))
            inkBottom = centre.y - ink.height / 2
        }
        if let action = text.action {
            let font = resolvedStyles.actionFont
            let ink = inkBounds(action, font: font)
            drawCentred(action,
                        font: font,
                        color: isDark ? Palette.actionDark : Palette.action,
                        shadow: resolvedStyles.shadow,
                        in: lineRect(ink: ink, font: font,
                                     inkCentreY: inkBottom - 2 * unit - ink.height / 2,
                                     centreX: centre.x, width: textWidth))
        }

        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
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

    private func drawCentred(_ text: String, font: NSFont, color: NSColor, shadow: NSShadow, in rect: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle,
            .shadow: shadow
        ]
        (text as NSString).draw(in: rect, withAttributes: attrs)
    }
}
