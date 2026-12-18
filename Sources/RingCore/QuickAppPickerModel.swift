import Foundation

/// A single application candidate presented in the quick app picker.
public struct QuickAppCandidate: Identifiable, Equatable, Sendable {
    public var id: String { path }
    public var name: String
    public var path: String
    public var bundleIdentifier: String?
    public var isRunning: Bool
    public var parentDirectoryName: String?

    public init(name: String,
                path: String,
                bundleIdentifier: String? = nil,
                isRunning: Bool = false,
                parentDirectoryName: String? = nil) {
        self.name = name
        self.path = path
        self.bundleIdentifier = bundleIdentifier
        self.isRunning = isRunning
        self.parentDirectoryName = parentDirectoryName
    }

    public var url: URL {
        URL(fileURLWithPath: path)
    }

    public func toAppReference() -> AppReference {
        AppReference(bundleIdentifier: bundleIdentifier,
                     displayName: name,
                     path: path)
    }
}

/// Independent filtering and matching for app picker items.
public enum QuickAppFilter {
    /// Case-insensitive match on both the app display name and the bundle file name (e.g. "Safari.app" or "Safari").
    public static func matches(candidate: QuickAppCandidate, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }

        let fileName = Self.lastPathComponent(of: candidate.path)
        let fileNameWithoutExtension = Self.deletingPathExtension(of: fileName)

        return candidate.name.localizedCaseInsensitiveContains(trimmed)
            || fileName.localizedCaseInsensitiveContains(trimmed)
            || fileNameWithoutExtension.localizedCaseInsensitiveContains(trimmed)
            || (candidate.bundleIdentifier?.localizedCaseInsensitiveContains(trimmed) ?? false)
    }

    private static func lastPathComponent(of path: String) -> Substring {
        var trimmed = path[...]
        while trimmed.count > 1 && trimmed.last == "/" {
            trimmed = trimmed.dropLast()
        }
        if let slash = trimmed.lastIndex(of: "/") {
            let next = trimmed.index(after: slash)
            return next < trimmed.endIndex ? trimmed[next...] : trimmed
        }
        return trimmed
    }

    private static func deletingPathExtension(of fileName: Substring) -> Substring {
        if let dot = fileName.lastIndex(of: "."), dot > fileName.startIndex {
            return fileName[..<dot]
        }
        return fileName
    }

    /// Filters and preserves ranking (running apps first, then installed apps).
    public static func filter(candidates: [QuickAppCandidate], query: String) -> [QuickAppCandidate] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return candidates
        }
        return candidates.filter { matches(candidate: $0, query: trimmed) }
    }
}

/// Cache validation outcome for stamp-checked filesystem caches (`SlotIconProvider`).
public enum TimedStampDecision: Equatable, Sendable {
    case fresh
    case staleUseAndRevalidateAsync
    case expiredRevalidateSync
}

/// Shared TTL validity check for short-lived filesystem stamp caches (`SlotIconProvider`,
/// `QuickAppDiskScanCache`) so repeated checks within `ttl` avoid redundant `stat()` calls.
public enum TimedStampPolicy: Sendable {
    public static func isValid(validatedAt: TimeInterval,
                               now: TimeInterval,
                               ttl: TimeInterval) -> Bool {
        ttl > 0 && now >= validatedAt && (now - validatedAt) < ttl
    }

    public static func cacheDecision(validatedAt: TimeInterval,
                                     now: TimeInterval,
                                     ttl: TimeInterval,
                                     allowStale: Bool) -> TimedStampDecision {
        if isValid(validatedAt: validatedAt, now: now, ttl: ttl) {
            return .fresh
        }
        if allowStale && ttl > 0 {
            return .staleUseAndRevalidateAsync
        }
        return .expiredRevalidateSync
    }
}

/// Thread-safe session cache for disk application discovery, invalidated by TTL or
/// top-level directory `mtime`/existence changes.
public final class QuickAppDiskScanCache: @unchecked Sendable {
    public static let defaultTTLSeconds: TimeInterval = 60
    public static let shared = QuickAppDiskScanCache()

    private struct DirectoryStamp: Equatable {
        let path: String
        let exists: Bool
        let modificationDate: Date?
    }

    private struct CacheKey: Hashable {
        let paths: [String]
        let ownBundleIdentifier: String?
    }

