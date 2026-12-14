import AppKit
import XCTest
@testable import RingApp
@testable import RingCore

@MainActor
final class SlotPathResolverTests: XCTestCase {
    func testRenamedAndMovedFileAndDirectoryHealViaBookmarkAndPersistToStore() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let originalFile = scratch.appendingPathComponent("draft.txt", isDirectory: false)
        try Data("hello".utf8).write(to: originalFile)
        let fileBookmark = try XCTUnwrap(SlotPathResolver.makeBookmarkData(for: originalFile))

        let originalDir = scratch.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: originalDir, withIntermediateDirectories: true)
        let dirBookmark = try XCTUnwrap(SlotPathResolver.makeBookmarkData(for: originalDir))

        let movedDir = scratch.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: movedDir, withIntermediateDirectories: true)
        let renamedFile = movedDir.appendingPathComponent("final.txt", isDirectory: false)
        let renamedDir = movedDir.appendingPathComponent("Workspaces", isDirectory: true)
        try FileManager.default.moveItem(at: originalFile, to: renamedFile)
        try FileManager.default.moveItem(at: originalDir, to: renamedDir)

        var config = LauncherConfiguration.empty(visibleSlotCount: 4)
        config.slots[0].action = .file(FileReference(
            path: originalFile.path,
            displayName: "草稿本",
            isDirectory: false,
            bookmarkData: fileBookmark,
            customIcon: .symbol(name: "doc.text.fill", color: .blue)
        ))
        config.slots[1].action = .folder(SlotFolder(
            name: "常用目录",
            items: [
                FolderItem(action: .file(FileReference(
                    path: originalDir.path,
                    displayName: "项目空间",
                    isDirectory: true,
                    bookmarkData: dirBookmark
                )))
            ]
        ))

        let store = SlotStore(directory: scratch.appendingPathComponent("store", isDirectory: true))
        try store.save(config)

        let result = SlotPathResolver.healConfiguration(try store.load())
        XCTAssertTrue(result.healed)
        XCTAssertTrue(result.brokenSlotIDs.isEmpty)

        if case .file(let healedFile)? = result.configuration.slots[0].action {
            XCTAssertEqual(healedFile.path, renamedFile.standardizedFileURL.path)
            XCTAssertEqual(healedFile.displayName, "草稿本")
            XCTAssertFalse(healedFile.isDirectory)
            XCTAssertEqual(healedFile.customIcon, .symbol(name: "doc.text.fill", color: .blue))
            XCTAssertNotNil(healedFile.bookmarkData)
        } else {
            XCTFail("Expected healed file in slot 0")
        }

        if case .folder(let folder)? = result.configuration.slots[1].action,
           case .file(let healedChild) = folder.items[0].action {
            XCTAssertEqual(healedChild.path, renamedDir.standardizedFileURL.path)
            XCTAssertEqual(healedChild.displayName, "项目空间")
            XCTAssertTrue(healedChild.isDirectory)
        } else {
            XCTFail("Expected healed directory inside folder")
        }

        // Persist healed configuration and confirm a second pass is already clean (no-op).
        try store.save(result.configuration)
        let secondPass = SlotPathResolver.healConfiguration(try store.load())
        XCTAssertFalse(secondPass.healed)
        XCTAssertTrue(secondPass.brokenSlotIDs.isEmpty)
    }

    func testMovedAppBundleHealsViaBookmarkAndBundleIdentifierFallback() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let oldApp = scratch.appendingPathComponent("Alpha.app", isDirectory: true)
        try makeStubAppBundle(at: oldApp, bundleIdentifier: "com.test.ring.alpha")
        let bookmark = try XCTUnwrap(SlotPathResolver.makeBookmarkData(for: oldApp))

        let movedApp = scratch.appendingPathComponent("Utilities/AlphaMoved.app", isDirectory: true)
        try FileManager.default.createDirectory(at: movedApp.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: oldApp, to: movedApp)

        // 1. Bookmark resolution heals moved .app and preserves custom displayName
        let refWithBookmark = AppReference(
            bundleIdentifier: "com.test.ring.alpha",
            displayName: "我的 Alpha",
            path: oldApp.path,
            bookmarkData: bookmark
        )
        let resolvedViaBookmark = SlotPathResolver.resolveApp(refWithBookmark, appURLForBundleID: { _ in nil })
        guard case .resolved(let healedByBookmark, let resolvedURL, let didHealBookmark) = resolvedViaBookmark else {
            return XCTFail("Expected app to resolve via bookmark")
        }
        XCTAssertTrue(didHealBookmark)
        XCTAssertEqual(resolvedURL.standardizedFileURL.path, movedApp.standardizedFileURL.path)
        XCTAssertEqual(healedByBookmark.path, movedApp.standardizedFileURL.path)
        XCTAssertEqual(healedByBookmark.displayName, "我的 Alpha")

        // 2. When bookmark is absent/invalid, bundleIdentifier fallback resolves moved app
        let refWithoutBookmark = AppReference(
            bundleIdentifier: "com.test.ring.alpha",
            displayName: "我的 Alpha",
            path: oldApp.path,
            bookmarkData: Data("corrupt-bookmark".utf8)
        )
        let resolvedViaBundleID = SlotPathResolver.resolveApp(
            refWithoutBookmark,
            appURLForBundleID: { bundleID in
                bundleID == "com.test.ring.alpha" ? movedApp : nil
            }
        )
        guard case .resolved(let healedByBundle, _, let didHealBundle) = resolvedViaBundleID else {
            return XCTFail("Expected app to resolve via bundle identifier fallback")
        }
        XCTAssertTrue(didHealBundle)
        XCTAssertEqual(healedByBundle.path, movedApp.standardizedFileURL.path)
        XCTAssertNotNil(healedByBundle.bookmarkData)
        XCTAssertNotEqual(healedByBundle.bookmarkData, Data("corrupt-bookmark".utf8))
    }

    func testMissingTargetsPopulateBrokenSlotIDsAndRenderBadgeWithoutBlockingHits() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let validFile = scratch.appendingPathComponent("ok.txt")
        try Data("ok".utf8).write(to: validFile)

        var config = LauncherConfiguration.empty(visibleSlotCount: 6)
        config.slots[0].action = .app(AppReference(
            bundleIdentifier: "com.test.nonexistent",
            displayName: "MissingApp",
            path: scratch.appendingPathComponent("Missing.app").path
        ))
        config.slots[1].action = .file(FileReference(
            path: scratch.appendingPathComponent("missing.txt").path,
            displayName: "MissingFile",
            isDirectory: false
        ))
        config.slots[2].action = .webURL(WebURLReference(
            urlString: "https://example.com",
            displayName: "Web",
            preferredBrowser: AppReference(
                bundleIdentifier: "com.test.missing.browser",
                displayName: "MissingBrowser",
                path: scratch.appendingPathComponent("MissingBrowser.app").path
            )
        ))
        config.slots[3].action = .folder(SlotFolder(
            name: "FolderWithBrokenChild",
            items: [
                FolderItem(action: .file(FileReference(
                    path: scratch.appendingPathComponent("missing-child.txt").path,
                    displayName: "BrokenChild",
                    isDirectory: false
                )))
            ]
        ))
        config.slots[4].action = .file(FileReference(
            path: validFile.path,
            displayName: "ValidFile",
            isDirectory: false
        ))

        let result = SlotPathResolver.healConfiguration(config, appURLForBundleID: { _ in nil })
        XCTAssertFalse(result.healed)
        XCTAssertEqual(
            result.brokenSlotIDs,
            Set([config.slots[0].id, config.slots[1].id, config.slots[2].id, config.slots[3].id])
        )

        // Preview host renders broken badges for broken slots without disrupting hit-testing
        let hostView = RingPreviewHostView(frame: NSRect(x: 0, y: 0, width: HTMLSpecs.ringDiameter, height: HTMLSpecs.ringDiameter))
        hostView.iconProvider = SlotIconProvider(dataDirectory: scratch)
        hostView.update(slots: result.configuration.visibleSlots, brokenSlotIDs: result.brokenSlotIDs)
        hostView.layoutSubtreeIfNeeded()
        XCTAssertEqual(hostView.brokenBadgeCountForTesting, 4)

        let slot0Point = hostView.pointForSlot(at: 0)
        XCTAssertEqual(hostView.slotIndex(at: slot0Point), 0)
        XCTAssertTrue(hostView.isPointOverOccupiedSlot(slot0Point))

        // Clearing brokenSlotIDs removes the badges
        hostView.update(slots: result.configuration.visibleSlots, brokenSlotIDs: [])
        hostView.layoutSubtreeIfNeeded()
        XCTAssertEqual(hostView.brokenBadgeCountForTesting, 0)
    }

    func testSettingsModelAssignActionEnrichesBookmarkDataAndLauncherReportsMissingGracefully() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let targetFile = scratch.appendingPathComponent("note.txt")
        try Data("hi".utf8).write(to: targetFile)

        let store = SlotStore(directory: scratch.appendingPathComponent("store", isDirectory: true))
        let initialConfig = LauncherConfiguration.empty(visibleSlotCount: 4)
        let model = SettingsModel(config: initialConfig, store: store)
        let slotID = initialConfig.slots[0].id

        model.assignAction(
            .file(FileReference(path: targetFile.path, displayName: "Note", isDirectory: false, bookmarkData: nil)),
            toSlotID: slotID
        )
        if case .file(let stored)? = try store.load().slots[0].action {
            XCTAssertNotNil(stored.bookmarkData)
        } else {
            XCTFail("Expected enriched bookmarkData in stored file slot")
        }

        // Verify launcher reports missing errors cleanly without crashing or UI blocking
        let launcher = Launcher()
        let appExp = expectation(description: "missing app")
        launcher.openApp(AppReference(bundleIdentifier: nil, displayName: "Ghost", path: scratch.appendingPathComponent("Ghost.app").path)) { error in
            XCTAssertNotNil(error)
            appExp.fulfill()
        }
        let fileExp = expectation(description: "missing file")
        launcher.openFile(FileReference(path: scratch.appendingPathComponent("ghost.txt").path, displayName: "Ghost", isDirectory: false)) { error in
            XCTAssertNotNil(error)
            fileExp.fulfill()
        }
        wait(for: [appExp, fileExp], timeout: 2.0)
    }

    func testHealConfigurationSymmetryBetweenTopLevelSlotsAndFolderItems() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let movedDir = scratch.appendingPathComponent("Moved", isDirectory: true)
        try FileManager.default.createDirectory(at: movedDir, withIntermediateDirectories: true)

        // 1. Moved app bundles (bookmark heal + bundleID fallback) & moved preferred browser
        let topAppOld = scratch.appendingPathComponent("TopApp.app", isDirectory: true)
        try makeStubAppBundle(at: topAppOld, bundleIdentifier: "com.test.ring.topapp")
        let topAppBookmark = try XCTUnwrap(SlotPathResolver.makeBookmarkData(for: topAppOld))
        let topAppMoved = movedDir.appendingPathComponent("TopAppMoved.app", isDirectory: true)
        try FileManager.default.moveItem(at: topAppOld, to: topAppMoved)

        let childAppOld = scratch.appendingPathComponent("ChildApp.app", isDirectory: true)
        try makeStubAppBundle(at: childAppOld, bundleIdentifier: "com.test.ring.childapp")
        let childAppMoved = movedDir.appendingPathComponent("ChildAppMoved.app", isDirectory: true)
        try FileManager.default.moveItem(at: childAppOld, to: childAppMoved)

        let browserOld = scratch.appendingPathComponent("CustomBrowser.app", isDirectory: true)
        try makeStubAppBundle(at: browserOld, bundleIdentifier: "com.test.ring.browser")
        let browserBookmark = try XCTUnwrap(SlotPathResolver.makeBookmarkData(for: browserOld))
        let browserMoved = movedDir.appendingPathComponent("CustomBrowserMoved.app", isDirectory: true)
        try FileManager.default.moveItem(at: browserOld, to: browserMoved)

        // 2. Moved files for top-level and folder child
        let topFileOld = scratch.appendingPathComponent("top.txt", isDirectory: false)
        try Data("top".utf8).write(to: topFileOld)
        let topFileBookmark = try XCTUnwrap(SlotPathResolver.makeBookmarkData(for: topFileOld))
        let topFileMoved = movedDir.appendingPathComponent("top-moved.txt", isDirectory: false)
        try FileManager.default.moveItem(at: topFileOld, to: topFileMoved)

        let childFileOld = scratch.appendingPathComponent("child.txt", isDirectory: false)
        try Data("child".utf8).write(to: childFileOld)
        let childFileBookmark = try XCTUnwrap(SlotPathResolver.makeBookmarkData(for: childFileOld))
        let childFileMoved = movedDir.appendingPathComponent("child-moved.txt", isDirectory: false)
        try FileManager.default.moveItem(at: childFileOld, to: childFileMoved)

        let staleBrowserRef = AppReference(
            bundleIdentifier: "com.test.ring.browser",
            displayName: "CustomBrowser",
            path: browserOld.path,
            bookmarkData: browserBookmark
        )

        // Part A: Healing symmetry (top-level .app/.file/.webURL vs folder containing all three + unaffected leaf types)
        var healConfig = LauncherConfiguration.empty(visibleSlotCount: 6)
        healConfig.slots[0].action = .app(AppReference(
            bundleIdentifier: "com.test.ring.topapp",
            displayName: "Top Custom",
            path: topAppOld.path,
            bookmarkData: topAppBookmark
        ))
        healConfig.slots[1].action = .file(FileReference(
            path: topFileOld.path,
            displayName: "Top Doc",
            isDirectory: false,
            bookmarkData: topFileBookmark
        ))
        healConfig.slots[2].action = .webURL(WebURLReference(
            urlString: "https://example.com/top",
            displayName: "Top Web",
            preferredBrowser: staleBrowserRef
        ))
        healConfig.slots[3].action = .folder(SlotFolder(
            name: "HealedFolder",
            items: [
                FolderItem(action: .app(AppReference(
                    bundleIdentifier: "com.test.ring.childapp",
                    displayName: "Child Custom",
                    path: childAppOld.path,
                    bookmarkData: nil
                ))),
                FolderItem(action: .file(FileReference(
                    path: childFileOld.path,
                    displayName: "Child Doc",
                    isDirectory: false,
                    bookmarkData: childFileBookmark
                ))),
                FolderItem(action: .webURL(WebURLReference(
                    urlString: "https://example.com/child",
                    displayName: "Child Web",
                    preferredBrowser: staleBrowserRef
                ))),
                FolderItem(action: .webURL(WebURLReference(
                    urlString: "https://example.com/default",
                    displayName: "Default Web",
                    preferredBrowser: nil
                ))),
                FolderItem(action: .systemAction(.toggleMute)),
                FolderItem(action: .shortcut(ShortcutReference(shortcutName: "Morning")))
            ]
        ))
        healConfig.slots[4].action = .systemAction(.lockScreen)
        healConfig.slots[5].action = .shortcut(ShortcutReference(shortcutName: "Evening"))

        let healResult = SlotPathResolver.healConfiguration(
            healConfig,
            appURLForBundleID: { bundleID in
                bundleID == "com.test.ring.childapp" ? childAppMoved : nil
            }
        )
        XCTAssertTrue(healResult.healed)
        XCTAssertTrue(healResult.brokenSlotIDs.isEmpty)

        if case .app(let app)? = healResult.configuration.slots[0].action {
            XCTAssertEqual(app.path, topAppMoved.standardizedFileURL.path)
            XCTAssertEqual(app.displayName, "Top Custom")
        } else {
            XCTFail("Expected healed top-level app")
        }
        if case .file(let file)? = healResult.configuration.slots[1].action {
            XCTAssertEqual(file.path, topFileMoved.standardizedFileURL.path)
            XCTAssertEqual(file.displayName, "Top Doc")
        } else {
            XCTFail("Expected healed top-level file")
        }
        if case .webURL(let web)? = healResult.configuration.slots[2].action {
            XCTAssertEqual(web.preferredBrowser?.path, browserMoved.standardizedFileURL.path)
        } else {
            XCTFail("Expected healed top-level webURL preferredBrowser")
        }
        if case .folder(let folder)? = healResult.configuration.slots[3].action {
            if case .app(let childApp) = folder.items[0].action {
                XCTAssertEqual(childApp.path, childAppMoved.standardizedFileURL.path)
                XCTAssertEqual(childApp.displayName, "Child Custom")
            } else {
                XCTFail("Expected healed folder app item")
            }
            if case .file(let childFile) = folder.items[1].action {
                XCTAssertEqual(childFile.path, childFileMoved.standardizedFileURL.path)
                XCTAssertEqual(childFile.displayName, "Child Doc")
            } else {
                XCTFail("Expected healed folder file item")
            }
            if case .webURL(let childWeb) = folder.items[2].action {
                XCTAssertEqual(childWeb.preferredBrowser?.path, browserMoved.standardizedFileURL.path)
            } else {
                XCTFail("Expected healed folder webURL preferredBrowser")
            }
        } else {
            XCTFail("Expected healed folder in slot 3")
        }

        // Second pass on healed configuration is a clean no-op.
        let secondPass = SlotPathResolver.healConfiguration(
            healResult.configuration,
            appURLForBundleID: { _ in nil }
        )
        XCTAssertFalse(secondPass.healed)
        XCTAssertTrue(secondPass.brokenSlotIDs.isEmpty)

        // Part B: Broken-marking symmetry across all three target kinds in top-level vs folder items.
        let missingApp = AppReference(
            bundleIdentifier: "com.test.ring.missing.app",
            displayName: "GhostApp",
            path: scratch.appendingPathComponent("GhostApp.app").path
        )
        let missingFile = FileReference(
            path: scratch.appendingPathComponent("ghost-doc.txt").path,
            displayName: "GhostDoc",
            isDirectory: false
        )
        let missingBrowserWeb = WebURLReference(
            urlString: "https://example.com/broken",
            displayName: "BrokenBrowserWeb",
            preferredBrowser: AppReference(
                bundleIdentifier: "com.test.ring.missing.browser",
                displayName: "GhostBrowser",
                path: scratch.appendingPathComponent("GhostBrowser.app").path
            )
        )

        var brokenConfig = LauncherConfiguration.empty(visibleSlotCount: 8)
        brokenConfig.slots[0].action = .app(missingApp)
        brokenConfig.slots[1].action = .file(missingFile)
        brokenConfig.slots[2].action = .webURL(missingBrowserWeb)
        brokenConfig.slots[3].action = .folder(SlotFolder(name: "BrokenAppFolder", items: [FolderItem(action: .app(missingApp))]))
        brokenConfig.slots[4].action = .folder(SlotFolder(name: "BrokenFileFolder", items: [FolderItem(action: .file(missingFile))]))
        brokenConfig.slots[5].action = .folder(SlotFolder(name: "BrokenWebFolder", items: [FolderItem(action: .webURL(missingBrowserWeb))]))
        brokenConfig.slots[6].action = .webURL(WebURLReference(urlString: "https://example.com/ok", displayName: "OKWeb", preferredBrowser: nil))
        brokenConfig.slots[7].action = .folder(SlotFolder(name: "HealthyFolder", items: [
            FolderItem(action: .systemAction(.toggleMute)),
            FolderItem(action: .shortcut(ShortcutReference(shortcutName: "Healthy")))
        ]))

        let brokenResult = SlotPathResolver.healConfiguration(brokenConfig, appURLForBundleID: { _ in nil })
        XCTAssertFalse(brokenResult.healed)
        XCTAssertEqual(
            brokenResult.brokenSlotIDs,
            Set(brokenConfig.slots[0...5].map(\.id))
        )
    }

    private func makeStubAppBundle(at appURL: URL, bundleIdentifier: String) throws {
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleIdentifier,
            "CFBundleName": appURL.deletingPathExtension().lastPathComponent,
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))
    }
}
