import AppKit
import Foundation

struct DMGLayoutGeometry {
    let widthPt: CGFloat
    let heightPt: CGFloat
    let ringAppX: CGFloat
    let ringAppYFromTop: CGFloat
    let applicationsX: CGFloat
    let applicationsYFromTop: CGFloat
    let iconSize: CGFloat
}

guard CommandLine.arguments.count == 10,
      let widthPt = Double(CommandLine.arguments[3]),
      let heightPt = Double(CommandLine.arguments[4]),
      let ringAppX = Double(CommandLine.arguments[5]),
      let ringAppY = Double(CommandLine.arguments[6]),
      let applicationsX = Double(CommandLine.arguments[7]),
      let applicationsY = Double(CommandLine.arguments[8]),
      let iconSize = Double(CommandLine.arguments[9]) else {
    fputs("usage: swift render-dmg-background.swift <out-1x.png> <out-2x.png> <width> <height> <ring-x> <ring-y> <apps-x> <apps-y> <icon-size>\n", stderr)
    exit(1)
}

let geometry = DMGLayoutGeometry(
    widthPt: CGFloat(widthPt),
    heightPt: CGFloat(heightPt),
    ringAppX: CGFloat(ringAppX),
    ringAppYFromTop: CGFloat(ringAppY),
    applicationsX: CGFloat(applicationsX),
    applicationsYFromTop: CGFloat(applicationsY),
    iconSize: CGFloat(iconSize)
)

func renderBackground(scale: Int, geometry: DMGLayoutGeometry, outputPath: String) throws {
    let widthPt = geometry.widthPt
    let heightPt = geometry.heightPt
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

    // Finder positions icon centers relative to the top-left of the content area.
    let appsCenterY = heightPt - geometry.applicationsYFromTop
    let arrowCenterY = heightPt - ((geometry.ringAppYFromTop + geometry.applicationsYFromTop) / 2.0)

    // Subtle dashed drop zone around the Applications icon center.
    let dropZoneSize = geometry.iconSize + 12.0
    let dropRect = CGRect(
        x: geometry.applicationsX - dropZoneSize / 2,
        y: appsCenterY - dropZoneSize / 2,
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

    // Crisp right-pointing drag arrow centered horizontally between Ring.app and Applications.
    let gap = geometry.applicationsX - geometry.ringAppX
    let midX = (geometry.ringAppX + geometry.applicationsX) / 2.0
    let arrowLength = min(84.0, max(36.0, gap - geometry.iconSize - 68.0))
    let startX = midX - arrowLength / 2.0
    let endX = midX + arrowLength / 2.0
    let headLength: CGFloat = 14
    let headHalfHeight: CGFloat = 11

    cg.saveGState()
    cg.setStrokeColor(CGColor(srgbRed: 0x8E / 255.0, green: 0x85 / 255.0, blue: 0x79 / 255.0, alpha: 0.90))
    cg.setLineWidth(3.2)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    cg.move(to: CGPoint(x: startX, y: arrowCenterY))
    cg.addLine(to: CGPoint(x: endX - 2, y: arrowCenterY))
    cg.move(to: CGPoint(x: endX - headLength, y: arrowCenterY + headHalfHeight))
    cg.addLine(to: CGPoint(x: endX, y: arrowCenterY))
    cg.addLine(to: CGPoint(x: endX - headLength, y: arrowCenterY - headHalfHeight))
    cg.strokePath()
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "RingDMGBackground", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
    }
    try pngData.write(to: URL(fileURLWithPath: outputPath))
}

try renderBackground(scale: 1, geometry: geometry, outputPath: CommandLine.arguments[1])
try renderBackground(scale: 2, geometry: geometry, outputPath: CommandLine.arguments[2])
