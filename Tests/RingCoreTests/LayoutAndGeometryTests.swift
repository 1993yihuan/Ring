import XCTest
@testable import RingCore
import CoreGraphics

final class LayoutTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let visible = CGRect(x: 0, y: 0, width: 1512, height: 950)

    func testGeometryFitsOnScreenAtMousePoint() {
        let mouse = CGPoint(x: 700, y: 500)
        let geometry = RingLayout.geometry(slotCount: 8,
                                           mouse: mouse,
                                           screens: [screen],
                                           visibleFrames: [visible])
        let unwrapped = try! XCTUnwrap(geometry)
        XCTAssertTrue(unwrapped.panelFrame.minX >= visible.minX)
        XCTAssertTrue(unwrapped.panelFrame.minY >= visible.minY)
        XCTAssertTrue(unwrapped.panelFrame.maxX <= visible.maxX)
        XCTAssertTrue(unwrapped.panelFrame.maxY <= visible.maxY)
        XCTAssertTrue(unwrapped.panelFrame.insetBy(dx: -1, dy: -1).contains(mouse))
        XCTAssertEqual(unwrapped.iconFrames.count, 8)
    }

    func testGeometryShiftsInwardNearTopRightCorner() {
        let mouse = CGPoint(x: 1500, y: 970)
        let geometry = RingLayout.geometry(slotCount: 8,
                                           mouse: mouse,
                                           screens: [screen],
                                           visibleFrames: [visible])
        let unwrapped = try! XCTUnwrap(geometry)
        XCTAssertGreaterThanOrEqual(unwrapped.panelFrame.minX, visible.minX)
        XCTAssertLessThanOrEqual(unwrapped.panelFrame.maxX, visible.maxX)
        XCTAssertLessThanOrEqual(unwrapped.panelFrame.maxY, visible.maxY)
    }

    func testGeometryHandlesNegativeOriginScreen() {
        let left = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let mouse = CGPoint(x: -1900, y: 800)
        let geometry = RingLayout.geometry(slotCount: 8,
                                           mouse: mouse,
                                           screens: [screen, left],
                                           visibleFrames: [visible, left])
        let unwrapped = try! XCTUnwrap(geometry)
        XCTAssertTrue(unwrapped.panelFrame.minX >= left.minX)
        XCTAssertTrue(unwrapped.panelFrame.maxX <= left.maxX)
        XCTAssertTrue(unwrapped.panelFrame.minY >= left.minY)
    }

    func testScreenSelectionFollowsMouseNotMainScreen() {
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        XCTAssertEqual(RingLayout.screenIndex(for: CGPoint(x: -100, y: 100), screens: [screen, left]), 1)
        XCTAssertEqual(RingLayout.screenIndex(for: CGPoint(x: 100, y: 100), screens: [screen, left]), 0)
    }

    func testScreenSelectionFallsBackToNearest() {
        let other = CGRect(x: 2000, y: 0, width: 1000, height: 800)
        XCTAssertEqual(RingLayout.screenIndex(for: CGPoint(x: 1900, y: 100), screens: [screen, other]), 1)
        XCTAssertNil(RingLayout.screenIndex(for: CGPoint(x: 0, y: 0), screens: []))
    }

    func testTinyScreenShrinksThenReportsUnsupported() {
        let tiny = CGRect(x: 0, y: 0, width: 90, height: 90)
        let geometry = RingLayout.geometry(slotCount: 8,
                                           mouse: CGPoint(x: 45, y: 45),
                                           screens: [tiny],
                                           visibleFrames: [tiny])
        XCTAssertNotNil(geometry)
        let micro = CGRect(x: 0, y: 0, width: 30, height: 30)
        XCTAssertNil(RingLayout.geometry(slotCount: 8,
                                         mouse: CGPoint(x: 15, y: 15),
                                         screens: [micro],
                                         visibleFrames: [micro]))
    }

    /// What the user asked for: everything at half the website's size on a normal screen.
    /// 面板 424→212、外径 344→172、内孔直径 168→84、图标 63.2→31.6、图标圆心半径 128→64。
    func testNormalScreenDrawsTheRingAtHalfTheWebsiteSize() {
        let geometry = try! XCTUnwrap(RingLayout.geometry(slotCount: 8,
                                                          mouse: CGPoint(x: 700, y: 500),
                                                          screens: [screen],
                                                          visibleFrames: [visible]))
        let plate = geometry.plateRect
        XCTAssertEqual(geometry.panelFrame.width, 212, accuracy: 0.001, "面板应减半")
        XCTAssertEqual(plate.width, 172, accuracy: 0.001, "环外径应减半")
        XCTAssertEqual(RingPresentation.innerRadius(plateRect: plate) * 2, 84, accuracy: 0.001,
                       "内孔直径应减半")
        XCTAssertEqual(geometry.cancelFrame.width, 84, accuracy: 0.001, "取消区应等于可见内孔")
        XCTAssertEqual(RingPresentation.iconRect(hitFrame: geometry.iconFrames[0], isHovered: false).width,
                       31.6, accuracy: 0.001, "图标应减半")
        let centre = CGPoint(x: plate.midX, y: plate.midY)
        let distance = ((geometry.iconFrames[0].midX - centre.x) * (geometry.iconFrames[0].midX - centre.x)
            + (geometry.iconFrames[0].midY - centre.y) * (geometry.iconFrames[0].midY - centre.y)).squareRoot()
        XCTAssertEqual(distance, 64, accuracy: 0.001, "图标圆心半径应减半")
    }

    func testHitTestDistinguishesSlotCancelEmptyAndOutside() {
        let mouse = CGPoint(x: 700, y: 500)
        let geometry = try! XCTUnwrap(RingLayout.geometry(slotCount: 8,
                                                         mouse: mouse,
                                                         screens: [screen],
                                                         visibleFrames: [visible]))
        let firstIcon = geometry.iconFrames[0]
        let slotPoint = CGPoint(x: geometry.panelFrame.minX + firstIcon.midX,
                                y: geometry.panelFrame.minY + firstIcon.midY)
        XCTAssertEqual(RingLayout.hitTest(geometry, screenPoint: slotPoint), .slot(0))

        let cancel = geometry.cancelFrame
        let cancelPoint = CGPoint(x: geometry.panelFrame.minX + cancel.midX,
                                  y: geometry.panelFrame.minY + cancel.midY)
        XCTAssertEqual(RingLayout.hitTest(geometry, screenPoint: cancelPoint), .cancel)

        let padding = CGPoint(x: geometry.panelFrame.minX + 2, y: geometry.panelFrame.maxY - 2)
        XCTAssertEqual(RingLayout.hitTest(geometry, screenPoint: padding), .empty)

        let outside = CGPoint(x: geometry.panelFrame.maxX + 40, y: geometry.panelFrame.midY)
        XCTAssertEqual(RingLayout.hitTest(geometry, screenPoint: outside), .outside)
    }

    func testSlotCountUsesOnlyConfiguredSlots() {
        let geometry = try! XCTUnwrap(RingLayout.geometry(slotCount: 3,
                                                         mouse: CGPoint(x: 400, y: 400),
                                                         screens: [screen],
                                                         visibleFrames: [visible]))
        XCTAssertEqual(geometry.iconFrames.count, 3)
    }

    /// Slot 1 sits at the top and the order runs clockwise, so the list number, the
    /// settings preview and the real ring all mean the same position.
    func testSlotOffsetsStartAtTopAndRunClockwise() {
        let top = RingLayout.slotOffset(0, count: 8)
        XCTAssertEqual(top.x, 0, accuracy: 1e-9)
        XCTAssertEqual(top.y, 1, accuracy: 1e-9)

        let upperRight = RingLayout.slotOffset(1, count: 8)
        XCTAssertEqual(upperRight.x, 0.7071067811865476, accuracy: 1e-9)
        XCTAssertEqual(upperRight.y, 0.7071067811865476, accuracy: 1e-9)

        let right = RingLayout.slotOffset(2, count: 8)
        XCTAssertEqual(right.x, 1, accuracy: 1e-9)
        XCTAssertEqual(right.y, 0, accuracy: 1e-9)

        let bottom = RingLayout.slotOffset(4, count: 8)
        XCTAssertEqual(bottom.y, -1, accuracy: 1e-9)

        let left = RingLayout.slotOffset(6, count: 8)
        XCTAssertEqual(left.x, -1, accuracy: 1e-9)
    }

    /// The hit test reads the same frames the panel draws, so a wrong order would also
    /// mean clicking one icon launches another.
    func testFirstIconIsTheTopOneAndSecondIsToItsRight() {
        let geometry = try! XCTUnwrap(RingLayout.geometry(slotCount: 8,
                                                         mouse: CGPoint(x: 700, y: 500),
                                                         screens: [screen],
                                                         visibleFrames: [visible]))
        let first = geometry.iconFrames[0]
        let second = geometry.iconFrames[1]
        let fifth = geometry.iconFrames[4]
        XCTAssertEqual(first.midX, geometry.cancelFrame.midX, accuracy: 0.5)
        XCTAssertGreaterThan(first.minY, geometry.cancelFrame.maxY)
        XCTAssertGreaterThan(second.midX, first.midX)
        XCTAssertLessThan(second.midY, first.midY)
        XCTAssertGreaterThan(second.midY, geometry.cancelFrame.midY)
        XCTAssertLessThan(fifth.maxY, geometry.cancelFrame.minY)

        let highest = geometry.iconFrames.enumerated().max { $0.element.midY < $1.element.midY }?.offset
        XCTAssertEqual(highest, 0)
    }

    /// The plate is the ring's own circle: narrower than the square panel (a rounded
    /// rectangle would be full width) and wide enough that no icon tile touches its edge.
    func testPlateIsACircleThatFitsEveryIconTile() {
        let geometry = try! XCTUnwrap(RingLayout.geometry(slotCount: 8,
                                                         mouse: CGPoint(x: 700, y: 500),
                                                         screens: [screen],
                                                         visibleFrames: [visible]))
        let plate = geometry.plateRect
        XCTAssertEqual(plate.width, plate.height, accuracy: 0.001, "plate must be a circle")
        XCTAssertLessThan(plate.width, geometry.panelFrame.width, "a full-width plate is a rounded rectangle, not a ring")
        XCTAssertEqual(plate.midX, geometry.panelFrame.width / 2, accuracy: 0.001)
        XCTAssertEqual(plate.midY, geometry.panelFrame.height / 2, accuracy: 0.001)

        let centre = CGPoint(x: geometry.panelFrame.width / 2, y: geometry.panelFrame.height / 2)
        for frame in geometry.iconFrames {
            for isHovered in [false, true] {
                let icon = RingPresentation.iconRect(hitFrame: frame, isHovered: isHovered)
                let dx = icon.midX - centre.x
                let dy = icon.midY - centre.y
                let reach = (dx * dx + dy * dy).squareRoot() + icon.width / 2
                XCTAssertLessThanOrEqual(reach, plate.width / 2, "图标越过环外轮廓")
            }
        }
    }

    /// A hovered icon grows and lifts, but must stay inside its clickable frame: a
    /// visible overhang would be a dead pixel the user expects to click.
    func testHoveredIconStaysInsideItsHitFrame() {
        let geometry = try! XCTUnwrap(RingLayout.geometry(slotCount: 8,
                                                         mouse: CGPoint(x: 700, y: 500),
                                                         screens: [screen],
                                                         visibleFrames: [visible]))
        for frame in geometry.iconFrames {
            let idle = RingPresentation.iconRect(hitFrame: frame, isHovered: false)
            let hovered = RingPresentation.iconRect(hitFrame: frame, isHovered: true)
            XCTAssertTrue(frame.contains(idle), "静态图标超出命中框")
            XCTAssertTrue(frame.contains(hovered), "悬停图标超出命中框：看得见却点不到")
            XCTAssertGreaterThan(hovered.width, idle.width)
        }
    }

    /// Pure geometry extraction must produce bit-for-bit identical geometry to runtime launcher layout.
    func testPureGeometryExtractionMatchesRuntimeLayout() {
        for count in 3...8 {
            let mouse = CGPoint(x: 650, y: 450)
            let runtimeGeometry = try! XCTUnwrap(RingLayout.geometry(slotCount: count,
                                                                     mouse: mouse,
                                                                     screens: [screen],
                                                                     visibleFrames: [visible]))
            let side = runtimeGeometry.panelFrame.width
            let extracted = RingLayout.geometry(slotCount: count,
                                                side: side,
                                                panelOrigin: runtimeGeometry.panelFrame.origin)

            XCTAssertEqual(extracted.panelFrame, runtimeGeometry.panelFrame, "Panel frames must match exactly")
            XCTAssertEqual(extracted.iconFrames, runtimeGeometry.iconFrames, "Icon frames must match exactly")
            XCTAssertEqual(extracted.cancelFrame, runtimeGeometry.cancelFrame, "Cancel frame must match exactly")
            XCTAssertEqual(extracted.iconSize, runtimeGeometry.iconSize, accuracy: 0.0001, "Icon size must match")
            XCTAssertEqual(extracted.plateInset, runtimeGeometry.plateInset, accuracy: 0.0001, "Plate inset must match")
            XCTAssertEqual(extracted.plateRect, runtimeGeometry.plateRect, "Plate rect must match")
        }
    }

    /// Pure geometry scales proportionally across arbitrary sizes without being clamped to 0.5 default scale.
    func testPureGeometryScalesProportionallyAcrossArbitrarySides() {
        let smallSide: CGFloat = 100
        let largeSide: CGFloat = 424 // nominal full canvas scale
        for count in 3...8 {
            let small = RingLayout.geometry(slotCount: count, side: smallSide)
            let large = RingLayout.geometry(slotCount: count, side: largeSide)

            let scaleRatio = largeSide / smallSide // 4.24
            XCTAssertEqual(large.iconSize / small.iconSize, scaleRatio, accuracy: 0.001)
            XCTAssertEqual(large.plateInset / small.plateInset, scaleRatio, accuracy: 0.001)
            XCTAssertEqual(large.cancelFrame.width / small.cancelFrame.width, scaleRatio, accuracy: 0.001)
            XCTAssertEqual(large.plateRect.width / small.plateRect.width, scaleRatio, accuracy: 0.001)

            // At nominal 424, plate diameter should be exactly 2 * 172 = 344, inset 40
            XCTAssertEqual(large.panelFrame.width, 424, accuracy: 0.001)
            XCTAssertEqual(large.plateInset, 40, accuracy: 0.001)
            XCTAssertEqual(large.plateRect.width, 344, accuracy: 0.001)
            XCTAssertEqual(large.plateRect.midX, 212, accuracy: 0.001)
            XCTAssertEqual(large.plateRect.midY, 212, accuracy: 0.001)
        }
    }

    /// All slot counts (3..8) keep non-overlapping hit frames, centered layout and clear center opening.
    func testPureGeometryMaintainsNoOverlapAndCenteredAtAllSlotCounts() {
        let sides: [CGFloat] = [120, 200, 280, 360, 500]
        for side in sides {
            for count in 3...8 {
                let geom = RingLayout.geometry(slotCount: count, side: side)
                XCTAssertEqual(geom.iconFrames.count, count)
                XCTAssertEqual(geom.panelFrame.size, CGSize(width: side, height: side))

                // Plate is centered
                XCTAssertEqual(geom.plateRect.midX, side / 2, accuracy: 0.001)
                XCTAssertEqual(geom.plateRect.midY, side / 2, accuracy: 0.001)

                // Cancel frame is centered
                XCTAssertEqual(geom.cancelFrame.midX, side / 2, accuracy: 0.001)
                XCTAssertEqual(geom.cancelFrame.midY, side / 2, accuracy: 0.001)

                // Center hole and icons maintain clear radial separation
                let discRadius = geom.cancelFrame.width / 2
                let unit = side / (2 * (RingPresentation.outerRadius + RingPresentation.shadowInset))
                let iconDrawnRadius = RingPresentation.iconSize * unit / 2
                let centre = CGPoint(x: side / 2, y: side / 2)
                for frame in geom.iconFrames {
                    let distance = hypot(frame.midX - centre.x, frame.midY - centre.y)
                    XCTAssertGreaterThanOrEqual(distance, discRadius + iconDrawnRadius, "图标绘制圆不应侵入中心取消孔")
                    XCTAssertTrue(geom.panelFrame.contains(frame), "槽位命中框必须落在面板内")
                }

                // No two icon frames overlap
                for i in 0..<count {
                    for j in (i + 1)..<count {
                        XCTAssertFalse(geom.iconFrames[i].intersects(geom.iconFrames[j]),
                                       "\(count) 槽在边长 \(side) 下槽位 \(i) 与 \(j) 重叠")
                    }
                }
            }
        }
    }

    /// Pure geometry handles zero or negative side safely without crashing or returning NaN.
    func testPureGeometryZeroAndNegativeSideSafety() {
        for badSide in [CGFloat(0), CGFloat(-50)] {
            let geom = RingLayout.geometry(slotCount: 6, side: badSide)
            XCTAssertEqual(geom.panelFrame.width, 0)
            XCTAssertEqual(geom.panelFrame.height, 0)
            XCTAssertEqual(geom.iconFrames.count, 6)
            for frame in geom.iconFrames {
                XCTAssertFalse(frame.origin.x.isNaN)
                XCTAssertFalse(frame.origin.y.isNaN)
            }
        }
    }
}

