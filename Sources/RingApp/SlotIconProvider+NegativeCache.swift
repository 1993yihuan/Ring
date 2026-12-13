import AppKit
import RingCore

extension SlotIconProvider {
    enum MissingTargetKey: Hashable, Sendable {
        case app(path: String, bundleIdentifier: String?, bookmarkData: Data?)
        case file(path: String, isDirectory: Bool, bookmarkData: Data?)
    }

    private enum NegativeCacheLookupResult {
        case miss
        case hitUseFallback
    }

    private static let maxMissingTargetCacheEntries = 256

    func resolveAppIconWithNegativeCache(
        _ app: AppReference,
        size: CGSize,
        allowStale: Bool
    ) -> NSImage {
        let key = MissingTargetKey.app(
            path: app.path,
            bundleIdentifier: app.bundleIdentifier,
            bookmarkData: app.bookmarkData
        )
        if case .hitUseFallback = lookupNegativeCache(for: key, allowStale: allowStale, app: app, file: nil) {
            return fallbackIcon(name: app.displayName, size: size)
        }

        if let image = workspaceIconIfPresent(atPath: app.path, checkBundleInfoPlist: true, allowStale: allowStale) {
            clearMissingTarget(for: key)
            return image
        }
        if case .resolved(_, let resolvedURL, _) = SlotPathResolver.resolveApp(app),
           let image = workspaceIconIfPresent(atPath: resolvedURL.path, checkBundleInfoPlist: true, allowStale: allowStale) {
            clearMissingTarget(for: key)
            return image
        }

        recordMissingTarget(for: key)
        return fallbackIcon(name: app.displayName, size: size)
    }

    func resolveFileIconWithNegativeCache(
        _ file: FileReference,
        size: CGSize,
        allowStale: Bool,
        isDark: Bool
    ) -> NSImage {
        if let customIcon = file.customIcon,
           let customImage = customIconImage(customIcon, size: size, allowStale: allowStale, isDark: isDark) {
            return customImage
        }

        let key = MissingTargetKey.file(
            path: file.path,
            isDirectory: file.isDirectory,
            bookmarkData: file.bookmarkData
        )
        if case .hitUseFallback = lookupNegativeCache(for: key, allowStale: allowStale, app: nil, file: file) {
            return defaultFileTypeIcon(isDirectory: file.isDirectory)
        }

        if let image = workspaceIconIfPresent(atPath: file.path, checkBundleInfoPlist: false, allowStale: allowStale) {
            clearMissingTarget(for: key)
            return image
        }
        if file.bookmarkData != nil,
           case .resolved(_, let resolvedURL, _) = SlotPathResolver.resolveFile(file),
           let image = workspaceIconIfPresent(atPath: resolvedURL.path, checkBundleInfoPlist: false, allowStale: allowStale) {
            clearMissingTarget(for: key)
            return image
        }

        recordMissingTarget(for: key)
        return defaultFileTypeIcon(isDirectory: file.isDirectory)
    }

    private func defaultFileTypeIcon(isDirectory: Bool) -> NSImage {
        let key = (isDirectory ? "uttype:folder" : "uttype:data") as NSString
        cacheLock.lock()
        if let cached = generatedIconCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let image = NSWorkspace.shared.icon(for: isDirectory ? .folder : .data)
        cacheLock.lock()
        generatedIconCache.setObject(image, forKey: key)
        cacheLock.unlock()
        return image
    }

    private func lookupNegativeCache(
        for key: MissingTargetKey,
        allowStale: Bool,
        app: AppReference?,
        file: FileReference?
    ) -> NegativeCacheLookupResult {
        let currentTime = now()
        cacheLock.lock()
        guard let validatedAt = missingTargetCache[key] else {
            cacheLock.unlock()
            return .miss
        }
        let decision = TimedStampPolicy.cacheDecision(
            validatedAt: validatedAt,
            now: currentTime,
            ttl: stampTTL,
            allowStale: allowStale
        )
        switch decision {
        case .fresh:
            cacheLock.unlock()
            return .hitUseFallback
        case .staleUseAndRevalidateAsync:
            let shouldSchedule = inFlightMissingRevalidations.insert(key).inserted
            let generation = cacheGeneration
            cacheLock.unlock()
            if shouldSchedule {
                scheduleMissingTargetRevalidation(key: key, generation: generation, app: app, file: file)
            }
            return .hitUseFallback
        case .expiredRevalidateSync:
            cacheLock.unlock()
            return .miss
        }
    }

    func clearMissingTarget(for key: MissingTargetKey) {
        cacheLock.lock()
        missingTargetCache.removeValue(forKey: key)
        cacheLock.unlock()
    }

    private func recordMissingTarget(for key: MissingTargetKey) {
        guard stampTTL > 0 else { return }
        let currentTime = now()
        cacheLock.lock()
        if missingTargetCache.count >= Self.maxMissingTargetCacheEntries,
           missingTargetCache[key] == nil {
            let ttl = stampTTL
            missingTargetCache = missingTargetCache.filter {
                TimedStampPolicy.isValid(validatedAt: $0.value, now: currentTime, ttl: ttl)
            }
            if missingTargetCache.count >= Self.maxMissingTargetCacheEntries {
                missingTargetCache.removeAll(keepingCapacity: true)
            }
        }
        missingTargetCache[key] = currentTime
        cacheLock.unlock()
    }

    private func scheduleMissingTargetRevalidation(
        key: MissingTargetKey,
        generation: UInt64,
        app: AppReference?,
        file: FileReference?
    ) {
        prewarmQueue.async { [weak self] in
            guard let self else { return }
            defer {
                self.cacheLock.lock()
                self.inFlightMissingRevalidations.remove(key)
                self.cacheLock.unlock()
            }

            let resolvedPath: String?
            let checkInfoPlist: Bool
            if let app {
                checkInfoPlist = true
                if Self.fileStamp(atPath: app.path, checkBundleInfoPlist: true) != nil {
                    resolvedPath = app.path
                } else if case .resolved(_, let url, _) = SlotPathResolver.resolveApp(app) {
                    resolvedPath = url.path
                } else {
                    resolvedPath = nil
                }
            } else if let file {
                checkInfoPlist = false
                if Self.fileStamp(atPath: file.path, checkBundleInfoPlist: false) != nil {
                    resolvedPath = file.path
                } else if file.bookmarkData != nil,
                          case .resolved(_, let url, _) = SlotPathResolver.resolveFile(file) {
                    resolvedPath = url.path
                } else {
                    resolvedPath = nil
                }
            } else {
                checkInfoPlist = false
                resolvedPath = nil
            }

            guard let resolvedPath,
                  let stamp = Self.fileStamp(atPath: resolvedPath, checkBundleInfoPlist: checkInfoPlist) else {
                self.cacheLock.lock()
                if self.cacheGeneration == generation, self.missingTargetCache[key] != nil {
                    self.missingTargetCache[key] = self.now()
                }
                self.cacheLock.unlock()
                return
            }

            let freshImage = NSWorkspace.shared.icon(forFile: resolvedPath)
            let timestamp = self.now()
            self.cacheLock.lock()
            if self.cacheGeneration == generation {
                self.missingTargetCache.removeValue(forKey: key)
                self.storePathIconLocked(
                    path: resolvedPath,
                    stamp: stamp,
                    image: freshImage,
                    validatedAt: timestamp
                )
                self.invalidateFolderCacheLocked()
            }
            self.cacheLock.unlock()
        }
    }
}
