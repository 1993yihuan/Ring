import AppKit
import XCTest
@testable import RingApp
@testable import RingCore

@MainActor
final class ExternalDropTests: XCTestCase {
    func testPasteboardExtractionBuildsAppFileFolderAndWebActionsAndRejectsSelfOrPlainText() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let pb = NSPasteboard(name: NSPasteboard.Name("RingExternalDropTest-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }

        // 1. Plain text is rejected
        pb.clearContents()
        pb.setString("just some plain text", forType: .string)
        XCTAssertNil(RingPreviewHostView.extractFirstDropItem(from: pb))

        // 2. Web URL with public.url-name title
        pb.clearContents()
        pb.setString("https://github.com/1993yihuan/Ring", forType: .URL)
        pb.setString("Ring Repository", forType: RingPreviewHostView.urlNamePasteboardType)
        let webItem = try XCTUnwrap(RingPreviewHostView.extractFirstDropItem(from: pb))
        if case .webURL(let web) = RingPreviewHostView.slotAction(from: webItem) {
            XCTAssertEqual(web.urlString, "https://github.com/1993yihuan/Ring")
            XCTAssertEqual(web.displayName, "Ring Repository")
        } else {
            XCTFail("Expected webURL SlotAction")
        }

        // 3. Regular file & directory yield FileReference with bookmarkData
        let fileURL = scratch.appendingPathComponent("notes.md")
        try Data("hi".utf8).write(to: fileURL)
        pb.clearContents()
        pb.writeObjects([fileURL as NSURL])
        let fileItem = try XCTUnwrap(RingPreviewHostView.extractFirstDropItem(from: pb))
        if case .file(let fileRef) = RingPreviewHostView.slotAction(from: fileItem) {
            XCTAssertEqual(fileRef.path, fileURL.standardizedFileURL.path)
            XCTAssertFalse(fileRef.isDirectory)
            XCTAssertNotNil(fileRef.bookmarkData)
        } else {
            XCTFail("Expected file SlotAction")
        }

        let dirURL = scratch.appendingPathComponent("Workspace", isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        pb.clearContents()
        pb.writeObjects([dirURL as NSURL])
        let dirItem = try XCTUnwrap(RingPreviewHostView.extractFirstDropItem(from: pb))
        if case .file(let dirRef) = RingPreviewHostView.slotAction(from: dirItem) {
            XCTAssertEqual(dirRef.path, dirURL.standardizedFileURL.path)
            XCTAssertTrue(dirRef.isDirectory)
            XCTAssertNotNil(dirRef.bookmarkData)
        } else {
            XCTFail("Expected directory FileReference SlotAction")
        }

        // 4. .app bundle yields AppReference; self-app is rejected
        let thirdPartyApp = scratch.appendingPathComponent("Helper.app", isDirectory: true)
        try makeStubAppBundle(at: thirdPartyApp, bundleIdentifier: "com.test.helper")
        pb.clearContents()
        pb.writeObjects([thirdPartyApp as NSURL])
        let appItem = try XCTUnwrap(RingPreviewHostView.extractFirstDropItem(
            from: pb,
            ownBundleIdentifier: "com.jusda.Ring",
            ownBundlePath: scratch.appendingPathComponent("Ring.app").path
        ))
        if case .app(let appRef) = RingPreviewHostView.slotAction(from: appItem) {
            XCTAssertEqual(appRef.bundleIdentifier, "com.test.helper")
            XCTAssertEqual(appRef.path, thirdPartyApp.standardizedFileURL.path)
            XCTAssertNotNil(appRef.bookmarkData)
        } else {
            XCTFail("Expected app SlotAction")
        }

        let selfApp = scratch.appendingPathComponent("Ring.app", isDirectory: true)
        try makeStubAppBundle(at: selfApp, bundleIdentifier: "com.jusda.Ring")
        pb.clearContents()
        pb.writeObjects([selfApp as NSURL])
        XCTAssertNil(RingPreviewHostView.extractFirstDropItem(
            from: pb,
            ownBundleIdentifier: "com.jusda.Ring",
            ownBundlePath: selfApp.path
        ))
    }

    func testSettingsModelApplyFetchedDropMetadataOnlyUpdatesUntouchedMatchingSlot() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let store = SlotStore(directory: scratch.appendingPathComponent("store", isDirectory: true))
        var initial = LauncherConfiguration.empty(visibleSlotCount: 4)
        let droppedRef = WebURLReference(urlString: "https://example.com", displayName: "example.com")
        initial.slots[0].action = .webURL(droppedRef)
        let slotID = initial.slots[0].id
        try store.save(initial)

        let model = SettingsModel(config: initial, store: store)

        // Backfills title + favicon when slot still holds exact dropped WebURLReference
        let applied = model.applyFetchedDropMetadata(
            title: "Example Domain",
            cachedIconFileName: "favicon.png",
            toSlotID: slotID,
            expectedReference: droppedRef
        )
        XCTAssertTrue(applied)
        if case .webURL(let updated)? = try store.load().slots[0].action {
            XCTAssertEqual(updated.displayName, "Example Domain")
            XCTAssertEqual(updated.cachedIconFileName, "favicon.png")
        } else {
            XCTFail("Expected updated webURL in slot 0")
        }

        // Stale completion for old expectedReference after slot was modified must be ignored
        let staleApplied = model.applyFetchedDropMetadata(
            title: "Stale Title",
            cachedIconFileName: "stale.png",
            toSlotID: slotID,
            expectedReference: droppedRef
        )
        XCTAssertFalse(staleApplied)
        if case .webURL(let current)? = model.slots[0].action {
            XCTAssertEqual(current.displayName, "Example Domain")
            XCTAssertEqual(current.cachedIconFileName, "favicon.png")
        } else {
            XCTFail("Expected slot 0 to keep latest metadata")
        }

        // Explicit public.url-name title must not be overwritten by page <title>, only favicon is added
        let namedRef = WebURLReference(urlString: "https://apple.com", displayName: "My Custom Title")
        let slot1ID = initial.slots[1].id
        model.assignAction(.webURL(namedRef), toSlotID: slot1ID)
        let namedApplied = model.applyFetchedDropMetadata(
            title: "Apple",
            cachedIconFileName: "apple.png",
            toSlotID: slot1ID,
            expectedReference: namedRef
        )
        XCTAssertTrue(namedApplied)
        if case .webURL(let updatedNamed)? = model.slots[1].action {
            XCTAssertEqual(updatedNamed.displayName, "My Custom Title")
            XCTAssertEqual(updatedNamed.cachedIconFileName, "apple.png")
        } else {
            XCTFail("Expected slot 1 webURL")
        }
    }

    func testRingPreviewHostViewExternalDropHighlightsTargetAndAssignsSlotAction() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let fileURL = scratch.appendingPathComponent("dropped.txt")
        try Data("hello".utf8).write(to: fileURL)

        let pb = NSPasteboard(name: NSPasteboard.Name("RingHostDropTest-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        pb.clearContents()
        pb.writeObjects([fileURL as NSURL])

        let hostView = RingPreviewHostView(frame: NSRect(x: 0, y: 0, width: HTMLSpecs.ringDiameter, height: HTMLSpecs.ringDiameter))
        hostView.iconProvider = SlotIconProvider(dataDirectory: scratch)
        let slots = (0..<4).map { _ in Slot() }
        hostView.update(slots: slots)
        hostView.layoutSubtreeIfNeeded()

        var dropped: (Int, SlotAction)?
        hostView.onExternalDrop = { index, action in
            dropped = (index, action)
        }

        // Center hole rejects drop and keeps highlight hidden
        let centerDrag = MockDraggingInfo(
            pasteboard: pb,
            location: NSPoint(x: HTMLSpecs.ringDiameter / 2, y: HTMLSpecs.ringDiameter / 2)
        )
        XCTAssertEqual(hostView.draggingEntered(centerDrag), [])
        XCTAssertTrue(hostView.targetHighlightLayer.isHidden)

        // Slot 1 band accepts drop, highlights targetHighlightLayer, and clears on exit
        let slot1Point = hostView.pointForSlot(at: 1)
        let slot1Drag = MockDraggingInfo(pasteboard: pb, location: slot1Point)
        XCTAssertEqual(hostView.draggingUpdated(slot1Drag), .copy)
        XCTAssertFalse(hostView.targetHighlightLayer.isHidden)
        XCTAssertTrue(hostView.isExternalDropActive)

        hostView.draggingExited(slot1Drag)
        XCTAssertTrue(hostView.targetHighlightLayer.isHidden)
        XCTAssertFalse(hostView.isExternalDropActive)

        // Performing drop assigns SlotAction to slot 1 and clears highlight
        XCTAssertTrue(hostView.prepareForDragOperation(slot1Drag))
        XCTAssertTrue(hostView.performDragOperation(slot1Drag))
        XCTAssertTrue(hostView.targetHighlightLayer.isHidden)
        XCTAssertEqual(dropped?.0, 1)
        if case .file(let fileRef)? = dropped?.1 {
            XCTAssertEqual(fileRef.path, fileURL.standardizedFileURL.path)
        } else {
            XCTFail("Expected dropped file SlotAction at slot 1")
        }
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

@MainActor
private final class MockDraggingInfo: NSObject, @preconcurrency NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    let draggingLocation: NSPoint

    init(pasteboard: NSPasteboard, location: NSPoint) {
        self.draggingPasteboard = pasteboard
        self.draggingLocation = location
        super.init()
    }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 0 }
    var draggingFormation: NSDraggingFormation {
        get { .default }
        set {}
    }
    var animatesToDestination: Bool {
        get { false }
        set {}
    }
    var numberOfValidItemsForDrop: Int {
        get { 1 }
        set {}
    }
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }
    func enumerateDraggingItems(
        options enumOpts: NSDraggingItemEnumerationOptions,
        for view: NSView?,
        classes classArray: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
    func resetSpringLoading() {}
}
