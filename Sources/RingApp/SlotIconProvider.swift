import AppKit
import Darwin
import Foundation
import RingCore

/// Unified icon resolver for all slot action types and picker candidates.
/// Never performs network requests; web icons are read synchronously from `<dataDir>/favicon-cache/`.
/// Maintains bounded in-memory caches validated against filesystem inode/mtime stamps so deleted,
/// replaced, or updated apps/files/favicons invalidate immediately without stale icons.
/// `cacheLock` guards `deepLinkHandlerCache`, `CachedFileIcon.validatedAt`, and cache mutations
/// across `prewarmQueue` and the main thread; `NSCache` instances are thread-safe.
final class SlotIconProvider: @unchecked Sendable {
    struct FileStamp: Equatable {
        let inode: UInt64
        let mtimeSec: Int
        let mtimeNsec: Int
        let infoPlistMtimeSec: Int
        let infoPlistMtimeNsec: Int
    }

    final class CachedFileIcon {
        let stamp: FileStamp
        let image: NSImage
        var validatedAt: TimeInterval

        init(stamp: FileStamp, image: NSImage, validatedAt: TimeInterval) {
            self.stamp = stamp
            self.image = image
            self.validatedAt = validatedAt
        }
    }

    private final class CachedCGImageBox {
        let cgImage: CGImage

        init(_ cgImage: CGImage) {
            self.cgImage = cgImage
        }
    }

    struct CachedHandlerPath {
        let path: String?
        let validatedAt: TimeInterval
    }

    static let defaultStampTTL: TimeInterval = 30

    let dataDirectory: URL
    let stampTTL: TimeInterval
    let now: @Sendable () -> TimeInterval
    let prewarmQueue = DispatchQueue(label: "com.jusda.ring.icon-prewarm", qos: .utility)

    let cacheLock = NSLock()
    let pathIconCache = NSCache<NSString, CachedFileIcon>()
    let faviconCache = NSCache<NSString, CachedFileIcon>()
    let customImageCache = NSCache<NSString, CachedFileIcon>()
    let generatedIconCache = NSCache<NSString, NSImage>()
    private let cgImageCache = NSMapTable<NSImage, CachedCGImageBox>(
        keyOptions: [.weakMemory, .objectPointerPersonality],
        valueOptions: [.strongMemory]
    )
    var deepLinkHandlerCache: [String: CachedHandlerPath] = [:]
    var folderCacheKeys: Set<NSString> = []
    var inFlightPathRevalidations: Set<String> = []
    var inFlightFaviconRevalidations: Set<String> = []
    var inFlightCustomImageRevalidations: Set<String> = []
    var inFlightDeepLinkRevalidations: Set<String> = []
    var missingTargetCache: [MissingTargetKey: TimeInterval] = [:]
    var inFlightMissingRevalidations: Set<MissingTargetKey> = []
    var cacheGeneration: UInt64 = 0

    var faviconCacheDirectory: URL {
        dataDirectory.appendingPathComponent("favicon-cache", isDirectory: true)
    }

    var customIconsDirectory: URL {
        dataDirectory.appendingPathComponent(CustomIconImageStore.directoryName, isDirectory: true)
    }

    init(dataDirectory: URL,
         stampTTL: TimeInterval = defaultStampTTL,
         now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.dataDirectory = dataDirectory
        self.stampTTL = max(0, stampTTL)
        self.now = now
        pathIconCache.countLimit = 256
        faviconCache.countLimit = 128
        customImageCache.countLimit = 128
        generatedIconCache.countLimit = 128
    }

    func invalidateCache() {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        cacheGeneration &+= 1
        pathIconCache.removeAllObjects()
        faviconCache.removeAllObjects()
        customImageCache.removeAllObjects()
        generatedIconCache.removeAllObjects()
        cgImageCache.removeAllObjects()
        deepLinkHandlerCache.removeAll()
        folderCacheKeys.removeAll()
        inFlightPathRevalidations.removeAll()
        inFlightFaviconRevalidations.removeAll()
        inFlightCustomImageRevalidations.removeAll()
        inFlightDeepLinkRevalidations.removeAll()
        missingTargetCache.removeAll()
        inFlightMissingRevalidations.removeAll()
    }

    /// Returns a cached decoded `CGImage` bound to the `NSImage` instance's lifetime via weak
    /// pointer-identity keys, avoiding repeated `NSImage.cgImage(forProposedRect:)` decoding
    /// across main-ring rebuilds and outer-arc openings without ABA collisions.
    func cgImage(for image: NSImage) -> CGImage? {
        cacheLock.lock()
        if let boxed = cgImageCache.object(forKey: image) {
            cacheLock.unlock()
            return boxed.cgImage
        }
        cacheLock.unlock()

        var rect = CGRect(origin: .zero, size: image.size)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            return nil
        }

