import AppKit
import Darwin
import Foundation
import RingCore
import UniformTypeIdentifiers

/// Unified icon resolver for all slot action types and picker candidates.
/// Never performs network requests; web icons are read synchronously from `<dataDir>/favicon-cache/`.
/// Maintains bounded in-memory caches validated against filesystem inode/mtime stamps so deleted,
/// replaced, or updated apps/files/favicons invalidate immediately without stale icons.
/// `cacheLock` guards `deepLinkHandlerCache`, `CachedFileIcon.validatedAt`, and cache mutations
/// across `prewarmQueue` and the main thread; `NSCache` instances are thread-safe.
final class SlotIconProvider: @unchecked Sendable {
    private struct FileStamp: Equatable {
        let inode: UInt64
        let mtimeSec: Int
        let mtimeNsec: Int
        let infoPlistMtimeSec: Int
        let infoPlistMtimeNsec: Int
    }

    private final class CachedFileIcon {
        let stamp: FileStamp
        let image: NSImage
        var validatedAt: TimeInterval

        init(stamp: FileStamp, image: NSImage, validatedAt: TimeInterval) {
            self.stamp = stamp
            self.image = image
            self.validatedAt = validatedAt
        }
    }

    private struct CachedHandlerPath {
        let path: String?
        let validatedAt: TimeInterval
    }

    static let defaultStampTTL: TimeInterval = 30

    let dataDirectory: URL
    private let stampTTL: TimeInterval
    private let now: @Sendable () -> TimeInterval
    private let prewarmQueue = DispatchQueue(label: "com.jusda.ring.icon-prewarm", qos: .utility)

    private let cacheLock = NSLock()
    private let pathIconCache = NSCache<NSString, CachedFileIcon>()
    private let faviconCache = NSCache<NSString, CachedFileIcon>()
    private let generatedIconCache = NSCache<NSString, NSImage>()
    private var deepLinkHandlerCache: [String: CachedHandlerPath] = [:]

    var faviconCacheDirectory: URL {
        dataDirectory.appendingPathComponent("favicon-cache", isDirectory: true)
    }

    init(dataDirectory: URL,
         stampTTL: TimeInterval = defaultStampTTL,
         now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.dataDirectory = dataDirectory
        self.stampTTL = max(0, stampTTL)
        self.now = now
        pathIconCache.countLimit = 256
        faviconCache.countLimit = 128
        generatedIconCache.countLimit = 128
    }

    func invalidateCache() {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        pathIconCache.removeAllObjects()
        faviconCache.removeAllObjects()
        generatedIconCache.removeAllObjects()
        deepLinkHandlerCache.removeAll()
    }

    func prewarm(slots: [Slot], size: CGSize = CGSize(width: 64, height: 64)) {
        let actions = slots.compactMap(\.action)
        prewarmQueue.async { [weak self] in
            guard let self else { return }
            for kind in SystemActionKind.allCases {
                _ = self.systemActionIcon(for: kind, size: size)
            }
            _ = self.shortcutIcon(size: size)
            _ = self.returnToPreviousAppIcon(size: size)
            for action in actions {
                _ = self.icon(for: action, size: size)
                if case .folder(let folder) = action {
                    for item in folder.items {
                        _ = self.icon(for: item.action, size: size)
                    }
                }
            }
        }
    }

    func prewarm(candidates: [QuickAppCandidate], size: CGSize = CGSize(width: 44, height: 44)) {
        guard !candidates.isEmpty else { return }
        prewarmQueue.async { [weak self] in
            guard let self else { return }
            for candidate in candidates {
                _ = self.icon(for: candidate, size: size)
            }
        }
    }

    func icon(for action: SlotAction, size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        switch action {
        case .app(let app):
            return icon(forApp: app, size: size)
        case .file(let file):
            return icon(forFile: file)
        case .webURL(let web):
            return icon(forWebURL: web, size: size)
        case .systemAction(let kind):
            return systemActionIcon(for: kind, size: size)
        case .shortcut:
            return shortcutIcon(size: size)
        case .folder(let folder):
            return icon(for: folder, size: size)
        }
    }

    func icon(for leafAction: LeafSlotAction, size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        icon(for: leafAction.asSlotAction, size: size)
    }

