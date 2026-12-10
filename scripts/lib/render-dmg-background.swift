import AppKit
import Foundation

guard CommandLine.arguments.count == 3 else {
    fputs("usage: swift render-dmg-background.swift <out-1x.png> <out-2x.png>\n", stderr)
    exit(1)
}

func renderBackground(scale: Int, outputPath: String) throws {
    let widthPt: CGFloat = 640
    let heightPt: CGFloat = 400
    let pixelWidth = Int(widthPt) * scale
    let pixelHeight = Int(heightPt) * scale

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
        throw NSError(domain: "RingDMGBackground", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create bitmap representation"])
    }
    // Pin logical size in points so tiffutil records 72 DPI (1x) and 144 DPI (2x).
    rep.size = NSSize(width: widthPt, height: heightPt)

    guard let nsContext = NSGraphicsContext(bitmapImageRep: rep) else {
        throw NSError(domain: "RingDMGBackground", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to create graphics context"])
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsContext
    let cg = nsContext.cgContext
    cg.setShouldAntialias(true)
    cg.setAllowsAntialiasing(true)

    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let topColor = CGColor(srgbRed: 0xFA / 255.0, green: 0xF8 / 255.0, blue: 0xF4 / 255.0, alpha: 1.0)
    let bottomColor = CGColor(srgbRed: 0xF1 / 255.0, green: 0xEC / 255.0, blue: 0xE4 / 255.0, alpha: 1.0)
    let gradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [bottomColor, topColor] as CFArray,
        locations: [0.0, 1.0]
    )!
    cg.drawLinearGradient(
        gradient,
        start: CGPoint(x: 0, y: 0),
        end: CGPoint(x: 0, y: heightPt),
        options: []
    )

    // Finder positions icon centers relative to the top-left of the content area (y = 172 pt).
    let iconCenterYFromTop: CGFloat = 172
    let centerY = heightPt - iconCenterYFromTop

    // Subtle dashed drop zone around the Applications icon center (x = 460 pt).
    let dropZoneSize: CGFloat = 140
    let dropRect = CGRect(
        x: 460 - dropZoneSize / 2,
        y: centerY - dropZoneSize / 2,
        width: dropZoneSize,
        height: dropZoneSize
    )
    let dropPath = CGPath(roundedRect: dropRect, cornerWidth: 30, cornerHeight: 30, transform: nil)
    cg.saveGState()
    cg.setStrokeColor(CGColor(srgbRed: 0xB8 / 255.0, green: 0xB0 / 255.0, blue: 0xA4 / 255.0, alpha: 0.42))
    cg.setLineWidth(1.5)
    cg.setLineDash(phase: 0, lengths: [5, 5])
    cg.addPath(dropPath)
    cg.strokePath()
    cg.restoreGState()

    // Crisp right-pointing drag arrow centered horizontally between Ring.app (180) and Applications (460).
    let startX: CGFloat = 278
    let endX: CGFloat = 362
    let headLength: CGFloat = 14
    let headHalfHeight: CGFloat = 11

    cg.saveGState()
    cg.setStrokeColor(CGColor(srgbRed: 0x8E / 255.0, green: 0x85 / 255.0, blue: 0x79 / 255.0, alpha: 0.90))
    cg.setLineWidth(3.2)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    cg.move(to: CGPoint(x: startX, y: centerY))
    cg.addLine(to: CGPoint(x: endX - 2, y: centerY))
    cg.move(to: CGPoint(x: endX - headLength, y: centerY + headHalfHeight))
    cg.addLine(to: CGPoint(x: endX, y: centerY))
    cg.addLine(to: CGPoint(x: endX - headLength, y: centerY - headHalfHeight))
    cg.strokePath()
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "RingDMGBackground", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
    }
    try pngData.write(to: URL(fileURLWithPath: outputPath))
}

try renderBackground(scale: 1, outputPath: CommandLine.arguments[1])
try renderBackground(scale: 2, outputPath: CommandLine.arguments[2])
