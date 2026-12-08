import CoreGraphics
import Foundation
import Testing
@testable import RingCore

struct ConcentricFolderModelTests {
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