    func icon(for folder: SlotFolder, size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        let side = max(min(size.width, size.height), 16)
        let previewItems = Array(folder.items.prefix(4))
        let key = FolderIconCacheKey.folderSignature(items: previewItems, side: Int(side.rounded())) as NSString

        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let cellSide = max((side - side * 0.28 - side * 0.08) / 2, 8)
        let miniIcons = previewItems.map {
            icon(for: $0.action, size: CGSize(width: cellSide * 2, height: cellSide * 2))
        }

        let targetSize = NSSize(width: side, height: side)
        let image = NSImage(size: targetSize, flipped: false) { rect in
            let insetRect = rect.insetBy(dx: side * 0.03, dy: side * 0.03)
            let cornerRadius = insetRect.width * 0.24
            let backgroundPath = NSBezierPath(roundedRect: insetRect, xRadius: cornerRadius, yRadius: cornerRadius)

            let topColor = NSColor(srgbRed: 0xEA / 255, green: 0xE4 / 255, blue: 0xDB / 255, alpha: 0.94)
            let bottomColor = NSColor(srgbRed: 0xD8 / 255, green: 0xD1 / 255, blue: 0xC6 / 255, alpha: 0.96)
            NSGradient(starting: topColor, ending: bottomColor)?.draw(in: backgroundPath, angle: -90)

            NSColor.white.withAlphaComponent(0.62).setStroke()
            backgroundPath.lineWidth = max(1, side * 0.02)
            backgroundPath.stroke()

            let outerStroke = NSColor(srgbRed: 0xB7 / 255, green: 0xAF / 255, blue: 0xA4 / 255, alpha: 0.55)
            outerStroke.setStroke()
            backgroundPath.lineWidth = max(0.75, side * 0.015)
            backgroundPath.stroke()

            if miniIcons.isEmpty {
                let symbolConfig = NSImage.SymbolConfiguration(pointSize: side * 0.44, weight: .medium)
                if let symbol = NSImage(systemSymbolName: "folder", accessibilityDescription: folder.displayName)?
                    .withSymbolConfiguration(symbolConfig) {
                    let tinted = NSImage(size: symbol.size, flipped: false) { symRect in
                        symbol.draw(in: symRect)
                        NSColor(srgbRed: 0x6E / 255, green: 0x68 / 255, blue: 0x62 / 255, alpha: 0.85).set()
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

        cacheLock.lock()
        generatedIconCache.setObject(image, forKey: key)
        cacheLock.unlock()
        return image
    }

    func icon(for candidate: QuickAppCandidate, size: CGSize = CGSize(width: 44, height: 44)) -> NSImage {
        if let image = workspaceIconIfPresent(atPath: candidate.path, checkBundleInfoPlist: true) {
            return image
        }
        return fallbackIcon(name: candidate.name, size: size)
    }

    func icon(forApp app: AppReference, size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        if let image = workspaceIconIfPresent(atPath: app.path, checkBundleInfoPlist: true) {
            return image
        }
        if let bundleID = app.bundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           let image = workspaceIconIfPresent(atPath: url.path, checkBundleInfoPlist: true) {
            return image
        }
        return fallbackIcon(name: app.displayName, size: size)
    }

    func icon(forFile file: FileReference) -> NSImage {
        if let image = workspaceIconIfPresent(atPath: file.path, checkBundleInfoPlist: false) {
            return image
        }
        let key = (file.isDirectory ? "uttype:folder" : "uttype:data") as NSString
        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let image = NSWorkspace.shared.icon(for: file.isDirectory ? .folder : .data)
        cacheLock.lock()
        generatedIconCache.setObject(image, forKey: key)
        cacheLock.unlock()
        return image
    }

    func icon(forWebURL web: WebURLReference, size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        if let cached = cachedFavicon(fileName: web.cachedIconFileName) {
            return cached
        }
        if !WebURLValidator.isWebPageURL(web.urlString),
           let handlerPath = deepLinkHandlerPath(for: web.urlString),
           let image = workspaceIconIfPresent(atPath: handlerPath, checkBundleInfoPlist: true) {
            return image
        }
        return fallbackIcon(name: web.displayName, size: size)
    }

    private func deepLinkHandlerPath(for urlString: String) -> String? {
        let currentTime = now()
        cacheLock.lock()
        if let cached = deepLinkHandlerCache[urlString],
           isWithinTTL(validatedAt: cached.validatedAt, now: currentTime) {
            cacheLock.unlock()
            return cached.path
        }
        cacheLock.unlock()

        let resolvedPath: String?
        if let url = WebURLValidator.normalizedURL(from: urlString) {
            resolvedPath = NSWorkspace.shared.urlForApplication(toOpen: url)?.path
        } else {
            resolvedPath = nil
        }

        cacheLock.lock()
        deepLinkHandlerCache[urlString] = CachedHandlerPath(path: resolvedPath, validatedAt: currentTime)
        cacheLock.unlock()
        return resolvedPath
    }

    func cachedFavicon(fileName: String?) -> NSImage? {
        guard let fileName,
              !fileName.isEmpty,
              !fileName.contains("/"),
              !fileName.contains("..") else {
            return nil
        }
        let key = fileName as NSString
        let currentTime = now()

        cacheLock.lock()
        if let cached = faviconCache.object(forKey: key),
           isWithinTTL(validatedAt: cached.validatedAt, now: currentTime) {
            cacheLock.unlock()
            return cached.image
        }
        cacheLock.unlock()

        let fileURL = faviconCacheDirectory.appendingPathComponent(fileName, isDirectory: false)
        guard let stamp = Self.fileStamp(atPath: fileURL.path, checkBundleInfoPlist: false) else {
            cacheLock.lock()
            faviconCache.removeObject(forKey: key)
            cacheLock.unlock()
            return nil
        }

        cacheLock.lock()
        if let cached = faviconCache.object(forKey: key), cached.stamp == stamp {
            cached.validatedAt = currentTime
            cacheLock.unlock()
            return cached.image
        }
        cacheLock.unlock()

        guard let image = NSImage(contentsOf: fileURL),
              image.isValid else {
            cacheLock.lock()
            faviconCache.removeObject(forKey: key)
            cacheLock.unlock()
            return nil
        }

        cacheLock.lock()
        faviconCache.setObject(CachedFileIcon(stamp: stamp, image: image, validatedAt: currentTime), forKey: key)
        cacheLock.unlock()
        return image
    }

    func lockScreenIcon(size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        systemActionIcon(for: .lockScreen, size: size)
    }

    func systemActionIcon(for kind: SystemActionKind, size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        let side = max(min(size.width, size.height), 16)
        let key = "badge:sys:\(kind.rawValue):\(Int(side.rounded()))" as NSString
        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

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
        cacheLock.lock()
        generatedIconCache.setObject(image, forKey: key)
        cacheLock.unlock()
        return image
    }

    func shortcutIcon(size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        let side = max(min(size.width, size.height), 16)
        let key = "badge:shortcut:\(Int(side.rounded()))" as NSString
        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let image = badgeSymbolIcon(
            symbolName: "square.stack.3d.up.fill",
            accessibilityDescription: "快捷指令",
            topColor: NSColor(srgbRed: 0.91, green: 0.27, blue: 0.61, alpha: 1.0),
            bottomColor: NSColor(srgbRed: 0.43, green: 0.25, blue: 0.86, alpha: 1.0),
            borderAlpha: 0.22,
            pointSizeRatio: 0.43,
            size: size
        )
        cacheLock.lock()
        generatedIconCache.setObject(image, forKey: key)
        cacheLock.unlock()
        return image
    }

    func returnToPreviousAppIcon(size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        let side = max(min(size.width, size.height), 16)
        let key = "badge:return:\(Int(side.rounded()))" as NSString
        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let image = badgeSymbolIcon(
            symbolName: "arrow.uturn.backward",
            accessibilityDescription: "返回上一个应用",
            topColor: NSColor(srgbRed: 0.18, green: 0.54, blue: 0.98, alpha: 1.0),
            bottomColor: NSColor(srgbRed: 0.04, green: 0.41, blue: 0.90, alpha: 1.0),
            borderAlpha: 0.22,
            pointSizeRatio: 0.40,
            size: size
        )
        cacheLock.lock()
        generatedIconCache.setObject(image, forKey: key)
        cacheLock.unlock()
        return image
    }

    private func workspaceIconIfPresent(atPath path: String, checkBundleInfoPlist: Bool) -> NSImage? {
        let key = path as NSString
        let currentTime = now()

        cacheLock.lock()
        if let cached = pathIconCache.object(forKey: key),
           isWithinTTL(validatedAt: cached.validatedAt, now: currentTime) {
            cacheLock.unlock()
            return cached.image
        }
        cacheLock.unlock()

        guard let stamp = Self.fileStamp(atPath: path, checkBundleInfoPlist: checkBundleInfoPlist) else {
            cacheLock.lock()
            pathIconCache.removeObject(forKey: key)
            cacheLock.unlock()
            return nil
        }

        cacheLock.lock()
        if let cached = pathIconCache.object(forKey: key), cached.stamp == stamp {
            cached.validatedAt = currentTime
            cacheLock.unlock()
            return cached.image
        }
        cacheLock.unlock()

        let image = NSWorkspace.shared.icon(forFile: path)
        cacheLock.lock()
        pathIconCache.setObject(CachedFileIcon(stamp: stamp, image: image, validatedAt: currentTime), forKey: key)
        cacheLock.unlock()
        return image
    }

    private func isWithinTTL(validatedAt: TimeInterval, now: TimeInterval) -> Bool {
        TimedStampPolicy.isValid(validatedAt: validatedAt, now: now, ttl: stampTTL)
    }

    private static func fileStamp(atPath path: String, checkBundleInfoPlist: Bool) -> FileStamp? {
        var st = stat()
        guard stat(path, &st) == 0 else { return nil }
        var plistSec = 0
        var plistNsec = 0
        if checkBundleInfoPlist {
            var plistStat = stat()
            if stat(path + "/Contents/Info.plist", &plistStat) == 0 {
                plistSec = plistStat.st_mtimespec.tv_sec
                plistNsec = plistStat.st_mtimespec.tv_nsec
            }
        }
        return FileStamp(
            inode: UInt64(st.st_ino),
            mtimeSec: st.st_mtimespec.tv_sec,
            mtimeNsec: st.st_mtimespec.tv_nsec,
            infoPlistMtimeSec: plistSec,
            infoPlistMtimeNsec: plistNsec
        )
    }

    private func badgeSymbolIcon(symbolName: String,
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
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = cleanName.isEmpty ? "?" : String(cleanName.prefix(1)).uppercased()
        let hueIndex = cleanName.utf8.reduce(0) { ($0 * 31 + Int($1)) % 100 }
        let key = "fallback:\(Int(side.rounded())):\(label):\(hueIndex)" as NSString

        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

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

        cacheLock.lock()
        generatedIconCache.setObject(image, forKey: key)
        cacheLock.unlock()
        return image
    }
}
