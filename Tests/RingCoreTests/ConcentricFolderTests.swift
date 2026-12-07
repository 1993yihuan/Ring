import CoreGraphics
import Foundation
import Testing
@testable import RingCore

struct ConcentricFolderTests {
    private let sampleAppA = AppReference(bundleIdentifier: "com.apple.Safari",
                                          displayName: "Safari",
                                          path: "/Applications/Safari.app")
    private let sampleAppB = AppReference(bundleIdentifier: "com.apple.TextEdit",
                                          displayName: "TextEdit",
                                          path: "/System/Applications/TextEdit.app")
    private let sampleWeb = WebURLReference(urlString: "https://example.com",
                                            displayName: "Example")
    private let sampleFile = FileReference(path: "/tmp",
                                           displayName: "Tmp",
                                           isDirectory: true)

    private func makeFolder(name: String = "工作流", count: Int = 3) -> SlotFolder {
        let candidates: [LeafSlotAction] = [
            .app(sampleAppA),
            .webURL(sampleWeb),
            .file(sampleFile),
            .systemAction(.lockScreen),
            .app(sampleAppB),
            .webURL(WebURLReference(urlString: "https://apple.com", displayName: "Apple"))
        ]
        let items = Array(candidates.prefix(count)).map { FolderItem(action: $0) }
        return SlotFolder(name: name, items: items)
    }

    private func makeSlots(withFolderAt index: Int, folder: SlotFolder, normalSlotAt normalIndex: Int = 1) -> [Slot] {
        var slots = (0..<8).map { _ in Slot() }
        slots[index] = Slot(action: .folder(folder))
        if normalIndex != index {
            slots[normalIndex] = Slot(action: .app(sampleAppB))
        }
        return slots
    }

    // MARK: - Model & Validation

    @Test
    func folderConfigurationRoundTripsAndPreservesCompatibility() throws {
        let folder = makeFolder(name: "开发套件", count: 4)
        var config = LauncherConfiguration.empty()
        config.slots[0] = Slot(action: .folder(folder))
        config.slots[1] = Slot(action: .app(sampleAppA))

        let data = try config.encoded()
        let decoded = try LauncherConfiguration.decoded(from: data)

        #expect(decoded == config)
        #expect(LeafSlotAction(slotAction: .folder(folder)) == nil)
        #expect(SlotAction.folder(folder).displayName == "开发套件")
    }

    @Test
    func legacyConfigurationWithoutFolderStillDecodesCleanly() throws {
        let json = """
        {
          "version": 1,
          "visibleSlotCount": 8,
          "slots": [
            {
              "id": "00000000-0000-0000-0000-000000000001",
              "action": {
                "type": "app",
                "app": {
                  "bundleIdentifier": "com.apple.Safari",
                  "displayName": "Safari",
                  "path": "/Applications/Safari.app"
                }
              }
            }
          ]
        }
        """
        let decoded = try LauncherConfiguration.decoded(from: Data(json.utf8))
        #expect(decoded.slots.count == LauncherConfiguration.slotCapacity)
        #expect(decoded.slots[0].action == .app(sampleAppA))
    }

    @Test
    func validationRejectsEmptyNameExcessItemsDuplicateIDsAndInvalidLeaves() {
        var config = LauncherConfiguration.empty()
        config.slots[0] = Slot(action: .folder(SlotFolder(name: "   ", items: [])))
        #expect(throws: ConfigurationError.self) {
            try config.validate()
        }