    struct PreparedEntry: Sendable {
        let name: String
        let lowerName: String
        let path: String
        let bundleIdentifier: String?
        let parentDirectoryLabel: String
    }

    struct PreparedDiskSnapshot: Sendable {
        let sortedEntries: [PreparedEntry]
        let indexByPath: [String: Int]
        let nameCounts: [String: Int]
    }

    private struct Entry {
        let items: [QuickAppScanner.DiscoveredItem]
        let prepared: PreparedDiskSnapshot
        let stamps: [DirectoryStamp]
        let cachedAt: TimeInterval
    }

    private let ttlSeconds: TimeInterval
    private let now: @Sendable () -> TimeInterval
    private let lock = NSLock()
    private var entries: [CacheKey: Entry] = [:]

    public init(ttlSeconds: TimeInterval = defaultTTLSeconds,
                now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.ttlSeconds = max(0, ttlSeconds)
        self.now = now
    }

    public func invalidate() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }

    func items(for directories: [URL],
               ownBundleIdentifier: String?,
               loader: () -> [QuickAppScanner.DiscoveredItem]) -> [QuickAppScanner.DiscoveredItem] {
        resolveEntry(for: directories, ownBundleIdentifier: ownBundleIdentifier, loader: loader).items
    }

    func preparedSnapshot(for directories: [URL],
                          ownBundleIdentifier: String?,
                          loader: () -> [QuickAppScanner.DiscoveredItem]) -> PreparedDiskSnapshot {
        resolveEntry(for: directories, ownBundleIdentifier: ownBundleIdentifier, loader: loader).prepared
    }

    private func resolveEntry(for directories: [URL],
                              ownBundleIdentifier: String?,
                              loader: () -> [QuickAppScanner.DiscoveredItem]) -> Entry {
        let key = CacheKey(paths: directories.map { QuickAppScanner.fastStandardizePath($0.path) },
                           ownBundleIdentifier: ownBundleIdentifier)
        let currentNow = now()

        lock.lock()
        let existingEntry = entries[key]
        let withinTTL = existingEntry.map {
            TimedStampPolicy.isValid(validatedAt: $0.cachedAt, now: currentNow, ttl: ttlSeconds)
        } ?? false
        lock.unlock()

        let stampsBeforeLoad: [DirectoryStamp]
        if let existingEntry, withinTTL {
            let currentStamps = key.paths.map(Self.directoryStamp(atPath:))
            if existingEntry.stamps == currentStamps {
                return existingEntry
            }
            stampsBeforeLoad = currentStamps
        } else {
            stampsBeforeLoad = key.paths.map(Self.directoryStamp(atPath:))
        }

        let loaded = loader()
        let prepared = Self.buildPreparedSnapshot(from: loaded)
        let recordedAt = now()
        let entry = Entry(items: loaded, prepared: prepared, stamps: stampsBeforeLoad, cachedAt: recordedAt)

        lock.lock()
        entries[key] = entry
        lock.unlock()
        return entry
    }

    private static func buildPreparedSnapshot(from installed: [QuickAppScanner.DiscoveredItem]) -> PreparedDiskSnapshot {
        var dedupedByPath: [String: QuickAppScanner.DiscoveredItem] = [:]
        dedupedByPath.reserveCapacity(installed.count)
        for item in installed {
            dedupedByPath[item.path] = item
        }

        var entries: [PreparedEntry] = []
        entries.reserveCapacity(dedupedByPath.count)
        var nameCounts: [String: Int] = [:]
        nameCounts.reserveCapacity(dedupedByPath.count)

        for item in dedupedByPath.values {
            let lower = item.name.lowercased()
            nameCounts[lower, default: 0] += 1
            entries.append(PreparedEntry(
                name: item.name,
                lowerName: lower,
                path: item.path,
                bundleIdentifier: item.bundleIdentifier,
                parentDirectoryLabel: QuickAppScanner.displayParentDirectoryPath(forStandardizedFilePath: item.path)
            ))
        }

        entries.sort { a, b in
            let cmp = a.name.localizedStandardCompare(b.name)
            if cmp != .orderedSame {
                return cmp == .orderedAscending
            }
            return a.path < b.path
        }

        var indexByPath: [String: Int] = [:]
        indexByPath.reserveCapacity(entries.count)
        for (index, entry) in entries.enumerated() {
            indexByPath[entry.path] = index
        }
        return PreparedDiskSnapshot(sortedEntries: entries, indexByPath: indexByPath, nameCounts: nameCounts)
    }

    private static func directoryStamp(atPath path: String) -> DirectoryStamp {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else {
            return DirectoryStamp(path: path, exists: false, modificationDate: nil)
        }
        let modDate = attrs[.modificationDate] as? Date
        return DirectoryStamp(path: path, exists: true, modificationDate: modDate)
    }
}

