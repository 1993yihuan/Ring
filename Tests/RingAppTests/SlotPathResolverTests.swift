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
