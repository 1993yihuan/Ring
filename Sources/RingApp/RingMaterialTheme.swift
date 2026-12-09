import AppKit
import QuartzCore

/// Single source of truth for Ring's ceramic plate appearance shared across
/// the main ring (`RingMaterialView`) and concentric outer-arc panels (`RingSubArcView`).
/// Light colours and dual drop shadows match `website/index.html` and `website/styles.css`.
enum RingMaterialTheme {
    struct DropShadow {
        let offsetY: CGFloat
        let radius: CGFloat
        let opacity: Float
    }

    struct Resolved {
        let isDark: Bool
        let bandTop: NSColor
        let bandMid: NSColor
        let bandBottom: NSColor
        let bezel: NSColor
        let outerHighlight: NSColor
        let innerHighlight: NSColor
        let subArcInnerHighlight: NSColor
        let shadow: NSColor
        let washFill: NSColor
        let farShadow: DropShadow
        let nearShadow: DropShadow
        let grainOpacity: Float
    }

    static let light = Resolved(
        isDark: false,
        bandTop: NSColor(srgbRed: 0xF6 / 255, green: 0xF2 / 255, blue: 0xEC / 255, alpha: 1),
        bandMid: NSColor(srgbRed: 0xEE / 255, green: 0xE9 / 255, blue: 0xE1 / 255, alpha: 1),
        bandBottom: NSColor(srgbRed: 0xE3 / 255, green: 0xDD / 255, blue: 0xD4 / 255, alpha: 1),
        bezel: NSColor(srgbRed: 0xC9 / 255, green: 0xC3 / 255, blue: 0xB9 / 255, alpha: 1),
        outerHighlight: NSColor.white.withAlphaComponent(0.70),
        innerHighlight: NSColor.white.withAlphaComponent(0.65),
        subArcInnerHighlight: NSColor.white.withAlphaComponent(0.68),
        shadow: NSColor(srgbRed: 48 / 255, green: 42 / 255, blue: 36 / 255, alpha: 1),
        washFill: NSColor(srgbRed: 0xC9 / 255, green: 0xC3 / 255, blue: 0xB9 / 255, alpha: 0.62),
        farShadow: DropShadow(offsetY: -14, radius: 12, opacity: 0.10),
        nearShadow: DropShadow(offsetY: -3, radius: 3, opacity: 0.05),
        grainOpacity: 1.0
    )

    static let dark = Resolved(
        isDark: true,
        // Warm deep charcoal ceramic keeps dark app icons clearly separated from the plate.
        bandTop: NSColor(srgbRed: 0x2F / 255, green: 0x2E / 255, blue: 0x2C / 255, alpha: 1),
        bandMid: NSColor(srgbRed: 0x26 / 255, green: 0x25 / 255, blue: 0x23 / 255, alpha: 1),
        bandBottom: NSColor(srgbRed: 0x1F / 255, green: 0x1E / 255, blue: 0x1C / 255, alpha: 1),
        bezel: NSColor(srgbRed: 0x12 / 255, green: 0x11 / 255, blue: 0x10 / 255, alpha: 0.86),
        outerHighlight: NSColor.white.withAlphaComponent(0.12),
        innerHighlight: NSColor.white.withAlphaComponent(0.10),
        subArcInnerHighlight: NSColor.white.withAlphaComponent(0.11),
        shadow: NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1),
        washFill: NSColor.white.withAlphaComponent(0.13),
        farShadow: DropShadow(offsetY: -14, radius: 14, opacity: 0.36),
        nearShadow: DropShadow(offsetY: -3, radius: 3, opacity: 0.22),
        grainOpacity: 0.65
    )

    static func resolved(isDark: Bool) -> Resolved {
        isDark ? dark : light
    }

    private static let grainTileSide = 128
    private static let sharedGrainTile: CGImage? = makeGrainTile(side: grainTileSide)

    static func configureShadowCaster(_ layer: CAShapeLayer, spec: DropShadow, theme: Resolved) {
        // A layer with no content casts no shadow, even with a shadowPath (measured:
        // build/site-parity/probe/shadow-test). So the caster is filled with the band's
        // own colour: the opaque material covers it, and only its shadow shows.
        layer.fillColor = theme.bandMid.cgColor
        layer.strokeColor = nil
        layer.shadowColor = theme.shadow.cgColor
        layer.shadowOffset = CGSize(width: 0, height: spec.offsetY)
        layer.shadowRadius = spec.radius
        layer.shadowOpacity = spec.opacity
    }

    static func layoutShadowCaster(_ layer: CAShapeLayer,
                                   spec: DropShadow,
                                   frame: CGRect,
                                   path: CGPath,
                                   unit: CGFloat) {
        layer.frame = frame
        layer.path = path
        layer.shadowPath = path
        layer.shadowOffset = CGSize(width: 0, height: spec.offsetY * unit)
        layer.shadowRadius = spec.radius * unit
        layer.shadowOpacity = spec.opacity
    }

    static func configureTintLayer(_ layer: CAGradientLayer, theme: Resolved) {
        layer.type = .axial
        layer.colors = [theme.bandTop.cgColor, theme.bandMid.cgColor, theme.bandBottom.cgColor]
        layer.locations = [0, 0.48, 1]
        // `<linearGradient x1="0.32" y1="0" x2="0.68" y2="1">`: top-left to bottom-right.
        // Layers here are y-up, so the SVG's top edge is y = 1.
        layer.startPoint = CGPoint(x: 0.32, y: 1)
        layer.endPoint = CGPoint(x: 0.68, y: 0)
    }

    /// The website's grain is `<feTurbulence type="fractalNoise" baseFrequency="1.4"
    /// numOctaves="2" seed="3">` under an alpha table that tops out at 5.5%.
    static func makeGrainPatternColor(scale: CGFloat) -> CGColor? {
        guard let tile = sharedGrainTile else { return nil }
        let safeScale = max(scale, 1)
        let pointSide = CGFloat(grainTileSide) / safeScale
        let patternImage = NSImage(cgImage: tile, size: NSSize(width: pointSide, height: pointSide))
        return NSColor(patternImage: patternImage).cgColor
    }

    /// Generates a reusable 128×128 seeded noise tile (~64 KB) once per process instead of
    /// allocating a full-canvas bitmap (~2.56 MB at Retina scale) on first ring opening.
    private static func makeGrainTile(side: Int) -> CGImage? {
        guard side > 1 else { return nil }
        var state: UInt64 = 3
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let alpha = UInt8((Int((state >> 33) & 0xFF) * 14) / 255)
            // Mid grey at that alpha, premultiplied.
            pixels[index] = alpha / 2
            pixels[index + 1] = alpha / 2
            pixels[index + 2] = alpha / 2
            pixels[index + 3] = alpha
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: side,
                                  height: side,
                                  bitsPerComponent: 8,
                                  bitsPerPixel: 32,
                                  bytesPerRow: side * 4,
                                  space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider,
                                  decode: nil,
                                  shouldInterpolate: false,
                                  intent: .defaultIntent) else { return nil }
        return image
    }
}