/// Discovers, deduplicates, and sorts application candidates from running apps and on-disk paths.
public struct QuickAppScanner: Sendable {
    public var standardDirectories: [URL]
    public var diskCache: QuickAppDiskScanCache?
    public var runningApplicationsProvider: @Sendable (_ ownBundleIdentifier: String?) -> [DiscoveredItem]

    /// Creates a scanner with an injectable running-applications provider.
    /// The default empty provider is intended for unit tests only; production `RingApp` code
    /// must use `QuickAppScanner.live(...)` so running apps are populated.
    public init(standardDirectories: [URL] = QuickAppScanner.defaultDirectories,
                diskCache: QuickAppDiskScanCache? = .shared,
                runningApplicationsProvider: @escaping @Sendable (_ ownBundleIdentifier: String?) -> [DiscoveredItem] = { _ in [] }) {
        self.standardDirectories = standardDirectories
        self.diskCache = diskCache
        self.runningApplicationsProvider = runningApplicationsProvider
    }

    public static var defaultDirectories: [URL] {
        var dirs: [URL] = [URL(fileURLWithPath: "/Applications", isDirectory: true)]
        let userApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        dirs.append(userApps)
        return dirs
    }

    public struct DiscoveredItem: Equatable, Sendable {
        public var name: String
        public var path: String
        public var bundleIdentifier: String?
        public var isRunning: Bool

        public init(name: String, path: String, bundleIdentifier: String? = nil, isRunning: Bool = false) {
            self.name = name
            self.path = QuickAppScanner.fastStandardizePath(path)
            self.bundleIdentifier = bundleIdentifier
            self.isRunning = isRunning
        }
    }

    private static let standardizedHomePath: String = fastStandardizePath(
        FileManager.default.homeDirectoryForCurrentUser.path
    )

    /// Scans candidates by pulling running applications and reading disk directories.
    public func scan(running: [DiscoveredItem]? = nil,
                     fileManager: FileManager = .default) -> [QuickAppCandidate] {
        let runningItems = running ?? scanRunningApplications()
        if let diskCache {
            let normalizedOwnBundleID = Self.normalizedNonEmpty(Bundle.main.bundleIdentifier)
            let snapshot = diskCache.preparedSnapshot(
                for: standardDirectories,
                ownBundleIdentifier: normalizedOwnBundleID
            ) {
                enumerateDiskApplications(fileManager: fileManager, normalizedOwnBundleID: normalizedOwnBundleID)
            }
            return mergePrepared(running: runningItems, diskSnapshot: snapshot)
        }
        let normalizedOwnBundleID = Self.normalizedNonEmpty(Bundle.main.bundleIdentifier)
        let diskItems = enumerateDiskApplications(fileManager: fileManager, normalizedOwnBundleID: normalizedOwnBundleID)
        return processDiscovered(running: runningItems, installed: diskItems)
    }

