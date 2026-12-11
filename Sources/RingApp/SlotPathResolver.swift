import AppKit
import Foundation
import RingCore

/// Single AppKit/Foundation resolution boundary for app and file slot references.
/// Uses `.withoutUI` and `.withoutMounting` exclusively so stale bookmarks never trigger
/// blocking UI prompts or network volume mounts.
enum SlotPathResolver {
    enum Resolution<Reference: Equatable>: Equatable {
        case resolved(reference: Reference, url: URL, didHeal: Bool)
        case missing
    }

    struct HealingResult: Equatable {
        let configuration: LauncherConfiguration
        let healed: Bool
        let brokenSlotIDs: Set<UUID>
    }

    static func makeBookmarkData(for url: URL) -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    static func enrichBookmarks(in action: SlotAction) -> SlotAction {
        switch action {
        case .app, .file, .webURL:
            guard let leaf = LeafSlotAction(slotAction: action) else { return action }
            return enrichBookmarks(in: leaf).asSlotAction
        case .folder(var folder):
            folder.items = folder.items.map { item in
                FolderItem(id: item.id, action: enrichBookmarks(in: item.action))
            }
            return .folder(folder)
        case .systemAction, .shortcut:
            return action
        }
    }

    static func enrichBookmarks(in leaf: LeafSlotAction) -> LeafSlotAction {
        switch leaf {
        case .app(var app):
            if app.bookmarkData == nil {
                app.bookmarkData = makeBookmarkData(for: URL(fileURLWithPath: app.path))
            }
            return .app(app)
        case .file(var file):
            if file.bookmarkData == nil {
                file.bookmarkData = makeBookmarkData(for: URL(fileURLWithPath: file.path))
            }
            return .file(file)
        case .webURL(var web):
            if var browser = web.preferredBrowser, browser.bookmarkData == nil {
                browser.bookmarkData = makeBookmarkData(for: URL(fileURLWithPath: browser.path))
                web.preferredBrowser = browser
            }
            return .webURL(web)
        case .systemAction, .shortcut:
            return leaf
        }
    }