        let itemID = UUID()
        config.slots[0] = Slot(action: .folder(SlotFolder(name: "重复",
                                                          items: [
                                                              FolderItem(id: itemID, action: .app(sampleAppA)),
                                                              FolderItem(id: itemID, action: .systemAction(.lockScreen))
                                                          ])))
        #expect(throws: ConfigurationError.self) {
            try config.validate()
        }

        let sevenItems = (0..<7).map { _ in FolderItem(action: .systemAction(.lockScreen)) }
        config.slots[0] = Slot(action: .folder(SlotFolder(name: "超限", items: sevenItems)))
        #expect(throws: ConfigurationError.self) {
            try config.validate()
        }

        config.slots[0] = Slot(action: .folder(SlotFolder(name: "无效子项",
                                                          items: [FolderItem(action: .webURL(WebURLReference(urlString: "not a url", displayName: "坏链")))])))
        #expect(throws: ConfigurationError.self) {
            try config.validate()
        }
    }

    @Test
    func folderItemReorderTargetsContinuousVisualOffsetAndMovesSafely() {
        let stride: CGFloat = 38

        // Target index across 1-5 row drags and upper/lower clamping.
        #expect(FolderItemReorder.targetIndex(startIndex: 0, translationY: 0, rowStride: stride, count: 6) == 0)
        #expect(FolderItemReorder.targetIndex(startIndex: 0, translationY: 38, rowStride: stride, count: 6) == 1)
        #expect(FolderItemReorder.targetIndex(startIndex: 0, translationY: 190, rowStride: stride, count: 6) == 5)
        #expect(FolderItemReorder.targetIndex(startIndex: 5, translationY: -190, rowStride: stride, count: 6) == 0)
        #expect(FolderItemReorder.targetIndex(startIndex: 2, translationY: -500, rowStride: stride, count: 6) == 0)
        #expect(FolderItemReorder.targetIndex(startIndex: 2, translationY: 500, rowStride: stride, count: 6) == 5)

        // Degenerate bounds fallbacks.
        #expect(FolderItemReorder.targetIndex(startIndex: 0, translationY: 100, rowStride: stride, count: 0) == 0)
        #expect(FolderItemReorder.targetIndex(startIndex: 0, translationY: 100, rowStride: stride, count: 1) == 0)
        #expect(FolderItemReorder.targetIndex(startIndex: 3, translationY: 100, rowStride: 0, count: 6) == 3)
        #expect(FolderItemReorder.targetIndex(startIndex: 2, translationY: .nan, rowStride: stride, count: 6) == 2)

        // Visual offset preserves exact pixel continuity across live row swaps.
        let startIndex = 1
        let translation: CGFloat = 58 // crosses 1 row (+38 -> 1.53 -> rounds to 2 steps -> index 3)
        let offsetBeforeSwap = FolderItemReorder.visualOffsetY(startIndex: startIndex,
                                                               currentIndex: startIndex,
                                                               translationY: translation,
                                                               rowStride: stride)
        let targetAfter = FolderItemReorder.targetIndex(startIndex: startIndex,
                                                        translationY: translation,
                                                        rowStride: stride,
                                                        count: 6)
        #expect(targetAfter == 3)
        let offsetAfterSwap = FolderItemReorder.visualOffsetY(startIndex: startIndex,
                                                              currentIndex: targetAfter,
                                                              translationY: translation,
                                                              rowStride: stride)
        #expect(abs((CGFloat(startIndex) * stride + offsetBeforeSwap) - (CGFloat(targetAfter) * stride + offsetAfterSwap)) < 1e-6)

        // Safe array moves: down, up, same-index no-op, and out-of-bounds no-op.
        let itemA = FolderItem(action: .app(sampleAppA))
        let itemB = FolderItem(action: .webURL(sampleWeb))
        let itemC = FolderItem(action: .file(sampleFile))
        let itemD = FolderItem(action: .systemAction(.lockScreen))
        var list = [itemA, itemB, itemC, itemD]

        FolderItemReorder.move(&list, from: 0, to: 2)
        #expect(list.map(\.id) == [itemB.id, itemC.id, itemA.id, itemD.id])

        FolderItemReorder.move(&list, from: 3, to: 1)
        #expect(list.map(\.id) == [itemB.id, itemD.id, itemC.id, itemA.id])

        let snapshot = list
        FolderItemReorder.move(&list, from: 1, to: 1)
        FolderItemReorder.move(&list, from: -1, to: 2)
        FolderItemReorder.move(&list, from: 1, to: 10)
        #expect(list == snapshot)
    }

    // MARK: - Sub-Arc Geometry & 4-Edge Clamping

    @Test
    func centeredSubArcExpandsSymmetricallyAroundParentAngle() throws {
        let center = CGPoint(x: 700, y: 450)
        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let unit: CGFloat = 0.5

        let geometry = try #require(
            RingSubArcLayout.computeLayout(ringCenter: center,
                                           unit: unit,
                                           parentSlotIndex: 0,
                                           visibleSlotCount: 8,
                                           itemCount: 3,
                                           visibleFrame: visibleFrame)
        )

        #expect(geometry.ringCenter == center)
        #expect(abs(geometry.clampedDeltaAngleRadians) < 0.0001)
        #expect(geometry.items.count == 3)
        #expect(abs(geometry.arcCenterAngleRadians - .pi / 2) < 0.0001)

        // Middle item sits straight up along the folder slot radius (subIconRadius * unit).
        let mid = geometry.items[1]
        #expect(abs(mid.center.x - center.x) < 0.01)
        #expect(abs((mid.center.y - center.y) - (RingSubArcLayout.subIconRadiusBase * unit)) < 0.01)

        // Neighbor spacing is 26 degrees; 1-item arc guarantees at least 34 degrees width.
        let oneItem = try #require(
            RingSubArcLayout.computeLayout(ringCenter: center,
                                           unit: unit,
                                           parentSlotIndex: 2,
                                           visibleSlotCount: 8,
                                           itemCount: 1,
                                           visibleFrame: visibleFrame)
        )
        #expect(abs((oneItem.halfSpanRadians * 2 * 180 / .pi) - 34) < 0.1)
    }

    @Test
    func subArcItemSectorsTileFullArcSpanIncludingAcrossPiBoundary() throws {
        let center = CGPoint(x: 700, y: 450)
        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let unit: CGFloat = 0.5
        // Slot 0 = top (pi/2), slot 6 = 9 o'clock (-pi/+pi boundary).
        for slotIndex in [0, 6] {
            for itemCount in [1, 2, 4, 6] {
                let geometry = try #require(
                    RingSubArcLayout.computeLayout(ringCenter: center,
                                                   unit: unit,
                                                   parentSlotIndex: slotIndex,
                                                   visibleSlotCount: 8,
                                                   itemCount: itemCount,
                                                   visibleFrame: visibleFrame)
                )
                #expect(geometry.items.count == itemCount)
                let first = try #require(geometry.items.first)
                let last = try #require(geometry.items.last)

                #expect(abs(first.sectorEndAngleRadians - (geometry.arcCenterAngleRadians + geometry.halfSpanRadians)) < 1e-9)
                #expect(abs(last.sectorStartAngleRadians - (geometry.arcCenterAngleRadians - geometry.halfSpanRadians)) < 1e-9)

                var totalSpan: CGFloat = 0
                for idx in geometry.items.indices {
                    let item = geometry.items[idx]
                    #expect(item.sectorEndAngleRadians > item.sectorStartAngleRadians)
                    #expect(item.sectorHalfAngleRadians > 0)
                    #expect(geometry.itemSectorPath(at: idx) != nil)
                    totalSpan += (item.sectorEndAngleRadians - item.sectorStartAngleRadians)
                    if idx + 1 < geometry.items.count {
                        let next = geometry.items[idx + 1]
                        #expect(abs(item.sectorStartAngleRadians - next.sectorEndAngleRadians) < 1e-9)
                    }
                }
                #expect(abs(totalSpan - 2 * geometry.halfSpanRadians) < 1e-9)
            }
        }
    }

    @Test
    func edgeClampingRotatesOnlySubArcAndNeverMovesMainCenter() throws {
        let unit: CGFloat = 0.5
        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        // Main ring radius is 86pt; place centers 95pt from each edge so outer sub-arc (131pt) overflows without clamping.
        let cases: [(slot: Int, center: CGPoint)] = [
            (0, CGPoint(x: 720, y: visibleFrame.maxY - 95)), // top edge
            (2, CGPoint(x: visibleFrame.maxX - 95, y: 450)), // right edge
            (4, CGPoint(x: 720, y: visibleFrame.minY + 95)), // bottom edge
            (6, CGPoint(x: visibleFrame.minX + 95, y: 450))  // left edge
        ]

        for testCase in cases {
            let geometry = try #require(
                RingSubArcLayout.computeLayout(ringCenter: testCase.center,
                                               unit: unit,
                                               parentSlotIndex: testCase.slot,
                                               visibleSlotCount: 8,
                                               itemCount: 4,
                                               visibleFrame: visibleFrame)
            )
            #expect(geometry.ringCenter == testCase.center)
            #expect(abs(geometry.clampedDeltaAngleRadians) > 0.05)

            for item in geometry.items {
                #expect(visibleFrame.contains(item.center))
                // Verify outer arc boundary around each item also stays inside visibleFrame.
                let outerPoint = CGPoint(
                    x: geometry.ringCenter.x + cos(item.angleRadians) * geometry.outerRadius,
                    y: geometry.ringCenter.y + sin(item.angleRadians) * geometry.outerRadius
                )
                #expect(visibleFrame.contains(outerPoint))
            }
        }
    }

    // MARK: - Pointer State Machine & Three Radial Zones

    @Test
    func folderDebounceWaitAndCollapseSemantics() {
        let center = CGPoint(x: 500, y: 500)
        let unit: CGFloat = 0.5
        let visibleFrame = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let slots = makeSlots(withFolderAt: 0, folder: makeFolder(count: 3), normalSlotAt: 2)

        // Hover non-empty folder inside main ring band (r = 128 * 0.5 = 64pt).
        let folderPoint = CGPoint(x: center.x, y: center.y + 64)
        let hoverResult = RingSubArcPointer.step(state: .collapsed,
                                                 cursor: folderPoint,
                                                 ringCenter: center,
                                                 unit: unit,
                                                 slots: slots,
                                                 visibleSlotCount: 8)
        #expect(hoverResult.zone == .mainRing)
        #expect(hoverResult.shouldScheduleDebounceForSlot == 0)
        #expect(hoverResult.state.expandedFolderSlot == nil)

        // Releasing before sliding into outer arc cancels immediately (folder click/release never launches folder).
        let directFolderRelease = RingSubArcPointer.releaseAction(state: hoverResult.state,
                                                                  cursor: folderPoint,
                                                                  ringCenter: center,
                                                                  unit: unit,
                                                                  slots: slots,
                                                                  visibleSlotCount: 8)
        #expect(directFolderRelease == .cancel)

        // Commit 40ms debounce -> sub-arc expands; staying on same folder does not collapse or re-debounce.
        var expanded = RingSubArcPointer.expandPendingFolder(state: hoverResult.state,
                                                             expectedFolderSlot: 0,
                                                             ringCenter: center,
                                                             unit: unit,
                                                             slots: slots,
                                                             visibleSlotCount: 8,
                                                             visibleFrame: visibleFrame,
                                                             cursor: folderPoint)
        #expect(expanded.expandedFolderSlot == 0)

        let stayResult = RingSubArcPointer.step(state: expanded,
                                                cursor: CGPoint(x: center.x + 2, y: center.y + 65),
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8)
        #expect(stayResult.state.expandedFolderSlot == 0)
        #expect(stayResult.shouldScheduleDebounceForSlot == nil)

        // Even once expanded, releasing directly on folder itself without entering outer arc cancels.
        #expect(RingSubArcPointer.releaseAction(state: stayResult.state,
                                                cursor: folderPoint,
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8) == .cancel)

        // Moving into center dead zone collapses immediately.
        let deadZoneResult = RingSubArcPointer.step(state: expanded,
                                                    cursor: CGPoint(x: center.x, y: center.y + 10),
                                                    ringCenter: center,
                                                    unit: unit,
                                                    slots: slots,
                                                    visibleSlotCount: 8)
        #expect(deadZoneResult.zone == .centerDeadZone)
        #expect(deadZoneResult.state == .collapsed)

        // Moving to normal slot (slot 2 at 3 o'clock) collapses sub-arc and launches normal slot cleanly.
        let normalPoint = CGPoint(x: center.x + 70, y: center.y)
        let normalResult = RingSubArcPointer.step(state: expanded,
                                                  cursor: normalPoint,
                                                  ringCenter: center,
                                                  unit: unit,
                                                  slots: slots,
                                                  visibleSlotCount: 8)
        #expect(normalResult.state == .collapsed)
        #expect(normalResult.mainSlotIndex == 2)
        #expect(RingSubArcPointer.releaseAction(state: expanded,
                                                cursor: normalPoint,
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8) == .launchMainSlot(2))
        expanded.collapse()
        #expect(expanded == .collapsed)
    }

    @Test
    func emptyFolderNeverExpandsAndQuickFlickCancelsPendingDebounce() {
        let center = CGPoint(x: 500, y: 500)
        let unit: CGFloat = 0.5
        let slots = makeSlots(withFolderAt: 0, folder: SlotFolder(name: "空", items: []), normalSlotAt: 2)

        let folderPoint = CGPoint(x: center.x, y: center.y + 64)
        let emptyHover = RingSubArcPointer.step(state: .collapsed,
                                                cursor: folderPoint,
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8)
        #expect(emptyHover.shouldScheduleDebounceForSlot == nil)
        #expect(emptyHover.state.expandedFolderSlot == nil)

        // Non-empty folder pending debounce stays active anywhere outside dead zone in the same folder,
        // and gets cancelled if cursor sweeps onto another slot or back into dead zone before 40ms.
        let populatedSlots = makeSlots(withFolderAt: 0, folder: makeFolder(count: 3), normalSlotAt: 2)
        let pending = RingSubArcPointer.step(state: .collapsed,
                                             cursor: folderPoint,
                                             ringCenter: center,
                                             unit: unit,
                                             slots: populatedSlots,
                                             visibleSlotCount: 8).state
        let stayInFolderOuter = RingSubArcPointer.step(state: pending,
                                                       cursor: CGPoint(x: center.x, y: center.y + 200),
                                                       ringCenter: center,
                                                       unit: unit,
                                                       slots: populatedSlots,
                                                       visibleSlotCount: 8)
        #expect(!stayInFolderOuter.shouldCancelPendingDebounce)
        #expect(stayInFolderOuter.state.pendingFolderSlot == 0)

        let quickFlickToNeighbor = RingSubArcPointer.step(state: stayInFolderOuter.state,
                                                          cursor: CGPoint(x: center.x + 200, y: center.y),
                                                          ringCenter: center,
                                                          unit: unit,
                                                          slots: populatedSlots,
                                                          visibleSlotCount: 8)
        #expect(quickFlickToNeighbor.shouldCancelPendingDebounce)
        #expect(quickFlickToNeighbor.state.pendingFolderSlot == nil)
    }

    @Test
    func outerRingHoverExpandsPushesOutwardCollapsesInwardAndSuppressesRebound() {
        let center = CGPoint(x: 500, y: 500)
        let unit: CGFloat = 0.5
        let visibleFrame = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let slots = makeSlots(withFolderAt: 0, folder: makeFolder(count: 3), normalSlotAt: 2)

        // 1) Hover outside the main ring (d = 180pt) on non-empty folder -> schedules 40ms debounce.
        let outerHoverPoint = CGPoint(x: center.x, y: center.y + 180)
        let pendingResult = RingSubArcPointer.step(state: .collapsed,
                                                   cursor: outerHoverPoint,
                                                   ringCenter: center,
                                                   unit: unit,
                                                   slots: slots,
                                                   visibleSlotCount: 8)
        #expect(pendingResult.zone == .mainRing)
        #expect(pendingResult.mainSlotIndex == 0)
        #expect(pendingResult.shouldScheduleDebounceForSlot == 0)

        // 2) Commit 40ms debounce -> expands with d_open = 180, initially waiting (not stealing focus), release cancels.
        var expanded = RingSubArcPointer.expandPendingFolder(state: pendingResult.state,
                                                             expectedFolderSlot: 0,
                                                             ringCenter: center,
                                                             unit: unit,
                                                             slots: slots,
                                                             visibleSlotCount: 8,
                                                             visibleFrame: visibleFrame,
                                                             cursor: outerHoverPoint)
        #expect(expanded.expandedFolderSlot == 0)
        #expect(expanded.anchorDistance == 180)
        #expect(!expanded.isCursorInOuterBand)
        #expect(expanded.focusedItemIndex == nil)
        #expect(RingSubArcPointer.releaseAction(state: expanded,
                                                cursor: outerHoverPoint,
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8) == .cancel)

        // Lateral move to adjacent slot 2 while waiting collapses immediately.
        let lateralResult = RingSubArcPointer.step(state: expanded,
                                                   cursor: CGPoint(x: center.x + 180, y: center.y),
                                                   ringCenter: center,
                                                   unit: unit,
                                                   slots: slots,
                                                   visibleSlotCount: 8)
        #expect(lateralResult.state == .collapsed)
        #expect(lateralResult.mainSlotIndex == 2)

        // 3) Push further outward > d_open + 18 (199pt > 198pt) -> enters outerArc child focus & launches on release.
        let pushOutPoint = CGPoint(x: center.x, y: center.y + 199)
        let pushedResult = RingSubArcPointer.step(state: expanded,
                                                  cursor: pushOutPoint,
                                                  ringCenter: center,
                                                  unit: unit,
                                                  slots: slots,
                                                  visibleSlotCount: 8)
        #expect(pushedResult.zone == .outerArc)
        #expect(pushedResult.state.isCursorInOuterBand)
        #expect(pushedResult.state.focusedItemIndex == 1)
        #expect(RingSubArcPointer.releaseAction(state: pushedResult.state,
                                                cursor: pushOutPoint,
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8) == .launchSubArcItem(folderSlot: 0, itemIndex: 1))

        // 4) Pull inward <= d_open - 18 (162pt) -> collapses immediately and sets rebound suppression.
        let pullInPoint = CGPoint(x: center.x, y: center.y + 162)
        let pulledResult = RingSubArcPointer.step(state: pushedResult.state,
                                                  cursor: pullInPoint,
                                                  ringCenter: center,
                                                  unit: unit,
                                                  slots: slots,
                                                  visibleSlotCount: 8)
        #expect(pulledResult.zone == .mainRing)
        #expect(pulledResult.state.expandedFolderSlot == nil)
        #expect(pulledResult.state.suppressedFolderSlot == 0)
        #expect(pulledResult.state.suppressedCollapseDistance == 162)
        #expect(pulledResult.shouldScheduleDebounceForSlot == nil)

        // Moving further inward keeps updating min suppressedCollapseDistance without re-expanding.
        let furtherIn = RingSubArcPointer.step(state: pulledResult.state,
                                               cursor: CGPoint(x: center.x, y: center.y + 140),
                                               ringCenter: center,
                                               unit: unit,
                                               slots: slots,
                                               visibleSlotCount: 8)
        #expect(furtherIn.state.suppressedCollapseDistance == 140)
        #expect(furtherIn.shouldScheduleDebounceForSlot == nil)

        // Pushing outward again >= 140 + 18 = 158 clears suppression and re-schedules debounce.
        let pushAgain = RingSubArcPointer.step(state: furtherIn.state,
                                               cursor: CGPoint(x: center.x, y: center.y + 158),
                                               ringCenter: center,
                                               unit: unit,
                                               slots: slots,
                                               visibleSlotCount: 8)
        #expect(pushAgain.state.suppressedFolderSlot == nil)
        #expect(pushAgain.shouldScheduleDebounceForSlot == 0)

        // Leaving sector or entering dead zone also clears suppression cleanly.
        let deadZoneClear = RingSubArcPointer.step(state: furtherIn.state,
                                                   cursor: CGPoint(x: center.x, y: center.y + 20),
                                                   ringCenter: center,
                                                   unit: unit,
                                                   slots: slots,
                                                   visibleSlotCount: 8)
        #expect(deadZoneClear.state == .collapsed)

        let neighborClear = RingSubArcPointer.step(state: furtherIn.state,
                                                   cursor: CGPoint(x: center.x + 120, y: center.y),
                                                   ringCenter: center,
                                                   unit: unit,
                                                   slots: slots,
                                                   visibleSlotCount: 8)
        #expect(neighborClear.state == .collapsed)

        // Main-ring expand (d_open = 64) -> push into outerArc -> pull back to <= 84pt collapses immediately.
        let mainPoint = CGPoint(x: center.x, y: center.y + 64)
        expanded = RingSubArcPointer.expandPendingFolder(
            state: RingSubArcPointer.step(state: .collapsed,
                                          cursor: mainPoint,
                                          ringCenter: center,
                                          unit: unit,
                                          slots: slots,
                                          visibleSlotCount: 8).state,
            expectedFolderSlot: 0,
            ringCenter: center,
            unit: unit,
            slots: slots,
            visibleSlotCount: 8,
            visibleFrame: visibleFrame,
            cursor: mainPoint)
        let inOuter = RingSubArcPointer.step(state: expanded,
                                             cursor: CGPoint(x: center.x, y: center.y + 120),
                                             ringCenter: center,
                                             unit: unit,
                                             slots: slots,
                                             visibleSlotCount: 8).state
        #expect(inOuter.isCursorInOuterBand)
        let backAtMainEdge = RingSubArcPointer.step(state: inOuter,
                                                    cursor: CGPoint(x: center.x, y: center.y + 84),
                                                    ringCenter: center,
                                                    unit: unit,
                                                    slots: slots,
                                                    visibleSlotCount: 8)
        #expect(backAtMainEdge.state.expandedFolderSlot == nil)
        #expect(backAtMainEdge.state.suppressedFolderSlot == 0)
    }

    @Test
    func edgeFallbackFocusesChildOnExpandWhenOutwardRoomBelowThreshold() {
        let visibleFrame = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let center = CGPoint(x: 500, y: 800)
        let unit: CGFloat = 0.5
        let slots = makeSlots(withFolderAt: 0, folder: makeFolder(count: 3), normalSlotAt: 2)

        // Only 10pt away from visibleFrame.maxY (< 18pt outward room).
        let nearTopEdgeCursor = CGPoint(x: center.x, y: 990)
        let pending = RingSubArcPointer.step(state: .collapsed,
                                             cursor: nearTopEdgeCursor,
                                             ringCenter: center,
                                             unit: unit,
                                             slots: slots,
                                             visibleSlotCount: 8).state
        let expanded = RingSubArcPointer.expandPendingFolder(state: pending,
                                                             expectedFolderSlot: 0,
                                                             ringCenter: center,
                                                             unit: unit,
                                                             slots: slots,
                                                             visibleSlotCount: 8,
                                                             visibleFrame: visibleFrame,
                                                             cursor: nearTopEdgeCursor)
        #expect(expanded.expandedFolderSlot == 0)
        #expect(expanded.anchorDistance == 190)
        #expect(expanded.isCursorInOuterBand)
        #expect(expanded.focusedItemIndex == 1)

        // Pulling inward <= d_open - 18 (172pt) still collapses cleanly.
        let collapsed = RingSubArcPointer.step(state: expanded,
                                               cursor: CGPoint(x: center.x, y: center.y + 172),
                                               ringCenter: center,
                                               unit: unit,
                                               slots: slots,
                                               visibleSlotCount: 8)
        #expect(collapsed.state.expandedFolderSlot == nil)
        #expect(collapsed.state.suppressedFolderSlot == 0)
    }

    @Test
    func outerArcFocusLocksFarAwaySupportsSnapMarginHysteresisAndOverflowExit() throws {
        let center = CGPoint(x: 500, y: 500)
        let unit: CGFloat = 0.5
        let visibleFrame = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        // Folder at slot 0 (12 o'clock), 3 items (-26°, 0°, +26°, halfSpan = 43°).
        let slots = makeSlots(withFolderAt: 0, folder: makeFolder(count: 3), normalSlotAt: 2)

        let folderPoint = CGPoint(x: center.x, y: center.y + 64)
        let pending = RingSubArcPointer.step(state: .collapsed,
                                             cursor: folderPoint,
                                             ringCenter: center,
                                             unit: unit,
                                             slots: slots,
                                             visibleSlotCount: 8).state
        var state = RingSubArcPointer.expandPendingFolder(state: pending,
                                                          expectedFolderSlot: 0,
                                                          ringCenter: center,
                                                          unit: unit,
                                                          slots: slots,
                                                          visibleSlotCount: 8,
                                                          visibleFrame: visibleFrame)

        // Move far outward (500pt) straight toward center child item (index 1).
        let farCenterChild = CGPoint(x: center.x, y: center.y + 500)
        let focusCenter = RingSubArcPointer.step(state: state,
                                                 cursor: farCenterChild,
                                                 ringCenter: center,
                                                 unit: unit,
                                                 slots: slots,
                                                 visibleSlotCount: 8)
        state = focusCenter.state
        #expect(focusCenter.zone == .outerArc)
        #expect(state.isCursorInOuterBand)
        #expect(state.focusedItemIndex == 1)

        // Inside 18° forgiving margin past right end (halfSpan 43° + 10° = 53° clockwise from 90° -> angle = 37°): stays locked on item 2.
        let marginAngleRad = (90.0 - 53.0) * .pi / 180.0
        let snapPoint = CGPoint(x: center.x + cos(marginAngleRad) * 400,
                                y: center.y + sin(marginAngleRad) * 400)
        let snapResult = RingSubArcPointer.step(state: state,
                                                cursor: snapPoint,
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8)
        #expect(snapResult.zone == .outerArc)
        #expect(snapResult.state.focusedItemIndex == 2)
        state = snapResult.state

        // 4pt hysteresis: pulling cursor to (outerRadius - 2) * unit = 85pt stays locked in outer arc.
        let hysteresisPoint = CGPoint(x: center.x + cos(marginAngleRad) * ((RingPresentation.outerRadius - 2) * unit),
                                      y: center.y + sin(marginAngleRad) * ((RingPresentation.outerRadius - 2) * unit))
        let hysteresisResult = RingSubArcPointer.step(state: state,
                                                      cursor: hysteresisPoint,
                                                      ringCenter: center,
                                                      unit: unit,
                                                      slots: slots,
                                                      visibleSlotCount: 8)
        #expect(hysteresisResult.zone == .outerArc)
        #expect(hysteresisResult.state.isCursorInOuterBand)

        // Release on child item launches that child item and advances RingSession cleanly.
        #expect(RingSubArcPointer.releaseAction(state: state,
                                                cursor: snapPoint,
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8) == .launchSubArcItem(folderSlot: 0, itemIndex: 2))

        let session = RingSession(config: LauncherConfiguration(version: 1, slots: slots, visibleSlotCount: 8))
        session.trigger()
        guard case .folder(let folder) = slots[0].action else {
            Issue.record("Expected folder action")
            return
        }
        let outcome = session.click(leafAction: folder.items[2].action, slotID: folder.items[2].id)
        if case .launch(let request) = outcome {
            #expect(request.action == folder.items[2].action.asSlotAction)
        } else {
            Issue.record("Expected child launch outcome")
        }

        // Pulling below exit threshold (outerRadius - 6) * unit exits outer arc cleanly back to main ring.
        let exitHysteresisPoint = CGPoint(x: center.x,
                                          y: center.y + ((RingPresentation.outerRadius - 6) * unit))
        let exited = RingSubArcPointer.step(state: state,
                                            cursor: exitHysteresisPoint,
                                            ringCenter: center,
                                            unit: unit,
                                            slots: slots,
                                            visibleSlotCount: 8)
        #expect(exited.zone == .mainRing)
        #expect(!exited.state.isCursorInOuterBand)

        // Exceeding 18° margin past arc end (e.g. 90° away at 3 o'clock -> slot 2) collapses sub-arc and selects main slot 2.
        let overflowPoint = CGPoint(x: center.x + 240, y: center.y)
        let overflowed = RingSubArcPointer.step(state: state,
                                                cursor: overflowPoint,
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8)
        #expect(overflowed.state == .collapsed)
        #expect(overflowed.mainSlotIndex == 2)
    }

    // MARK: - Center Copy, Haptics & Return Target

    @Test
    func centerCopyRespectsModesAndShowCenterLabelSetting() {
        #expect(RingCenter.folderText(name: "开发", itemCount: 3, showCenterLabel: true)
            == RingCenterText(title: "开发", action: "3 项 · 向外滑选"))
        #expect(RingCenter.folderText(name: "开发", itemCount: 0, showCenterLabel: true)
            == RingCenterText(title: "开发", action: "空文件夹"))
        #expect(RingCenter.folderText(name: "开发", itemCount: 3, showCenterLabel: false)
            == RingCenterText(title: nil, action: nil))

        #expect(RingCenter.subArcItemText(name: "Safari", mode: .holdToLaunch, showCenterLabel: true)
            == RingCenterText(title: "Safari", action: "松手启动"))
        #expect(RingCenter.subArcItemText(name: "Safari", mode: .angularClick, showCenterLabel: true)
            == RingCenterText(title: "Safari", action: "点击启动"))
        #expect(RingCenter.subArcItemText(name: "Safari", mode: .holdToLaunch, showCenterLabel: false)
            == RingCenterText(title: nil, action: nil))
    }

    @Test
    func subArcHapticsAndPreviousAppReturnTarget() {
        let slots = makeSlots(withFolderAt: 0, folder: makeFolder(count: 3), normalSlotAt: 2)
        var haptics = RingHapticFeedbackState()

        let enterMain0 = haptics.handleSubArcPointerUpdate(target: .mainSlot(0), slots: slots, isRingVisible: true, isEnabled: true)
        let stayMain0 = haptics.handleSubArcPointerUpdate(target: .mainSlot(0), slots: slots, isRingVisible: true, isEnabled: true)
        let enterSub0 = haptics.handleSubArcPointerUpdate(target: .subArcItem(folderSlot: 0, itemIndex: 0), slots: slots, isRingVisible: true, isEnabled: true)
        let enterSub1 = haptics.handleSubArcPointerUpdate(target: .subArcItem(folderSlot: 0, itemIndex: 1), slots: slots, isRingVisible: true, isEnabled: true)
        let staySub1 = haptics.handleSubArcPointerUpdate(target: .subArcItem(folderSlot: 0, itemIndex: 1), slots: slots, isRingVisible: true, isEnabled: true)
        let moveMain2 = haptics.handleSubArcPointerUpdate(target: .mainSlot(2), slots: slots, isRingVisible: true, isEnabled: true)

        #expect(enterMain0)
        #expect(!stayMain0)
        #expect(enterSub0)
        #expect(enterSub1)
        #expect(!staySub1)
        #expect(moveMain2)

        let tracker = PreviousAppTracker(ownProcessIdentifier: 100, ownBundleIdentifier: "com.jusda.ring")
        let safari = RunningAppIdentity(processIdentifier: 200,
                                        bundleIdentifier: "com.apple.Safari",
                                        bundlePath: "/Applications/Safari.app",
                                        displayName: "Safari")
        let notes = RunningAppIdentity(processIdentifier: 201,
                                       bundleIdentifier: "com.apple.Notes",
                                       bundlePath: "/System/Applications/Notes.app",
                                       displayName: "Notes")
        tracker.recordActivation(notes)
        tracker.recordActivation(safari)

        let returned = tracker.returnTarget(forLeaf: .app(sampleAppA), frontmost: safari, isEnabled: true)
        #expect(returned == notes)
        #expect(tracker.returnTarget(forLeaf: .webURL(sampleWeb), frontmost: safari, isEnabled: true) == nil)
    }
}