    public func scanRunningApplications(
        ownBundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> [DiscoveredItem] {
        runningApplicationsProvider(Self.normalizedNonEmpty(ownBundleIdentifier))
    }

    public func scanDiskApplications(
        fileManager: FileManager = .default,
        ownBundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> [DiscoveredItem] {
        let normalizedOwnBundleID = Self.normalizedNonEmpty(ownBundleIdentifier)
        if let diskCache {
            return diskCache.items(for: standardDirectories, ownBundleIdentifier: normalizedOwnBundleID) {
                enumerateDiskApplications(fileManager: fileManager, normalizedOwnBundleID: normalizedOwnBundleID)
            }
        }
        return enumerateDiskApplications(fileManager: fileManager, normalizedOwnBundleID: normalizedOwnBundleID)
    }

    private func enumerateDiskApplications(
        fileManager: FileManager,
        normalizedOwnBundleID: String?
    ) -> [DiscoveredItem] {
        var appURLs: [URL] = []
        for dir in standardDirectories {
            guard fileManager.fileExists(atPath: dir.path) else { continue }
            guard let enumerator = fileManager.enumerator(at: dir,
                                                          includingPropertiesForKeys: [.localizedNameKey],
                                                          options: [.skipsPackageDescendants, .skipsHiddenFiles]) else {
                continue
            }

            while let fileURL = enumerator.nextObject() as? URL {
                if fileURL.pathExtension == "app" {
                    appURLs.append(fileURL)
                }
            }
        }
        guard !appURLs.isEmpty else { return [] }

        if appURLs.count < 4 {
            var items: [DiscoveredItem] = []
            items.reserveCapacity(appURLs.count)
            for fileURL in appURLs {
                if let item = Self.buildDiskItem(at: fileURL, fileManager: fileManager, normalizedOwnBundleID: normalizedOwnBundleID) {
                    items.append(item)
                }
            }
            return items
        }

        final class ConcurrentItemsBox: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [DiscoveredItem?]

            init(count: Int) {
                self.items = [DiscoveredItem?](repeating: nil, count: count)
            }

            func set(_ item: DiscoveredItem?, at index: Int) {
                lock.lock()
                items[index] = item
                lock.unlock()
            }

            func compact() -> [DiscoveredItem] {
                lock.lock()
                defer { lock.unlock() }
                return items.compactMap { $0 }
            }
        }

        let box = ConcurrentItemsBox(count: appURLs.count)
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = min(6, max(2, ProcessInfo.processInfo.activeProcessorCount))
        for index in appURLs.indices {
            let fileURL = appURLs[index]
            queue.addOperation {
                let workerFM = FileManager()
                let item = Self.buildDiskItem(at: fileURL, fileManager: workerFM, normalizedOwnBundleID: normalizedOwnBundleID)
                box.set(item, at: index)
            }
        }
        queue.waitUntilAllOperationsAreFinished()
        return box.compact()
    }

    private static func buildDiskItem(
        at fileURL: URL,
        fileManager: FileManager,
        normalizedOwnBundleID: String?
    ) -> DiscoveredItem? {
        let bundleID = readBundleIdentifier(at: fileURL)
        if let normalizedOwnBundleID,
           let candidateID = normalizedNonEmpty(bundleID),
           candidateID == normalizedOwnBundleID {
            return nil
        }
        let localizedName = (try? fileURL.resourceValues(forKeys: [.localizedNameKey]).localizedName)
        let name = (localizedName?.isEmpty == false) ? localizedName! : fileManager.displayName(atPath: fileURL.path)
        return DiscoveredItem(name: name,
                              path: fileURL.path,
                              bundleIdentifier: bundleID,
                              isRunning: false)
    }

    static func readBundleIdentifier(at appURL: URL) -> String? {
        let infoPlistURL = appURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist", isDirectory: false)
        if let data = try? Data(contentsOf: infoPlistURL),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
            return normalizedNonEmpty(plist["CFBundleIdentifier"] as? String)
        }
        return normalizedNonEmpty(Bundle(url: appURL)?.bundleIdentifier)
    }

    private static func normalizedNonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// Abbreviates a directory path by replacing the user home directory with "~" when applicable.
    public static func displayDirectoryPath(for url: URL) -> String {
        abbreviateHomePath(fastStandardizePath(url.path))
    }

    static func displayParentDirectoryPath(forStandardizedFilePath path: String) -> String {
        let parent: String
        if let lastSlash = path.lastIndex(of: "/"), lastSlash > path.startIndex {
            parent = String(path[..<lastSlash])
        } else if path.hasPrefix("/") {
            parent = "/"
        } else {
            parent = fastStandardizePath(URL(fileURLWithPath: path).deletingLastPathComponent().path)
        }
        return abbreviateHomePath(parent)
    }

