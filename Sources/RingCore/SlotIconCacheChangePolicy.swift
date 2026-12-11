import Foundation

/// Result of comparing two configurations to decide what icon cache work is needed.
public struct SlotIconCacheUpdatePlan: Sendable, Equatable {
    public let shouldInvalidateAll: Bool
    public let slotsToPrewarm: [Slot]

    public init(shouldInvalidateAll: Bool, slotsToPrewarm: [Slot]) {
        self.shouldInvalidateAll = shouldInvalidateAll
        self.slotsToPrewarm = slotsToPrewarm
    }

    public var needsPrewarm: Bool {
        !slotsToPrewarm.isEmpty
    }
}

/// Determines the minimal icon cache action on configuration updates.
/// Non-slot toggles (haptics, center label, menu bar icon, entrance duration, etc.)
/// neither invalidate caches nor re-prewarm; slot updates prewarm only changed slots.
public enum SlotIconCacheChangePolicy {
    public static func plan(previous: LauncherConfiguration, next: LauncherConfiguration) -> SlotIconCacheUpdatePlan {
        let prevVisible = previous.normalized().visibleSlots
        let nextVisible = next.normalized().visibleSlots
        let prevActionsByID = Dictionary(
            prevVisible.compactMap { slot in slot.action.map { (slot.id, $0) } },
            uniquingKeysWith: { _, latest in latest }
        )

        var changedSlots: [Slot] = []
        for slot in nextVisible {
            guard let nextAction = slot.action else { continue }
            if prevActionsByID[slot.id] != nextAction {
                changedSlots.append(slot)
            }
        }
        return SlotIconCacheUpdatePlan(shouldInvalidateAll: false, slotsToPrewarm: changedSlots)
    }
}

/// Pure policy for collecting referenced favicon filenames across all persisted slots
/// (including hidden trailing slots and folder items) and identifying orphaned PNGs to prune.
public enum FaviconCacheCleanupPolicy {
    public static let defaultGracePeriodSeconds: TimeInterval = 60

    public static func referencedFileNames(in configuration: LauncherConfiguration) -> Set<String> {
        var names = Set<String>()
        for slot in configuration.slots {
            guard let action = slot.action else { continue }
            collectReferencedFileNames(from: action, into: &names)
        }
        return names
    }

    private static func collectReferencedFileNames(from action: SlotAction, into names: inout Set<String>) {
        switch action {
        case .webURL(let web):
            if let fileName = validFileName(web.cachedIconFileName) {
                names.insert(fileName)
            }
        case .folder(let folder):
            for item in folder.items {
                if case .webURL(let web) = item.action,
                   let fileName = validFileName(web.cachedIconFileName) {
                    names.insert(fileName)
                }
            }
        case .app, .file, .systemAction, .shortcut:
            break
        }
    }

    private static func validFileName(_ fileName: String?) -> String? {
        guard let fileName,
              CustomIconCacheCleanupPolicy.isValidCacheFileName(fileName) else {
            return nil
        }
        return fileName
    }

    public static func orphanedFileNames(
        existingFiles: [(fileName: String, modifiedAt: Date?)],
        referencedFileNames: Set<String>,
        now: Date,
        gracePeriodSeconds: TimeInterval = defaultGracePeriodSeconds
    ) -> [String] {
        CustomIconCacheCleanupPolicy.orphanedFileNames(
            existingFiles: existingFiles,
            referencedFileNames: referencedFileNames,
            now: now,
            gracePeriodSeconds: gracePeriodSeconds
        )
    }
}

/// Pure policy for collecting referenced custom-icon PNG filenames across all persisted slots
/// (including hidden trailing slots and folder items) and identifying orphaned PNGs to prune.
public enum CustomIconCacheCleanupPolicy {
    public static let defaultGracePeriodSeconds: TimeInterval = 60

    public static func referencedFileNames(in configuration: LauncherConfiguration) -> Set<String> {
        var names = Set<String>()
        for slot in configuration.slots {
            guard let action = slot.action else { continue }
            collectReferencedFileNames(from: action, into: &names)
        }
        return names
    }

    private static func collectReferencedFileNames(from action: SlotAction, into names: inout Set<String>) {
        switch action {
        case .webURL(let web):
            insertCustomImageFileName(from: web.customIcon, into: &names)
        case .file(let file):
            insertCustomImageFileName(from: file.customIcon, into: &names)
        case .folder(let folder):
            insertCustomImageFileName(from: folder.customIcon, into: &names)
            for item in folder.items {
                switch item.action {
                case .webURL(let web):
                    insertCustomImageFileName(from: web.customIcon, into: &names)
                case .file(let file):
                    insertCustomImageFileName(from: file.customIcon, into: &names)
                case .shortcut(let shortcut):
                    insertCustomImageFileName(from: shortcut.customIcon, into: &names)
                case .app, .systemAction:
                    break
                }
            }
        case .shortcut(let shortcut):
            insertCustomImageFileName(from: shortcut.customIcon, into: &names)
        case .app, .systemAction:
            break
        }
    }

    private static func insertCustomImageFileName(from customIcon: CustomSlotIcon?, into names: inout Set<String>) {
        if case .image(let fileName) = customIcon,
           CustomSlotIcon.isValidImageFileName(fileName) {
            names.insert(fileName)
        }
    }

    fileprivate static func isValidCacheFileName(_ fileName: String) -> Bool {
        !fileName.isEmpty && !fileName.contains("/") && !fileName.contains("..")
    }

    public static func orphanedFileNames(
        existingFiles: [(fileName: String, modifiedAt: Date?)],
        referencedFileNames: Set<String>,
        now: Date,
        gracePeriodSeconds: TimeInterval = defaultGracePeriodSeconds
    ) -> [String] {
        var orphaned: [String] = []
        for entry in existingFiles {
            guard entry.fileName.lowercased().hasSuffix(".png"),
                  !referencedFileNames.contains(entry.fileName),
                  let modifiedAt = entry.modifiedAt,
                  now.timeIntervalSince(modifiedAt) >= gracePeriodSeconds else {
                continue
            }
            orphaned.append(entry.fileName)
        }
        return orphaned
    }
}
