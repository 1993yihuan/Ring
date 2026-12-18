import AppKit
import RingCore

extension SlotIconProvider {
    func icon(for folder: SlotFolder,
              size: CGSize = CGSize(width: 64, height: 64),
              allowStale: Bool = false,
              isDark: Bool = false) -> NSImage {
        if let customIcon = folder.customIcon,
           let customImage = customIconImage(customIcon, size: size, allowStale: allowStale, isDark: isDark) {
            return customImage
        }
        let side = max(min(size.width, size.height), 16)
        let previewItems = Array(folder.items.prefix(4))
        let keyString = FolderIconCacheKey.folderSignature(items: previewItems, side: Int(side.rounded()), isDark: isDark)
        let key = keyString as NSString

        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            if allowStale && stampTTL > 0 {
                revalidateStaleFolderChildrenIfNeeded(previewItems)
            }
            return cached
        }
        cacheLock.unlock()

        let folderStamp = (Int(side.rounded()) == 64) ? folderChildrenStamp(for: previewItems) : nil
        if let folderStamp,
           let diskCached = loadDiskCachedGeneratedIcon(cacheKey: keyString, expectedStamp: folderStamp) {
            cacheLock.lock()
            storeGeneratedIconLocked(image: diskCached.image, cgImage: diskCached.cgImage, forKey: key, isFolder: true)
            cacheLock.unlock()
            return diskCached.image
        }

        let cellSide = max((side - side * 0.28 - side * 0.08) / 2, 8)
        let miniIcons = previewItems.map {
            icon(for: $0.action, size: CGSize(width: cellSide * 2, height: cellSide * 2), allowStale: allowStale, isDark: isDark)
        }

        let targetSize = NSSize(width: side, height: side)
        let image = NSImage(size: targetSize, flipped: false) { rect in
            let insetRect = rect.insetBy(dx: side * 0.03, dy: side * 0.03)
            let cornerRadius = insetRect.width * 0.24
            let backgroundPath = NSBezierPath(roundedRect: insetRect, xRadius: cornerRadius, yRadius: cornerRadius)

            let topColor = isDark
                ? NSColor(srgbRed: 0x3C / 255, green: 0x3A / 255, blue: 0x37 / 255, alpha: 0.96)
                : NSColor(srgbRed: 0xEA / 255, green: 0xE4 / 255, blue: 0xDB / 255, alpha: 0.94)
            let bottomColor = isDark
                ? NSColor(srgbRed: 0x2C / 255, green: 0x2A / 255, blue: 0x28 / 255, alpha: 0.98)
                : NSColor(srgbRed: 0xD8 / 255, green: 0xD1 / 255, blue: 0xC6 / 255, alpha: 0.96)
            NSGradient(starting: topColor, ending: bottomColor)?.draw(in: backgroundPath, angle: -90)

            let innerStroke = isDark
                ? NSColor.white.withAlphaComponent(0.14)
                : NSColor.white.withAlphaComponent(0.62)
            innerStroke.setStroke()
            backgroundPath.lineWidth = max(1, side * 0.02)
            backgroundPath.stroke()

            let outerStroke = isDark
                ? NSColor(srgbRed: 0x10 / 255, green: 0x10 / 255, blue: 0x0F / 255, alpha: 0.72)
                : NSColor(srgbRed: 0xB7 / 255, green: 0xAF / 255, blue: 0xA4 / 255, alpha: 0.55)
            outerStroke.setStroke()
            backgroundPath.lineWidth = max(0.75, side * 0.015)
            backgroundPath.stroke()

            if miniIcons.isEmpty {
                let symbolConfig = NSImage.SymbolConfiguration(pointSize: side * 0.44, weight: .medium)
                if let symbol = NSImage(systemSymbolName: "folder", accessibilityDescription: folder.displayName)?
                    .withSymbolConfiguration(symbolConfig) {
                    let tinted = NSImage(size: symbol.size, flipped: false) { symRect in
                        symbol.draw(in: symRect)
                        let symbolTint = isDark
                            ? NSColor.white.withAlphaComponent(0.58)
                            : NSColor(srgbRed: 0x6E / 255, green: 0x68 / 255, blue: 0x62 / 255, alpha: 0.85)
                        symbolTint.set()
                        symRect.fill(using: .sourceAtop)
                        return true
                    }
                    let drawRect = NSRect(x: (rect.width - symbol.size.width) / 2,
                                          y: (rect.height - symbol.size.height) / 2,
                                          width: symbol.size.width,
                                          height: symbol.size.height)
                    tinted.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
                }
                return true
            }

            let padding = side * 0.14
            let gap = side * 0.08
            let itemSide = (side - padding * 2 - gap) / 2
            let origins: [CGPoint] = [
                CGPoint(x: padding, y: side - padding - itemSide),
                CGPoint(x: padding + itemSide + gap, y: side - padding - itemSide),
                CGPoint(x: padding, y: padding),
                CGPoint(x: padding + itemSide + gap, y: padding)
            ]

            for (index, miniIcon) in miniIcons.enumerated() where origins.indices.contains(index) {
                let cellRect = NSRect(origin: origins[index], size: CGSize(width: itemSide, height: itemSide))
                NSGraphicsContext.saveGraphicsState()
                let clipPath = NSBezierPath(roundedRect: cellRect, xRadius: itemSide * 0.24, yRadius: itemSide * 0.24)
                clipPath.addClip()
                miniIcon.draw(in: cellRect, from: .zero, operation: .sourceOver, fraction: 1.0)
                NSGraphicsContext.restoreGraphicsState()
            }
            return true
        }

