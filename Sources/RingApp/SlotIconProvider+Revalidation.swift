import AppKit
import Foundation
import RingCore

extension SlotIconProvider {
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

    func schedulePathRevalidation(path: String, checkBundleInfoPlist: Bool) {
        let dedupKey = "\(checkBundleInfoPlist ? 1 : 0):\(path)"
        scheduleFileCacheRevalidation(
            kind: .path,
            keyString: path,
            dedupKey: dedupKey,
            stampCheck: { Self.fileStamp(atPath: path, checkBundleInfoPlist: checkBundleInfoPlist) },
            loadImage: { [weak self] stamp in
                guard let self else { return nil }
                if let diskCached = self.loadDiskCachedPathIcon(path: path, checkBundleInfoPlist: checkBundleInfoPlist, expectedStamp: stamp) {
                    return diskCached.image
                }
                return self.loadAndPersistWorkspaceIcon(atPath: path, checkBundleInfoPlist: checkBundleInfoPlist, stamp: stamp).image
            }
        )
    }

    func scheduleFaviconRevalidation(fileName: String) {
        let fileURL = faviconCacheDirectory.appendingPathComponent(fileName, isDirectory: false)
        scheduleFileCacheRevalidation(
            kind: .favicon,
            keyString: fileName,
            dedupKey: fileName,
            stampCheck: { Self.fileStamp(atPath: fileURL.path, checkBundleInfoPlist: false) },
            loadImage: { _ in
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
            loadImage: { _ in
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
        loadImage: @escaping @Sendable (FileStamp) -> NSImage?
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

            guard let freshImage = loadImage(stamp) else {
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

    func scheduleDeepLinkRevalidation(urlString: String) {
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
}
