import AppKit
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

/// Shared TTL validity check for short-lived filesystem stamp caches (`SlotIconProvider`,
/// `QuickAppDiskScanCache`) so repeated checks within `ttl` avoid redundant `stat()` calls.
public enum TimedStampPolicy: Sendable {
    public static func isValid(validatedAt: TimeInterval,
                               now: TimeInterval,
                               ttl: TimeInterval) -> Bool {
        ttl > 0 && now >= validatedAt && (now - validatedAt) < ttl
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

    private struct Entry {
        let items: [QuickAppScanner.DiscoveredItem]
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
        let key = CacheKey(paths: directories.map { $0.standardizedFileURL.path },
                           ownBundleIdentifier: ownBundleIdentifier)
        let currentStamps = key.paths.map(Self.directoryStamp(atPath:))
        let currentNow = now()

        lock.lock()
        if let entry = entries[key],
           TimedStampPolicy.isValid(validatedAt: entry.cachedAt, now: currentNow, ttl: ttlSeconds),
           entry.stamps == currentStamps {
            let items = entry.items
            lock.unlock()
            return items
        }
        lock.unlock()

        let loaded = loader()
        let freshStamps = key.paths.map(Self.directoryStamp(atPath:))
        let recordedAt = now()

        lock.lock()
        entries[key] = Entry(items: loaded, stamps: freshStamps, cachedAt: recordedAt)
        lock.unlock()
        return loaded
    }

    private static func directoryStamp(atPath path: String) -> DirectoryStamp {
        guard FileManager.default.fileExists(atPath: path) else {
            return DirectoryStamp(path: path, exists: false, modificationDate: nil)
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        let modDate = attrs?[.modificationDate] as? Date
        return DirectoryStamp(path: path, exists: true, modificationDate: modDate)
    }
}

/// Discovers, deduplicates, and sorts application candidates from running apps and on-disk paths.
public struct QuickAppScanner: Sendable {
    public var standardDirectories: [URL]
    public var diskCache: QuickAppDiskScanCache?

    public init(standardDirectories: [URL] = QuickAppScanner.defaultDirectories,
                diskCache: QuickAppDiskScanCache? = .shared) {
        self.standardDirectories = standardDirectories
        self.diskCache = diskCache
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
            self.path = URL(fileURLWithPath: path).standardized.path
            self.bundleIdentifier = bundleIdentifier
            self.isRunning = isRunning
        }
    }

    /// Scans candidates by pulling running applications and reading disk directories.
    public func scan(running: [DiscoveredItem]? = nil,
                     fileManager: FileManager = .default) -> [QuickAppCandidate] {
        let runningItems = running ?? scanRunningApplications()
        let diskItems = scanDiskApplications(fileManager: fileManager)
        return processDiscovered(running: runningItems, installed: diskItems)
    }

    public func scanRunningApplications(
        ownProcessIdentifier: Int32 = ProcessInfo.processInfo.processIdentifier,
        ownBundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> [DiscoveredItem] {
        var items: [DiscoveredItem] = []
        let normalizedOwnBundleID = Self.normalizedNonEmpty(ownBundleIdentifier)
        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                  app.processIdentifier != ownProcessIdentifier,
                  let bundleURL = app.bundleURL,
                  bundleURL.pathExtension == "app" else { continue }
            if let normalizedOwnBundleID,
               let appBundleID = Self.normalizedNonEmpty(app.bundleIdentifier),
               appBundleID == normalizedOwnBundleID {
                continue
            }
            let name = app.localizedName ?? FileManager.default.displayName(atPath: bundleURL.path)
            items.append(DiscoveredItem(name: name,
                                       path: bundleURL.path,
                                       bundleIdentifier: app.bundleIdentifier,
                                       isRunning: true))
        }
        return items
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
        var items: [DiscoveredItem] = []
        for dir in standardDirectories {
            guard fileManager.fileExists(atPath: dir.path) else { continue }
            guard let enumerator = fileManager.enumerator(at: dir,
                                                          includingPropertiesForKeys: [.isDirectoryKey],
                                                          options: [.skipsPackageDescendants, .skipsHiddenFiles]) else {
                continue
            }

            while let fileURL = enumerator.nextObject() as? URL {
                if fileURL.pathExtension == "app" {
                    let bundle = Bundle(url: fileURL)
                    let bundleID = bundle?.bundleIdentifier
                    if let normalizedOwnBundleID,
                       let candidateID = Self.normalizedNonEmpty(bundleID),
                       candidateID == normalizedOwnBundleID {
                        continue
                    }
                    let name = fileManager.displayName(atPath: fileURL.path)
                    items.append(DiscoveredItem(name: name,
                                               path: fileURL.path,
                                               bundleIdentifier: bundleID,
                                               isRunning: false))
                }
            }
        }
        return items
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
        let path = url.standardized.path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardized.path
        if path == home {
            return "~"
        } else if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    /// Deduplicates by path, distinguishes duplicate names by setting parentDirectoryName,
    /// and orders running apps first, followed by alphabetical order.
    public func processDiscovered(running: [DiscoveredItem], installed: [DiscoveredItem]) -> [QuickAppCandidate] {
        var pathMap: [String: DiscoveredItem] = [:]

        // Running apps take precedence for `isRunning = true`
        for item in running {
            let stdPath = standardize(item.path)
            pathMap[stdPath] = DiscoveredItem(name: item.name,
                                              path: stdPath,
                                              bundleIdentifier: item.bundleIdentifier,
                                              isRunning: true)
        }

        // Add installed apps if not already present
        for item in installed {
            let stdPath = standardize(item.path)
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
        for item in pathMap.values {
            let lower = item.name.lowercased()
            nameCounts[lower, default: 0] += 1
        }

        var candidates: [QuickAppCandidate] = []
        for item in pathMap.values {
            let lower = item.name.lowercased()
            let hasDuplicate = (nameCounts[lower] ?? 0) > 1
            let parentDirName: String?
            if hasDuplicate {
                let url = URL(fileURLWithPath: item.path)
                let parentURL = url.deletingLastPathComponent()
                parentDirName = QuickAppScanner.displayDirectoryPath(for: parentURL)
            } else {
                parentDirName = nil
            }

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

    private func standardize(_ path: String) -> String {
        URL(fileURLWithPath: path).standardized.path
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

/// Hit tester for the static ring preview to detect clicks on empty slots with proper coordinate transformation.
public enum QuickAppPreviewHitTester {
    public static func emptySlotIndex(at localPoint: CGPoint,
                                      squareFrame: CGRect,
                                      geometry: RingGeometry,
                                      slots: [Slot]) -> Int? {
        guard squareFrame.width > 0, squareFrame.contains(localPoint) else { return nil }
        let pointInRing = CGPoint(x: localPoint.x - squareFrame.origin.x,
                                  y: localPoint.y - squareFrame.origin.y)
        for (index, frame) in geometry.iconFrames.enumerated() {
            if frame.contains(pointInRing) {
                if slots.indices.contains(index) && !slots[index].isFilled {
                    return index
                }
                return nil
            }
        }
        return nil
    }
}

/// Manages keyboard selection navigation (Up, Down, boundary clamping, Return selection).
public struct QuickAppSelectionState: Equatable, Sendable {
    public var selectedIndex: Int

    public init(selectedIndex: Int = 0) {
        self.selectedIndex = selectedIndex
    }

    public mutating func moveDown(count: Int) {
        guard count > 0 else {
            selectedIndex = 0
            return
        }
        selectedIndex = min(selectedIndex + 1, count - 1)
    }

    public mutating func moveUp(count: Int) {
        guard count > 0 else {
            selectedIndex = 0
            return
        }
        selectedIndex = max(selectedIndex - 1, 0)
    }

    public func currentCandidate(in candidates: [QuickAppCandidate]) -> QuickAppCandidate? {
        guard candidates.indices.contains(selectedIndex) else { return nil }
        return candidates[selectedIndex]
    }
}