        let persistedCG = folderStamp.flatMap { persistGeneratedIconToDisk(image: image, cacheKey: keyString, stamp: $0) }
        cacheLock.lock()
        storeGeneratedIconLocked(image: image, cgImage: persistedCG, forKey: key, isFolder: true)
        cacheLock.unlock()
        return image
    }

    func systemActionIcon(for kind: SystemActionKind, size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        let side = max(min(size.width, size.height), 16)
        let sideInt = Int(side.rounded())
        let keyString = "badge:sys:\(kind.rawValue):\(sideInt)"
        let key = keyString as NSString
        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()
        if sideInt == 64, let diskCached = loadDiskCachedGeneratedIcon(cacheKey: keyString) {
            cacheLock.lock()
            storeGeneratedIconLocked(image: diskCached.image, cgImage: diskCached.cgImage, forKey: key)
            cacheLock.unlock()
            return diskCached.image
        }

        let style: (symbol: String, top: NSColor, bottom: NSColor, borderAlpha: CGFloat, ratio: CGFloat) = switch kind {
        case .lockScreen:
            ("lock.fill",
             NSColor(srgbRed: 0.23, green: 0.28, blue: 0.36, alpha: 1.0),
             NSColor(srgbRed: 0.13, green: 0.16, blue: 0.22, alpha: 1.0),
             0.18, 0.42)
        case .screenshotArea:
            ("viewfinder",
             NSColor(srgbRed: 0.16, green: 0.62, blue: 0.96, alpha: 1.0),
             NSColor(srgbRed: 0.05, green: 0.43, blue: 0.85, alpha: 1.0),
             0.22, 0.44)
        case .toggleAppearance:
            ("circle.lefthalf.filled",
             NSColor(srgbRed: 0.39, green: 0.36, blue: 0.82, alpha: 1.0),
             NSColor(srgbRed: 0.21, green: 0.19, blue: 0.52, alpha: 1.0),
             0.20, 0.44)
        case .toggleMute:
            ("speaker.slash.fill",
             NSColor(srgbRed: 0.95, green: 0.44, blue: 0.27, alpha: 1.0),
             NSColor(srgbRed: 0.78, green: 0.23, blue: 0.17, alpha: 1.0),
             0.20, 0.42)
        case .displaySleep:
            ("display",
             NSColor(srgbRed: 0.14, green: 0.56, blue: 0.56, alpha: 1.0),
             NSColor(srgbRed: 0.07, green: 0.36, blue: 0.39, alpha: 1.0),
             0.20, 0.42)
        case .sleep:
            ("moon.zzz.fill",
             NSColor(srgbRed: 0.30, green: 0.35, blue: 0.72, alpha: 1.0),
             NSColor(srgbRed: 0.14, green: 0.17, blue: 0.44, alpha: 1.0),
             0.20, 0.42)
        }

        let image = badgeSymbolIcon(
            symbolName: style.symbol,
            accessibilityDescription: kind.defaultDisplayName,
            topColor: style.top,
            bottomColor: style.bottom,
            borderAlpha: style.borderAlpha,
            pointSizeRatio: style.ratio,
            size: size
        )
        let persistedCG = (sideInt == 64) ? persistGeneratedIconToDisk(image: image, cacheKey: keyString) : nil
        cacheLock.lock()
        storeGeneratedIconLocked(image: image, cgImage: persistedCG, forKey: key)
        cacheLock.unlock()
        return image
    }

    func shortcutIcon(size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        let side = max(min(size.width, size.height), 16)
        let sideInt = Int(side.rounded())
        let keyString = "badge:shortcut:\(sideInt)"
        let key = keyString as NSString
        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()
        if sideInt == 64, let diskCached = loadDiskCachedGeneratedIcon(cacheKey: keyString) {
            cacheLock.lock()
            storeGeneratedIconLocked(image: diskCached.image, cgImage: diskCached.cgImage, forKey: key)
            cacheLock.unlock()
            return diskCached.image
        }

        let image = badgeSymbolIcon(
            symbolName: "square.stack.3d.up.fill",
            accessibilityDescription: RingLocalization.text(.shortcutA11y),
            topColor: NSColor(srgbRed: 0.91, green: 0.27, blue: 0.61, alpha: 1.0),
            bottomColor: NSColor(srgbRed: 0.43, green: 0.25, blue: 0.86, alpha: 1.0),
            borderAlpha: 0.22,
            pointSizeRatio: 0.43,
            size: size
        )
        let persistedCG = (sideInt == 64) ? persistGeneratedIconToDisk(image: image, cacheKey: keyString) : nil
        cacheLock.lock()
        storeGeneratedIconLocked(image: image, cgImage: persistedCG, forKey: key)
        cacheLock.unlock()
        return image
    }

    func returnToPreviousAppIcon(size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        let side = max(min(size.width, size.height), 16)
        let sideInt = Int(side.rounded())
        let keyString = "badge:return:\(sideInt)"
        let key = keyString as NSString
        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()
        if sideInt == 64, let diskCached = loadDiskCachedGeneratedIcon(cacheKey: keyString) {
            cacheLock.lock()
            storeGeneratedIconLocked(image: diskCached.image, cgImage: diskCached.cgImage, forKey: key)
            cacheLock.unlock()
            return diskCached.image
        }

        let image = badgeSymbolIcon(
            symbolName: "arrow.uturn.backward",
            accessibilityDescription: RingLocalization.text(.returnToPreviousApp),
            topColor: NSColor(srgbRed: 0.18, green: 0.54, blue: 0.98, alpha: 1.0),
            bottomColor: NSColor(srgbRed: 0.04, green: 0.41, blue: 0.90, alpha: 1.0),
            borderAlpha: 0.22,
            pointSizeRatio: 0.40,
            size: size
        )
        let persistedCG = (sideInt == 64) ? persistGeneratedIconToDisk(image: image, cacheKey: keyString) : nil
        cacheLock.lock()
        storeGeneratedIconLocked(image: image, cgImage: persistedCG, forKey: key)
        cacheLock.unlock()
        return image
    }

    func badgeSymbolIcon(symbolName: String,
                         accessibilityDescription: String,
                         topColor: NSColor,
                         bottomColor: NSColor,
                         borderAlpha: CGFloat,
                         pointSizeRatio: CGFloat,
                         size: CGSize) -> NSImage {
        let side = max(min(size.width, size.height), 16)
        let targetSize = NSSize(width: side, height: side)
        return NSImage(size: targetSize, flipped: false) { rect in
            let insetRect = rect.insetBy(dx: side * 0.04, dy: side * 0.04)
            let cornerRadius = insetRect.width * 0.22
            let backgroundPath = NSBezierPath(roundedRect: insetRect, xRadius: cornerRadius, yRadius: cornerRadius)

            let gradient = NSGradient(starting: topColor, ending: bottomColor)
            gradient?.draw(in: backgroundPath, angle: -90)

            NSColor.white.withAlphaComponent(borderAlpha).setStroke()
            backgroundPath.lineWidth = max(1, side * 0.02)
            backgroundPath.stroke()

            let symbolConfig = NSImage.SymbolConfiguration(pointSize: side * pointSizeRatio, weight: .semibold)
            if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityDescription)?
                .withSymbolConfiguration(symbolConfig) {
                let tinted = NSImage(size: symbol.size, flipped: false) { symRect in
                    symbol.draw(in: symRect)
                    NSColor.white.withAlphaComponent(0.96).set()
                    symRect.fill(using: .sourceAtop)
                    return true
                }
                let drawSize = symbol.size
                let drawRect = NSRect(x: (rect.width - drawSize.width) / 2,
                                      y: (rect.height - drawSize.height) / 2,
                                      width: drawSize.width,
                                      height: drawSize.height)
                tinted.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            }
            return true
        }
    }

    func fallbackIcon(name: String, size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        let side = max(min(size.width, size.height), 16)
        let sideInt = Int(side.rounded())
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = cleanName.isEmpty ? "?" : String(cleanName.prefix(1)).uppercased()
        let hueIndex = cleanName.utf8.reduce(0) { ($0 * 31 + Int($1)) % 100 }
        let keyString = "fallback:\(sideInt):\(label):\(hueIndex)"
        let key = keyString as NSString

        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()
        if sideInt == 64, let diskCached = loadDiskCachedGeneratedIcon(cacheKey: keyString) {
            cacheLock.lock()
            storeGeneratedIconLocked(image: diskCached.image, cgImage: diskCached.cgImage, forKey: key)
            cacheLock.unlock()
            return diskCached.image
        }

        let targetSize = NSSize(width: side, height: side)
        let image = NSImage(size: targetSize, flipped: false) { rect in
            let cornerRadius = side * 0.22
            let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
            let hue = CGFloat(hueIndex) / 100.0
            let bg = NSColor(hue: hue, saturation: 0.58, brightness: 0.85, alpha: 1.0)
            bg.setFill()
            path.fill()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: side * 0.46, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            let attributed = NSAttributedString(string: label, attributes: attrs)
            let strSize = attributed.size()
            let strRect = NSRect(x: (rect.width - strSize.width) / 2,
                                 y: (rect.height - strSize.height) / 2,
                                 width: strSize.width,
                                 height: strSize.height)
            attributed.draw(in: strRect)
            return true
        }

        let persistedCG = (sideInt == 64) ? persistGeneratedIconToDisk(image: image, cacheKey: keyString) : nil
        cacheLock.lock()
        storeGeneratedIconLocked(image: image, cgImage: persistedCG, forKey: key)
        cacheLock.unlock()
        return image
    }
}
