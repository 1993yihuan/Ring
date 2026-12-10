import AppKit
import RingCore

extension CustomIconColor {
    var badgeGradientColors: (top: NSColor, bottom: NSColor) {
        switch self {
        case .blue:
            return (NSColor(srgbRed: 0.16, green: 0.56, blue: 0.98, alpha: 1.0),
                    NSColor(srgbRed: 0.04, green: 0.39, blue: 0.88, alpha: 1.0))
        case .indigo:
            return (NSColor(srgbRed: 0.38, green: 0.37, blue: 0.90, alpha: 1.0),
                    NSColor(srgbRed: 0.22, green: 0.20, blue: 0.66, alpha: 1.0))
        case .purple:
            return (NSColor(srgbRed: 0.67, green: 0.34, blue: 0.92, alpha: 1.0),
                    NSColor(srgbRed: 0.45, green: 0.17, blue: 0.72, alpha: 1.0))
        case .pink:
            return (NSColor(srgbRed: 0.95, green: 0.31, blue: 0.60, alpha: 1.0),
                    NSColor(srgbRed: 0.74, green: 0.14, blue: 0.43, alpha: 1.0))
        case .red:
            return (NSColor(srgbRed: 0.95, green: 0.32, blue: 0.28, alpha: 1.0),
                    NSColor(srgbRed: 0.75, green: 0.15, blue: 0.15, alpha: 1.0))
        case .orange:
            return (NSColor(srgbRed: 0.97, green: 0.52, blue: 0.18, alpha: 1.0),
                    NSColor(srgbRed: 0.80, green: 0.31, blue: 0.06, alpha: 1.0))
        case .amber:
            return (NSColor(srgbRed: 0.95, green: 0.69, blue: 0.16, alpha: 1.0),
                    NSColor(srgbRed: 0.78, green: 0.47, blue: 0.04, alpha: 1.0))
        case .green:
            return (NSColor(srgbRed: 0.20, green: 0.77, blue: 0.44, alpha: 1.0),
                    NSColor(srgbRed: 0.08, green: 0.56, blue: 0.28, alpha: 1.0))
        case .teal:
            return (NSColor(srgbRed: 0.14, green: 0.68, blue: 0.68, alpha: 1.0),
                    NSColor(srgbRed: 0.05, green: 0.47, blue: 0.50, alpha: 1.0))
        case .slate:
            return (NSColor(srgbRed: 0.40, green: 0.45, blue: 0.52, alpha: 1.0),
                    NSColor(srgbRed: 0.22, green: 0.26, blue: 0.33, alpha: 1.0))
        }
    }
}

extension SlotIconProvider {
    func customIconImage(_ customIcon: CustomSlotIcon,
                         size: CGSize = CGSize(width: 64, height: 64),
                         allowStale: Bool = false,
                         isDark: Bool = false) -> NSImage? {
        switch customIcon {
        case .symbol(let name, let color):
            return customSymbolIcon(name: name, color: color, size: size, isDark: isDark)
        case .image(let fileName):
            return customImageIcon(fileName: fileName, size: size, allowStale: allowStale, isDark: isDark)
        }
    }

    func customSymbolIcon(name: String,
                          color: CustomIconColor,
                          size: CGSize = CGSize(width: 64, height: 64),
                          isDark: Bool = false) -> NSImage? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let side = max(min(size.width, size.height), 16)
        let key = "custom-sym:\(trimmed):\(color.rawValue):\(Int(side.rounded())):\(isDark ? "dark" : "light")" as NSString
        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        // Verify the symbol exists on this macOS version before constructing a badge,
        // so unknown symbols cleanly fall back to the slot's default icon.
        let probeConfig = NSImage.SymbolConfiguration(pointSize: side * 0.44, weight: .semibold)
        guard NSImage(systemSymbolName: trimmed, accessibilityDescription: trimmed)?
            .withSymbolConfiguration(probeConfig) != nil else {
            return nil
        }