final class RingCenterTests: XCTestCase {
    private let names = ["微信", "", "OpenBot"]
    private let filled = [true, false, true]

    func testHoverOnFilledSlotNamesThatApp() {
        XCTAssertEqual(RingCenter.hover(index: 0, names: names, filled: filled), .slot("微信"))
        XCTAssertEqual(RingCenter.hover(index: 2, names: names, filled: filled), .slot("OpenBot"))
    }

    func testHoverOnEmptySlotDoesNotBorrowANeighbourName() {
        XCTAssertEqual(RingCenter.hover(index: 1, names: names, filled: filled), .emptySlot)
    }

    func testNoHoverOrUnknownIndexSaysNothing() {
        XCTAssertEqual(RingCenter.hover(index: nil, names: names, filled: filled), .none)
        XCTAssertEqual(RingCenter.hover(index: 7, names: names, filled: filled), .none)
    }

    func testCentreTextForEachHoverState() {
        let shown = RingCenter.text(for: .slot("微信"), showCenterLabel: true)
        XCTAssertEqual(shown.title, "微信")
        XCTAssertNil(shown.action)

        let hidden = RingCenter.text(for: .slot("微信"), showCenterLabel: false)
        XCTAssertNil(hidden.title, "关闭开关时中心完全空白：不显示名字")
        XCTAssertNil(hidden.action, "关闭开关时中心完全空白：不显示提示")

        let empty = RingCenter.text(for: .emptySlot)
        XCTAssertEqual(empty.title, "空位")
        XCTAssertEqual(empty.action, "点击取消")

        let emptyHidden = RingCenter.text(for: .emptySlot, showCenterLabel: false)
        XCTAssertNil(emptyHidden.title, "关闭开关时中心完全空白：不显示空位")
        XCTAssertNil(emptyHidden.action, "关闭开关时中心完全空白：不显示点击取消")

        let idle = RingCenter.text(for: .none)
        XCTAssertNil(idle.title)
        XCTAssertNil(idle.action)

        let idleHidden = RingCenter.text(for: .none, showCenterLabel: false)
        XCTAssertNil(idleHidden.title)
        XCTAssertNil(idleHidden.action)
    }

