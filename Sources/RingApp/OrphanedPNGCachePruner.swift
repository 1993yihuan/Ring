import Foundation
import RingCore

/// Shared directory pruner for local PNG icon caches (custom icons and favicons).
/// Keeps directory enumeration, modification-date lookup, grace-period filtering,
/// and deletion logic in a single place.
enum OrphanedPNGCachePruner {
    static func prune(
        in directory: URL,
        referencedFileNames: Set<String>,
        now: Date = Date(),
        gracePeriodSeconds: TimeInterval = CustomIconCacheCleanupPolicy.defaultGracePeriodSeconds
    ) {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        var existingFiles: [(fileName: String, modifiedAt: Date?)] = []
        for url in entries {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            guard values?.isRegularFile != false else { continue }
            existingFiles.append((fileName: url.lastPathComponent, modifiedAt: values?.contentModificationDate))
        }
        let orphaned = CustomIconCacheCleanupPolicy.orphanedFileNames(
            existingFiles: existingFiles,
            referencedFileNames: referencedFileNames,
            now: now,
            gracePeriodSeconds: gracePeriodSeconds
        )
        for fileName in orphaned {
            try? fileManager.removeItem(at: directory.appendingPathComponent(fileName, isDirectory: false))
        }
    }
}