    private static func abbreviateHomePath(_ path: String) -> String {
        let home = standardizedHomePath
        if path == home {
            return "~"
        } else if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private func mergePrepared(
        running: [DiscoveredItem],
        diskSnapshot: QuickAppDiskScanCache.PreparedDiskSnapshot
    ) -> [QuickAppCandidate] {
        let diskEntries = diskSnapshot.sortedEntries
        if running.isEmpty {
            return diskEntries.map { entry in
                let hasDuplicate = (diskSnapshot.nameCounts[entry.lowerName] ?? 0) > 1
                return QuickAppCandidate(
                    name: entry.name,
                    path: entry.path,
                    bundleIdentifier: entry.bundleIdentifier,
                    isRunning: false,
                    parentDirectoryName: hasDuplicate ? entry.parentDirectoryLabel : nil
                )
            }
        }

        var matchedDiskMask = [Bool](repeating: false, count: diskEntries.count)
        var nameCountsDelta: [String: Int] = [:]
        var runningIndexByPath: [String: Int] = [:]
        runningIndexByPath.reserveCapacity(running.count)

        struct RunningEntry {
            let name: String
            let lowerName: String
            let path: String
            let bundleIdentifier: String?
            let parentDirectoryLabel: String
        }
        var runningEntries: [RunningEntry] = []
        runningEntries.reserveCapacity(running.count)

        for item in running {
            let stdPath = Self.fastStandardizePath(item.path)
            if let existingIdx = runningIndexByPath[stdPath] {
                let previous = runningEntries[existingIdx]
                if item.name != previous.name {
                    let nextLower = item.name.lowercased()
                    if nextLower != previous.lowerName {
                        nameCountsDelta[previous.lowerName, default: 0] -= 1
                        nameCountsDelta[nextLower, default: 0] += 1
                    }
                    runningEntries[existingIdx] = RunningEntry(
                        name: item.name,
                        lowerName: nextLower,
                        path: stdPath,
                        bundleIdentifier: item.bundleIdentifier,
                        parentDirectoryLabel: previous.parentDirectoryLabel
                    )
                } else {
                    runningEntries[existingIdx] = RunningEntry(
                        name: item.name,
                        lowerName: previous.lowerName,
                        path: stdPath,
                        bundleIdentifier: item.bundleIdentifier,
                        parentDirectoryLabel: previous.parentDirectoryLabel
                    )
                }
                continue
            }

            if let diskIndex = diskSnapshot.indexByPath[stdPath] {
                matchedDiskMask[diskIndex] = true
                let diskEntry = diskEntries[diskIndex]
                let resolvedBID = item.bundleIdentifier ?? diskEntry.bundleIdentifier
                let lowerName: String
                if item.name == diskEntry.name {
                    lowerName = diskEntry.lowerName
                } else {
                    lowerName = item.name.lowercased()
                    if lowerName != diskEntry.lowerName {
                        nameCountsDelta[diskEntry.lowerName, default: 0] -= 1
                        nameCountsDelta[lowerName, default: 0] += 1
                    }
                }
                runningIndexByPath[stdPath] = runningEntries.count
                runningEntries.append(RunningEntry(
                    name: item.name,
                    lowerName: lowerName,
                    path: stdPath,
                    bundleIdentifier: resolvedBID,
                    parentDirectoryLabel: diskEntry.parentDirectoryLabel
                ))
            } else {
                let lowerName = item.name.lowercased()
                nameCountsDelta[lowerName, default: 0] += 1
                runningIndexByPath[stdPath] = runningEntries.count
                runningEntries.append(RunningEntry(
                    name: item.name,
                    lowerName: lowerName,
                    path: stdPath,
                    bundleIdentifier: item.bundleIdentifier,
                    parentDirectoryLabel: Self.displayParentDirectoryPath(forStandardizedFilePath: stdPath)
                ))
            }
        }

        if runningEntries.count > 1 {
            runningEntries.sort { a, b in
                let cmp = a.name.localizedStandardCompare(b.name)
                if cmp != .orderedSame {
                    return cmp == .orderedAscending
                }
                return a.path < b.path
            }
        }

        @inline(__always)
        func hasDuplicateName(_ lowerName: String) -> Bool {
            let base = diskSnapshot.nameCounts[lowerName] ?? 0
            let delta = nameCountsDelta.isEmpty ? 0 : (nameCountsDelta[lowerName] ?? 0)
            return base + delta > 1
        }

        var result: [QuickAppCandidate] = []
        result.reserveCapacity(runningEntries.count + diskEntries.count)
        for entry in runningEntries {
            result.append(QuickAppCandidate(
                name: entry.name,
                path: entry.path,
                bundleIdentifier: entry.bundleIdentifier,
                isRunning: true,
                parentDirectoryName: hasDuplicateName(entry.lowerName) ? entry.parentDirectoryLabel : nil
            ))
        }
        for (index, entry) in diskEntries.enumerated() where !matchedDiskMask[index] {
            result.append(QuickAppCandidate(
                name: entry.name,
                path: entry.path,
                bundleIdentifier: entry.bundleIdentifier,
                isRunning: false,
                parentDirectoryName: hasDuplicateName(entry.lowerName) ? entry.parentDirectoryLabel : nil
            ))
        }
        return result
    }

    /// Deduplicates by path, distinguishes duplicate names by setting parentDirectoryName,
    /// and orders running apps first, followed by alphabetical order.
    public func processDiscovered(running: [DiscoveredItem], installed: [DiscoveredItem]) -> [QuickAppCandidate] {
        var pathMap: [String: DiscoveredItem] = [:]
        pathMap.reserveCapacity(running.count + installed.count)

        // Running apps take precedence for `isRunning = true`
        for item in running {
            let stdPath = Self.fastStandardizePath(item.path)
            pathMap[stdPath] = DiscoveredItem(name: item.name,
                                              path: stdPath,
                                              bundleIdentifier: item.bundleIdentifier,
                                              isRunning: true)
        }

        // Add installed apps if not already present
        for item in installed {
            let stdPath = Self.fastStandardizePath(item.path)
            if var existing = pathMap[stdPath] {
                // If it was marked running, ensure bundleIdentifier and name are filled
                if existing.bundleIdentifier == nil {
                    existing.bundleIdentifier = item.bundleIdentifier
                }
                pathMap[stdPath] = existing
            } else {
                pathMap[stdPath] = DiscoveredItem(name: item.name,
                                                  path: stdPath,
                                                  bundleIdentifier: item.bundleIdentifier,
                                                  isRunning: false)
            }
        }

        // Count display names to detect collision
        var nameCounts: [String: Int] = [:]
        nameCounts.reserveCapacity(pathMap.count)
        for item in pathMap.values {
            let lower = item.name.lowercased()
            nameCounts[lower, default: 0] += 1
        }

        var candidates: [QuickAppCandidate] = []
        candidates.reserveCapacity(pathMap.count)
        for item in pathMap.values {
            let lower = item.name.lowercased()
            let hasDuplicate = (nameCounts[lower] ?? 0) > 1
            let parentDirName = hasDuplicate ? Self.displayParentDirectoryPath(forStandardizedFilePath: item.path) : nil

            candidates.append(QuickAppCandidate(name: item.name,
                                                path: item.path,
                                                bundleIdentifier: item.bundleIdentifier,
                                                isRunning: item.isRunning,
                                                parentDirectoryName: parentDirName))
        }

        // Sort: running apps first, then alphabetical by name
        return candidates.sorted { a, b in
            if a.isRunning != b.isRunning {
                return a.isRunning && !b.isRunning
            }
            let cmp = a.name.localizedStandardCompare(b.name)
            if cmp != .orderedSame {
                return cmp == .orderedAscending
            }
            return a.path < b.path
        }
    }

    static func fastStandardizePath(_ path: String) -> String {
        let utf8 = path.utf8
        guard let first = utf8.first, first == 0x2F else {
            return URL(fileURLWithPath: path).standardized.path
        }
        if utf8.count == 1 {
            return path
        }
        var prevWasSlash = false
        for byte in utf8 {
            if byte == 0x2F {
                if prevWasSlash {
                    return URL(fileURLWithPath: path).standardized.path
                }
                prevWasSlash = true
            } else if byte == 0x2E && prevWasSlash {
                return URL(fileURLWithPath: path).standardized.path
            } else {
                prevWasSlash = false
            }
        }
        if prevWasSlash {
            return URL(fileURLWithPath: path).standardized.path
        }
        return path
    }
}

/// Slot re-targeting and writing logic: locates the slot by UUID and writes back safely.
public enum SlotActionWriter {
    /// Re-locates the slot by `targetSlotID` in `config.slots` and updates its action.
    /// If the slot is no longer found, returns the config unchanged.
    public static func apply(action: SlotAction?,
                             toSlotID targetSlotID: UUID,
                             in config: LauncherConfiguration) -> LauncherConfiguration {
        var updated = config
        guard let index = updated.slots.firstIndex(where: { $0.id == targetSlotID }) else {
            return config
        }
        updated.slots[index].action = action
        return updated.normalized()
    }
}