    /// The user removed both cancel hints from the middle of the ring: no decision, in
    /// either entry, puts "松开取消" or "Esc 取消" there again.
    func testCentreNeverShowsACancelHint() {
        let decisions = [
            RingCenter.text(for: .none, showCenterLabel: true),
            RingCenter.text(for: .none, showCenterLabel: false),
            RingCenter.text(for: .emptySlot, showCenterLabel: true),
            RingCenter.text(for: .emptySlot, showCenterLabel: false),
            RingCenter.text(for: .slot("微信"), showCenterLabel: true),
            RingCenter.text(for: .slot("微信"), showCenterLabel: false)
        ]
        for copy in decisions {
            XCTAssertNotEqual(copy.title, "松开取消")
            XCTAssertNotEqual(copy.action, "松开取消")
            XCTAssertNotEqual(copy.title, "Esc 取消")
            XCTAssertNotEqual(copy.action, "Esc 取消")
        }
    }

}

final class SlotCountTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let visibleFrame = CGRect(x: 0, y: 0, width: 1512, height: 950)

    private func app(_ name: String) -> AppReference {
        AppReference(bundleIdentifier: "com.example.\(name)", displayName: name, path: "/Applications/\(name).app")
    }

    private func configuration(visible: Int, filled: [Int: String]) -> LauncherConfiguration {
        var slots = LauncherConfiguration.empty().slots
        for (index, name) in filled { slots[index].action = .app(app(name)) }
        return LauncherConfiguration(slots: slots, visibleSlotCount: visible).normalized()
    }

    // MARK: - Storage

    func testMissingVisibleCountDefaultsToEight() throws {
        // A file written before the field existed: no "visibleSlotCount" key at all.
        let legacy: [String: Any] = [
            "version": 1,
            "slots": (0..<8).map { _ in ["id": UUID().uuidString, "app": NSNull()] }
        ]
        let data = try JSONSerialization.data(withJSONObject: legacy)
        let decoded = try LauncherConfiguration.decoded(from: data)
        XCTAssertEqual(decoded.visibleSlotCount, 8)
        XCTAssertEqual(decoded.slots.count, 8)
    }

    func testOutOfRangeVisibleCountIsRejected() {
        for count in [2, 9, 0, -1] {
            let configuration = LauncherConfiguration(slots: LauncherConfiguration.empty().slots, visibleSlotCount: count)
            XCTAssertThrowsError(try configuration.validate()) { error in
                XCTAssertEqual(error as? ConfigurationError, .invalidVisibleSlotCount(count))
            }
        }
    }

    func testWrongVisibleCountTypeIsADecodingError() {
        let json = """
        {"version": 1, "visibleSlotCount": "many", "slots": []}
        """
        XCTAssertThrowsError(try LauncherConfiguration.decoded(from: Data(json.utf8))) { error in
            guard case ConfigurationError.decoding = error else { return XCTFail("expected decoding error, got \(error)") }
        }
    }

    func testShortSlotListIsPaddedButKeepsItsVisibleCount() throws {
        let short = LauncherConfiguration(version: 1,
                                          slots: [Slot(), Slot(), Slot()],
                                          visibleSlotCount: 3)
        let decoded = try LauncherConfiguration.decoded(from: try short.encoded())
        XCTAssertEqual(decoded.slots.count, 8)
        XCTAssertEqual(decoded.visibleSlotCount, 3)
        XCTAssertEqual(decoded.visibleSlots.count, 3)
    }

    /// 8 → 3 → 8 must return the very same apps, ids and order: the hidden tail is stored,
    /// not deleted.
    func testLoweringThenRaisingTheCountRestoresEverySlot() throws {
        let original = configuration(visible: 8, filled: [0: "A", 1: "B", 2: "C", 5: "E", 7: "G"])
        let ids = original.slots.map(\.id)

        var lowered = original
        lowered.visibleSlotCount = 3
        let stored = try LauncherConfiguration.decoded(from: try lowered.encoded())
        XCTAssertEqual(stored.visibleSlotCount, 3)
        XCTAssertEqual(stored.visibleSlots.map { $0.action?.displayName }, ["A", "B", "C"])

        var raised = stored
        raised.visibleSlotCount = 8
        let back = try LauncherConfiguration.decoded(from: try raised.encoded())
        XCTAssertEqual(back.visibleSlotCount, 8)
        XCTAssertEqual(back.slots.map(\.id), ids)
        let expectedNames: [String?] = ["A", "B", "C", nil, nil, "E", nil, "G"]
        XCTAssertEqual(back.slots.map { $0.action?.displayName }, expectedNames)
    }

    func testSaveFailureKeepsThePreviousFile() throws {
        let directory = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SlotStore(directory: directory)
        try store.save(configuration(visible: 8, filled: [0: "A"]))
        let before = try String(contentsOf: store.fileURL, encoding: .utf8)
        let invalid = configuration(visible: 8, filled: [0: "A"])
        var broken = invalid
        broken.visibleSlotCount = 2
        XCTAssertThrowsError(try store.save(broken))
        XCTAssertEqual(try String(contentsOf: store.fileURL, encoding: .utf8), before)
    }

    // MARK: - Session

    func testSessionExposesOnlyTheVisiblePrefix() {
        let session = RingSession(config: configuration(visible: 4, filled: [3: "D", 6: "G"]))
        XCTAssertEqual(session.visibleSlotCount, 4)
        XCTAssertEqual(session.slots.count, 4)
        XCTAssertEqual(session.slots[3].displayName, "D")
    }

    /// A hidden slot must not launch even when its index is passed in directly.
    func testHiddenSlotNeverLaunches() {
        let session = RingSession(config: configuration(visible: 3, filled: [5: "F"]))
        XCTAssertTrue(session.trigger())
        XCTAssertEqual(session.click(slot: 5), .emptySlot)
        XCTAssertEqual(session.launchCount, 0)
        XCTAssertFalse(session.isVisible)
    }

    func testVisibleSlotInAShortRingLaunches() {
        let session = RingSession(config: configuration(visible: 3, filled: [2: "C"]))
        XCTAssertTrue(session.trigger())
        guard case .launch(let request) = session.click(slot: 2) else { return XCTFail("expected launch") }
        XCTAssertEqual(request.action.displayName, "C")
        XCTAssertEqual(session.launchCount, 1)
    }

    func testChangingTheCountHidesAVisibleRing() {
        let session = RingSession(config: configuration(visible: 8, filled: [0: "A"]))
        XCTAssertTrue(session.trigger())
        session.update(config: configuration(visible: 4, filled: [0: "A"]))
        XCTAssertFalse(session.isVisible, "旧几何不能继续配新数量")
        XCTAssertEqual(session.slots.count, 4)
    }

    func testSetActionAndMoveSlotStayInsideTheVisiblePrefix() {
        let session = RingSession(config: configuration(visible: 3, filled: [0: "A", 1: "B", 2: "C"]))
        session.setAction(.app(app("H")), at: 6)
        XCTAssertNil(session.config.slots[6].action, "隐藏位不可通过 setAction 修改")

        let hiddenBefore = session.config.slots[6]
        let moved = SlotReordering.moveSlot(in: session.config, from: 0, to: 5)
        XCTAssertEqual(moved, session.config, "隐藏位参与的重排必须整体无效")
        XCTAssertEqual(moved.slots[6], hiddenBefore)

        let swapped = SlotReordering.moveSlot(in: session.config, from: 0, to: 2)
        XCTAssertEqual(swapped.visibleSlotCount, 3)
        XCTAssertEqual(swapped.slots[0].displayName, "C")
        XCTAssertEqual(swapped.slots[2].displayName, "A")
        XCTAssertEqual(swapped.slots[6], hiddenBefore)
    }

    // MARK: - Geometry for every count

    private func geometry(count: Int) -> RingGeometry {
        try! XCTUnwrap(RingLayout.geometry(slotCount: count,
                                           mouse: CGPoint(x: 700, y: 500),
                                           screens: [screen],
                                           visibleFrames: [visibleFrame]))
    }

    /// 3…8 slots must all keep the middle free: the centre carries the cancel target and
    /// up to three lines, and icons must never reach into it.
    func testEveryCountKeepsTheMiddleClear() {
        for count in LauncherConfiguration.visibleSlotRange {
            let ring = geometry(count: count)
            XCTAssertEqual(ring.iconFrames.count, count, "N=\(count)")
            let discRadius = ring.cancelFrame.width / 2
            XCTAssertGreaterThanOrEqual(ring.cancelFrame.width, 80, "N=\(count) 中心太窄")
            // The drawn icon is an oval inside its frame (inset 6 idle, 3 hovered): the
            // frames' corners are never painted, so the invariant is about drawn shapes.
            let hoverTileRadius = (ring.iconSize - 6) / 2
            let centre = CGPoint(x: ring.panelFrame.midX, y: ring.panelFrame.midY)
            for (index, frame) in ring.iconFrames.enumerated() {
                let distance = ((frame.midX - centre.x) * (frame.midX - centre.x)
                    + (frame.midY - centre.y) * (frame.midY - centre.y)).squareRoot()
                XCTAssertGreaterThanOrEqual(distance, discRadius + hoverTileRadius,
                                            "N=\(count) 图标 \(index) 的绘制圆贴到中心盘")
            }
            XCTAssertTrue(visibleFrame.contains(ring.panelFrame), "N=\(count) 面板超出可见区域")
        }
    }

    func testEveryCountPlacesIconsEvenlyAroundTheCircle() {
        for count in LauncherConfiguration.visibleSlotRange {
            let ring = geometry(count: count)
            let centre = RingPointer.ringCenter(of: ring)
            let angles = ring.iconFrames.map { frame in
                RingPointer.degrees(from: centre,
                                    to: CGPoint(x: ring.panelFrame.minX + frame.midX,
                                                y: ring.panelFrame.minY + frame.midY))
            }
            for index in 1..<count {
                let step = (angles[index] - angles[index - 1] + 360).truncatingRemainder(dividingBy: 360)
                XCTAssertEqual(step, 360 / Double(count), accuracy: 0.5, "N=\(count) 相邻图标不等距")
            }
        }
    }

    func testAngularSelectionFollowsTheConfiguredCount() {
        for count in LauncherConfiguration.visibleSlotRange {
            let ring = geometry(count: count)
            let centre = RingPointer.ringCenter(of: ring)
            let filled = Array(repeating: true, count: count)
            let step = 360 / Double(count)
            for index in 0..<count {
                let radians = (Double(index) * step) * .pi / 180
                let far = CGPoint(x: centre.x + sin(radians) * 400, y: centre.y + cos(radians) * 400)
                XCTAssertEqual(RingPointer.decide(far, activeScreenFrame: screen, geometry: ring, filled: filled).action,
                               .launch(index), "N=\(count) 方向 \(index)")
            }
        }
    }

    func testThreeSlotRingKeepsTheSeamlessSectorAndCentreRules() {
        let ring = geometry(count: 3)
        let centre = RingPointer.ringCenter(of: ring)
        let filled = [true, true, true]
        let step = 360.0 / 3
        // 扇区边界（图标之间）在环心死区外：按角度无缝选中槽 1 并可启动。
        let gap = CGPoint(x: centre.x + sin((step / 2) * .pi / 180) * (ring.plateRect.width / 2 - 2),
                          y: centre.y + cos((step / 2) * .pi / 180) * (ring.plateRect.width / 2 - 2))
        let gapDecision = RingPointer.decide(gap, activeScreenFrame: screen, geometry: ring, filled: filled)
        XCTAssertEqual(gapDecision.slot, 1)
        XCTAssertEqual(gapDecision.action, .launch(1))
        // 环外同方向一致启动。
        let outside = CGPoint(x: centre.x + sin((step / 2) * .pi / 180) * (ring.plateRect.width / 2 + 60),
                              y: centre.y + cos((step / 2) * .pi / 180) * (ring.plateRect.width / 2 + 60))
        XCTAssertEqual(RingPointer.decide(outside, activeScreenFrame: screen, geometry: ring, filled: filled).action, .launch(1))
        // 中心死区仍取消且无方向。
        let centreDecision = RingPointer.decide(centre, activeScreenFrame: screen, geometry: ring, filled: filled)
        XCTAssertNil(centreDecision.slot)
        XCTAssertEqual(centreDecision.action, .cancel)
    }
}

/// The Option gesture: hold the second press, release to launch what is under the pointer.