    static func resolveApp(
        _ reference: AppReference,
        fileManager: FileManager = .default,
        appURLForBundleID: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    ) -> Resolution<AppReference> {
        let originalURL = URL(fileURLWithPath: reference.path)
        if isExistingAppBundle(at: originalURL, fileManager: fileManager) {
            return .resolved(reference: reference, url: originalURL, didHeal: false)
        }

        if let bookmarkData = reference.bookmarkData {
            var isStale = false
            if let resolvedURL = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withoutUI, .withoutMounting],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ),
               isExistingAppBundle(at: resolvedURL, fileManager: fileManager) {
                let standardizedPath = resolvedURL.standardizedFileURL.path
                let refreshedBookmark = (isStale || standardizedPath != reference.path)
                    ? (makeBookmarkData(for: resolvedURL) ?? bookmarkData)
                    : bookmarkData
                let bundleID = reference.bundleIdentifier ?? Bundle(url: resolvedURL)?.bundleIdentifier
                let updated = AppReference(
                    bundleIdentifier: bundleID,
                    displayName: reference.displayName,
                    path: standardizedPath,
                    bookmarkData: refreshedBookmark
                )
                return .resolved(reference: updated, url: resolvedURL, didHeal: updated != reference)
            }
        }

        if let rawBundleID = reference.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawBundleID.isEmpty,
           let fallbackURL = appURLForBundleID(rawBundleID),
           isExistingAppBundle(at: fallbackURL, fileManager: fileManager) {
            let standardizedPath = fallbackURL.standardizedFileURL.path
            let freshBookmark = makeBookmarkData(for: fallbackURL) ?? reference.bookmarkData
            let updated = AppReference(
                bundleIdentifier: rawBundleID,
                displayName: reference.displayName,
                path: standardizedPath,
                bookmarkData: freshBookmark
            )
            return .resolved(reference: updated, url: fallbackURL, didHeal: updated != reference)
        }

        return .missing
    }

    static func resolveFile(
        _ reference: FileReference,
        fileManager: FileManager = .default
    ) -> Resolution<FileReference> {
        let originalURL = URL(fileURLWithPath: reference.path)
        var originalIsDir: ObjCBool = false
        if fileManager.fileExists(atPath: originalURL.path, isDirectory: &originalIsDir) {
            return .resolved(reference: reference, url: originalURL, didHeal: false)
        }

        if let bookmarkData = reference.bookmarkData {
            var isStale = false
            if let resolvedURL = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withoutUI, .withoutMounting],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                var resolvedIsDir: ObjCBool = false
                if fileManager.fileExists(atPath: resolvedURL.path, isDirectory: &resolvedIsDir) {
                    let standardizedPath = resolvedURL.standardizedFileURL.path
                    let refreshedBookmark = (isStale || standardizedPath != reference.path)
                        ? (makeBookmarkData(for: resolvedURL) ?? bookmarkData)
                        : bookmarkData
                    let updated = FileReference(
                        path: standardizedPath,
                        displayName: reference.displayName,
                        isDirectory: resolvedIsDir.boolValue,
                        bookmarkData: refreshedBookmark,
                        customIcon: reference.customIcon
                    )
                    return .resolved(reference: updated, url: resolvedURL, didHeal: updated != reference)
                }
            }
        }

        return .missing
    }

    static func healConfiguration(
        _ configuration: LauncherConfiguration,
        fileManager: FileManager = .default,
        appURLForBundleID: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    ) -> HealingResult {
        var updated = configuration
        var healedAny = false
        var brokenSlotIDs = Set<UUID>()

        for index in updated.slots.indices {
            guard let action = updated.slots[index].action else { continue }
            switch action {
            case .app(let app):
                switch resolveApp(app, fileManager: fileManager, appURLForBundleID: appURLForBundleID) {
                case .resolved(let nextApp, _, let didHeal):
                    if didHeal {
                        updated.slots[index].action = .app(nextApp)
                        healedAny = true
                    }
                case .missing:
                    brokenSlotIDs.insert(updated.slots[index].id)
                }

            case .file(let file):
                switch resolveFile(file, fileManager: fileManager) {
                case .resolved(let nextFile, _, let didHeal):
                    if didHeal {
                        updated.slots[index].action = .file(nextFile)
                        healedAny = true
                    }
                case .missing:
                    brokenSlotIDs.insert(updated.slots[index].id)
                }

            case .webURL(var web):
                if let browser = web.preferredBrowser {
                    switch resolveApp(browser, fileManager: fileManager, appURLForBundleID: appURLForBundleID) {
                    case .resolved(let nextBrowser, _, let didHeal):
                        if didHeal {
                            web.preferredBrowser = nextBrowser
                            updated.slots[index].action = .webURL(web)
                            healedAny = true
                        }
                    case .missing:
                        brokenSlotIDs.insert(updated.slots[index].id)
                    }
                }

            case .folder(var folder):
                var folderHealed = false
                var folderBroken = false
                for itemIndex in folder.items.indices {
                    switch folder.items[itemIndex].action {
                    case .app(let app):
                        switch resolveApp(app, fileManager: fileManager, appURLForBundleID: appURLForBundleID) {
                        case .resolved(let nextApp, _, let didHeal):
                            if didHeal {
                                folder.items[itemIndex].action = .app(nextApp)
                                folderHealed = true
                            }
                        case .missing:
                            folderBroken = true
                        }
                    case .file(let file):
                        switch resolveFile(file, fileManager: fileManager) {
                        case .resolved(let nextFile, _, let didHeal):
                            if didHeal {
                                folder.items[itemIndex].action = .file(nextFile)
                                folderHealed = true
                            }
                        case .missing:
                            folderBroken = true
                        }
                    case .webURL(var web):
                        if let browser = web.preferredBrowser {
                            switch resolveApp(browser, fileManager: fileManager, appURLForBundleID: appURLForBundleID) {
                            case .resolved(let nextBrowser, _, let didHeal):
                                if didHeal {
                                    web.preferredBrowser = nextBrowser
                                    folder.items[itemIndex].action = .webURL(web)
                                    folderHealed = true
                                }
                            case .missing:
                                folderBroken = true
                            }
                        }
                    case .systemAction, .shortcut:
                        break
                    }
                }
                if folderHealed {
                    updated.slots[index].action = .folder(folder)
                    healedAny = true
                }
                if folderBroken {
                    brokenSlotIDs.insert(updated.slots[index].id)
                }

            case .systemAction, .shortcut:
                break
            }
        }

        let finalConfig = healedAny ? updated.normalized() : configuration
        return HealingResult(configuration: finalConfig, healed: healedAny, brokenSlotIDs: brokenSlotIDs)
    }

    private static func isExistingAppBundle(at url: URL, fileManager: FileManager) -> Bool {
        guard url.pathExtension.lowercased() == "app" else { return false }
        var isDir: ObjCBool = false
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }
}