        cacheLock.lock()
        if let existing = cgImageCache.object(forKey: image) {
            cacheLock.unlock()
            return existing.cgImage
        }
        cgImageCache.setObject(CachedCGImageBox(cg), forKey: image)
        cacheLock.unlock()
        return cg
    }

    func hasCachedCGImageForTesting(_ image: NSImage) -> Bool {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cgImageCache.object(forKey: image) != nil
    }

    func invalidateFolderCacheLocked() {
        for key in folderCacheKeys {
            generatedIconCache.removeObject(forKey: key)
        }
        folderCacheKeys.removeAll()
    }

    func storePathIconLocked(path: String, stamp: FileStamp, image: NSImage, cgImage: CGImage? = nil, validatedAt: TimeInterval) {
        pathIconCache.setObject(CachedFileIcon(stamp: stamp, image: image, validatedAt: validatedAt), forKey: path as NSString)
        if let cgImage {
            cgImageCache.setObject(CachedCGImageBox(cgImage), forKey: image)
        }
    }

    func storeGeneratedIconLocked(image: NSImage, cgImage: CGImage? = nil, forKey key: NSString, isFolder: Bool = false) {
        generatedIconCache.setObject(image, forKey: key)
        if isFolder {
            folderCacheKeys.insert(key)
        }
        if let cgImage {
            cgImageCache.setObject(CachedCGImageBox(cgImage), forKey: image)
        }
    }

    func icon(for action: SlotAction,
              size: CGSize = CGSize(width: 64, height: 64),
              allowStale: Bool = false,
              isDark: Bool = false) -> NSImage {
        switch action {
        case .app(let app):
            return icon(forApp: app, size: size, allowStale: allowStale)
        case .file(let file):
            return icon(forFile: file, size: size, allowStale: allowStale, isDark: isDark)
        case .webURL(let web):
            return icon(forWebURL: web, size: size, allowStale: allowStale, isDark: isDark)
        case .systemAction(let kind):
            return systemActionIcon(for: kind, size: size)
        case .shortcut(let shortcut):
            return icon(forShortcut: shortcut, size: size, allowStale: allowStale, isDark: isDark)
        case .folder(let folder):
            return icon(for: folder, size: size, allowStale: allowStale, isDark: isDark)
        }
    }

    func icon(for leafAction: LeafSlotAction,
              size: CGSize = CGSize(width: 64, height: 64),
              allowStale: Bool = false,
              isDark: Bool = false) -> NSImage {
        icon(for: leafAction.asSlotAction, size: size, allowStale: allowStale, isDark: isDark)
    }

    /// Returns a cached candidate icon without performing `stat()` or `NSWorkspace` IPC on the
    /// caller thread. Stale entries still return immediately while revalidating in the background.
    func cachedCandidateIconIfPresent(for candidate: QuickAppCandidate) -> NSImage? {
        let key = candidate.path as NSString
        let currentTime = now()
        cacheLock.lock()
        guard let cached = pathIconCache.object(forKey: key) else {
            cacheLock.unlock()
            return nil
        }
        let decision = TimedStampPolicy.cacheDecision(
            validatedAt: cached.validatedAt,
            now: currentTime,
            ttl: stampTTL,
            allowStale: true
        )
        cacheLock.unlock()
        if case .staleUseAndRevalidateAsync = decision {
            schedulePathRevalidation(path: candidate.path, checkBundleInfoPlist: true)
        }
        return cached.image
    }

    func loadCandidateIcon(_ candidate: QuickAppCandidate,
                           size: CGSize = CGSize(width: 44, height: 44)) async -> NSImage {
        if let cached = cachedCandidateIconIfPresent(for: candidate) {
            return cached
        }
        return await withCheckedContinuation { continuation in
            prewarmQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: NSImage())
                    return
                }
                let image = self.icon(for: candidate, size: size)
                continuation.resume(returning: image)
            }
        }
    }

    func icon(for candidate: QuickAppCandidate, size: CGSize = CGSize(width: 44, height: 44)) -> NSImage {
        if let image = workspaceIconIfPresent(atPath: candidate.path, checkBundleInfoPlist: true, allowStale: false) {
            return image
        }
        return fallbackIcon(name: candidate.name, size: size)
    }

    func icon(forApp app: AppReference, size: CGSize = CGSize(width: 64, height: 64), allowStale: Bool = false) -> NSImage {
        resolveAppIconWithNegativeCache(app, size: size, allowStale: allowStale)
    }

    func icon(forFile file: FileReference,
              size: CGSize = CGSize(width: 64, height: 64),
              allowStale: Bool = false,
              isDark: Bool = false) -> NSImage {
        resolveFileIconWithNegativeCache(file, size: size, allowStale: allowStale, isDark: isDark)
    }

    func icon(forShortcut shortcut: ShortcutReference,
              size: CGSize = CGSize(width: 64, height: 64),
              allowStale: Bool = false,
              isDark: Bool = false) -> NSImage {
        if let customIcon = shortcut.customIcon,
           let customImage = customIconImage(customIcon, size: size, allowStale: allowStale, isDark: isDark) {
            return customImage
        }
        return shortcutIcon(size: size)
    }

    func icon(forWebURL web: WebURLReference,
              size: CGSize = CGSize(width: 64, height: 64),
              allowStale: Bool = false,
              isDark: Bool = false) -> NSImage {
        if let customIcon = web.customIcon,
           let customImage = customIconImage(customIcon, size: size, allowStale: allowStale, isDark: isDark) {
            return customImage
        }
        if let cached = cachedFavicon(fileName: web.cachedIconFileName, allowStale: allowStale) {
            return cached
        }
        if !WebURLValidator.isWebPageURL(web.urlString),
           let handlerPath = deepLinkHandlerPath(for: web.urlString, allowStale: allowStale),
           let image = workspaceIconIfPresent(atPath: handlerPath, checkBundleInfoPlist: true, allowStale: allowStale) {
            return image
        }
        return fallbackIcon(name: web.displayName, size: size)
    }

    private func deepLinkHandlerPath(for urlString: String, allowStale: Bool) -> String? {
        let currentTime = now()
        cacheLock.lock()
        if let cached = deepLinkHandlerCache[urlString] {
            let decision = TimedStampPolicy.cacheDecision(
                validatedAt: cached.validatedAt,
                now: currentTime,
                ttl: stampTTL,
                allowStale: allowStale
            )
            switch decision {
            case .fresh:
                cacheLock.unlock()
                return cached.path
            case .staleUseAndRevalidateAsync:
                cacheLock.unlock()
                scheduleDeepLinkRevalidation(urlString: urlString)
                return cached.path
            case .expiredRevalidateSync:
                break
            }
        }
        cacheLock.unlock()

        let resolvedPath = resolveDeepLinkHandlerPath(for: urlString)
        cacheLock.lock()
        deepLinkHandlerCache[urlString] = CachedHandlerPath(path: resolvedPath, validatedAt: now())
        cacheLock.unlock()
        return resolvedPath
    }

    func resolveDeepLinkHandlerPath(for urlString: String) -> String? {
        guard let url = WebURLValidator.normalizedURL(from: urlString) else { return nil }
        return NSWorkspace.shared.urlForApplication(toOpen: url)?.path
    }

    func cachedFavicon(fileName: String?, allowStale: Bool = false) -> NSImage? {
        guard let fileName,
              !fileName.isEmpty,
              !fileName.contains("/"),
              !fileName.contains("..") else {
            return nil
        }
        let key = fileName as NSString
        let currentTime = now()

        cacheLock.lock()
        if let cached = faviconCache.object(forKey: key) {
            let decision = TimedStampPolicy.cacheDecision(
                validatedAt: cached.validatedAt,
                now: currentTime,
                ttl: stampTTL,
                allowStale: allowStale
            )
            switch decision {
            case .fresh:
                cacheLock.unlock()
                return cached.image
            case .staleUseAndRevalidateAsync:
                cacheLock.unlock()
                scheduleFaviconRevalidation(fileName: fileName)
                return cached.image
            case .expiredRevalidateSync:
                break
            }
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

    func workspaceIconIfPresent(atPath path: String,
                                checkBundleInfoPlist: Bool,
                                allowStale: Bool) -> NSImage? {
        let key = path as NSString
        let currentTime = now()

        cacheLock.lock()
        if let cached = pathIconCache.object(forKey: key) {
            let decision = TimedStampPolicy.cacheDecision(
                validatedAt: cached.validatedAt,
                now: currentTime,
                ttl: stampTTL,
                allowStale: allowStale
            )
            switch decision {
            case .fresh:
                cacheLock.unlock()
                return cached.image
            case .staleUseAndRevalidateAsync:
                cacheLock.unlock()
                schedulePathRevalidation(path: path, checkBundleInfoPlist: checkBundleInfoPlist)
                return cached.image
            case .expiredRevalidateSync:
                break
            }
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

        let resolved: (image: NSImage, cgImage: CGImage?)
        if let diskCached = loadDiskCachedPathIcon(path: path, checkBundleInfoPlist: checkBundleInfoPlist, expectedStamp: stamp) {
            resolved = (diskCached.image, diskCached.cgImage)
        } else {
            resolved = loadAndPersistWorkspaceIcon(atPath: path, checkBundleInfoPlist: checkBundleInfoPlist, stamp: stamp)
        }

        cacheLock.lock()
        if let cached = pathIconCache.object(forKey: key), cached.stamp == stamp {
            cached.validatedAt = currentTime
            let existingImage = cached.image
            cacheLock.unlock()
            return existingImage
        }
        storePathIconLocked(path: path, stamp: stamp, image: resolved.image, cgImage: resolved.cgImage, validatedAt: currentTime)
        cacheLock.unlock()
        return resolved.image
    }

    static func fileStamp(atPath path: String, checkBundleInfoPlist: Bool) -> FileStamp? {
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
}
