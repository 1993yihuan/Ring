import Foundation
import XCTest
@testable import RingCore

final class RingPreviewEditTests: XCTestCase {
    func testNonAdjacentSwapOneAndFourPreservesOthersAndHiddenTail() {
        let id1 = UUID(), id2 = UUID(), id3 = UUID(), id4 = UUID(), id5 = UUID()
        let id6 = UUID(), id7 = UUID(), id8 = UUID()

        let app1 = AppReference(bundleIdentifier: "b1", displayName: "App1", path: "/Applications/App1.app")
        let app2 = AppReference(bundleIdentifier: "b2", displayName: "App2", path: "/Applications/App2.app")
        let app3 = AppReference(bundleIdentifier: "b3", displayName: "App3", path: "/Applications/App3.app")
        let app4 = AppReference(bundleIdentifier: "b4", displayName: "App4", path: "/Applications/App4.app")
        let app5 = AppReference(bundleIdentifier: "b5", displayName: "App5", path: "/Applications/App5.app")
        let hiddenApp6 = AppReference(bundleIdentifier: "b6", displayName: "Hidden6", path: "/Applications/Hidden6.app")

        let slots = [
            Slot(id: id1, action: .app(app1)), // index 0 (Slot 1)
            Slot(id: id2, action: .app(app2)), // index 1 (Slot 2)
            Slot(id: id3, action: .app(app3)), // index 2 (Slot 3)
            Slot(id: id4, action: .app(app4)), // index 3 (Slot 4)
            Slot(id: id5, action: .app(app5)), // index 4 (Slot 5)
            Slot(id: id6, action: .app(hiddenApp6)), // index 5 (Hidden)
            Slot(id: id7, action: nil),
            Slot(id: id8, action: nil)
        ]

        let initialConfig = LauncherConfiguration(slots: slots, visibleSlotCount: 5).normalized()

        // Swap 1 <-> 4 (index 0 <-> index 3)
        let swappedConfig = RingPreviewSlotSwap.swap(in: initialConfig, source: 0, destination: 3)

        // Slot 1 (index 0) must now hold App4, with its original id1
        XCTAssertEqual(swappedConfig.slots[0].id, id1)
        XCTAssertEqual(swappedConfig.slots[0].displayName, "App4")

        // Slot 4 (index 3) must now hold App1, with its original id4
        XCTAssertEqual(swappedConfig.slots[3].id, id4)
        XCTAssertEqual(swappedConfig.slots[3].displayName, "App1")

        // Intermediate slots 2 & 3 must remain untouched
        XCTAssertEqual(swappedConfig.slots[1].id, id2)
        XCTAssertEqual(swappedConfig.slots[1].displayName, "App2")
        XCTAssertEqual(swappedConfig.slots[2].id, id3)
        XCTAssertEqual(swappedConfig.slots[2].displayName, "App3")

        // Slot 5 must remain untouched
        XCTAssertEqual(swappedConfig.slots[4].id, id5)
        XCTAssertEqual(swappedConfig.slots[4].displayName, "App5")

        // Hidden tail (6..8) must remain untouched
        XCTAssertEqual(swappedConfig.slots[5].id, id6)
        XCTAssertEqual(swappedConfig.slots[5].displayName, "Hidden6")
        XCTAssertEqual(swappedConfig.slots[6].id, id7)
        XCTAssertNil(swappedConfig.slots[6].action)
        XCTAssertEqual(swappedConfig.slots[7].id, id8)
        XCTAssertNil(swappedConfig.slots[7].action)

        XCTAssertEqual(swappedConfig.visibleSlotCount, 5)
    }

