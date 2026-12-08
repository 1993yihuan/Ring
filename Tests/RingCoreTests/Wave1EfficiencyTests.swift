import CoreGraphics
import Foundation
import Testing
@testable import RingCore

struct Wave1EfficiencyTests {

    // MARK: - 1. SubArc Presentation Sync Deduplication

    @Test
    func subArcSyncPlansExpandFastPathRebuildAndCollapseCleanly() throws {
        let geometry0 = try #require(
            RingSubArcLayout.computeLayout(ringCenter: CGPoint(x: 500, y: 500),
                                           unit: 1.0,
                                           parentSlotIndex: 0,
                                           visibleSlotCount: 8,
                                           itemCount: 2,
                                           visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900))
        )
        let geometry1 = try #require(
            RingSubArcLayout.computeLayout(ringCenter: CGPoint(x: 500, y: 500),
                                           unit: 1.0,
                                           parentSlotIndex: 2,
                                           visibleSlotCount: 8,
                                           itemCount: 2,
                                           visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900))
        )

        let appA = AppReference(bundleIdentifier: "com.example.A", displayName: "App A", path: "/Applications/A.app")
        let appB = AppReference(bundleIdentifier: "com.example.B", displayName: "App B", path: "/Applications/B.app")
        let snapshotA = SubArcPresentationSnapshot(
            folderSlot: 0,
            geometry: geometry0,
            panelFrame: geometry0.boundingRect(margin: 36),
            items: [
                SubArcPresentationItemSignature(displayName: "App A", action: .app(appA), showsReturnIcon: false),
                SubArcPresentationItemSignature(displayName: "App B", action: .app(appB), showsReturnIcon: false)
            ]
        )

        // Initial expansion must rebuild and play expand animation.
        let initial = SubArcPresentationSync.plan(previousSnapshot: nil,
                                                  wasExpanded: false,
                                                  isPanelVisible: false,
                                                  nextSnapshot: snapshotA,
                                                  focusedItemIndex: nil)
        #expect(initial == .rebuild(snapshot: snapshotA, focusedItemIndex: nil, playExpandAnimation: true))

        // Subsequent 120Hz pointer moves inside the same folder take fast path (focus update only).
        let fastPath0 = SubArcPresentationSync.plan(previousSnapshot: snapshotA,
                                                    wasExpanded: true,
                                                    isPanelVisible: true,
                                                    nextSnapshot: snapshotA,
                                                    focusedItemIndex: 0)
        #expect(fastPath0 == .updateFocusOnly(focusedItemIndex: 0))

        let fastPath1 = SubArcPresentationSync.plan(previousSnapshot: snapshotA,
                                                    wasExpanded: true,
                                                    isPanelVisible: true,
                                                    nextSnapshot: snapshotA,
                                                    focusedItemIndex: 1)
        #expect(fastPath1 == .updateFocusOnly(focusedItemIndex: 1))

        // Return-target hover icon state change triggers rebuild without replaying expand animation.
        let snapshotAReturn = SubArcPresentationSnapshot(
            folderSlot: 0,
            geometry: geometry0,
            panelFrame: geometry0.boundingRect(margin: 36),
            items: [
                SubArcPresentationItemSignature(displayName: "App A", action: .app(appA), showsReturnIcon: true),
                SubArcPresentationItemSignature(displayName: "App B", action: .app(appB), showsReturnIcon: false)
            ]
        )
        let returnRebuild = SubArcPresentationSync.plan(previousSnapshot: snapshotA,
                                                        wasExpanded: true,
                                                        isPanelVisible: true,
                                                        nextSnapshot: snapshotAReturn,
                                                        focusedItemIndex: 0)
        #expect(returnRebuild == .rebuild(snapshot: snapshotAReturn, focusedItemIndex: 0, playExpandAnimation: false))

        // Switching directly to another folder slot triggers rebuild.
        let snapshotB = SubArcPresentationSnapshot(
            folderSlot: 2,
            geometry: geometry1,
            panelFrame: geometry1.boundingRect(margin: 36),
            items: snapshotA.items
        )
        let folderSwitch = SubArcPresentationSync.plan(previousSnapshot: snapshotA,
                                                       wasExpanded: true,
                                                       isPanelVisible: true,
                                                       nextSnapshot: snapshotB,
                                                       focusedItemIndex: nil)
        #expect(folderSwitch == .rebuild(snapshot: snapshotB, focusedItemIndex: nil, playExpandAnimation: false))

        // Collapsing emits `.hide`, and reopening after snapshot reset replays expand animation.
        let collapse = SubArcPresentationSync.plan(previousSnapshot: snapshotB,
                                                   wasExpanded: true,
                                                   isPanelVisible: true,
                                                   nextSnapshot: nil,
                                                   focusedItemIndex: nil)
        #expect(collapse == .hide)

        let reopenAfterReset = SubArcPresentationSync.plan(previousSnapshot: nil,
                                                           wasExpanded: false,
                                                           isPanelVisible: false,
                                                           nextSnapshot: snapshotA,
                                                           focusedItemIndex: 0)
        #expect(reopenAfterReset == .rebuild(snapshot: snapshotA, focusedItemIndex: 0, playExpandAnimation: true))
    }

    // MARK: - 2. Chunked Stream Bounded Byte Buffer & HTTP Status Policy

    @Test
    func boundedByteBufferHandlesEmptyUnderLimitExactAndCrossChunkTruncation() {
        var buffer = BoundedByteBuffer(maxBytes: 10)
        #expect(!buffer.reachedLimit)

        // Empty chunk keeps state unchanged and does not trigger cancel.
        let emptyHit = buffer.append(Data())
        #expect(!emptyHit)
        #expect(buffer.data.isEmpty)
        #expect(!buffer.reachedLimit)

        // Under limit preserves all bytes.
        let underHit = buffer.append(Data([1, 2, 3, 4]))
        #expect(!underHit)
        #expect(buffer.data == Data([1, 2, 3, 4]))
        #expect(!buffer.reachedLimit)

        // Cross-chunk overflow truncates to exact prefix and signals immediate cancel.
        let crossHit = buffer.append(Data([5, 6, 7, 8, 9, 10, 11, 12]))
        #expect(crossHit)
        #expect(buffer.reachedLimit)
        #expect(buffer.data == Data([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]))

        // Any trailing chunks arriving before cancel completes are ignored.
        let trailingHit = buffer.append(Data([99, 100]))
        #expect(trailingHit)
        #expect(buffer.data.count == 10)

        // Exact limit on a single chunk also signals cancel immediately.
        var exact = BoundedByteBuffer(maxBytes: 5)
        let exactHit = exact.append(Data([10, 20, 30, 40, 50]))
        #expect(exactHit)
        #expect(exact.reachedLimit)
        #expect(exact.data == Data([10, 20, 30, 40, 50]))
    }

    @Test
    func boundedHTTPResponsePolicyAccepts2xxAnd3xxOnly() {
        #expect(BoundedHTTPResponsePolicy.isAcceptableStatusCode(200))
        #expect(BoundedHTTPResponsePolicy.isAcceptableStatusCode(302))
        #expect(BoundedHTTPResponsePolicy.isAcceptableStatusCode(399))
        #expect(!BoundedHTTPResponsePolicy.isAcceptableStatusCode(199))
        #expect(!BoundedHTTPResponsePolicy.isAcceptableStatusCode(404))
        #expect(!BoundedHTTPResponsePolicy.isAcceptableStatusCode(500))
    }

    // MARK: - 3. Configuration Change Icon Cache Policy

    @Test
    func iconCachePolicySkipsPrewarmOnNonSlotSettingsAndPrewarmsOnlyChangedSlots() {
        var base = LauncherConfiguration.empty(visibleSlotCount: 4)
        let appA = AppReference(bundleIdentifier: "com.example.A", displayName: "A", path: "/Applications/A.app")
        let webB = WebURLReference(urlString: "https://example.com", displayName: "Example", cachedIconFileName: "old.png")
        base.slots[0].action = .app(appA)
        base.slots[1].action = .webURL(webB)

        // Non-slot toggles must neither invalidate caches nor prewarm.
        var toggledSettings = base
        toggledSettings.hapticFeedbackEnabled.toggle()
        toggledSettings.showCenterLabelOnHover.toggle()
        toggledSettings.returnToPreviousAppEnabled.toggle()
        toggledSettings.showMenuBarIcon.toggle()
        toggledSettings.entranceDurationMilliseconds = 240

        let nonSlotPlan = SlotIconCacheChangePolicy.plan(previous: base, next: toggledSettings)
        #expect(!nonSlotPlan.shouldInvalidateAll)
        #expect(!nonSlotPlan.needsPrewarm)
        #expect(nonSlotPlan.slotsToPrewarm.isEmpty)

        // Updating one slot prewarms only the changed slot without invalidating the whole cache.
        var updatedWeb = base
        updatedWeb.slots[1].action = .webURL(
            WebURLReference(urlString: "https://example.com", displayName: "Example", cachedIconFileName: "new.png")
        )
        let webPlan = SlotIconCacheChangePolicy.plan(previous: base, next: updatedWeb)
        #expect(!webPlan.shouldInvalidateAll)
        #expect(webPlan.slotsToPrewarm == [updatedWeb.slots[1]])

        // Expanding visibleSlotCount prewarms newly revealed filled slots only.
        var expanded = base
        expanded.visibleSlotCount = 6
        expanded.slots[4].action = .systemAction(.screenshotArea)
        let expandPlan = SlotIconCacheChangePolicy.plan(previous: base, next: expanded)
        #expect(!expandPlan.shouldInvalidateAll)
        #expect(expandPlan.slotsToPrewarm == [expanded.slots[4]])
    }

    // MARK: - 4. QuickAppScanner Direct Info.plist Read & Fallback

    @Test
    func quickAppScannerReadsInfoPlistDirectlyAndFallsBackSafelyWithoutInfoPlist() throws {
        let root = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath()
            .appendingPathComponent("ring-plist-scan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // App with standard Contents/Info.plist
        let standardApp = root.appendingPathComponent("Standard.app", isDirectory: true)
        let standardContents = standardApp.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: standardContents, withIntermediateDirectories: true)
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "  com.test.standard  ", "CFBundleName": "Standard"],
            format: .xml,
            options: 0
        )
        try plistData.write(to: standardContents.appendingPathComponent("Info.plist"))

        // Shallow bundle (Info.plist at bundle root instead of Contents/Info.plist) falls back to Bundle(url:)
        let shallowApp = root.appendingPathComponent("Shallow.app", isDirectory: true)
        try FileManager.default.createDirectory(at: shallowApp, withIntermediateDirectories: true)
        let shallowPlist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "com.test.shallow", "CFBundleName": "Shallow"],
            format: .xml,
            options: 0
        )
        try shallowPlist.write(to: shallowApp.appendingPathComponent("Info.plist"))

        // App without any Info.plist
        let bareApp = root.appendingPathComponent("BareNoPlist.app", isDirectory: true)
        try FileManager.default.createDirectory(at: bareApp, withIntermediateDirectories: true)

        // App with corrupted Info.plist
        let corruptApp = root.appendingPathComponent("CorruptPlist.app", isDirectory: true)
        let corruptContents = corruptApp.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: corruptContents, withIntermediateDirectories: true)
        try Data("not-a-plist".utf8).write(to: corruptContents.appendingPathComponent("Info.plist"))

        // App matching ownBundleIdentifier should be skipped via direct plist read
        let selfApp = root.appendingPathComponent("SelfRing.app", isDirectory: true)
        let selfContents = selfApp.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: selfContents, withIntermediateDirectories: true)
        let selfPlist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "com.jusda.ring.demo"],
            format: .xml,
            options: 0
        )
        try selfPlist.write(to: selfContents.appendingPathComponent("Info.plist"))

        let scanner = QuickAppScanner(standardDirectories: [root], diskCache: nil)
        let scanned = scanner.scanDiskApplications(ownBundleIdentifier: "com.jusda.ring.demo")

        let byAppName = Dictionary(uniqueKeysWithValues: scanned.map {
            (URL(fileURLWithPath: $0.path).lastPathComponent, $0)
        })
        #expect(scanned.count == 4)
        #expect(byAppName["Standard.app"]?.bundleIdentifier == "com.test.standard")
        #expect(byAppName["Shallow.app"]?.bundleIdentifier == "com.test.shallow")
        #expect(byAppName["BareNoPlist.app"] != nil)
        #expect(byAppName["BareNoPlist.app"]?.bundleIdentifier == nil)
        #expect(byAppName["CorruptPlist.app"] != nil)
        #expect(byAppName["CorruptPlist.app"]?.bundleIdentifier == nil)
        #expect(byAppName["SelfRing.app"] == nil)
    }
}
