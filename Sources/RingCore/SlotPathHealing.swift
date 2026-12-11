import Foundation

/// A single resolved reference replacement produced by path self-healing,
/// preserving user-customized display names and custom icons.
public enum HealedSlotReference: Equatable, Sendable {
    case app(original: AppReference, updated: AppReference)
    case file(original: FileReference, updated: FileReference)
}

/// Pure configuration transformer that applies healed app/file references across all
/// persisted slots (including hidden trailing slots, web preferred browsers, and folder items).
public enum SlotPathHealer {
    public static func applying(_ healed: HealedSlotReference,
                                in configuration: LauncherConfiguration) -> LauncherConfiguration {
        applying([healed], in: configuration)
    }

    public static func applying(_ healedList: [HealedSlotReference],
                                in configuration: LauncherConfiguration) -> LauncherConfiguration {
        guard !healedList.isEmpty else { return configuration }
        var updated = configuration
        var didModify = false

        for index in updated.slots.indices {
            guard let action = updated.slots[index].action else { continue }
            var currentAction = action
            for healed in healedList {
                if let nextAction = applying(healed, to: currentAction) {
                    currentAction = nextAction
                    didModify = true
                }
            }
            updated.slots[index].action = currentAction
        }

        return didModify ? updated.normalized() : configuration
    }

    private static func applying(_ healed: HealedSlotReference, to action: SlotAction) -> SlotAction? {
        switch action {
        case .app, .file, .webURL:
            guard let leaf = LeafSlotAction(slotAction: action),
                  let updatedLeaf = applying(healed, toLeaf: leaf) else {
                return nil
            }
            return updatedLeaf.asSlotAction

        case .folder(var folder):
            var folderChanged = false
            for itemIndex in folder.items.indices {
                if let updatedLeaf = applying(healed, toLeaf: folder.items[itemIndex].action) {
                    folder.items[itemIndex].action = updatedLeaf
                    folderChanged = true
                }
            }
            return folderChanged ? .folder(folder) : nil

        case .systemAction, .shortcut:
            return nil
        }
    }

    private static func applying(_ healed: HealedSlotReference, toLeaf leaf: LeafSlotAction) -> LeafSlotAction? {
        switch (leaf, healed) {
        case (.app(let app), .app(let original, let updated)):
            guard let replacement = mergedApp(app, matching: original, updated: updated) else {
                return nil
            }
            return .app(replacement)

        case (.webURL(var web), .app(let original, let updated)):
            guard let browser = web.preferredBrowser,
                  let replacement = mergedApp(browser, matching: original, updated: updated) else {
                return nil
            }
            web.preferredBrowser = replacement
            return .webURL(web)

        case (.file(let file), .file(let original, let updated)):
            guard let replacement = mergedFile(file, matching: original, updated: updated) else {
                return nil
            }
            return .file(replacement)

        default:
            return nil
        }
    }

    private static func mergedApp(_ current: AppReference,
                                  matching original: AppReference,
                                  updated: AppReference) -> AppReference? {
        guard current == original ||
                (current.path == original.path &&
                 current.bundleIdentifier == original.bundleIdentifier &&
                 current.bookmarkData == original.bookmarkData) else {
            return nil
        }
        let next = AppReference(
            bundleIdentifier: current.bundleIdentifier ?? updated.bundleIdentifier,
            displayName: current.displayName,
            path: updated.path,
            bookmarkData: updated.bookmarkData ?? current.bookmarkData
        )
        return next == current ? nil : next
    }

    private static func mergedFile(_ current: FileReference,
                                   matching original: FileReference,
                                   updated: FileReference) -> FileReference? {
        guard current == original ||
                (current.path == original.path &&
                 current.bookmarkData == original.bookmarkData) else {
            return nil
        }
        let next = FileReference(
            path: updated.path,
            displayName: current.displayName,
            isDirectory: updated.isDirectory,
            bookmarkData: updated.bookmarkData ?? current.bookmarkData,
            customIcon: current.customIcon
        )
        return next == current ? nil : next
    }
}