    func testSwapAndMoveBehavior() {
        let app1 = AppReference(bundleIdentifier: "b1", displayName: "App1", path: "/1.app")
        let app2 = AppReference(bundleIdentifier: "b2", displayName: "App2", path: "/2.app")
        let id0 = UUID(), id1 = UUID(), id2 = UUID()
        let slots = [
            Slot(id: id0, action: .app(app1)),
            Slot(id: id1, action: nil), // empty slot
            Slot(id: id2, action: .app(app2))
        ]
        let config = LauncherConfiguration(slots: slots, visibleSlotCount: 3).normalized()

        // 1. Move occupied slot 0 to empty slot 1: slot 1 gets App1, slot 0 becomes nil, IDs preserved
        let movedToEmpty = RingPreviewSlotSwap.swap(in: config, source: 0, destination: 1)
        XCTAssertEqual(movedToEmpty.slots[0].id, id0)
        XCTAssertNil(movedToEmpty.slots[0].action, "原槽位必须变为空位")
        XCTAssertEqual(movedToEmpty.slots[1].id, id1)
        XCTAssertEqual(movedToEmpty.slots[1].displayName, "App1", "空位目标必须获得移动的应用")
        XCTAssertEqual(movedToEmpty.slots[2].id, id2)
        XCTAssertEqual(movedToEmpty.slots[2].displayName, "App2", "其余槽位保持不变")

        // 2. Swap occupied slot 0 with occupied slot 2: both apps swapped
        let swappedOccupied = RingPreviewSlotSwap.swap(in: config, source: 0, destination: 2)
        XCTAssertEqual(swappedOccupied.slots[0].id, id0)
        XCTAssertEqual(swappedOccupied.slots[0].displayName, "App2")
        XCTAssertEqual(swappedOccupied.slots[2].id, id2)
        XCTAssertEqual(swappedOccupied.slots[2].displayName, "App1")
        XCTAssertNil(swappedOccupied.slots[1].action)

        // 3. RingPreviewSlotSwap refuses dragging from an empty source slot
        let dragFromEmpty = RingPreviewSlotSwap.swap(in: config, source: 1, destination: 2)
        XCTAssertEqual(dragFromEmpty, config, "从空槽拖动必须无操作并保持原配置")

        // 4. RingPreviewSlotSwap refuses swapping with self
        let swapWithSelf = RingPreviewSlotSwap.swap(in: config, source: 0, destination: 0)
        XCTAssertEqual(swapWithSelf, config, "自身互换必须无操作")

        // 5. RingPreviewSlotSwap refuses out-of-bounds indices
        let swapOutOfBounds = RingPreviewSlotSwap.swap(in: config, source: 0, destination: 99)
        XCTAssertEqual(swapOutOfBounds, config, "越界互换必须无操作")
    }

    func testSwapAndSaveRoundTrip() throws {
        let testDir = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: testDir) }

        let store = SlotStore(directory: testDir)
        let id1 = UUID(), id2 = UUID()
        let app1 = AppReference(bundleIdentifier: "b1", displayName: "First", path: "/First.app")
        let app2 = AppReference(bundleIdentifier: "b2", displayName: "Second", path: "/Second.app")

        let config = LauncherConfiguration(slots: [Slot(id: id1, action: .app(app1)), Slot(id: id2, action: .app(app2))],
                                           visibleSlotCount: 4).normalized()
        try store.save(config)

        let loaded = try store.load()
        let swapped = RingPreviewSlotSwap.swap(in: loaded, source: 0, destination: 1)
        try store.save(swapped)

        let reloaded = try store.load()
        XCTAssertEqual(reloaded.slots[0].id, id1)
        XCTAssertEqual(reloaded.slots[0].displayName, "Second")
        XCTAssertEqual(reloaded.slots[1].id, id2)
        XCTAssertEqual(reloaded.slots[1].displayName, "First")
    }

    func testMoveToEmptyAndSaveRoundTrip() throws {
        let testDir = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: testDir) }

        let store = SlotStore(directory: testDir)
        let id1 = UUID(), id2 = UUID(), id3 = UUID(), id4 = UUID()
        let app1 = AppReference(bundleIdentifier: "b1", displayName: "First", path: "/First.app")
        let hiddenApp = AppReference(bundleIdentifier: "b4", displayName: "HiddenApp", path: "/Hidden.app")

        let config = LauncherConfiguration(slots: [
            Slot(id: id1, action: .app(app1)),
            Slot(id: id2, action: nil),
            Slot(id: id3, action: nil),
            Slot(id: id4, action: .app(hiddenApp))
        ], visibleSlotCount: 3).normalized()
        try store.save(config)

        let loaded = try store.load()
        // Move slot 0 (First) to empty slot 1
        let moved = RingPreviewSlotSwap.swap(in: loaded, source: 0, destination: 1)
        try store.save(moved)

        let reloaded = try store.load()
        // Slot 0 is now empty, retains id1
        XCTAssertEqual(reloaded.slots[0].id, id1)
        XCTAssertNil(reloaded.slots[0].action)
        // Slot 1 now holds First, retains id2
        XCTAssertEqual(reloaded.slots[1].id, id2)
        XCTAssertEqual(reloaded.slots[1].displayName, "First")
        // Slot 2 untouched
        XCTAssertEqual(reloaded.slots[2].id, id3)
        XCTAssertNil(reloaded.slots[2].action)
        // Slot 3 (hidden tail) untouched
        XCTAssertEqual(reloaded.slots[3].id, id4)
        XCTAssertEqual(reloaded.slots[3].displayName, "HiddenApp")
    }
}
