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

    private struct CachedHandlerPath {
        let path: String?
        let validatedAt: TimeInterval
    }

    static let defaultStampTTL: TimeInterval = 30

    let dataDirectory: URL
    let stampTTL: TimeInterval
    let now: @Sendable () -> TimeInterval
    let prewarmQueue = DispatchQueue(label: "com.jusda.ring.icon-prewarm", qos: .utility)

    let cacheLock = NSLock()
    private let pathIconCache = NSCache<NSString, CachedFileIcon>()
    private let faviconCache = NSCache<NSString, CachedFileIcon>()
    let customImageCache = NSCache<NSString, CachedFileIcon>()
    let generatedIconCache = NSCache<NSString, NSImage>()
    private let cgImageCache = NSMapTable<NSImage, CachedCGImageBox>(
        keyOptions: [.weakMemory, .objectPointerPersonality],
        valueOptions: [.strongMemory]
    )
    private var deepLinkHandlerCache: [String: CachedHandlerPath] = [:]
    var folderCacheKeys: Set<NSString> = []
    private var inFlightPathRevalidations: Set<String> = []
    private var inFlightFaviconRevalidations: Set<String> = []
    private var inFlightCustomImageRevalidations: Set<String> = []
    private var inFlightDeepLinkRevalidations: Set<String> = []
    private var cacheGeneration: UInt64 = 0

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

    private func invalidateFolderCacheLocked() {
        for key in folderCacheKeys {
            generatedIconCache.removeObject(forKey: key)
        }
        folderCacheKeys.removeAll()
    }

    func prewarm(slots: [Slot], size: CGSize = CGSize(width: 64, height: 64), isDark: Bool = false) {
        let actions = slots.compactMap(\.action)
        prewarmQueue.async { [weak self] in
            guard let self else { return }
            for kind in SystemActionKind.allCases {
                _ = self.systemActionIcon(for: kind, size: size)
            }
            _ = self.shortcutIcon(size: size)
            _ = self.returnToPreviousAppIcon(size: size)
            for action in actions {
                _ = self.icon(for: action, size: size, isDark: isDark)
                if case .folder(let folder) = action {
                    for item in folder.items {
                        _ = self.icon(for: item.action, size: size, isDark: isDark)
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
        if let image = workspaceIconIfPresent(atPath: app.path, checkBundleInfoPlist: true, allowStale: allowStale) {
            return image
        }
        if case .resolved(_, let resolvedURL, _) = SlotPathResolver.resolveApp(app),
           let image = workspaceIconIfPresent(atPath: resolvedURL.path, checkBundleInfoPlist: true, allowStale: allowStale) {
            return image
        }
        return fallbackIcon(name: app.displayName, size: size)
    }

    func icon(forFile file: FileReference,
              size: CGSize = CGSize(width: 64, height: 64),
              allowStale: Bool = false,
              isDark: Bool = false) -> NSImage {
        if let customIcon = file.customIcon,
           let customImage = customIconImage(customIcon, size: size, allowStale: allowStale, isDark: isDark) {
            return customImage
        }
        if let image = workspaceIconIfPresent(atPath: file.path, checkBundleInfoPlist: false, allowStale: allowStale) {
            return image
        }
        if file.bookmarkData != nil,
           case .resolved(_, let resolvedURL, _) = SlotPathResolver.resolveFile(file),
           let image = workspaceIconIfPresent(atPath: resolvedURL.path, checkBundleInfoPlist: false, allowStale: allowStale) {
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

    private func resolveDeepLinkHandlerPath(for urlString: String) -> String? {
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

    private func workspaceIconIfPresent(atPath path: String,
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

        let image = NSWorkspace.shared.icon(forFile: path)
        cacheLock.lock()
        pathIconCache.setObject(CachedFileIcon(stamp: stamp, image: image, validatedAt: currentTime), forKey: key)
        cacheLock.unlock()
        return image
    }

    func revalidateStaleFolderChildrenIfNeeded(_ items: [FolderItem]) {
        let currentTime = now()
        for item in items {
            switch item.action {
            case .app(let app):
                checkAndSchedulePathRevalidationIfStale(path: app.path, checkBundleInfoPlist: true, now: currentTime)
            case .file(let file):
                if case .image(let fileName) = file.customIcon {
                    checkAndScheduleCustomImageRevalidationIfStale(fileName: fileName, now: currentTime)
                } else if file.customIcon == nil {
                    checkAndSchedulePathRevalidationIfStale(path: file.path, checkBundleInfoPlist: false, now: currentTime)
                }
            case .webURL(let web):
                if case .image(let fileName) = web.customIcon {
                    checkAndScheduleCustomImageRevalidationIfStale(fileName: fileName, now: currentTime)
                } else if web.customIcon == nil,
                          let fileName = web.cachedIconFileName,
                          !fileName.isEmpty,
                          !fileName.contains("/"),
                          !fileName.contains("..") {
                    cacheLock.lock()
                    let isStale = faviconCache.object(forKey: fileName as NSString).map {
                        !isWithinTTL(validatedAt: $0.validatedAt, now: currentTime)
                    } ?? false
                    cacheLock.unlock()
                    if isStale {
                        scheduleFaviconRevalidation(fileName: fileName)
                    }
                } else if !WebURLValidator.isWebPageURL(web.urlString) {
                    cacheLock.lock()
                    let cachedPath = deepLinkHandlerCache[web.urlString]
                    let isStale = cachedPath.map { !isWithinTTL(validatedAt: $0.validatedAt, now: currentTime) } ?? false
                    cacheLock.unlock()
                    if isStale {
                        scheduleDeepLinkRevalidation(urlString: web.urlString)
                    }
                    if let path = cachedPath?.path {
                        checkAndSchedulePathRevalidationIfStale(path: path, checkBundleInfoPlist: true, now: currentTime)
                    }
                }
            case .shortcut(let shortcut):
                if case .image(let fileName) = shortcut.customIcon {
                    checkAndScheduleCustomImageRevalidationIfStale(fileName: fileName, now: currentTime)
                }
            case .systemAction:
                break
            }
        }
    }

    private func checkAndScheduleCustomImageRevalidationIfStale(fileName: String, now currentTime: TimeInterval) {
        guard CustomSlotIcon.isValidImageFileName(fileName) else { return }
        cacheLock.lock()
        let isStale = customImageCache.object(forKey: fileName as NSString).map {
            !isWithinTTL(validatedAt: $0.validatedAt, now: currentTime)
        } ?? false
        cacheLock.unlock()
        if isStale {
            scheduleCustomImageRevalidation(fileName: fileName)
        }
    }

    private func checkAndSchedulePathRevalidationIfStale(path: String, checkBundleInfoPlist: Bool, now currentTime: TimeInterval) {
        cacheLock.lock()
        let isStale = pathIconCache.object(forKey: path as NSString).map {
            !isWithinTTL(validatedAt: $0.validatedAt, now: currentTime)
        } ?? false
        cacheLock.unlock()
        if isStale {
            schedulePathRevalidation(path: path, checkBundleInfoPlist: checkBundleInfoPlist)
        }
    }

    private enum StampedCacheKind: Sendable {
        case path
        case favicon
        case customImage
    }

    private func cacheLocked(for kind: StampedCacheKind) -> NSCache<NSString, CachedFileIcon> {
        switch kind {
        case .path: return pathIconCache
        case .favicon: return faviconCache
        case .customImage: return customImageCache
        }
    }

    private func insertInFlightRevalidationLocked(kind: StampedCacheKind, dedupKey: String) -> Bool {
        switch kind {
        case .path: return inFlightPathRevalidations.insert(dedupKey).inserted
        case .favicon: return inFlightFaviconRevalidations.insert(dedupKey).inserted
        case .customImage: return inFlightCustomImageRevalidations.insert(dedupKey).inserted
        }
    }

    private func removeInFlightRevalidationLocked(kind: StampedCacheKind, dedupKey: String) {
        switch kind {
        case .path: _ = inFlightPathRevalidations.remove(dedupKey)
        case .favicon: _ = inFlightFaviconRevalidations.remove(dedupKey)
        case .customImage: _ = inFlightCustomImageRevalidations.remove(dedupKey)
        }
    }

    private func schedulePathRevalidation(path: String, checkBundleInfoPlist: Bool) {
        let dedupKey = "\(checkBundleInfoPlist ? 1 : 0):\(path)"
        scheduleFileCacheRevalidation(
            kind: .path,
            keyString: path,
            dedupKey: dedupKey,
            stampCheck: { Self.fileStamp(atPath: path, checkBundleInfoPlist: checkBundleInfoPlist) },
            loadImage: { NSWorkspace.shared.icon(forFile: path) }
        )
    }

    private func scheduleFaviconRevalidation(fileName: String) {
        let fileURL = faviconCacheDirectory.appendingPathComponent(fileName, isDirectory: false)
        scheduleFileCacheRevalidation(
            kind: .favicon,
            keyString: fileName,
            dedupKey: fileName,
            stampCheck: { Self.fileStamp(atPath: fileURL.path, checkBundleInfoPlist: false) },
            loadImage: {
                guard let image = NSImage(contentsOf: fileURL), image.isValid else { return nil }
                return image
            }
        )
    }

    func scheduleCustomImageRevalidation(fileName: String) {
        let fileURL = customIconsDirectory.appendingPathComponent(fileName, isDirectory: false)
        scheduleFileCacheRevalidation(
            kind: .customImage,
            keyString: fileName,
            dedupKey: fileName,
            stampCheck: { Self.fileStamp(atPath: fileURL.path, checkBundleInfoPlist: false) },
            loadImage: {
                guard let image = NSImage(contentsOf: fileURL),
                      image.isValid,
                      image.size.width > 0,
                      image.size.height > 0 else {
                    return nil
                }
                return image
            }
        )
    }

    private func scheduleFileCacheRevalidation(
        kind: StampedCacheKind,
        keyString: String,
        dedupKey: String,
        stampCheck: @escaping @Sendable () -> FileStamp?,
        loadImage: @escaping @Sendable () -> NSImage?
    ) {
        cacheLock.lock()
        guard insertInFlightRevalidationLocked(kind: kind, dedupKey: dedupKey) else {
            cacheLock.unlock()
            return
        }
        let generation = cacheGeneration
        cacheLock.unlock()

        prewarmQueue.async { [weak self] in
            guard let self else { return }
            let key = keyString as NSString
            defer {
                self.cacheLock.lock()
                self.removeInFlightRevalidationLocked(kind: kind, dedupKey: dedupKey)
                self.cacheLock.unlock()
            }
            guard let stamp = stampCheck() else {
                self.cacheLock.lock()
                if self.cacheGeneration == generation {
                    self.cacheLocked(for: kind).removeObject(forKey: key)
                    self.invalidateFolderCacheLocked()
                }
                self.cacheLock.unlock()
                return
            }

            self.cacheLock.lock()
            let cache = self.cacheLocked(for: kind)
            let existingStamp = cache.object(forKey: key)?.stamp
            if self.cacheGeneration == generation, let cached = cache.object(forKey: key), cached.stamp == stamp {
                cached.validatedAt = self.now()
                self.cacheLock.unlock()
                return
            }
            self.cacheLock.unlock()

            guard let freshImage = loadImage() else {
                self.cacheLock.lock()
                if self.cacheGeneration == generation {
                    self.cacheLocked(for: kind).removeObject(forKey: key)
                    self.invalidateFolderCacheLocked()
                }
                self.cacheLock.unlock()
                return
            }

            self.cacheLock.lock()
            if self.cacheGeneration == generation {
                self.cacheLocked(for: kind).setObject(
                    CachedFileIcon(stamp: stamp, image: freshImage, validatedAt: self.now()),
                    forKey: key
                )
                if existingStamp != stamp {
                    self.invalidateFolderCacheLocked()
                }
            }
            self.cacheLock.unlock()
        }
    }

    private func scheduleDeepLinkRevalidation(urlString: String) {
        cacheLock.lock()
        guard inFlightDeepLinkRevalidations.insert(urlString).inserted else {
            cacheLock.unlock()
            return
        }
        let generation = cacheGeneration
        cacheLock.unlock()

        prewarmQueue.async { [weak self] in
            guard let self else { return }
            defer {
                self.cacheLock.lock()
                self.inFlightDeepLinkRevalidations.remove(urlString)
                self.cacheLock.unlock()
            }
            let resolvedPath = self.resolveDeepLinkHandlerPath(for: urlString)
            self.cacheLock.lock()
            if self.cacheGeneration == generation {
                let previousPath = self.deepLinkHandlerCache[urlString]?.path
                self.deepLinkHandlerCache[urlString] = CachedHandlerPath(path: resolvedPath, validatedAt: self.now())
                if previousPath != resolvedPath {
                    self.invalidateFolderCacheLocked()
                }
            }
            self.cacheLock.unlock()
        }
    }

    private func isWithinTTL(validatedAt: TimeInterval, now: TimeInterval) -> Bool {
        TimedStampPolicy.isValid(validatedAt: validatedAt, now: now, ttl: stampTTL)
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