        let palette = color.badgeGradientColors
        let borderAlpha: CGFloat = isDark ? 0.24 : 0.20
        let image = badgeSymbolIcon(
            symbolName: trimmed,
            accessibilityDescription: trimmed,
            topColor: palette.top,
            bottomColor: palette.bottom,
            borderAlpha: borderAlpha,
            pointSizeRatio: 0.44,
            size: size
        )
        cacheLock.lock()
        generatedIconCache.setObject(image, forKey: key)
        cacheLock.unlock()
        return image
    }

    func customImageIcon(fileName: String,
                         size: CGSize = CGSize(width: 64, height: 64),
                         allowStale: Bool = false,
                         isDark: Bool = false) -> NSImage? {
        guard let loaded = cachedCustomImage(fileName: fileName, allowStale: allowStale) else {
            return nil
        }
        let side = max(min(size.width, size.height), 16)
        let key = "custom-img:\(fileName):\(loaded.stamp.inode):\(loaded.stamp.mtimeSec):\(loaded.stamp.mtimeNsec):\(Int(side.rounded())):\(isDark ? "dark" : "light")" as NSString
        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let targetSize = NSSize(width: side, height: side)
        let source = loaded.image
        let rendered = NSImage(size: targetSize, flipped: false) { rect in
            let insetRect = rect.insetBy(dx: side * 0.04, dy: side * 0.04)
            let cornerRadius = insetRect.width * 0.22
            let clipPath = NSBezierPath(roundedRect: insetRect, xRadius: cornerRadius, yRadius: cornerRadius)

            NSGraphicsContext.saveGraphicsState()
            clipPath.addClip()

            let srcSize = source.size
            if srcSize.width > 0 && srcSize.height > 0 {
                let scale = max(insetRect.width / srcSize.width, insetRect.height / srcSize.height)
                let drawW = srcSize.width * scale
                let drawH = srcSize.height * scale
                let drawRect = NSRect(x: insetRect.midX - drawW / 2,
                                      y: insetRect.midY - drawH / 2,
                                      width: drawW,
                                      height: drawH)
                source.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            } else {
                source.draw(in: insetRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            }
            NSGraphicsContext.restoreGraphicsState()

            let borderColor = isDark
                ? NSColor.white.withAlphaComponent(0.16)
                : NSColor.black.withAlphaComponent(0.10)
            borderColor.setStroke()
            clipPath.lineWidth = max(0.75, side * 0.015)
            clipPath.stroke()
            return true
        }

        cacheLock.lock()
        generatedIconCache.setObject(rendered, forKey: key)
        cacheLock.unlock()
        return rendered
    }

    func cachedCustomImage(fileName: String, allowStale: Bool = false) -> (image: NSImage, stamp: FileStamp)? {
        guard CustomSlotIcon.isValidImageFileName(fileName) else {
            return nil
        }
        let key = fileName as NSString
        let currentTime = now()

        cacheLock.lock()
        if let cached = customImageCache.object(forKey: key) {
            let decision = TimedStampPolicy.cacheDecision(
                validatedAt: cached.validatedAt,
                now: currentTime,
                ttl: stampTTL,
                allowStale: allowStale
            )
            switch decision {
            case .fresh:
                cacheLock.unlock()
                return (cached.image, cached.stamp)
            case .staleUseAndRevalidateAsync:
                cacheLock.unlock()
                scheduleCustomImageRevalidation(fileName: fileName)
                return (cached.image, cached.stamp)
            case .expiredRevalidateSync:
                break
            }
        }
        cacheLock.unlock()

        let fileURL = customIconsDirectory.appendingPathComponent(fileName, isDirectory: false)
        guard let stamp = Self.fileStamp(atPath: fileURL.path, checkBundleInfoPlist: false) else {
            cacheLock.lock()
            customImageCache.removeObject(forKey: key)
            cacheLock.unlock()
            return nil
        }

        cacheLock.lock()
        if let cached = customImageCache.object(forKey: key), cached.stamp == stamp {
            cached.validatedAt = currentTime
            cacheLock.unlock()
            return (cached.image, cached.stamp)
        }
        cacheLock.unlock()

        guard let image = NSImage(contentsOf: fileURL),
              image.isValid,
              image.size.width > 0,
              image.size.height > 0 else {
            cacheLock.lock()
            customImageCache.removeObject(forKey: key)
            cacheLock.unlock()
            return nil
        }

        cacheLock.lock()
        customImageCache.setObject(CachedFileIcon(stamp: stamp, image: image, validatedAt: currentTime), forKey: key)
        cacheLock.unlock()
        return (image, stamp)
    }
}
