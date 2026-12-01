import XCTest
@testable import RingCore
import CoreGraphics

private let start: TimeInterval = 1_000

/// Root of the checkout, derived from this test file rather than from the process,
/// so a bare test run writes inside the project too.
private func projectRootFromSourceFile() -> URL {
    URL(fileURLWithPath: #filePath)          // <root>/Tests/RingCoreTests/RingCoreTests.swift
        .deletingLastPathComponent()          // <root>/Tests/RingCoreTests
        .deletingLastPathComponent()          // <root>/Tests
        .deletingLastPathComponent()          // <root>
}

/// Test data must live inside the project. Setting TMPDIR does not move
/// FileManager.temporaryDirectory in this process (measured), so this never falls back
/// to the system temp directory: it resolves the project from #filePath and fails loudly
/// when that location is not usable.
func testScratchDirectory() -> URL {
    let base: URL
    if let configured = ProcessInfo.processInfo.environment["RING_TEST_DATA_DIR"], !configured.isEmpty {
        base = URL(fileURLWithPath: configured, isDirectory: true)
    } else {
        base = projectRootFromSourceFile().appendingPathComponent("build/test-data", isDirectory: true)
    }
    do {
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    } catch {
        fatalError("Ring 测试数据目录不可用：\(base.path)（\(error)）。测试数据必须留在项目内，不回退系统临时目录。")
    }
    let directory = base.appendingPathComponent("RingTests-\(UUID().uuidString)", isDirectory: true)
    do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
        fatalError("无法创建 Ring 测试数据子目录：\(directory.path)（\(error)）")
    }
    return directory
}

final class OptionDoubleTapRecognizerTests: XCTestCase {
    /// The ring must appear on the second press, not wait for its release.
    func testSecondPressShowsImmediatelyAndReleaseCommits() {
        var recognizer = OptionDoubleTapRecognizer()
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: start), .none)
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.08), .none)
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: start + 0.2), .triggered(.left))
        XCTAssertEqual(recognizer.state, .holding(.left))
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.28), .released(.left))
        XCTAssertEqual(recognizer.state, .idle)
    }

    func testRightSideAlsoTriggersOnPress() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.right), at: start)
        _ = recognizer.handle(.optionUp(.right), at: start + 0.05)
        XCTAssertEqual(recognizer.handle(.optionDown(.right), at: start + 0.15), .triggered(.right))
        XCTAssertEqual(recognizer.handle(.optionUp(.right), at: start + 0.2), .released(.right))
    }

    /// A long hold is the normal way to aim: it must never expire or be treated as a stall.
    func testHoldingSurvivesAnyDuration() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.left), at: start)
        _ = recognizer.handle(.optionUp(.left), at: start + 0.05)
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: start + 0.15), .triggered(.left))
        for offset in [1.0, 5.0, 30.0] {
            XCTAssertEqual(recognizer.timeout(at: start + offset), .none, "按住 \(offset)s 不应超时")
            XCTAssertEqual(recognizer.state, .holding(.left))
        }
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 31), .released(.left))
    }

    func testOtherSideWhileHoldingCollapses() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.left), at: start)
        _ = recognizer.handle(.optionUp(.left), at: start + 0.05)
        _ = recognizer.handle(.optionDown(.left), at: start + 0.15)
        XCTAssertEqual(recognizer.handle(.optionDown(.right), at: start + 0.2), .reset)
        XCTAssertEqual(recognizer.state, .idle)
        XCTAssertEqual(recognizer.handle(.optionUp(.right), at: start + 0.25), .none)
    }

    func testWrongSideReleaseWhileHoldingCollapses() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.left), at: start)
        _ = recognizer.handle(.optionUp(.left), at: start + 0.05)
        _ = recognizer.handle(.optionDown(.left), at: start + 0.15)
        XCTAssertEqual(recognizer.handle(.optionUp(.right), at: start + 0.3), .reset)
        XCTAssertEqual(recognizer.state, .idle)
    }

    func testInterferenceWhileHoldingCollapses() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.left), at: start)
        _ = recognizer.handle(.optionUp(.left), at: start + 0.05)
        _ = recognizer.handle(.optionDown(.left), at: start + 0.15)
        XCTAssertEqual(recognizer.handle(.interference, at: start + 0.2), .reset)
        XCTAssertEqual(recognizer.state, .idle)
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.3), .none)
    }

    func testMixedSidesDoNotTrigger() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.left), at: start)
        _ = recognizer.handle(.optionUp(.left), at: start + 0.05)
        XCTAssertEqual(recognizer.handle(.optionDown(.right), at: start + 0.15), .reset)
        XCTAssertEqual(recognizer.handle(.optionUp(.right), at: start + 0.2), .none)
        XCTAssertEqual(recognizer.state, .idle)
    }

    func testTapGapTooLongDropsOldSequenceAndNeedsFullRetap() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.left), at: start)
        _ = recognizer.handle(.optionUp(.left), at: start + 0.05)
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: start + 0.45), .reset)
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.5), .none)
        XCTAssertEqual(recognizer.state, .awaitingSecondDown(.left))
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: start + 0.6), .triggered(.left))
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.65), .released(.left))
    }

    func testGapWithinThresholdStillTriggers() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.left), at: start)
        _ = recognizer.handle(.optionUp(.left), at: start + 0.05)
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: start + 0.05 + 0.34), .triggered(.left))
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.44), .released(.left))
    }

    func testLongHoldDoesNotCount() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.left), at: start)
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.6), .reset)
        XCTAssertEqual(recognizer.state, .idle)
    }

    func testTimeoutWhileIdleDoesNothing() {
        var recognizer = OptionDoubleTapRecognizer()
        XCTAssertEqual(recognizer.timeout(at: start + 10), .none)
        XCTAssertEqual(recognizer.state, .idle)
    }

    func testTimeoutDropsPendingGap() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.left), at: start)
        _ = recognizer.handle(.optionUp(.left), at: start + 0.05)
        XCTAssertEqual(recognizer.timeout(at: start + 0.5), .reset)
        XCTAssertEqual(recognizer.state, .idle)
    }

    func testInterferenceBreaksSequence() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.left), at: start)
        _ = recognizer.handle(.optionUp(.left), at: start + 0.05)
        XCTAssertEqual(recognizer.handle(.interference, at: start + 0.1), .reset)
        XCTAssertEqual(recognizer.state, .idle)
        _ = recognizer.handle(.optionDown(.left), at: start + 0.15)
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.2), .none)
        XCTAssertEqual(recognizer.state, .awaitingSecondDown(.left))
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: start + 0.25), .triggered(.left))
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.3), .released(.left))
    }

    func testInterferenceWhileIdleIsSilent() {
        var recognizer = OptionDoubleTapRecognizer()
        XCTAssertEqual(recognizer.handle(.interference, at: start), .none)
        XCTAssertEqual(recognizer.state, .idle)
    }

    func testThirdTapAfterTriggerStartsFresh() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.left), at: start)
        _ = recognizer.handle(.optionUp(.left), at: start + 0.05)
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: start + 0.15), .triggered(.left))
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.2), .released(.left))
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.21), .none)
        XCTAssertEqual(recognizer.state, .idle)
    }

    func testThreeTapsTriggerOnlyOnce() {
        var recognizer = OptionDoubleTapRecognizer()
        _ = recognizer.handle(.optionDown(.left), at: start)
        _ = recognizer.handle(.optionUp(.left), at: start + 0.05)
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: start + 0.1), .triggered(.left))
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.15), .released(.left))
        _ = recognizer.handle(.optionDown(.left), at: start + 0.2)
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.25), .none)
    }

    func testStrayOptionUpIsIgnored() {
        var recognizer = OptionDoubleTapRecognizer()
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start), .none)
        XCTAssertEqual(recognizer.state, .idle)
    }
}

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

final class ConfigurationTests: XCTestCase {
    func testEmptyConfigurationHasEightEmptySlots() {
        let configuration = LauncherConfiguration.empty()
        XCTAssertEqual(configuration.slots.count, 8)
        XCTAssertTrue(configuration.slots.allSatisfy { !$0.isFilled })
        XCTAssertTrue(configuration.showCenterLabelOnHover)
        XCTAssertNoThrow(try configuration.validate())
    }

    func testRoundTripKeepsAppAndSlotIdentity() throws {
        var slots = LauncherConfiguration.empty().slots
        let safari = AppReference(bundleIdentifier: "com.apple.Safari",
                                  displayName: "Safari",
                                  path: "/Applications/Safari.app")
        slots[2].action = .app(safari)
        let configuration = LauncherConfiguration(slots: slots)
        let data = try configuration.encoded()
        let decoded = try LauncherConfiguration.decoded(from: data)
        XCTAssertEqual(decoded.slots.count, 8)
        XCTAssertEqual(decoded.slots[2].action, .app(safari))
        XCTAssertEqual(decoded.slots[2].id, slots[2].id)
        XCTAssertFalse(decoded.slots[3].isFilled)
    }

    func testRemovedSlotStaysEmptyAndKeepsNeighbours() throws {
        var slots = LauncherConfiguration.empty().slots
        let appA = AppReference(bundleIdentifier: "com.a", displayName: "A", path: "/A.app")
        let appB = AppReference(bundleIdentifier: "com.b", displayName: "B", path: "/B.app")
        slots[1].action = .app(appA)
        slots[2].action = .app(appB)
        slots[2].action = nil
        let decoded = try LauncherConfiguration.decoded(from: try LauncherConfiguration(slots: slots).encoded())
        XCTAssertEqual(decoded.slots[1].action, .app(appA))
        XCTAssertNil(decoded.slots[2].action)
    }

    func testTooManySlotsIsRejected() {
        let configuration = LauncherConfiguration(slots: (0..<9).map { _ in Slot() })
        XCTAssertThrowsError(try configuration.validate()) { error in
            XCTAssertEqual(error as? ConfigurationError, .tooManySlots(9))
        }
    }

    func testUnsupportedSchemaIsRejected() {
        let configuration = LauncherConfiguration(version: 99, slots: [Slot()])
        XCTAssertThrowsError(try configuration.validate()) { error in
            XCTAssertEqual(error as? ConfigurationError, .unsupportedSchema(99))
        }
    }

    func testDuplicateSlotIDsAreRejected() {
        let id = UUID()
        let configuration = LauncherConfiguration(slots: [Slot(id: id), Slot(id: id)])
        XCTAssertThrowsError(try configuration.validate()) { error in
            XCTAssertEqual(error as? ConfigurationError, .duplicateSlotID(id))
        }
    }

    func testEmptyPathIsRejected() {
        let configuration = LauncherConfiguration(slots: [Slot(action: .app(AppReference(bundleIdentifier: "x", displayName: "X", path: "")))])
        XCTAssertThrowsError(try configuration.validate())
    }

    func testCorruptJSONFailsWithoutSilentDefaults() {
        let data = Data("{ nope".utf8)
        XCTAssertThrowsError(try LauncherConfiguration.decoded(from: data)) { error in
            guard case ConfigurationError.decoding = error else {
                return XCTFail("expected decoding error, got \(error)")
            }
        }
    }

    func testNormalizationPadsShortConfiguration() {
        let configuration = LauncherConfiguration(slots: [Slot()]).normalized()
        XCTAssertEqual(configuration.slots.count, 8)
    }
}

final class SlotStoreTests: XCTestCase {
    func testSaveLoadRoundTripInTempDirectory() throws {
        let directory = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertTrue(directory.path.contains("RingTests-"))
        // Default location (no RING_TEST_DATA_DIR) must stay inside the project.
        if ProcessInfo.processInfo.environment["RING_TEST_DATA_DIR"] == nil {
            XCTAssertTrue(directory.path.hasPrefix(projectRootFromSourceFile().path),
                          "测试数据落在项目外：\(directory.path)")
            XCTAssertTrue(directory.path.contains("/build/test-data/"))
            XCTAssertFalse(directory.path.contains("/var/folders/"))
        }
        let store = SlotStore(directory: directory)
        var slots = LauncherConfiguration.empty().slots
        slots[0].action = .app(AppReference(bundleIdentifier: "com.example.app",
                                            displayName: "Example",
                                            path: "/Applications/Example.app"))
        try store.save(LauncherConfiguration(slots: slots))
        let loaded = try store.load()
        XCTAssertEqual(loaded.slots.count, 8)
        XCTAssertEqual(loaded.slots[0].displayName, "Example")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    func testMissingFileIsFirstLaunch() throws {
        let directory = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let loaded = try SlotStore(directory: directory).load()
        XCTAssertEqual(loaded.slots.count, 8)
    }

    func testCorruptFileThrowsInsteadOfOverwriting() throws {
        let directory = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SlotStore(directory: directory)
        try Data("not json".utf8).write(to: store.fileURL)
        XCTAssertThrowsError(try store.load())
        let stillThere = try String(contentsOf: store.fileURL, encoding: .utf8)
        XCTAssertEqual(stillThere, "not json")
    }

    func testSaveLoadPreservesShowCenterLabelOnHoverAndLegacyFileDefaultsToTrue() throws {
        let directory = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SlotStore(directory: directory)

        var config = LauncherConfiguration.empty()
        config.visibleSlotCount = 5
        config.slots[0].action = .app(AppReference(bundleIdentifier: "com.apple.Safari",
                                                    displayName: "Safari",
                                                    path: "/Applications/Safari.app"))
        config.showCenterLabelOnHover = false
        try store.save(config)

        let reloadedDisabled = try store.load()
        XCTAssertFalse(reloadedDisabled.showCenterLabelOnHover)
        XCTAssertEqual(reloadedDisabled.visibleSlotCount, 5)
        XCTAssertEqual(reloadedDisabled.slots[0].displayName, "Safari")

        var reenabled = reloadedDisabled
        reenabled.showCenterLabelOnHover = true
        try store.save(reenabled)

        let reloadedEnabled = try store.load()
        XCTAssertTrue(reloadedEnabled.showCenterLabelOnHover)
        XCTAssertEqual(reloadedEnabled.slots[0].displayName, "Safari")

        let legacyID = UUID()
        let legacyJSON = """
        {
          "version": 1,
          "visibleSlotCount": 4,
          "slots": [
            {
              "id": "\(legacyID.uuidString)",
              "action": {
                "type": "app",
                "app": {
                  "bundleIdentifier": "com.apple.Notes",
                  "displayName": "Notes",
                  "path": "/Applications/Notes.app"
                }
              }
            }
          ]
        }
        """.data(using: .utf8)!
        try legacyJSON.write(to: store.fileURL)

        let migrated = try store.load()
        XCTAssertTrue(migrated.showCenterLabelOnHover, "缺少 showCenterLabelOnHover 的旧配置文件应兼容回退为开启")
        XCTAssertEqual(migrated.visibleSlotCount, 4)
        XCTAssertEqual(migrated.slots[0].id, legacyID)
        XCTAssertEqual(migrated.slots[0].displayName, "Notes")
        XCTAssertEqual(migrated.slots.count, 8)
    }
}

final class RingSessionTests: XCTestCase {
    private func filledConfiguration() -> LauncherConfiguration {
        var slots = LauncherConfiguration.empty().slots
        slots[0].action = .app(AppReference(bundleIdentifier: "com.a", displayName: "A", path: "/A.app"))
        slots[1].action = .app(AppReference(bundleIdentifier: "com.b", displayName: "B", path: "/B.app"))
        return LauncherConfiguration(slots: slots)
    }

    func testClickLaunchesFilledSlotOnceAndHidesRing() {
        let session = RingSession(config: filledConfiguration())
        XCTAssertTrue(session.trigger())
        guard case .launch(let request) = session.click(slot: 0) else {
            return XCTFail("expected launch")
        }
        XCTAssertEqual(request.action.displayName, "A")
        XCTAssertEqual(session.click(slot: 1), .busy)
        session.launchFinished()
        XCTAssertFalse(session.isVisible)
        XCTAssertEqual(session.launchCount, 1)
    }

    func testEmptySlotDoesNotLaunchNeighbour() {
        let session = RingSession(config: filledConfiguration())
        _ = session.trigger()
        XCTAssertEqual(session.click(slot: 5), .emptySlot)
        XCTAssertFalse(session.isVisible)
        XCTAssertEqual(session.launchCount, 0)
    }

    func testClickWhileHiddenIsIgnored() {
        let session = RingSession(config: filledConfiguration())
        XCTAssertEqual(session.click(slot: 0), .ignored)
        XCTAssertEqual(session.launchCount, 0)
    }

    func testCancelHidesWithoutLaunching() {
        let session = RingSession(config: filledConfiguration())
        _ = session.trigger()
        session.cancel()
        XCTAssertFalse(session.isVisible)
        XCTAssertEqual(session.launchCount, 0)
    }

    func testSecondTriggerWhileVisibleIsIgnored() {
        let session = RingSession(config: filledConfiguration())
        XCTAssertTrue(session.trigger())
        XCTAssertFalse(session.trigger())
        XCTAssertEqual(session.triggerCount, 1)
    }

    func testLaunchErrorIsReportedAndRingStaysHidden() {
        let session = RingSession(config: filledConfiguration())
        _ = session.trigger()
        _ = session.click(slot: 0)
        session.launchFinished(error: "启动失败：缺失")
        XCTAssertEqual(session.lastError, "启动失败：缺失")
        XCTAssertFalse(session.isVisible)
    }

    /// Re-triggering while A is still asynchronously launching must open immediately, and
    /// A's late success or failure callback must not tear down the visible ring or B's launch.
    func testRetriggerWhileLaunchingSucceedsAndLateCompletionCannotClobberVisibleRing() {
        let session = RingSession(config: filledConfiguration())

        XCTAssertTrue(session.trigger())
        guard case .launch(let reqA) = session.click(slot: 0) else {
            return XCTFail("expected launch A")
        }
        XCTAssertEqual(reqA.action.displayName, "A")
        let genA = session.launchGeneration
        XCTAssertEqual(session.phase, .launching(reqA.slotID))

        // Within the same open round, a duplicate click still returns .busy.
        XCTAssertEqual(session.click(slot: 1), .busy)
        XCTAssertEqual(session.launchCount, 1)

        // While A is still launching, re-triggering succeeds immediately.
        XCTAssertTrue(session.trigger())
        XCTAssertTrue(session.isVisible)
        XCTAssertEqual(session.triggerCount, 2)

        // Late completion (success, error, or untokenized) for A cannot hide the new visible ring.
        XCTAssertFalse(session.launchFinished(generation: genA, error: nil))
        XCTAssertTrue(session.isVisible)
        XCTAssertFalse(session.launchFinished(generation: genA, error: "A 启动超时"))
        XCTAssertTrue(session.isVisible)
        XCTAssertNil(session.lastError)
        session.launchFinished()
        XCTAssertTrue(session.isVisible)

        // User selects B; B launches normally while A is ignored even if it fails afterwards.
        guard case .launch(let reqB) = session.click(slot: 1) else {
            return XCTFail("expected launch B")
        }
        XCTAssertEqual(reqB.action.displayName, "B")
        let genB = session.launchGeneration
        XCTAssertEqual(session.phase, .launching(reqB.slotID))
        XCTAssertEqual(session.launchCount, 2)

        XCTAssertFalse(session.launchFinished(generation: genA, error: "A 迟到失败"))
        XCTAssertEqual(session.phase, .launching(reqB.slotID))
        XCTAssertNil(session.lastError)

        XCTAssertTrue(session.launchFinished(generation: genB, error: nil))
        XCTAssertEqual(session.phase, .hidden)
        XCTAssertNil(session.lastError)
    }

    /// Simulates double-tap Option and Command: select A on release, immediately double-tap
    /// again before A's async launch returns, then release on B to launch B.
    func testDoubleTapOptionAndCommandReopenAndLaunchBWhileALaunching() {
        for tapKey in TapKey.allCases {
            var poll = PollingOptionState()
            var recognizer = OptionDoubleTapRecognizer()
            let session = RingSession(config: filledConfiguration())
            var t: TimeInterval = 2_000

            func snap(down: Bool) -> OptionPollSnapshot {
                OptionPollSnapshot(leftDown: down, rightDown: false, aggregateFlag: down)
            }
            func step(_ down: Bool, dt: TimeInterval) -> [OptionDoubleTapRecognizer.Outcome] {
                t += dt
                return poll.consume(snap(down: down)).map { recognizer.handle($0, at: t) }
            }

            XCTAssertTrue(poll.consume(snap(down: false)).isEmpty, "baseline for \(tapKey)")
            XCTAssertEqual(step(true, dt: 0.02), [.none])
            XCTAssertEqual(step(false, dt: 0.05), [.none])
            XCTAssertEqual(step(true, dt: 0.08), [.triggered(.left)])
            XCTAssertTrue(session.trigger())

            XCTAssertEqual(step(false, dt: 0.10), [.released(.left)])
            guard case .launch(let reqA) = session.click(slot: 0) else {
                return XCTFail("expected launch A for \(tapKey)")
            }
            XCTAssertEqual(reqA.action.displayName, "A")
            let genA = session.launchGeneration

            // Immediately double-tap again while A is still launching.
            XCTAssertEqual(step(true, dt: 0.03), [.none])
            XCTAssertEqual(step(false, dt: 0.05), [.none])
            XCTAssertEqual(step(true, dt: 0.08), [.triggered(.left)])
            XCTAssertTrue(session.trigger())
            XCTAssertTrue(session.isVisible)

            // Late A completion while Ring is open for B does not break visibility.
            XCTAssertFalse(session.launchFinished(generation: genA, error: nil))
            XCTAssertTrue(session.isVisible)

            XCTAssertEqual(step(false, dt: 0.12), [.released(.left)])
            guard case .launch(let reqB) = session.click(slot: 1) else {
                return XCTFail("expected launch B for \(tapKey)")
            }
            XCTAssertEqual(reqB.action.displayName, "B")
            XCTAssertTrue(session.launchFinished(generation: session.launchGeneration, error: nil))
            XCTAssertEqual(session.phase, .hidden)
            XCTAssertEqual(session.launchCount, 2)
        }
    }

    func testMovingAppKeepsEmptySlotBehind() {
        let moved = SlotReordering.moveSlot(in: filledConfiguration(), from: 0, to: 5)
        XCTAssertEqual(moved.slots[5].displayName, "A")
        XCTAssertNil(moved.slots[0].action)
        XCTAssertEqual(moved.slots[1].displayName, "B")
        XCTAssertEqual(moved.slots.count, 8)
    }

    func testMovingOutOfRangeIsNoOp() {
        let original = filledConfiguration()
        XCTAssertEqual(SlotReordering.moveSlot(in: original, from: 0, to: 99).slots, original.slots)
    }
}

final class RingInteractionTests: XCTestCase {
    private let screen = CGRect(x: 100, y: 100, width: 1200, height: 800)
    private let otherScreen = CGRect(x: 1400, y: 100, width: 1200, height: 800)

    /// A click on the ring's screen belongs to the overlay: the global listener must not
    /// also cancel, and the overlay must not let the click reach the app behind it.
    func testPressOnRingScreenIsOwnedByOverlay() {
        XCTAssertEqual(RingInteraction.mouseDownAction(isRingVisible: true, activeScreenFrame: screen, mouse: CGPoint(x: 250, y: 260)), .ignore)
        XCTAssertEqual(RingInteraction.mouseDownAction(isRingVisible: true, activeScreenFrame: screen, mouse: CGPoint(x: screen.minX, y: screen.minY)), .ignore)
        // The far edge is exclusive: it belongs to the next screen, so it is not ours.
        XCTAssertEqual(RingInteraction.mouseDownAction(isRingVisible: true, activeScreenFrame: screen, mouse: CGPoint(x: screen.maxX, y: screen.maxY)), .cancelRing)
    }

    func testPressOnAnotherScreenCancelsWithoutLaunching() {
        XCTAssertEqual(RingInteraction.mouseDownAction(isRingVisible: true, activeScreenFrame: screen, mouse: CGPoint(x: otherScreen.midX, y: otherScreen.midY)), .cancelRing)
        XCTAssertEqual(RingInteraction.mouseDownAction(isRingVisible: true, activeScreenFrame: screen, mouse: CGPoint(x: screen.maxX + 1, y: screen.midY)), .cancelRing)
    }

    func testPressWhileHiddenResetsRecognizerOnEveryScreen() {
        XCTAssertEqual(RingInteraction.mouseDownAction(isRingVisible: false, activeScreenFrame: screen, mouse: CGPoint(x: 250, y: 260)), .resetRecognizer)
        XCTAssertEqual(RingInteraction.mouseDownAction(isRingVisible: false, activeScreenFrame: nil, mouse: CGPoint(x: 0, y: 0)), .resetRecognizer)
    }

    func testVisibleWithoutKnownScreenCancels() {
        XCTAssertEqual(RingInteraction.mouseDownAction(isRingVisible: true, activeScreenFrame: nil, mouse: CGPoint(x: 250, y: 260)), .cancelRing)
    }
}

final class RingPointerTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let visible = CGRect(x: 0, y: 0, width: 1512, height: 950)
    private let allFilled = Array(repeating: true, count: 8)

    private func geometry(mouse: CGPoint = CGPoint(x: 700, y: 500),
                          screens: [CGRect]? = nil,
                          visibleFrames: [CGRect]? = nil) -> RingGeometry {
        try! XCTUnwrap(RingLayout.geometry(slotCount: 8,
                                           mouse: mouse,
                                           screens: screens ?? [screen],
                                           visibleFrames: visibleFrames ?? [visible]))
    }

    /// Angle in degrees clockwise from the top, in AppKit screen coordinates.
    private func point(_ degrees: Double, radius: CGFloat, from center: CGPoint) -> CGPoint {
        let radians = degrees * .pi / 180
        return CGPoint(x: center.x + sin(radians) * radius, y: center.y + cos(radians) * radius)
    }

    private func insidePlate(_ degrees: Double, of ring: RingGeometry, radius: CGFloat? = nil) -> CGPoint {
        point(degrees, radius: radius ?? ring.plateRect.width / 2 - 2, from: RingPointer.ringCenter(of: ring))
    }

    private func outsidePlate(_ degrees: Double, of ring: RingGeometry) -> CGPoint {
        point(degrees, radius: ring.plateRect.width / 2 + 40, from: RingPointer.ringCenter(of: ring))
    }

    func testEightDirectionsMapClockwiseFromTheTop() {
        let ring = geometry()
        let center = RingPointer.ringCenter(of: ring)
        let expected: [(Double, Int)] = [(0, 0), (45, 1), (90, 2), (135, 3), (180, 4), (225, 5), (270, 6), (315, 7)]
        for (degrees, slot) in expected {
            XCTAssertEqual(RingPointer.slot(at: point(degrees, radius: 300, from: center), center: center, slotCount: 8),
                           slot, "方向 \(degrees)°")
        }
    }

    /// The boundary rule is decided on exact angles, so no trig rounding decides it.
    func testSectorBoundariesBelongToTheClockwiseLaterSlot() {
        XCTAssertEqual(RingPointer.slotIndex(degrees: 0, slotCount: 8), 0)
        XCTAssertEqual(RingPointer.slotIndex(degrees: 22.5, slotCount: 8), 1)
        XCTAssertEqual(RingPointer.slotIndex(degrees: 22.5 - 1e-9, slotCount: 8), 0)
        XCTAssertEqual(RingPointer.slotIndex(degrees: 22.5 + 1e-9, slotCount: 8), 1)
        XCTAssertEqual(RingPointer.slotIndex(degrees: 337.5, slotCount: 8), 0)
        XCTAssertEqual(RingPointer.slotIndex(degrees: 337.5 - 1e-9, slotCount: 8), 7)
        XCTAssertEqual(RingPointer.slotIndex(degrees: 359.999, slotCount: 8), 0)
        XCTAssertEqual(RingPointer.slotIndex(degrees: 44.999, slotCount: 8), 1)
    }

    /// The centre is a cancel target with no direction: no angle is computed there, so
    /// atan2(0, 0) can never decide a launch or name a slot.
    func testCentreStableZoneHasNoDirectionAndCancels() {
        let ring = geometry()
        let centre = RingPointer.ringCenter(of: ring)
        let decision = RingPointer.decide(centre, activeScreenFrame: screen, geometry: ring, filled: allFilled)
        XCTAssertNil(decision.slot)
        XCTAssertEqual(decision.action, .cancel)
    }

    /// Off-centre points inside the same stable zone behave the same way: no direction, no
    /// name, cancel — the zone is decided before any angle.
    func testCentreZoneDecidesWithoutADirection() {
        let ring = geometry()
        let centre = RingPointer.ringCenter(of: ring)
        let offset = CGPoint(x: centre.x + 12, y: centre.y - 9)
        XCTAssertEqual(RingLayout.hitTest(ring, screenPoint: offset), .cancel, "取点仍在取消区内")
        let decision = RingPointer.decide(offset, activeScreenFrame: screen, geometry: ring, filled: allFilled)
        XCTAssertNil(decision.slot)
        XCTAssertEqual(decision.action, .cancel)
    }

    /// Outside the circular centre dead zone, an in-ring gap selects and launches by angle
    /// just like points outside the plate.
    func testInsideRingGapLaunchesConfiguredSlotAndMatchesOutside() {
        let ring = geometry()
        // 22.5° 正好是槽 1 与槽 2 的交界，图标之间是空白，但位于环心死区之外。
        let gap = insidePlate(22.5, of: ring)
        XCTAssertEqual(RingLayout.hitTest(ring, screenPoint: gap), .empty, "必须是环内空白，不是图标")
        let decision = RingPointer.decide(gap, activeScreenFrame: screen, geometry: ring, filled: allFilled)
        XCTAssertEqual(decision.slot, 1)
        XCTAssertEqual(decision.action, .launch(1))
        XCTAssertTrue(decision.launches)
    }

    /// Crossing the drawn circle edge keeps the exact same slot and launch action seamlessly.
    func testOutsideThePlateLaunchesByAngleAndKeepsTheSameDirection() {
        let ring = geometry()
        let outside = outsidePlate(22.5, of: ring)
        let inside = insidePlate(22.5, of: ring)
        let outsideDecision = RingPointer.decide(outside, activeScreenFrame: screen, geometry: ring, filled: allFilled)
        let insideDecision = RingPointer.decide(inside, activeScreenFrame: screen, geometry: ring, filled: allFilled)
        XCTAssertEqual(outsideDecision, insideDecision, "跨越圆边选中方向与行为应完全一致")
        XCTAssertEqual(outsideDecision.action, .launch(1))
    }

    /// The plate is drawn as a circle, so the corners of its bounding square are outside the
    /// ring: a click there launches by angle instead of cancelling like an in-ring gap.
    func testPlateBoundingSquareCornerIsOutsideTheRing() {
        let ring = geometry()
        let plate = ring.plateRect
        let cornerInsideSquare = CGPoint(x: ring.panelFrame.minX + plate.minX + 1,
                                         y: ring.panelFrame.minY + plate.minY + 1)
        XCTAssertTrue(plate.contains(CGPoint(x: plate.minX + 1, y: plate.minY + 1)), "取点必须在包围方内")
        XCTAssertFalse(RingPointer.isInsideDrawnRing(cornerInsideSquare, geometry: ring), "包围方角点在圆外")
        let decision = RingPointer.decide(cornerInsideSquare, activeScreenFrame: screen, geometry: ring, filled: allFilled)
        guard case .launch = decision.action else { return XCTFail("方内圆外应角度启动，实际 \(decision.action)") }
        XCTAssertEqual(decision.slot, RingPointer.slot(at: cornerInsideSquare,
                                                       center: RingPointer.ringCenter(of: ring),
                                                       slotCount: 8))
    }

    /// The radial boundary includes the drawn edge and excludes a point just outside it.
    func testCircleBoundaryIsInclusiveAtTheEdge() {
        let ring = geometry()
        let radius = ring.plateRect.width / 2
        let centre = RingPointer.ringCenter(of: ring)
        // The rule is radial distance ≤ radius. A point *exactly* on the edge is a
        // measure-zero set whose side is decided by the panel→local coordinate rounding,
        // so the test pins the two sides at ±1e-6 instead of pretending to decide equality.
        let justInside = CGPoint(x: centre.x + radius - 1e-6, y: centre.y)
        let justOutside = CGPoint(x: centre.x + radius + 1e-6, y: centre.y)
        XCTAssertTrue(RingPointer.isInsideDrawnRing(justInside, geometry: ring))
        XCTAssertFalse(RingPointer.isInsideDrawnRing(justOutside, geometry: ring))
        XCTAssertTrue(RingPointer.isInsideDrawnRing(CGPoint(x: centre.x, y: centre.y - radius + 1e-6), geometry: ring))
        XCTAssertFalse(RingPointer.isInsideDrawnRing(CGPoint(x: centre.x, y: centre.y - radius - 1e-6), geometry: ring))
    }

    /// The transparent corners of the square panel are outside the ring: they launch by
    /// angle, which is why the boundary is the circle and not the panel rectangle.
    func testPanelCornerOutsideTheCircleLaunchesByAngle() {
        let ring = geometry()
        let corner = CGPoint(x: ring.panelFrame.minX + 2, y: ring.panelFrame.minY + 2)
        XCTAssertFalse(RingPointer.isInsideDrawnRing(corner, geometry: ring))
        let decision = RingPointer.decide(corner, activeScreenFrame: screen, geometry: ring, filled: allFilled)
        XCTAssertEqual(decision.slot, RingPointer.slot(at: corner, center: RingPointer.ringCenter(of: ring), slotCount: 8))
        guard case .launch = decision.action else { return XCTFail("透明角落应启动，实际 \(decision.action)") }
    }

    /// Outside the circular centre dead zone, every point of an icon selects that icon.
    func testEveryPointOfAnIconSelectsThatIcon() {
        let ring = geometry()
        for (index, frame) in ring.iconFrames.enumerated() {
            let inner = frame.insetBy(dx: 0.5, dy: 0.5)
            let points = [CGPoint(x: inner.minX, y: inner.minY), CGPoint(x: inner.maxX, y: inner.minY),
                          CGPoint(x: inner.minX, y: inner.maxY), CGPoint(x: inner.maxX, y: inner.maxY),
                          CGPoint(x: inner.midX, y: inner.midY)]
            for local in points {
                let screenPoint = CGPoint(x: ring.panelFrame.minX + local.x, y: ring.panelFrame.minY + local.y)
                let decision = RingPointer.decide(screenPoint, activeScreenFrame: screen, geometry: ring, filled: allFilled)
                if RingPointer.isInsideCenterDeadZone(screenPoint, geometry: ring) {
                    XCTAssertEqual(decision, RingPointerDecision(slot: nil, action: .cancel))
                } else {
                    XCTAssertEqual(decision.slot, index, "槽位 \(index) 的点选了别的槽：\(local)")
                    XCTAssertEqual(decision.action, .launch(index), "图标上应启动该图标：\(local)")
                }
            }
        }
    }

    /// With the website's proportions every icon's centre and inscribed circle stay strictly
    /// inside its own sector and outside the circular centre dead zone at every slot count (3–8),
    /// so angular selection always matches the icon under the pointer.
    func testIconFramesStayInsideTheirSectorAndOutsideCenterDeadZone() {
        for count in LauncherConfiguration.visibleSlotRange {
            let ring = try! XCTUnwrap(RingLayout.geometry(slotCount: count,
                                                          mouse: CGPoint(x: 700, y: 500),
                                                          screens: [screen],
                                                          visibleFrames: [visible]))
            for (index, frame) in ring.iconFrames.enumerated() {
                let radius = frame.width / 2
                for degrees in stride(from: 0.0, to: 360.0, by: 45.0) {
                    let rad = degrees * Double.pi / 180.0
                    let screenPoint = CGPoint(x: ring.panelFrame.minX + frame.midX + cos(rad) * radius * 0.99,
                                              y: ring.panelFrame.minY + frame.midY + sin(rad) * radius * 0.99)
                    XCTAssertFalse(RingPointer.isInsideCenterDeadZone(screenPoint, geometry: ring),
                                   "N=\(count) 图标 \(index) 内切圆不应落入环心死区")
                    XCTAssertEqual(RingPointer.slot(at: screenPoint,
                                                    center: RingPointer.ringCenter(of: ring),
                                                    slotCount: count),
                                   index,
                                   "N=\(count) 图标 \(index) 内切圆越过了自己的扇区")
                }
                let inner = frame.insetBy(dx: 0.5, dy: 0.5)
                let corners = [CGPoint(x: inner.minX, y: inner.minY), CGPoint(x: inner.maxX, y: inner.minY),
                               CGPoint(x: inner.minX, y: inner.maxY), CGPoint(x: inner.maxX, y: inner.maxY)]
                for local in corners {
                    let screenPoint = CGPoint(x: ring.panelFrame.minX + local.x,
                                              y: ring.panelFrame.minY + local.y)
                    XCTAssertEqual(RingPointer.slot(at: screenPoint,
                                                    center: RingPointer.ringCenter(of: ring),
                                                    slotCount: count),
                                   index,
                                   "N=\(count) 图标 \(index) 的角越过了自己的扇区：\(local)")
                }
            }
        }
    }

    /// One decision drives the centre copy across outside, in-ring gap, centre dead zone,
    /// and empty slot.
    func testDecisionDrivesTheCentreCopy() {
        let names = ["微信", "OpenBot", "", "", "", "", "", ""]
        var filled = allFilled
        let ring = geometry()

        let outside = RingPointer.decide(outsidePlate(22.5, of: ring), activeScreenFrame: screen, geometry: ring, filled: filled)
        XCTAssertEqual(outside.slot, 1)
        let outsideText = RingCenter.text(for: outside, names: names, filled: filled, showCenterLabel: false)
        XCTAssertNil(outsideText.title, "关闭开关时中心不显示名字")
        XCTAssertNil(outsideText.action, "关闭开关时中心不显示提示")
        let outsideShown = RingCenter.text(for: outside, names: names, filled: filled, showCenterLabel: true)
        XCTAssertEqual(outsideShown.title, "OpenBot", "开启开关时中心显示槽位名称")

        let gap = RingPointer.decide(insidePlate(22.5, of: ring), activeScreenFrame: screen, geometry: ring, filled: filled)
        XCTAssertEqual(gap.slot, 1, "间隙按角度高亮")
        XCTAssertEqual(gap.action, .launch(1), "环内间隙统一按角度启动")
        let gapShown = RingCenter.text(for: gap, names: names, filled: filled, showCenterLabel: true)
        XCTAssertEqual(gapShown.title, "OpenBot", "开启开关时环内间隙中心同样显示槽位名称")
        let gapText = RingCenter.text(for: gap, names: names, filled: filled, showCenterLabel: false)
        XCTAssertNil(gapText.title, "关闭开关时中心同样留空")
        XCTAssertNil(gapText.action)

        let centre = RingPointer.decide(RingPointer.ringCenter(of: ring), activeScreenFrame: screen, geometry: ring, filled: filled)
        let centreText = RingCenter.text(for: centre, names: names, filled: filled)
        XCTAssertNil(centreText.title)
        XCTAssertNil(centreText.action)

        filled[7] = false
        let emptySlot = RingPointer.decide(outsidePlate(315, of: ring), activeScreenFrame: screen, geometry: ring, filled: filled)
        XCTAssertEqual(emptySlot.slot, 7)
        let emptyText = RingCenter.text(for: emptySlot, names: names, filled: filled)
        XCTAssertEqual(emptyText.title, "空位")
        XCTAssertEqual(emptyText.action, "点击取消")

        let emptyHiddenText = RingCenter.text(for: emptySlot, names: names, filled: filled, showCenterLabel: false)
        XCTAssertNil(emptyHiddenText.title, "关闭开关时中心不显示空位文案")
        XCTAssertNil(emptyHiddenText.action, "关闭开关时中心不显示点击取消")
    }

    /// An empty slot keeps its direction for the name, and a click there cancels.
    func testEmptySlotCancelsAndKeepsItsDirection() {
        var filled = allFilled
        filled[3] = false
        let ring = geometry()
        let target = outsidePlate(135, of: ring)
        let decision = RingPointer.decide(target, activeScreenFrame: screen, geometry: ring, filled: filled)
        XCTAssertEqual(decision.slot, 3)
        XCTAssertEqual(decision.action, .cancel)
        // 邻居方向仍然可启动：空槽只影响自己的扇区
        XCTAssertEqual(RingPointer.decide(outsidePlate(90, of: ring), activeScreenFrame: screen, geometry: ring, filled: filled).action, .launch(2))
    }

    func testOtherScreenHasNoDirectionAndBelongsToTheGlobalPath() {
        let ring = geometry()
        let decision = RingPointer.decide(CGPoint(x: 2400, y: 300), activeScreenFrame: screen, geometry: ring, filled: allFilled)
        XCTAssertNil(decision.slot)
        XCTAssertEqual(decision.action, .otherScreen)
    }

    /// Two screens that share an edge: the shared pixel column belongs to exactly one, the
    /// same half-open rule the screen index uses.
    func testAdjacentScreensSharedEdgeBelongsToExactlyOne() {
        let left = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let right = CGRect(x: 1512, y: 0, width: 1512, height: 982)
        let shared = CGPoint(x: 1512, y: 300)
        XCTAssertTrue(RingLayout.frameContains(right, shared))
        XCTAssertFalse(RingLayout.frameContains(left, shared))
        XCTAssertEqual(RingLayout.screenIndex(for: shared, screens: [left, right]), 1)
        XCTAssertEqual(RingInteraction.mouseDownAction(isRingVisible: true, activeScreenFrame: left, mouse: shared), .cancelRing)
        XCTAssertEqual(RingInteraction.mouseDownAction(isRingVisible: true, activeScreenFrame: right, mouse: shared), .ignore)
    }

    /// Half-open containment, exact boundaries: min inclusive, max exclusive, epsilon on
    /// both sides. `frame.max` is a boundary, not the last pixel, and units are points.
    func testFrameContainmentIsHalfOpenAtBothAxes() {
        let frame = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        XCTAssertTrue(RingLayout.frameContains(frame, CGPoint(x: -1440, y: 450)))
        XCTAssertTrue(RingLayout.frameContains(frame, CGPoint(x: -1e-9, y: 450)))
        XCTAssertFalse(RingLayout.frameContains(frame, CGPoint(x: 0, y: 450)))
        XCTAssertFalse(RingLayout.frameContains(frame, CGPoint(x: 1e-9, y: 450)))
        XCTAssertTrue(RingLayout.frameContains(frame, CGPoint(x: -720, y: 0)))
        XCTAssertFalse(RingLayout.frameContains(frame, CGPoint(x: -720, y: 900)))
    }

    /// A point exactly on the shared edge belongs to the right screen, so the left screen
    /// must not launch from it.
    func testLeftScreenDoesNotOwnTheSharedEdge() {
        let left = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let right = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let ring = try! XCTUnwrap(RingLayout.geometry(slotCount: 8,
                                                      mouse: CGPoint(x: -700, y: 400),
                                                      screens: [left, right],
                                                      visibleFrames: [left, right]))
        let onEdge = CGPoint(x: 0, y: 400)
        XCTAssertEqual(RingPointer.decide(onEdge, activeScreenFrame: left, geometry: ring, filled: allFilled).action, .otherScreen)
        XCTAssertNotEqual(RingPointer.decide(onEdge, activeScreenFrame: right, geometry: ring, filled: allFilled).action, .otherScreen)
        XCTAssertEqual(RingLayout.screenIndex(for: onEdge, screens: [left, right]), 1)
    }

    func testNegativeOriginScreenRoutesOnlyInsideItself() {
        let leftScreen = CGRect(x: -1920, y: -300, width: 1920, height: 1080)
        let ring = geometry(mouse: CGPoint(x: -960, y: 200),
                            screens: [screen, leftScreen],
                            visibleFrames: [visible, leftScreen])
        let target = point(90, radius: 300, from: RingPointer.ringCenter(of: ring))
        XCTAssertEqual(RingPointer.decide(target, activeScreenFrame: leftScreen, geometry: ring, filled: allFilled).action, .launch(2))
        XCTAssertEqual(RingPointer.decide(CGPoint(x: 100, y: 100), activeScreenFrame: leftScreen, geometry: ring, filled: allFilled).action, .otherScreen)
    }

    func testDecisionWithoutSlotsIsNotOurs() {
        let ring = geometry()
        let decision = RingPointer.decide(CGPoint(x: 700, y: 900), activeScreenFrame: screen, geometry: ring, filled: [])
        XCTAssertNil(decision.slot)
        XCTAssertEqual(decision.action, .otherScreen)
    }
}


/// The regression the verifier reproduced: a click between the two taps must not
/// still produce a ring.
final class MousePressBetweenTapsTests: XCTestCase {
    func testPressDuringGapPreventsTrigger() {
        var recognizer = OptionDoubleTapRecognizer()
        let panel = CGRect(x: 100, y: 100, width: 300, height: 320)
        _ = recognizer.handle(.optionDown(.left), at: start)
        _ = recognizer.handle(.optionUp(.left), at: start + 0.05)

        let action = RingInteraction.mouseDownAction(isRingVisible: false,
                                                     activeScreenFrame: panel,
                                                     mouse: CGPoint(x: 250, y: 260))
        XCTAssertEqual(action, .resetRecognizer)
        recognizer.reset()

        _ = recognizer.handle(.optionDown(.left), at: start + 0.15)
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: start + 0.2), .none)
    }
}

final class ProjectPathsTests: XCTestCase {
    /// 注入的 support 目录留在项目内，测试永远不碰真实 home 或 /data。
    private var support: URL!

    override func setUpWithError() throws {
        support = testScratchDirectory().appendingPathComponent("Application Support", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: support.deletingLastPathComponent())
    }

    /// 真实磁盘 fixture：只有带 Sources/RingCore 的源码工程才算工程构建。
    private func makeCheckout(_ name: String) throws -> URL {
        let root = support.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Sources/RingCore", isDirectory: true),
            withIntermediateDirectories: true)
        return root
    }

    func testProjectBuildKeepsConfigurationInsideTheProject() throws {
        let checkout = try makeCheckout("RingProj")
        let executable = checkout.appendingPathComponent("build/Ring.app/Contents/MacOS/Ring")
        XCTAssertEqual(ProjectPaths.projectRoot(forExecutable: executable)?.path, checkout.path)
        XCTAssertEqual(ProjectPaths.dataDirectory(forExecutable: executable, supportDirectory: support).path,
                       checkout.appendingPathComponent("data").path)
    }

    /// 工程内的验证输出（build/verification、build/candidate 之类）仍算同一个工程。
    func testNestedBuildOutputStaysInsideTheProject() throws {
        let checkout = try makeCheckout("RingNested")
        for nested in ["build/verification/Ring.app", "build/candidate/Ring.app"] {
            let executable = checkout.appendingPathComponent(nested + "/Contents/MacOS/Ring")
            XCTAssertEqual(ProjectPaths.projectRoot(forExecutable: executable)?.path, checkout.path, nested)
            XCTAssertEqual(ProjectPaths.dataDirectory(forExecutable: executable, supportDirectory: support).path,
                           checkout.appendingPathComponent("data").path, nested)
        }
    }

    /// 真实仓库里的构建：本文件所在检出目录下的 build/Ring.app 必须算工程构建。
    func testTheRealCheckoutBuildUsesTheProjectData() {
        let executable = projectRootFromSourceFile().appendingPathComponent("build/Ring.app/Contents/MacOS/Ring")
        XCTAssertEqual(ProjectPaths.projectRoot(forExecutable: executable)?.path,
                       projectRootFromSourceFile().path)
    }

    /// 用户只是把 app 放进了自己叫 build 的目录，不算本工程，配置必须走用户 support。
    func testAUserFolderNamedBuildDoesNotHijackTheConfiguration() throws {
        let userBuild = support.deletingLastPathComponent().appendingPathComponent("Downloads/build", isDirectory: true)
        let executable = userBuild.appendingPathComponent("Ring.app/Contents/MacOS/Ring")
        XCTAssertNil(ProjectPaths.projectRoot(forExecutable: executable))
        XCTAssertEqual(ProjectPaths.dataDirectory(forExecutable: executable, supportDirectory: support).path,
                       support.appendingPathComponent("Ring").path)
    }

    /// 装到任何常见位置都不是项目构建，配置必须落到用户的 Application Support/Ring，
    /// 而不是从 bundle 往上数两层（那会给 /Applications 算出只读的 /data）。
    func testInstalledAppsUseTheUserSupportFolder() {
        for installed in ["/Applications/Ring.app/Contents/MacOS/Ring",
                          "/Applications/build/Ring.app/Contents/MacOS/Ring",
                          "/Users/example/Applications/Ring.app/Contents/MacOS/Ring",
                          "/Users/example/Downloads/Ring.app/Contents/MacOS/Ring",
                          "/Users/example/Downloads/build/Ring.app/Contents/MacOS/Ring",
                          "/Users/example/Desktop/Ring.app/Contents/MacOS/Ring"] {
            let executable = URL(fileURLWithPath: installed)
            XCTAssertNil(ProjectPaths.projectRoot(forExecutable: executable), "安装位置不是项目构建：\(installed)")
            XCTAssertEqual(ProjectPaths.dataDirectory(forExecutable: executable, supportDirectory: support).path,
                           support.appendingPathComponent("Ring").path,
                           "安装版配置必须落在注入的 support 目录：\(installed)")
        }
    }

    /// 真实 SlotStore 落盘往返：写进安装版路径，读回同一份配置，并确认文件确实在注入目录内。
    func testInstalledAppConfigurationRoundTripsThroughTheRealStore() throws {
        let directory = ProjectPaths.dataDirectory(
            forExecutable: URL(fileURLWithPath: "/Applications/Ring.app/Contents/MacOS/Ring"),
            supportDirectory: support)
        let store = SlotStore(directory: directory)
        var slots = LauncherConfiguration.empty().slots
        let safari = AppReference(bundleIdentifier: "com.apple.Safari",
                                  displayName: "Safari",
                                  path: "/Applications/Safari.app")
        slots[2].action = .app(safari)
        let saved = LauncherConfiguration(slots: slots, visibleSlotCount: 5).normalized()

        try store.save(saved)

        XCTAssertEqual(store.fileURL.path, support.appendingPathComponent("Ring/configuration.json").path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL.path), "配置没有真的写下来")
        let loaded = try SlotStore(directory: directory).load()
        XCTAssertEqual(loaded, saved)
        XCTAssertEqual(loaded.visibleSlotCount, 5)
        XCTAssertEqual(loaded.slots[2].action, .app(safari))
    }
}

/// A configurable number of visible slots (3…8) on top of the fixed eight-slot storage.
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
final class HoldToLaunchTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let visible = CGRect(x: 0, y: 0, width: 1512, height: 950)
    private let allFilled = Array(repeating: true, count: 8)
    private let names = ["A", "B", "C", "D", "E", "F", "G", "H"]

    private func geometry() -> RingGeometry {
        try! XCTUnwrap(RingLayout.geometry(slotCount: 8,
                                           mouse: CGPoint(x: 700, y: 500),
                                           screens: [screen],
                                           visibleFrames: [visible]))
    }

    private func world(_ local: CGPoint, in ring: RingGeometry) -> CGPoint {
        CGPoint(x: ring.panelFrame.minX + local.x, y: ring.panelFrame.minY + local.y)
    }

    private func hold(_ point: CGPoint, ring: RingGeometry, filled: [Bool]? = nil) -> RingPointerDecision {
        RingPointer.holdSelection(point, geometry: ring, filled: filled ?? allFilled)
    }

    /// A point inside the drawn circle that is not on any icon (25° is inside slot 1's gap).
    private func inRingBlank(_ ring: RingGeometry) -> CGPoint {
        let centre = RingPointer.ringCenter(of: ring)
        let radius = ring.plateRect.width / 2 - 4
        let radians = 25.0 * Double.pi / 180
        return CGPoint(x: centre.x + sin(radians) * radius, y: centre.y + cos(radians) * radius)
    }

    func testIconCentreIsSelected() {
        let ring = geometry()
        for (index, frame) in ring.iconFrames.enumerated() {
            let point = world(CGPoint(x: frame.midX, y: frame.midY), in: ring)
            let decision = hold(point, ring: ring)
            XCTAssertEqual(decision.slot, index)
            XCTAssertEqual(decision.action, .launch(index))
        }
    }

    /// Outside the centre dead zone, both points inside the icon circle and points just outside
    /// it on the ring band select that slot seamlessly.
    func testPointsInsideTheIconCircleAndBandSelectTheirIcon() {
        let ring = geometry()
        for (index, frame) in ring.iconFrames.enumerated() {
            let radius = frame.width / 2
            for degrees in stride(from: 0.0, to: 360.0, by: 45.0) {
                let radians = degrees * Double.pi / 180
                let local = CGPoint(x: frame.midX + cos(radians) * radius * 0.9,
                                    y: frame.midY + sin(radians) * radius * 0.9)
                XCTAssertEqual(hold(world(local, in: ring), ring: ring).action, .launch(index),
                               "槽位 \(index) 圆内 \(degrees)° 应选中自己")
            }
            let justInside = CGPoint(x: frame.midX + radius - 1e-3, y: frame.midY)
            let justOutside = CGPoint(x: frame.midX + radius + 1e-3, y: frame.midY)
            XCTAssertEqual(hold(world(justInside, in: ring), ring: ring).action, .launch(index))
            XCTAssertEqual(hold(world(justOutside, in: ring), ring: ring).action, .launch(index))
        }
    }

    /// Icon frame corners outside the circular centre dead zone select their own slot cleanly;
    /// corners whose padded box protrudes into the 42 pt centre hole follow the dead zone.
    func testFrameCornersFollowAngularSelectionOutsideCenterDeadZone() {
        let ring = geometry()
        for (index, frame) in ring.iconFrames.enumerated() {
            for local in [CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY),
                          CGPoint(x: frame.minX, y: frame.maxY), CGPoint(x: frame.maxX, y: frame.maxY)] {
                let point = world(local, in: ring)
                let decision = hold(point, ring: ring)
                if RingPointer.isInsideCenterDeadZone(point, geometry: ring) {
                    XCTAssertEqual(decision, RingPointerDecision(slot: nil, action: .cancel))
                } else {
                    XCTAssertEqual(decision.slot, index, "槽位 \(index) 的方角应选中自身扇区：\(local)")
                    XCTAssertEqual(decision.action, .launch(index))
                }
            }
        }
    }

    /// With the website's proportions no two hit frames share a point at any slot count.
    func testNoTwoHitFramesOverlapAtAnyCount() {
        for count in LauncherConfiguration.visibleSlotRange {
            let ring = try! XCTUnwrap(RingLayout.geometry(slotCount: count,
                                                          mouse: CGPoint(x: 700, y: 500),
                                                          screens: [screen],
                                                          visibleFrames: [visible]))
            for first in 0..<ring.iconFrames.count {
                for second in (first + 1)..<ring.iconFrames.count {
                    XCTAssertFalse(ring.iconFrames[first].intersects(ring.iconFrames[second]),
                                   "N=\(count) 槽 \(first) 与 \(second) 的命中框重叠")
                }
            }
        }
    }

    /// Inside the ring band between icons (outside the centre dead zone): selects the sector seamlessly.
    func testGapBetweenIconsInsideTheRingSelectsByAngle() {
        let ring = geometry()
        let point = inRingBlank(ring)
        XCTAssertEqual(RingLayout.hitTest(ring, screenPoint: point), .empty, "取点在图标之间空隙")
        XCTAssertFalse(RingPointer.isInsideCenterDeadZone(point, geometry: ring))
        let decision = hold(point, ring: ring)
        XCTAssertEqual(decision.slot, 1)
        XCTAssertEqual(decision.action, .launch(1))
    }

    func testCentreSelectsNothing() {
        let ring = geometry()
        let decision = hold(RingPointer.ringCenter(of: ring), ring: ring)
        XCTAssertNil(decision.slot)
        XCTAssertEqual(decision.action, .cancel)
    }

    /// Outside the drawn circle the gesture selects by angle — on this screen, far away, or
    /// on another display. The menu entry keeps its screen-limited rule, so the two are
    /// compared on the same point.
    func testOutsideTheRingSelectsByAngleAtAnyDistance() {
        let ring = geometry()
        let centre = RingPointer.ringCenter(of: ring)
        let probes = [
            CGPoint(x: 15, y: 960),          // 本屏远处
            CGPoint(x: centre.x + 5000, y: centre.y),
            CGPoint(x: centre.x - 3000, y: centre.y - 2000),
            CGPoint(x: centre.x, y: centre.y - 4000)
        ]
        for point in probes {
            let decision = hold(point, ring: ring)
            XCTAssertEqual(decision.slot,
                           RingPointer.slot(at: point, center: centre, slotCount: 8),
                           "环外任意距离都按角度选槽：\(point)")
            guard case .launch = decision.action else { return XCTFail("环外应可启动：\(point)") }
        }
    }

    /// Crossing the outer circle edge transitions seamlessly with no blank gap.
    func testCircleEdgeTransitionsSeamlesslyToOutside() {
        let ring = geometry()
        let centre = RingPointer.ringCenter(of: ring)
        let radius = ring.plateRect.width / 2
        let justInside = CGPoint(x: centre.x + radius - 1e-3, y: centre.y)
        let justOutside = CGPoint(x: centre.x + radius + 1e-3, y: centre.y)
        let expected = RingPointer.slot(at: justOutside, center: centre, slotCount: 8)
        XCTAssertEqual(hold(justInside, ring: ring), RingPointerDecision(slot: expected, action: .launch(expected)))
        XCTAssertEqual(hold(justOutside, ring: ring), RingPointerDecision(slot: expected, action: .launch(expected)))
    }

    /// Sector boundaries outside the ring follow the same half-open rule as everywhere else.
    func testSectorBoundariesOutsideTheRing() {
        let ring = geometry()
        let centre = RingPointer.ringCenter(of: ring)
        let radius = ring.plateRect.width / 2 + 100
        // 边界两侧各取 1e-3 度，避免三角函数舍入替规则做决定。
        for boundary in [22.5, 67.5, 112.5, 337.5] {
            for (offset, degrees) in [(-1e-3, boundary - 1e-3), (1e-3, boundary + 1e-3)] {
                let radians = degrees * Double.pi / 180
                let point = CGPoint(x: centre.x + sin(radians) * radius, y: centre.y + cos(radians) * radius)
                let expected = RingPointer.slotIndex(degrees: degrees, slotCount: 8)
                XCTAssertEqual(hold(point, ring: ring).slot, expected,
                               "边界 \(boundary)° \(offset > 0 ? "外侧" : "内侧")应归 \(expected) 槽")
            }
        }
    }

    /// 3…8 directions outside the ring all resolve to their own slot.
    func testEverySlotCountResolvesDirectionsOutsideTheRing() {
        for count in LauncherConfiguration.visibleSlotRange {
            let ring = try! XCTUnwrap(RingLayout.geometry(slotCount: count,
                                                          mouse: CGPoint(x: 700, y: 500),
                                                          screens: [screen],
                                                          visibleFrames: [visible]))
            let centre = RingPointer.ringCenter(of: ring)
            let filled = Array(repeating: true, count: count)
            let step = 360 / Double(count)
            for index in 0..<count {
                let radians = (Double(index) * step) * .pi / 180
                let point = CGPoint(x: centre.x + sin(radians) * 800, y: centre.y + cos(radians) * 800)
                XCTAssertEqual(RingPointer.holdSelection(point, geometry: ring, filled: filled).action,
                               .launch(index), "N=\(count) 环外方向 \(index)")
            }
        }
    }

    func testEmptySlotIconSelectsItsSlotButCancels() {
        var filled = allFilled
        filled[2] = false
        let ring = geometry()
        let frame = ring.iconFrames[2]
        let decision = hold(world(CGPoint(x: frame.midX, y: frame.midY), in: ring), ring: ring, filled: filled)
        XCTAssertEqual(decision.slot, 2)
        XCTAssertEqual(decision.action, .cancel)
    }

    /// The release is judged on its own point: in-ring gaps outside the centre dead zone
    /// select by angle, the centre dead zone cancels, and outside selects by angle.
    func testReleaseFollowsTheLastPoint() {
        let ring = geometry()
        let icon = ring.iconFrames[3]
        let hovered = hold(world(CGPoint(x: icon.midX, y: icon.midY), in: ring), ring: ring)
        XCTAssertEqual(hovered.action, .launch(3))

        let gapDecision = hold(inRingBlank(ring), ring: ring)
        XCTAssertEqual(gapDecision, RingPointerDecision(slot: 1, action: .launch(1)))

        let centreDeadZone = hold(RingPointer.ringCenter(of: ring), ring: ring)
        XCTAssertNil(centreDeadZone.slot, "环心死区不选中")
        XCTAssertEqual(centreDeadZone.action, .cancel)

        let outside = CGPoint(x: 15, y: 960)
        let outsideDecision = hold(outside, ring: ring)
        XCTAssertEqual(outsideDecision.slot, RingPointer.slot(at: outside,
                                                              center: RingPointer.ringCenter(of: ring),
                                                              slotCount: 8))
        guard case .launch = outsideDecision.action else { return XCTFail("环外应按最后位置启动") }
    }

    /// In the centre dead zone there is no selection, and the centre says nothing.
    func testNoSelectionSaysNothing() {
        let ring = geometry()
        let deadZone = hold(RingPointer.ringCenter(of: ring), ring: ring)
        XCTAssertNil(deadZone.slot, "环心死区不应选中任何槽")
        for mode in [RingInputMode.angularClick, .holdToLaunch] {
            let deadZoneText = RingCenter.text(for: deadZone, names: names, filled: allFilled, mode: mode)
            XCTAssertNil(deadZoneText.title, "\(mode) 未选中时不应有名字")
            XCTAssertNil(deadZoneText.action, "\(mode) 未选中时不应有动作文案")
        }
    }

    func testGestureCentreBehaviorWithCenterLabelToggle() {
        let ring = geometry()

        let icon = ring.iconFrames[1]
        let onApp = hold(world(CGPoint(x: icon.midX, y: icon.midY), in: ring), ring: ring)
        let appShownText = RingCenter.text(for: onApp, names: names, filled: allFilled, mode: .holdToLaunch, showCenterLabel: true)
        XCTAssertEqual(appShownText.title, "B")
        XCTAssertNil(appShownText.action)

        let appHiddenText = RingCenter.text(for: onApp, names: names, filled: allFilled, mode: .holdToLaunch, showCenterLabel: false)
        XCTAssertNil(appHiddenText.title, "关闭开关时中心不显示名字")
        XCTAssertNil(appHiddenText.action, "关闭开关时中心不显示提示")

        var withEmpty = allFilled
        withEmpty[4] = false
        let emptyFrame = ring.iconFrames[4]
        let onEmpty = hold(world(CGPoint(x: emptyFrame.midX, y: emptyFrame.midY), in: ring), ring: ring, filled: withEmpty)
        let emptyText = RingCenter.text(for: onEmpty, names: names, filled: withEmpty, mode: .holdToLaunch)
        XCTAssertEqual(emptyText.title, "空位")
        XCTAssertNil(emptyText.action, "空位只说明这里没有槽位内容，不该再挂取消文案")

        let emptyHiddenText = RingCenter.text(for: onEmpty, names: names, filled: withEmpty, mode: .holdToLaunch, showCenterLabel: false)
        XCTAssertNil(emptyHiddenText.title, "关闭开关时松手模式下空位也不显示文字")
        XCTAssertNil(emptyHiddenText.action)

        let deadZone = hold(RingPointer.ringCenter(of: ring), ring: ring)
        for showCenterLabel in [true, false] {
            let deadZoneText = RingCenter.text(for: deadZone,
                                               names: names,
                                               filled: allFilled,
                                               mode: .holdToLaunch,
                                               showCenterLabel: showCenterLabel)
            XCTAssertNil(deadZoneText.title)
            XCTAssertNil(deadZoneText.action)
        }
    }

    func testAngularModeBehaviorWithCenterLabelToggle() {
        let ring = geometry()
        let outside = CGPoint(x: 15, y: 960)
        let decision = RingPointer.decide(outside, activeScreenFrame: screen, geometry: ring, filled: allFilled)
        guard case .launch(let slotIndex) = decision.action else { return XCTFail("菜单入口应可按角度启动") }
        let shown = RingCenter.text(for: decision, names: names, filled: allFilled, mode: .angularClick, showCenterLabel: true)
        XCTAssertEqual(shown.title, names[slotIndex])
        XCTAssertNil(shown.action)

        let hidden = RingCenter.text(for: decision, names: names, filled: allFilled, mode: .angularClick, showCenterLabel: false)
        XCTAssertNil(hidden.title, "关闭开关时菜单入口选中槽位中心也不显示名字")
        XCTAssertNil(hidden.action, "关闭开关时菜单入口选中槽位中心也不显示提示")

        var withEmpty = allFilled
        withEmpty[slotIndex] = false
        let emptyDecision = RingPointer.decide(outside, activeScreenFrame: screen, geometry: ring, filled: withEmpty)
        XCTAssertEqual(emptyDecision, RingPointerDecision(slot: slotIndex, action: .cancel))

        let emptyShown = RingCenter.text(for: emptyDecision, names: names, filled: withEmpty, mode: .angularClick, showCenterLabel: true)
        XCTAssertEqual(emptyShown.title, "空位")
        XCTAssertEqual(emptyShown.action, "点击取消")

        let emptyHidden = RingCenter.text(for: emptyDecision, names: names, filled: withEmpty, mode: .angularClick, showCenterLabel: false)
        XCTAssertNil(emptyHidden.title, "关闭开关时菜单入口空槽中心也不显示空位")
        XCTAssertNil(emptyHidden.action, "关闭开关时菜单入口空槽中心也不显示点击取消")
    }

    /// 3–8 slots must all keep the gesture's icon hit and the angular rule working.
    func testEverySlotCountWorksInBothModes() {
        for count in LauncherConfiguration.visibleSlotRange {
            let ring = try! XCTUnwrap(RingLayout.geometry(slotCount: count,
                                                          mouse: CGPoint(x: 700, y: 500),
                                                          screens: [screen],
                                                          visibleFrames: [visible]))
            let filled = Array(repeating: true, count: count)
            for index in 0..<count {
                let frame = ring.iconFrames[index]
                let centre = world(CGPoint(x: frame.midX, y: frame.midY), in: ring)
                XCTAssertEqual(RingPointer.holdSelection(centre, geometry: ring, filled: filled).action,
                               .launch(index), "N=\(count) 槽 \(index) 圆心命中")
                let corner = world(CGPoint(x: frame.maxX, y: frame.maxY), in: ring)
                let cornerDecision = RingPointer.holdSelection(corner, geometry: ring, filled: filled)
                if RingPointer.isInsideCenterDeadZone(corner, geometry: ring) {
                    XCTAssertEqual(cornerDecision, RingPointerDecision(slot: nil, action: .cancel))
                } else {
                    XCTAssertEqual(cornerDecision, RingPointerDecision(slot: index, action: .launch(index)),
                                   "N=\(count) 槽 \(index) 方角在死区外应按角度选中自己")
                }
            }
        }
    }

    func testHoldClickSelectionMatchesHoldSelectionWYSIWYGAcrossAllZones() {
        let filled = [true, false, true, false, true, false, true, false]
        for count in LauncherConfiguration.visibleSlotRange {
            let ring = try! XCTUnwrap(RingLayout.geometry(slotCount: count,
                                                          mouse: CGPoint(x: 700, y: 500),
                                                          screens: [screen],
                                                          visibleFrames: [visible]))
            let activeFilled = Array(filled.prefix(count))
            let centre = RingPointer.ringCenter(of: ring)

            for (index, frame) in ring.iconFrames.enumerated() {
                let iconCentre = world(CGPoint(x: frame.midX, y: frame.midY), in: ring)
                let clickCentre = RingPointer.holdClickSelection(iconCentre, geometry: ring, filled: activeFilled)
                XCTAssertEqual(clickCentre, RingPointer.holdSelection(iconCentre, geometry: ring, filled: activeFilled))
                if activeFilled[index] {
                    XCTAssertEqual(clickCentre, RingPointerDecision(slot: index, action: .launch(index)))
                } else {
                    XCTAssertEqual(clickCentre, RingPointerDecision(slot: index, action: .cancel))
                }

                let radius = frame.width / 2
                let justInside = world(CGPoint(x: frame.midX + radius - 1e-3, y: frame.midY), in: ring)
                XCTAssertEqual(RingPointer.holdClickSelection(justInside, geometry: ring, filled: activeFilled),
                               RingPointer.holdSelection(justInside, geometry: ring, filled: activeFilled))

                let corner = world(CGPoint(x: frame.maxX, y: frame.maxY), in: ring)
                XCTAssertEqual(RingPointer.holdClickSelection(corner, geometry: ring, filled: activeFilled),
                               RingPointer.holdSelection(corner, geometry: ring, filled: activeFilled))
            }

            // Ring centre dead zone cancels; in-ring gap selects sector 1 (empty) and cancels.
            XCTAssertEqual(RingPointer.holdClickSelection(centre, geometry: ring, filled: activeFilled),
                           RingPointerDecision(slot: nil, action: .cancel))
            let gap = inRingBlank(ring)
            let expectedGapSlot = RingPointer.slot(at: gap, center: centre, slotCount: count)
            XCTAssertEqual(RingPointer.holdClickSelection(gap, geometry: ring, filled: activeFilled),
                           RingPointerDecision(slot: expectedGapSlot,
                                               action: activeFilled[expectedGapSlot] ? .launch(expectedGapSlot) : .cancel))
            XCTAssertEqual(RingPointer.holdClickSelection(gap, geometry: ring, filled: activeFilled),
                           RingPointer.holdSelection(gap, geometry: ring, filled: activeFilled))

            // Outside drawn ring: matches slot sector (launches configured slot 0, cancels empty slot 1).
            let outerRadius = ring.plateRect.width / 2 + 80
            for sector in 0..<count {
                let angle = (Double.pi / 2) - (2 * Double.pi / Double(count)) * Double(sector)
                let outerPoint = CGPoint(x: centre.x + cos(angle) * outerRadius,
                                         y: centre.y + sin(angle) * outerRadius)
                XCTAssertFalse(RingPointer.isInsideDrawnRing(outerPoint, geometry: ring))
                let clickDecision = RingPointer.holdClickSelection(outerPoint, geometry: ring, filled: activeFilled)
                XCTAssertEqual(clickDecision, RingPointer.holdSelection(outerPoint, geometry: ring, filled: activeFilled))
                XCTAssertEqual(clickDecision,
                               RingPointerDecision(slot: sector, action: activeFilled[sector] ? .launch(sector) : .cancel))
            }
        }
    }

    /// 3–8 slots across inner band edge, icon circle, outer band edge (±1e-3), outer area,
    /// and cross-display negative coordinates: 360° dense sampling and all sector boundaries
    /// never return nil and match `slotIndex`.
    func testSeamless360CoverageAcrossAllSlotCountsAndRadii() {
        for count in LauncherConfiguration.visibleSlotRange {
            let ring = try! XCTUnwrap(RingLayout.geometry(slotCount: count,
                                                          mouse: CGPoint(x: 700, y: 500),
                                                          screens: [screen],
                                                          visibleFrames: [visible]))
            let centre = RingPointer.ringCenter(of: ring)
            let unit = RingPresentation.unit(plateRect: ring.plateRect)
            let innerRadius = RingPresentation.innerRadius(plateRect: ring.plateRect)
            let iconRadius = RingPresentation.iconRadius * unit
            let outerRadius = ring.plateRect.width / 2
            let filled = Array(repeating: true, count: count)

            let radii: [CGFloat] = [
                innerRadius + 1e-3,
                iconRadius,
                outerRadius - 1e-3,
                outerRadius + 1e-3,
                outerRadius + 80,
                2500
            ]

            for radius in radii {
                for deg in stride(from: 0.0, to: 360.0, by: 1.0) {
                    let rad = deg * Double.pi / 180.0
                    let pt = CGPoint(x: centre.x + radius * CGFloat(sin(rad)),
                                     y: centre.y + radius * CGFloat(cos(rad)))
                    let expected = RingPointer.slot(at: pt, center: centre, slotCount: count)
                    let holdDecision = RingPointer.holdSelection(pt, geometry: ring, filled: filled)
                    XCTAssertNotNil(holdDecision.slot, "N=\(count) r=\(radius) deg=\(deg) 不应为 nil")
                    XCTAssertEqual(holdDecision, RingPointerDecision(slot: expected, action: .launch(expected)))
                    XCTAssertEqual(RingPointer.holdClickSelection(pt, geometry: ring, filled: filled), holdDecision)
                    if RingLayout.frameContains(screen, pt) {
                        XCTAssertEqual(RingPointer.decide(pt, activeScreenFrame: screen, geometry: ring, filled: filled),
                                       holdDecision)
                    } else {
                        XCTAssertEqual(RingPointer.decide(pt, activeScreenFrame: screen, geometry: ring, filled: filled),
                                       RingPointerDecision(slot: nil, action: .otherScreen))
                    }
                }

                let step = 360.0 / Double(count)
                for index in 0..<count {
                    let boundary = (Double(index) + 0.5) * step
                    for delta in [-1e-3, 1e-3] {
                        let deg = boundary + delta
                        let rad = deg * Double.pi / 180.0
                        let pt = CGPoint(x: centre.x + radius * CGFloat(sin(rad)),
                                         y: centre.y + radius * CGFloat(cos(rad)))
                        let expected = RingPointer.slotIndex(degrees: deg, slotCount: count)
                        let decision = RingPointer.holdSelection(pt, geometry: ring, filled: filled)
                        XCTAssertEqual(decision, RingPointerDecision(slot: expected, action: .launch(expected)),
                                       "N=\(count) r=\(radius) boundary=\(boundary) delta=\(delta)")
                        XCTAssertEqual(RingPointer.holdClickSelection(pt, geometry: ring, filled: filled), decision)
                    }
                }
            }

            // Cross-display negative coordinates
            let crossDisplayPoints = [
                CGPoint(x: -1200, y: 800),
                CGPoint(x: -500, y: -400),
                CGPoint(x: 2400, y: -600)
            ]
            for pt in crossDisplayPoints {
                let expected = RingPointer.slot(at: pt, center: centre, slotCount: count)
                let decision = RingPointer.holdSelection(pt, geometry: ring, filled: filled)
                XCTAssertEqual(decision, RingPointerDecision(slot: expected, action: .launch(expected)))
                XCTAssertEqual(RingPointer.holdClickSelection(pt, geometry: ring, filled: filled), decision)
            }
        }
    }

    /// Circular centre dead zone matches `innerRadius` radially (including 0°/45°/90°),
    /// so diagonal points like 45° at r=50 pt (inside old square cancelFrame) belong to the ring.
    func testCircularCenterDeadZoneBoundariesAndDiagonalExclusion() {
        let ring = geometry()
        let centre = RingPointer.ringCenter(of: ring)
        let innerRadius = RingPresentation.innerRadius(plateRect: ring.plateRect)

        for deg in [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0] {
            let rad = deg * Double.pi / 180.0
            let inside = CGPoint(x: centre.x + (innerRadius - 1e-3) * CGFloat(sin(rad)),
                                 y: centre.y + (innerRadius - 1e-3) * CGFloat(cos(rad)))
            let outside = CGPoint(x: centre.x + (innerRadius + 1e-3) * CGFloat(sin(rad)),
                                  y: centre.y + (innerRadius + 1e-3) * CGFloat(cos(rad)))

            XCTAssertTrue(RingPointer.isInsideCenterDeadZone(inside, geometry: ring), "\(deg)° 内侧应在死区")
            XCTAssertEqual(hold(inside, ring: ring), RingPointerDecision(slot: nil, action: .cancel))
            XCTAssertEqual(RingPointer.holdClickSelection(inside, geometry: ring, filled: allFilled),
                           RingPointerDecision(slot: nil, action: .cancel))
            XCTAssertEqual(RingPointer.decide(inside, activeScreenFrame: screen, geometry: ring, filled: allFilled),
                           RingPointerDecision(slot: nil, action: .cancel))

            XCTAssertFalse(RingPointer.isInsideCenterDeadZone(outside, geometry: ring), "\(deg)° 外侧应离开死区")
            let expected = RingPointer.slot(at: outside, center: centre, slotCount: 8)
            XCTAssertEqual(hold(outside, ring: ring), RingPointerDecision(slot: expected, action: .launch(expected)))
            XCTAssertEqual(RingPointer.holdClickSelection(outside, geometry: ring, filled: allFilled),
                           RingPointerDecision(slot: expected, action: .launch(expected)))
            XCTAssertEqual(RingPointer.decide(outside, activeScreenFrame: screen, geometry: ring, filled: allFilled),
                           RingPointerDecision(slot: expected, action: .launch(expected)))
        }

        // 45° direction at r = 50 pt: inside old square cancelFrame (50*cos45° ≈ 35.36 <= 42),
        // but outside circular innerRadius (42 pt) -> selects slot 1, not cancelled.
        let diagRad = 45.0 * Double.pi / 180.0
        let diagonalPoint = CGPoint(x: centre.x + 50 * CGFloat(sin(diagRad)),
                                    y: centre.y + 50 * CGFloat(cos(diagRad)))
        XCTAssertTrue(ring.cancelFrame.contains(ring.pointInPanel(diagonalPoint)), "旧方形取消框仍覆盖该角点")
        XCTAssertFalse(RingPointer.isInsideCenterDeadZone(diagonalPoint, geometry: ring))
        XCTAssertEqual(hold(diagonalPoint, ring: ring), RingPointerDecision(slot: 1, action: .launch(1)))

        // Also check 4-slot layout at 40° / r = 50 pt where old RingLayout.hitTest returned .cancel
        let ring4 = try! XCTUnwrap(RingLayout.geometry(slotCount: 4,
                                                       mouse: CGPoint(x: 700, y: 500),
                                                       screens: [screen],
                                                       visibleFrames: [visible]))
        let centre4 = RingPointer.ringCenter(of: ring4)
        let diag40 = 40.0 * Double.pi / 180.0
        let pt4 = CGPoint(x: centre4.x + 50 * CGFloat(sin(diag40)),
                          y: centre4.y + 50 * CGFloat(cos(diag40)))
        XCTAssertEqual(RingLayout.hitTest(ring4, screenPoint: pt4), .cancel)
        XCTAssertFalse(RingPointer.isInsideCenterDeadZone(pt4, geometry: ring4))
        XCTAssertEqual(RingPointer.holdSelection(pt4, geometry: ring4, filled: [true, true, true, true]),
                       RingPointerDecision(slot: 0, action: .launch(0)))
    }

    /// Continuous paths across icon->gap->icon, icon->outer edge->outside, and outer chord
    /// have zero nil gaps and trigger haptics strictly once per slot transition.
    func testContinuousSwitchingTrajectoriesHaveNoNilAndTriggerHapticsOnce() {
        for count in [4, 6, 8] {
            let ring = try! XCTUnwrap(RingLayout.geometry(slotCount: count,
                                                          mouse: CGPoint(x: 700, y: 500),
                                                          screens: [screen],
                                                          visibleFrames: [visible]))
            let centre = RingPointer.ringCenter(of: ring)
            let unit = RingPresentation.unit(plateRect: ring.plateRect)
            let iconRadius = RingPresentation.iconRadius * unit
            let outerRadius = ring.plateRect.width / 2
            let filled = Array(repeating: true, count: count)
            let slots = (0..<count).map { i in
                Slot(action: .app(AppReference(bundleIdentifier: "com.example.\(i)",
                                               displayName: "App\(i)",
                                               path: "/Applications/App\(i).app")))
            }

            let stepDeg = 360.0 / Double(count)
            // 1. Icon 0 -> gap -> Icon 1
            let pIcon0 = CGPoint(x: centre.x, y: centre.y + iconRadius)
            let pIcon1 = CGPoint(x: centre.x + iconRadius * CGFloat(sin(stepDeg * Double.pi / 180.0)),
                                 y: centre.y + iconRadius * CGFloat(cos(stepDeg * Double.pi / 180.0)))
            // 2. Icon 1 -> outer edge -> outside
            let pOut1 = CGPoint(x: centre.x + (outerRadius + 30) * CGFloat(sin(stepDeg * Double.pi / 180.0)),
                                y: centre.y + (outerRadius + 30) * CGFloat(cos(stepDeg * Double.pi / 180.0)))
            // 3. Outer 1 -> straight chord -> Outer 2 (for N>=4, chord midpoint stays well outside innerRadius)
            let twoStepRad = (2 * stepDeg) * Double.pi / 180.0
            let pOut2 = CGPoint(x: centre.x + (outerRadius + 30) * CGFloat(sin(twoStepRad)),
                                y: centre.y + (outerRadius + 30) * CGFloat(cos(twoStepRad)))

            var hapticState = RingHapticFeedbackState()
            var pulses = 0

            func sampleSegment(from startPt: CGPoint, to endPt: CGPoint, steps: Int = 20) {
                for s in 0...steps {
                    let t = CGFloat(s) / CGFloat(steps)
                    let pt = CGPoint(x: startPt.x + (endPt.x - startPt.x) * t,
                                     y: startPt.y + (endPt.y - startPt.y) * t)
                    let d = RingPointer.holdSelection(pt, geometry: ring, filled: filled)
                    XCTAssertNotNil(d.slot, "N=\(count) 轨迹出现 nil 断层：\(pt)")
                    XCTAssertEqual(RingPointer.holdClickSelection(pt, geometry: ring, filled: filled), d)
                    if hapticState.handlePointerUpdate(decision: d, slots: slots, isRingVisible: true, isEnabled: true) {
                        pulses += 1
                    }
                }
            }

            // Arc through icon 0 -> gap -> icon 1
            for s in 0...20 {
                let deg = stepDeg * Double(s) / 20.0
                let rad = deg * Double.pi / 180.0
                let pt = CGPoint(x: centre.x + iconRadius * CGFloat(sin(rad)),
                                 y: centre.y + iconRadius * CGFloat(cos(rad)))
                let d = RingPointer.holdSelection(pt, geometry: ring, filled: filled)
                XCTAssertNotNil(d.slot)
                XCTAssertEqual(RingPointer.holdClickSelection(pt, geometry: ring, filled: filled), d)
                if hapticState.handlePointerUpdate(decision: d, slots: slots, isRingVisible: true, isEnabled: true) {
                    pulses += 1
                }
            }
            XCTAssertEqual(pulses, 2, "N=\(count) 从 0 到 1 应仅入槽 0 和跨入槽 1 各震动 1 次")

            // Radial out across outerRadius ± 1e-3 in slot 1 -> no extra pulse
            sampleSegment(from: pIcon1, to: pOut1)
            XCTAssertEqual(pulses, 2, "N=\(count) 穿出环外缘不应额外震动")

            // Chord from outer 1 -> outer 2 -> exactly 1 more pulse (total 3)
            sampleSegment(from: pOut1, to: pOut2)
            XCTAssertEqual(pulses, 3, "N=\(count) 环外直线切弦跨槽 1->2 应仅触发 1 次震动")
            _ = pIcon0
        }
    }

    /// Empty slot keeps its sector highlight with `(slot: index, action: .cancel)` across
    /// icon, in-ring gap, and outside the ring, and never triggers haptics.
    func testEmptySlotInGapAndOutsideCancelsWithoutHaptic() {
        let ring = geometry()
        let centre = RingPointer.ringCenter(of: ring)
        let unit = RingPresentation.unit(plateRect: ring.plateRect)
        let iconRadius = RingPresentation.iconRadius * unit
        let outerRadius = ring.plateRect.width / 2
        var filled = allFilled
        filled[1] = false

        var slots = (0..<8).map { i in
            Slot(action: filled[i]
                 ? .app(AppReference(bundleIdentifier: "com.example.\(i)",
                                     displayName: "App\(i)",
                                     path: "/Applications/App\(i).app"))
                 : nil)
        }
        slots[1].action = nil

        var haptic = RingHapticFeedbackState()
        for (deg, radius) in [(45.0, iconRadius), (25.0, iconRadius), (65.0, outerRadius - 2), (45.0, outerRadius + 60)] {
            let rad = deg * Double.pi / 180.0
            let pt = CGPoint(x: centre.x + radius * CGFloat(sin(rad)),
                             y: centre.y + radius * CGFloat(cos(rad)))
            let expected = RingPointerDecision(slot: 1, action: .cancel)
            XCTAssertEqual(hold(pt, ring: ring, filled: filled), expected)
            XCTAssertEqual(RingPointer.holdClickSelection(pt, geometry: ring, filled: filled), expected)
            XCTAssertEqual(RingPointer.decide(pt, activeScreenFrame: screen, geometry: ring, filled: filled), expected)
            XCTAssertFalse(haptic.handlePointerUpdate(decision: expected, slots: slots, isRingVisible: true, isEnabled: true))
            XCTAssertNil(haptic.highlightedConfiguredSlot)
        }
    }

    /// Initial decision at ring open time matches immediate release: nil/.cancel when centred,
    /// and matches `holdSelection` when clamped near a screen edge pushes the cursor outside `innerRadius`.
    func testInitialOpeningDecisionMatchesReleaseForCenteredAndEdgeClampedOpenings() {
        let filled = [true, true, false, true, true, true, true, true]

        let centeredMouse = CGPoint(x: 700, y: 500)
        let centeredRing = try! XCTUnwrap(RingLayout.geometry(slotCount: 8,
                                                              mouse: centeredMouse,
                                                              screens: [screen],
                                                              visibleFrames: [visible]))
        for mode in [RingInputMode.holdToLaunch, .angularClick] {
            let initial = RingPointer.decision(at: centeredMouse,
                                               mode: mode,
                                               activeScreenFrame: screen,
                                               geometry: centeredRing,
                                               filled: filled)
            XCTAssertEqual(initial, RingPointerDecision(slot: nil, action: .cancel))
        }

        // Clamped near left edge -> panel shifts right so initial mouse sits to the left of centre (slot 6)
        let edgeMouse = CGPoint(x: 4, y: 500)
        let edgeRing = try! XCTUnwrap(RingLayout.geometry(slotCount: 8,
                                                          mouse: edgeMouse,
                                                          screens: [screen],
                                                          visibleFrames: [visible]))
        XCTAssertFalse(RingPointer.isInsideCenterDeadZone(edgeMouse, geometry: edgeRing))
        let expectedRelease = RingPointer.holdSelection(edgeMouse, geometry: edgeRing, filled: filled)
        XCTAssertEqual(expectedRelease, RingPointerDecision(slot: 6, action: .launch(6)))
        for mode in [RingInputMode.holdToLaunch, .angularClick] {
            let initial = RingPointer.decision(at: edgeMouse,
                                               mode: mode,
                                               activeScreenFrame: screen,
                                               geometry: edgeRing,
                                               filled: filled)
            XCTAssertEqual(initial, expectedRelease)
        }

        // Clamped near right edge where slot 2 is empty -> initial decision highlights slot 2 and cancels
        let rightEdgeMouse = CGPoint(x: visible.maxX - 4, y: 500)
        let rightEdgeRing = try! XCTUnwrap(RingLayout.geometry(slotCount: 8,
                                                               mouse: rightEdgeMouse,
                                                               screens: [screen],
                                                               visibleFrames: [visible]))
        let rightInitial = RingPointer.decision(at: rightEdgeMouse,
                                                mode: .holdToLaunch,
                                                activeScreenFrame: screen,
                                                geometry: rightEdgeRing,
                                                filled: filled)
        XCTAssertEqual(rightInitial, RingPointerDecision(slot: 2, action: .cancel))
        XCTAssertEqual(rightInitial, RingPointer.holdSelection(rightEdgeMouse, geometry: rightEdgeRing, filled: filled))
    }
}
/// Which input surface may drive the highlight: one per mode, and only while a ring is up.
final class RingPointerRoutingTests: XCTestCase {
    func testEachModeHasExactlyOneSource() {
        XCTAssertEqual(RingPointerRouting.source(for: .angularClick), .overlay)
        XCTAssertEqual(RingPointerRouting.source(for: .holdToLaunch), .global)
    }

    func testOnlyTheModesOwnSourceIsAcceptedWhileVisible() {
        XCTAssertTrue(RingPointerRouting.acceptsMove(from: .overlay, mode: .angularClick, ringVisible: true))
        XCTAssertFalse(RingPointerRouting.acceptsMove(from: .global, mode: .angularClick, ringVisible: true),
                       "菜单模式不接受全局 move：旧坐标会覆盖 overlay 的新位置")
        XCTAssertTrue(RingPointerRouting.acceptsMove(from: .global, mode: .holdToLaunch, ringVisible: true))
        XCTAssertFalse(RingPointerRouting.acceptsMove(from: .overlay, mode: .holdToLaunch, ringVisible: true),
                       "手势模式只由全局 move 驱动，overlay 不参与")
    }

    func testNothingIsAcceptedWhileTheRingIsHidden() {
        for source in [RingPointerSource.overlay, .global] {
            for mode in [RingInputMode.angularClick, .holdToLaunch] {
                XCTAssertFalse(RingPointerRouting.acceptsMove(from: source, mode: mode, ringVisible: false),
                               "\(source)/\(mode) 在环隐藏时不得更新高亮")
            }
        }
    }
}


/// The ring's look: a complete band with a see-through hole and icons that fit inside it.
/// These are appearance rules, checked on the mask path and the geometry the panel really
/// uses — not on drawing code. There is no launch animation to schedule.
final class RingPresentationTests: XCTestCase {
    private func point(centre: CGPoint, degrees: Double, radius: CGFloat) -> CGPoint {
        let radians = degrees * .pi / 180
        return CGPoint(x: centre.x + radius * cos(radians), y: centre.y + radius * sin(radians))
    }

    private func maskBand(centre: CGPoint, radius: CGFloat, lineWidth: CGFloat) -> CGPath {
        RingPresentation.maskPath(centre: centre, radius: radius)
            .copy(strokingWithWidth: lineWidth, lineCap: .butt, lineJoin: .miter, miterLimit: 10)
    }

    /// The mask is a closed band, not a thin circle: every angle, both edges, and nothing
    /// inside the hole or outside the ring.
    func testMaskRevealsTheWholeBand() {
        let centre = CGPoint(x: 100, y: 100)
        let full = maskBand(centre: centre, radius: 50, lineWidth: 20)
        for degrees in stride(from: 0.0, to: 360.0, by: 15.0) {
            XCTAssertTrue(full.contains(point(centre: centre, degrees: degrees, radius: 41)),
                          "环内边缘角 \(degrees) 处应显现")
            XCTAssertTrue(full.contains(point(centre: centre, degrees: degrees, radius: 59)),
                          "环外边缘角 \(degrees) 处应显现")
        }
        XCTAssertFalse(full.contains(centre), "中央必须真正镂空")
        XCTAssertFalse(full.contains(point(centre: centre, degrees: 45, radius: 30)), "内孔不得有材质")
        XCTAssertFalse(full.contains(point(centre: centre, degrees: 45, radius: 65)), "环外必须透明")
    }

    /// The hole is the website's ratio, and it must clear the icons: a hole that eats one
    /// icon would hide the app the user is aiming at.
    func testHoleKeepsItsRatioAndClearsEveryIcon() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 950)
        for count in LauncherConfiguration.visibleSlotRange {
            guard let geometry = RingLayout.geometry(slotCount: count,
                                                     mouse: CGPoint(x: 700, y: 500),
                                                     screens: [screen],
                                                     visibleFrames: [visible]) else {
                XCTFail("\(count) 槽无法布局")
                continue
            }
            let plate = geometry.plateRect
            let centre = CGPoint(x: plate.midX, y: plate.midY)
            let outer = plate.width / 2
            let inner = RingPresentation.innerRadius(plateRect: plate)
            XCTAssertEqual(inner / outer, 84.0 / 172.0, accuracy: 0.001,
                           "\(count) 槽内孔比例与官网 r=84/r=172 不一致")
            let band = (outer - inner) / plate.width
            XCTAssertEqual(band, 88.0 / 344.0, accuracy: 0.001,
                           "\(count) 槽环宽与官网 88/344 不一致")
            // The mask really covers this ring: a point on each icon's radius is inside it,
            // and a point just outside the plate is not.
            let covered = maskBand(centre: centre,
                                   radius: RingPresentation.maskRadius(plateRect: plate),
                                   lineWidth: RingPresentation.maskLineWidth(plateRect: plate))
            for frame in geometry.iconFrames {
                let dx = frame.midX - centre.x
                let dy = frame.midY - centre.y
                let distance = (dx * dx + dy * dy).squareRoot()
                XCTAssertGreaterThan(distance - frame.width / 2, inner, "\(count) 槽图标压到内孔")
                XCTAssertTrue(covered.contains(CGPoint(x: frame.midX, y: frame.midY)),
                              "\(count) 槽图标所在环面未被遮罩显现")
            }
            let outside = CGPoint(x: centre.x + outer + 3, y: centre.y)
            XCTAssertFalse(covered.contains(outside), "\(count) 槽环外出现了材质")
            XCTAssertFalse(covered.contains(centre), "\(count) 槽中央没有镂空")
        }
    }

    /// The website's proportions, read off its 400 × 400 SVG, as the geometry really
    /// produces them: plate 172, hole 84, icon circle 128, icon 63.2 (15.8%), and icons that
    /// neither collide nor leave the band at any slot count.
    func testGeometryFollowsTheWebsiteRatios() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 950)
        for count in LauncherConfiguration.visibleSlotRange {
            guard let geometry = RingLayout.geometry(slotCount: count,
                                                     mouse: CGPoint(x: 700, y: 500),
                                                     screens: [screen],
                                                     visibleFrames: [visible]) else {
                XCTFail("\(count) 槽无法布局")
                continue
            }
            let plate = geometry.plateRect
            // One canvas unit, from the plate the drawing and the hit frames both use.
            let unit = plate.width / (RingPresentation.outerRadius * 2)
            XCTAssertEqual(unit, RingPresentation.defaultScale, accuracy: 0.0001,
                           "1512×950 屏应给出设计尺寸（官网比例 × defaultScale）")
            let centre = CGPoint(x: plate.midX, y: plate.midY)
            XCTAssertEqual(RingPresentation.innerRadius(plateRect: plate),
                           RingPresentation.holeRadius * unit,
                           accuracy: 0.001)
            var drawn: [CGRect] = []
            for (index, frame) in geometry.iconFrames.enumerated() {
                let icon = RingPresentation.iconRect(hitFrame: frame, isHovered: false)
                XCTAssertEqual(icon.width, RingPresentation.iconSize * unit, accuracy: 0.001,
                               "N=\(count) 图标应为画布 15.8%")
                let distance = ((frame.midX - centre.x) * (frame.midX - centre.x)
                    + (frame.midY - centre.y) * (frame.midY - centre.y)).squareRoot()
                XCTAssertEqual(distance, RingPresentation.iconRadius * unit, accuracy: 0.001,
                               "N=\(count) 图标中心应在半径 32% 的圆上")
                XCTAssertGreaterThan(distance - icon.width / 2,
                                     RingPresentation.holeRadius * unit,
                                     "N=\(count) 图标 \(index) 压到内孔")
                XCTAssertLessThan(distance + icon.width / 2,
                                  RingPresentation.outerRadius * unit,
                                  "N=\(count) 图标 \(index) 越过环外缘")
                XCTAssertTrue(frame.contains(RingPresentation.iconRect(hitFrame: frame, isHovered: true)),
                              "N=\(count) 悬停放大后的图标超出命中框")
                let slotPoint = CGPoint(x: geometry.panelFrame.minX + frame.midX,
                                        y: geometry.panelFrame.minY + frame.midY)
                XCTAssertEqual(RingLayout.hitTest(geometry, screenPoint: slotPoint), .slot(index),
                               "N=\(count) 命中与绘制不一致")
                drawn.append(icon)
            }
            let middle = CGPoint(x: geometry.panelFrame.minX + centre.x,
                                 y: geometry.panelFrame.minY + centre.y)
            XCTAssertEqual(RingLayout.hitTest(geometry, screenPoint: middle), .cancel,
                           "N=\(count) 中央必须是取消区")
            for first in 0..<drawn.count {
                for second in (first + 1)..<drawn.count {
                    XCTAssertFalse(drawn[first].intersects(drawn[second]),
                                   "N=\(count) 图标 \(first) 与 \(second) 相互碰撞")
                }
            }
        }
    }

    /// Hover feedback stays a small growth, and it stays inside the clickable frame.
    func testHoverGrowsTheIconInsideTheAllowedRange() {
        let frame = CGRect(x: 10, y: 10, width: 52, height: 52)
        let idle = RingPresentation.iconRect(hitFrame: frame, isHovered: false)
        let hovered = RingPresentation.iconRect(hitFrame: frame, isHovered: true)
        let growth = hovered.width / idle.width
        XCTAssertGreaterThanOrEqual(growth, 1.05)
        XCTAssertLessThanOrEqual(growth, 1.10)
        XCTAssertEqual(hovered.midX, idle.midX, accuracy: 1e-9)
        XCTAssertEqual(hovered.midY, idle.midY, accuracy: 1e-9)
        XCTAssertTrue(frame.contains(hovered))
    }

    /// Whatever a slot can paint has to stay inside its clickable frame: the hovered app icon
    /// (63.2 × 1.08) and the empty slot's plus well (70.4, wider than an icon on the website)
    /// both fit the 72.23 hit frame. Growing the empty well broke this, so a click on a
    /// painted edge would have hit nothing.
    func testNothingASlotPaintsEscapesItsHitFrame() {
        let hit = RingPresentation.hitSide(drawnIcon: RingPresentation.iconSize)
        let frame = CGRect(x: 0, y: 0, width: hit, height: hit)
        let hovered = RingPresentation.iconRect(hitFrame: frame, isHovered: true)
        XCTAssertGreaterThan(hovered.width, RingPresentation.iconSize, "悬停必须真的放大")
        XCTAssertLessThanOrEqual(hovered.width, hit, "悬停图标越出命中框")
        XCTAssertLessThanOrEqual(RingPresentation.emptyWellDiameter, hit, "空槽加号井越出命中框")
    }

    /// The selected slot's background is that slot's own full `2π / N` sector of the band:
    /// it sits between the two band edges, is narrow at the hole and wide at the outer edge,
    /// keeps its corners rounded, never spills into a neighbouring slot's sector, and tiles
    /// 100% of the ring across 3–8 slots without unhighlighted gaps.
    func testSelectionPadIsOneRoundedSectorOfTheBand() {
        let centre = CGPoint(x: 200, y: 200)
        let inner: CGFloat = 86
        let outer: CGFloat = 170
        let inset = RingPresentation.selectionInset
        let midRadius = (inner + outer) / 2
        let epsilon: CGFloat = 1e-3

        for count in LauncherConfiguration.visibleSlotRange {
            let half = RingPresentation.selectionHalfAngle(slotCount: count)
            XCTAssertEqual(half, CGFloat.pi / CGFloat(count), accuracy: 1e-9, "N=\(count) 半角应为 π/N")
            XCTAssertEqual(CGFloat(count) * (2 * half), 2 * CGFloat.pi, accuracy: 1e-9, "N=\(count) 总弧宽应完整铺满 2π")

            let direction = RingLayout.slotOffset(0, count: count)
            func point(_ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
                CGPoint(x: centre.x + radius * cos(angle), y: centre.y + radius * sin(angle))
            }
            let path = RingPresentation.selectionSectorPath(centre: centre,
                                                             direction: direction,
                                                             innerRadius: inner + inset,
                                                             outerRadius: outer - inset,
                                                             halfAngle: half,
                                                             cornerRadius: RingPresentation.selectionCornerRadius)
            let base = atan2(direction.y, direction.x)

            // Under the icon, in the middle of the band: inside.
            XCTAssertTrue(path.contains(point(midRadius, base)), "N=\(count) 选中图标下方没有背景")

            // The two band edges hold: nothing in the hole, nothing past the outer edge.
            XCTAssertFalse(path.contains(point(inner - 6, base)), "N=\(count) 背景落进中孔")
            XCTAssertFalse(path.contains(point(outer + 6, base)), "N=\(count) 背景越过环外缘")

            // Narrow at the hole, wide at the outer edge: a finite chord offset that sits outside
            // the sector at the inner edge still sits inside the sector at the outer edge.
            let innerEdge = inner + inset + 1
            let outerEdge = outer - inset - 1
            let offset = (innerEdge * sin(half) + min(outerEdge * sin(half), innerEdge * 0.98)) / 2
            XCTAssertFalse(path.contains(point(innerEdge, base + asin(offset / innerEdge))),
                           "N=\(count) 背景在内缘应更窄")
            XCTAssertTrue(path.contains(point(outerEdge, base + asin(offset / outerEdge))),
                          "N=\(count) 背景在外缘应更宽")

            // Rounded corners: the sector's square corner is cut off, the pad a little inside
            // that corner is not.
            XCTAssertFalse(path.contains(point(outer - inset, base + half)), "N=\(count) 角没有圆润")
            XCTAssertTrue(path.contains(point(outer - inset, base + half - 25 / (outer - inset))),
                          "N=\(count) 圆角吃掉过多背景")

            // Full sector coverage at midRadius: (-half + eps, +half - eps) inside, ±(half + eps) outside.
            for delta in [-half + epsilon, -half * 0.5, 0, half * 0.5, half - epsilon] {
                XCTAssertTrue(path.contains(point(midRadius, base + delta)),
                              "N=\(count) 扇区内中线 \(delta) rad 应完全高亮")
            }
            for outsideDelta in [-half - epsilon, half + epsilon] {
                XCTAssertFalse(path.contains(point(midRadius, base + outsideDelta)),
                               "N=\(count) 越出扇区边界 \(outsideDelta) rad 不应侵入相邻槽")
            }

            // Next to the neighbouring slot's centre, not inside it.
            let neighbour = RingLayout.slotOffset(1, count: count)
            XCTAssertFalse(path.contains(point(midRadius, atan2(neighbour.y, neighbour.x))),
                           "N=\(count) 背景跨到相邻槽")

            // Rotating the pad across all N slots tiles 360° along midRadius with zero gaps and zero overlap.
            let rotatedPaths: [CGPath] = (0..<count).map { slot in
                let angle = CGFloat(RingLaunchAnimation.slotAngle(slot: slot, count: count))
                var transform = CGAffineTransform(translationX: centre.x, y: centre.y)
                    .rotated(by: angle)
                    .translatedBy(x: -centre.x, y: -centre.y)
                return path.copy(using: &transform)!
            }
            let step = 2 * Double.pi / Double(count)
            for deg in stride(from: 0.0, to: 360.0, by: 1.0) {
                let rad = deg * Double.pi / 180.0
                // Skip points within 1e-3 rad of a sector boundary where CGPath boundary equality is degenerate.
                let slotOffsetFromTop = ((rad - Double.pi / 2).truncatingRemainder(dividingBy: step) + step)
                    .truncatingRemainder(dividingBy: step)
                let distToBoundary = min(abs(slotOffsetFromTop - step / 2), abs(slotOffsetFromTop - step * 1.5))
                if distToBoundary < 1e-3 { continue }

                let probe = point(midRadius, CGFloat(rad))
                let hitCount = rotatedPaths.filter { $0.contains(probe) }.count
                XCTAssertEqual(hitCount, 1, "N=\(count) 角度 \(deg)° 处旋转扇区铺满计数应为 1，实际 \(hitCount)")
            }
        }
    }
}


/// The settings window must open inside the screen it is on and stay draggable there. The
/// rule is separate from AppKit so it can be checked with the sizes real screens report.
final class SettingsWindowGeometryTests: XCTestCase {
    private let laptop = CGRect(x: 0, y: 0, width: 1792, height: 1090)

    func testRoomyScreenGetsTheDesignedDefaultAndMinimum() {
        // 左侧栏占 210 pt：默认窗口 = 880 x 600，默认详情列为 670；最小窗口 800 对应详情列下限 590。
        XCTAssertEqual(SettingsWindowGeometry.sidebarWidth, 210)
        XCTAssertEqual(SettingsWindowGeometry.contentSize(fitting: laptop), CGSize(width: 880, height: 600))
        XCTAssertEqual(SettingsWindowGeometry.minimumSize(fitting: laptop), CGSize(width: 800, height: 560))
        XCTAssertEqual(SettingsWindowGeometry.detailMinimumSize(fitting: laptop), CGSize(width: 590, height: 560))
        XCTAssertEqual(SettingsWindowGeometry.contentSize(fitting: laptop).width
                        - SettingsWindowGeometry.sidebarWidth, 670)
        XCTAssertEqual(SettingsWindowGeometry.minimumSize(fitting: laptop).width
                        - SettingsWindowGeometry.sidebarWidth, SettingsWindowGeometry.detailMinimumWidth)
    }

    /// A short screen cannot hold 600 pt of content plus a title bar: the window must give
    /// way, not hang off the display.
    func testShortScreenShrinksTheDefaultAndTheMinimum() {
        let short = CGRect(x: 0, y: 0, width: 1024, height: 600)
        let content = SettingsWindowGeometry.contentSize(fitting: short)
        let minimum = SettingsWindowGeometry.minimumSize(fitting: short)
        // 高度按屏幕压到 520；宽度仍放得下 侧栏 + 详情。
        XCTAssertEqual(content, CGSize(width: 880, height: 520))
        XCTAssertEqual(minimum, CGSize(width: 800, height: 520))
        XCTAssertEqual(SettingsWindowGeometry.detailMinimumSize(fitting: short), CGSize(width: 590, height: 520))
        XCTAssertLessThanOrEqual(content.height, minimum.height == 0 ? 0 : short.height - 2 * SettingsWindowGeometry.screenInset)
        XCTAssertLessThanOrEqual(minimum.width, content.width)
        XCTAssertLessThanOrEqual(minimum.height, content.height)
    }

    func testTinyScreenNeverAsksForMoreThanItHas() {
        let tiny = CGRect(x: 0, y: 0, width: 800, height: 500)
        let content = SettingsWindowGeometry.contentSize(fitting: tiny)
        let minimum = SettingsWindowGeometry.minimumSize(fitting: tiny)
        // 屏宽 800 放不下 800+40：窗口被压到 720，详情列随之只有 510，页面自己滚动。
        XCTAssertEqual(content, CGSize(width: 720, height: 420))
        XCTAssertEqual(minimum, CGSize(width: 720, height: 420))
        XCTAssertEqual(SettingsWindowGeometry.detailMinimumSize(fitting: tiny), CGSize(width: 510, height: 420))
        XCTAssertLessThanOrEqual(minimum.height, content.height)
        XCTAssertLessThanOrEqual(SettingsWindowGeometry.sidebarWidth
                                    + SettingsWindowGeometry.detailMinimumSize(fitting: tiny).width,
                                 minimum.width)
    }

    /// A screen narrower than the sidebar plus the page floor: the window is what is left, so
    /// the detail has to give way with it instead of demanding more than the screen holds.
    func testAScreenNarrowerThanSidebarPlusFloorStillFits() {
        for width in [620, 700, 760] as [CGFloat] {
            let narrow = CGRect(x: 0, y: 0, width: width, height: 600)
            let minimum = SettingsWindowGeometry.minimumSize(fitting: narrow)
            let detail = SettingsWindowGeometry.detailMinimumSize(fitting: narrow)
            XCTAssertLessThanOrEqual(minimum.width, width - 2 * SettingsWindowGeometry.screenInset)
            XCTAssertEqual(SettingsWindowGeometry.sidebarWidth + detail.width, minimum.width,
                           "侧栏 + 详情下限必须正好落在窗口最小宽度里（屏宽 \(width)）")
            XCTAssertGreaterThan(detail.width, 0)
        }
    }

    /// The window is centred when it fits, and pulled inside when the system centred it
    /// off the top of the screen.
    func testOriginCentresAndPullsTheWindowInsideTheScreen() {
        let window = CGRect(x: 0, y: 0, width: 960, height: 672)
        let centred = SettingsWindowGeometry.centeredOrigin(windowFrame: window, fitting: laptop)
        XCTAssertEqual(centred, CGPoint(x: 416, y: 209))

        // A window taller than the screen cannot fit; it sits at the bottom edge instead
        // of hanging off the top where the title bar would be unreachable.
        let tallerThanTheScreen = CGRect(x: 416, y: 700, width: 960, height: 1200)
        let pulled = SettingsWindowGeometry.centeredOrigin(windowFrame: tallerThanTheScreen, fitting: laptop)
        XCTAssertEqual(pulled.y, 0)

        let widerThanTheScreen = CGRect(x: -300, y: 0, width: 2000, height: 672)
        XCTAssertEqual(SettingsWindowGeometry.centeredOrigin(windowFrame: widerThanTheScreen, fitting: laptop).x, 0)
    }

    /// Every size the rule hands out keeps a full window (content plus title bar) inside
    /// the visible area for the screens this app meets.
    func testEveryScreenKeepsTheWholeWindowInside() {
        let titleBar: CGFloat = 32
        for visible in [laptop,
                        CGRect(x: 0, y: 0, width: 1280, height: 720),
                        CGRect(x: 0, y: 0, width: 1024, height: 600),
                        CGRect(x: 0, y: 0, width: 800, height: 500)] {
            let content = SettingsWindowGeometry.contentSize(fitting: visible)
            let frame = CGRect(x: 0, y: 0, width: content.width, height: content.height + titleBar)
            let origin = SettingsWindowGeometry.centeredOrigin(windowFrame: frame.offsetBy(dx: 0, dy: 500), fitting: visible)
            let placed = CGRect(origin: origin, size: frame.size)
            XCTAssertLessThanOrEqual(placed.maxY, visible.maxY, "\(visible) 顶部越界")
            XCTAssertGreaterThanOrEqual(placed.minY, visible.minY, "\(visible) 底部越界")
            XCTAssertLessThanOrEqual(placed.maxX, visible.maxX, "\(visible) 右侧越界")
            XCTAssertGreaterThanOrEqual(placed.minX, visible.minX, "\(visible) 左侧越界")
        }
    }
}

/// The launcher's own entrance and exit: the numbers a frame shows, and the generation
/// that keeps a slow fade from hiding the ring that replaced it.
final class RingLaunchAnimationTests: XCTestCase {
    private let accuracy: CGFloat = 0.0001

    /// Reduce Motion is the same picture with every duration at zero; the callers then take
    /// the one branch that writes the final values and finishes at once.
    func testReduceMotionCollapsesEveryDurationAndChangesNothingElse() {
        XCTAssertEqual(RingLaunchAnimation.entranceDuration(milliseconds: 140, reduceMotion: true), 0)
        XCTAssertEqual(RingLaunchAnimation.exitDuration(entranceMilliseconds: 140, reduceMotion: true), 0)
        XCTAssertEqual(RingLaunchAnimation.highlightDuration(reduceMotion: true), 0)

        XCTAssertEqual(RingLaunchAnimation.entranceDuration(milliseconds: 140, reduceMotion: false), 0.14, accuracy: 0.000001)
        XCTAssertEqual(RingLaunchAnimation.exitDuration(entranceMilliseconds: 140, reduceMotion: false), 0.105, accuracy: 0.000001)
        XCTAssertEqual(RingLaunchAnimation.highlightDuration(reduceMotion: false), 0.05, accuracy: 0.000001)
    }

    /// A second invitation while the ring is up (or still coming up) replays nothing and
    /// keeps the same generation, so the centre and the running entrance are untouched.
    func testSecondInvitationWhileShownReplaysNothing() {
        var state = RingLaunchState()
        XCTAssertEqual(state.opening(), .playEntrance(generation: 1))
        XCTAssertEqual(state.opening(), .ignored)
        XCTAssertEqual(state.entranceFinished(generation: 1), .settled)
        XCTAssertEqual(state.phase, .shown)
        XCTAssertEqual(state.opening(), .ignored)
        XCTAssertEqual(state.generation, 1)
    }

    /// Input ends at once, so the ring may be asked to open again while it is still fading.
    /// The old fade's completion must not touch the new round.
    func testExitCompletionFromAnEarlierRoundCannotHideTheNewRing() {
        var state = RingLaunchState()
        XCTAssertEqual(state.opening(), .playEntrance(generation: 1))
        XCTAssertEqual(state.closing(), .playExit(generation: 1))
        XCTAssertEqual(state.phase, .exiting)

        // A valid new invocation during the fade starts a new round.
        XCTAssertEqual(state.opening(), .playEntrance(generation: 2))
        XCTAssertEqual(state.phase, .entering)

        XCTAssertEqual(state.exitFinished(generation: 1), .ignored)
        XCTAssertEqual(state.phase, .entering, "旧淡出完成不能关掉新一轮")

        XCTAssertEqual(state.entranceFinished(generation: 2), .settled)
        XCTAssertEqual(state.phase, .shown)
    }

    /// Closing is idempotent: the first call owns the fade and later ones change nothing,
    /// and the panel is ordered out exactly once, by the matching completion.
    func testClosingIsIdempotentAndTheMatchingCompletionSettles() {
        var state = RingLaunchState()
        _ = state.opening()
        _ = state.entranceFinished(generation: 1)
        XCTAssertEqual(state.closing(), .playExit(generation: 1))
        XCTAssertEqual(state.closing(), .ignored)
        XCTAssertEqual(state.exitFinished(generation: 1), .settled)
        XCTAssertEqual(state.phase, .hidden)
        XCTAssertEqual(state.exitFinished(generation: 1), .ignored)
        XCTAssertEqual(state.closing(), .ignored, "已隐藏时再取消不重复关闭")

        // A later round still works after the panel really went away.
        XCTAssertEqual(state.opening(), .playEntrance(generation: 2))
    }

    /// The entrance's completion is stale once the ring is on its way out: a start that
    /// finishes late must not turn into a second entrance.
    func testEntranceCompletionIsIgnoredOnceTheRingIsLeaving() {
        var state = RingLaunchState()
        _ = state.opening()
        XCTAssertEqual(state.closing(), .playExit(generation: 1))
        XCTAssertEqual(state.entranceFinished(generation: 1), .ignored)
        XCTAssertEqual(state.phase, .exiting)
    }

    /// The panel centre a launch animation grows from is the final panel's centre; an
    /// open near a screen edge is clamped first, so the scale never happens around a point
    /// that then moves.
    func testEntranceCentreIsTheFinalClampedPanelCentre() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 25, width: 1512, height: 950)
        let mouse = CGPoint(x: 4, y: 30)
        guard let ring = RingLayout.geometry(slotCount: 5, mouse: mouse, screens: [screen], visibleFrames: [visible]) else {
            return XCTFail("布局失败")
        }
        XCTAssertEqual(ring.panelFrame.minX, visible.minX)
        XCTAssertEqual(ring.panelFrame.minY, visible.minY)
        // The icons and the hit frames of the first frame are this geometry's, unclamped by
        // any animation: the hit test at an icon centre still names that slot.
        let centre = CGPoint(x: ring.panelFrame.minX + ring.iconFrames[2].midX,
                             y: ring.panelFrame.minY + ring.iconFrames[2].midY)
        XCTAssertEqual(RingLayout.hitTest(ring, screenPoint: centre), .slot(2))
    }
}


/// The ring's opening time as a configuration value: the default, the old file without the
/// key, the boundaries, and the refusals — plus the timing it really produces.
final class EntranceDurationConfigurationTests: XCTestCase {
    private let accuracy: CGFloat = 0.0001

    /// A file written before the setting existed keeps the timing the app had then, and a
    /// file that names 275 ms keeps exactly 275.
    func testOldFileFallsBackToTheShippedTimingAndAValidValueSurvivesARoundTrip() throws {
        let old = """
        {"version":1,"visibleSlotCount":5,"slots":[{"id":"0E4C0B44-3B39-4C56-9B0E-2A0D2C1E3F40"}]}
        """.data(using: .utf8)!
        let loadedOld = try LauncherConfiguration.decoded(from: old)
        XCTAssertEqual(loadedOld.entranceDurationMilliseconds, 140)
        XCTAssertEqual(loadedOld.visibleSlotCount, 5)

        let configured = LauncherConfiguration(slots: LauncherConfiguration.empty().slots,
                                              visibleSlotCount: 6,
                                              entranceDurationMilliseconds: 275)
        let reloaded = try LauncherConfiguration.decoded(from: try configured.encoded())
        XCTAssertEqual(reloaded.entranceDurationMilliseconds, 275)
        XCTAssertEqual(reloaded.visibleSlotCount, 6)
        XCTAssertEqual(reloaded.slots.map(\.id), configured.slots.map(\.id))
    }

    /// 0 means "show it at once" and 2000 ms is the longest allowed; the value is stored as
    /// the whole number the user typed, not rounded to a step.
    func testZeroAndTheUpperBoundAreAcceptedAsTyped() throws {
        for milliseconds in [0, 1, 275, 1999, 2000] {
            let configuration = LauncherConfiguration(slots: LauncherConfiguration.empty().slots,
                                                      entranceDurationMilliseconds: milliseconds)
            let reloaded = try LauncherConfiguration.decoded(from: try configuration.encoded())
            XCTAssertEqual(reloaded.entranceDurationMilliseconds, milliseconds)
        }
    }

    /// A value outside the range, a wrong JSON type or a non-number name the error instead of
    /// quietly becoming the default.
    func testOutOfRangeAndWrongTypeAreRefused() throws {
        for milliseconds in [-1, 2001, 60000] {
            let invalid = LauncherConfiguration(slots: LauncherConfiguration.empty().slots,
                                                entranceDurationMilliseconds: milliseconds)
            XCTAssertThrowsError(try invalid.encoded()) { error in
                XCTAssertEqual(error as? ConfigurationError,
                               .invalidEntranceDuration(milliseconds))
            }
            let data = """
            {"version":1,"visibleSlotCount":8,"entranceDurationMilliseconds":\(milliseconds),"slots":[]}
            """.data(using: .utf8)!
            XCTAssertThrowsError(try LauncherConfiguration.decoded(from: data))
        }

        for value in ["\"275\"", "27.5", "1e400", "true", "[275]"] {
            let data = """
            {"version":1,"visibleSlotCount":8,"entranceDurationMilliseconds":\(value),"slots":[]}
            """.data(using: .utf8)!
            XCTAssertThrowsError(try LauncherConfiguration.decoded(from: data), value)
        }

        // 1e3 是一个合法的 JSON 数值 1000，按 1000 毫秒读入，不算类型错误。
        let exponent = """
        {"version":1,"visibleSlotCount":8,"entranceDurationMilliseconds":1e3,"slots":[]}
        """.data(using: .utf8)!
        XCTAssertEqual(try LauncherConfiguration.decoded(from: exponent).entranceDurationMilliseconds, 1000)
    }

    /// The store writes and reads the field together with slots, ids and the hidden tail; a
    /// reorder rebuilds the configuration without losing it.
    func testStoreRoundTripAndReorderKeepTheDuration() throws {
        let directory = testScratchDirectory().appendingPathComponent("entrance-\(UUID().uuidString)")
        let store = SlotStore(directory: directory)
        var slots = LauncherConfiguration.empty().slots
        slots[0].action = .app(AppReference(bundleIdentifier: nil, displayName: "A", path: "/Applications/A.app"))
        slots[6].action = .app(AppReference(bundleIdentifier: nil, displayName: "G", path: "/Applications/G.app"))
        let saved = LauncherConfiguration(slots: slots, visibleSlotCount: 5, entranceDurationMilliseconds: 275)
        try store.save(saved)

        let reloaded = try SlotStore(directory: directory).load()
        XCTAssertEqual(reloaded.entranceDurationMilliseconds, 275)
        XCTAssertEqual(reloaded.visibleSlotCount, 5)
        XCTAssertEqual(reloaded.slots.map(\.id), saved.slots.map(\.id))
        XCTAssertEqual(reloaded.slots[6].displayName, "G", "隐藏尾部的槽位不能被丢")

        let moved = SlotReordering.moveSlot(in: reloaded, from: 0, to: 1)
        XCTAssertEqual(moved.entranceDurationMilliseconds, 275)
        XCTAssertEqual(moved.slots[1].displayName, "A")
        XCTAssertEqual(moved.slots[6].displayName, "G")
    }

    /// The parser is the field's whole boundary: only an unsigned whole number inside the
    /// range survives it.
    func testUserInputParsesOnlyWholeMillisecondsInsideTheRange() {
        XCTAssertEqual(LauncherConfiguration.entranceMilliseconds(fromInput: "275"), 275)
        XCTAssertEqual(LauncherConfiguration.entranceMilliseconds(fromInput: " 275 "), 275)
        XCTAssertEqual(LauncherConfiguration.entranceMilliseconds(fromInput: "0075"), 75)
        XCTAssertEqual(LauncherConfiguration.entranceMilliseconds(fromInput: "0"), 0)
        XCTAssertEqual(LauncherConfiguration.entranceMilliseconds(fromInput: "2000"), 2000)

        for refused in ["", "   ", "-5", "+5", "27.5", "2001", "99999", "1e3", "abc", "NaN", "Infinity", "1 4", "١٢٣"] {
            XCTAssertNil(LauncherConfiguration.entranceMilliseconds(fromInput: refused), refused)
        }
    }

    /// 275 ms drives the gentle scale entrance and clamps its paired exit duration.
    func testAConfiguredDurationDrivesPairedGentleScaleSpec() {
        XCTAssertEqual(RingLaunchAnimation.entranceDuration(milliseconds: 275, reduceMotion: false),
                       0.275, accuracy: 0.000001)
        let spec = RingLaunchAnimation.spec(entranceMilliseconds: 275, reduceMotion: false)
        XCTAssertEqual(spec.entranceDuration, 0.275, accuracy: 0.000001)
        XCTAssertEqual(spec.exitDuration, 0.18, accuracy: 0.000001)
        XCTAssertEqual(spec.previewHoldDuration, 0.45, accuracy: 0.000001)
    }

    /// Reduce Motion wins for that run only: the saved value is not rewritten, so the timing
    /// comes back when the preference is turned off again.
    func testReduceMotionZeroesTheRunWithoutTouchingTheSavedValue() {
        var configuration = LauncherConfiguration(slots: LauncherConfiguration.empty().slots,
                                                  entranceDurationMilliseconds: 275)
        XCTAssertEqual(RingLaunchAnimation.entranceDuration(
            milliseconds: configuration.entranceDurationMilliseconds, reduceMotion: true), 0)
        XCTAssertEqual(configuration.entranceDurationMilliseconds, 275, "用户保存值不能被改")

        configuration = configuration.normalized()
        XCTAssertEqual(configuration.entranceDurationMilliseconds, 275)
        XCTAssertEqual(RingLaunchAnimation.entranceDuration(
            milliseconds: configuration.entranceDurationMilliseconds, reduceMotion: false),
                       0.275, accuracy: 0.000001)
    }

    /// 0 ms means the ring is complete in its first frame: zero entrance, exit, and hold durations.
    func testZeroMillisecondsMeansNoEntranceTime() {
        XCTAssertEqual(RingLaunchAnimation.entranceDuration(milliseconds: 0, reduceMotion: false), 0)
        XCTAssertEqual(RingLaunchAnimation.exitDuration(entranceMilliseconds: 0, reduceMotion: false), 0)
        let spec = RingLaunchAnimation.spec(entranceMilliseconds: 0, reduceMotion: false)
        XCTAssertEqual(spec.entranceDuration, 0, accuracy: 1e-9)
        XCTAssertEqual(spec.exitDuration, 0, accuracy: 1e-9)
        XCTAssertEqual(spec.previewHoldDuration, 0, accuracy: 1e-9)
    }
}

/// The settings sidebar only shows current non-permission configuration.
final class SettingsSectionTests: XCTestCase {
    func testPagesAndOrder() {
        XCTAssertEqual(SettingsSection.allCases.map(\.title),
                       ["环形设置", "触发与手势", "通用设置", "关于"])
        XCTAssertEqual(SettingsSection.allCases.map(\.symbolName),
                       ["circle.dashed", "keyboard", "gearshape", "info.circle"])
        let ids = SettingsSection.allCases.map(\.id)
        XCTAssertEqual(ids, ["ring", "triggers", "general", "about"])
        XCTAssertEqual(Set(ids).count, 4)
        XCTAssertEqual(SettingsSection.allCases.first, .ring)
    }
}

/// Versions, release filtering and the checks a downloaded bundle has to pass. All pure: the
/// network, the disk image and the shell are outside this file.
final class UpdatePolicyTests: XCTestCase {
    private func release(_ tag: String,
                         draft: Bool = false,
                         prerelease: Bool = false,
                         assets: [(String, String?)]? = nil) -> ReleaseInfo {
        let defaultDigest = "sha256:" + String(repeating: "a", count: 64)
        let resolved = assets ?? [("Ring-\(tag)-apple-silicon.dmg", defaultDigest)]
        return ReleaseInfo(tagName: tag,
                           name: "Ring \(tag)",
                           body: "说明 \(tag)",
                           draft: draft,
                           prerelease: prerelease,
                           assets: resolved.map { name, digest in
                               ReleaseAssetInfo(name: name, size: 1024, digest: digest,
                                                browserDownloadURL: "https://example.com/\(name)")
                           })
    }

    func testVersionsParseAndOrderAsNumbers() {
        XCTAssertEqual(SemanticVersion(string: "0.1.7")?.description, "0.1.7")
        XCTAssertEqual(SemanticVersion(string: "v0.1.7")?.description, "0.1.7")
        XCTAssertEqual(SemanticVersion(string: "1.2")?.description, "1.2.0")
        for refused in ["", "v", "abc", "0.1.7-beta", "1.2.3.4", "１.２.３", "-1.2.3"] {
            XCTAssertNil(SemanticVersion(string: refused), refused)
        }
        XCTAssertTrue(SemanticVersion(major: 0, minor: 1, patch: 6) < SemanticVersion(major: 0, minor: 1, patch: 7))
        XCTAssertTrue(SemanticVersion(major: 0, minor: 9, patch: 9) < SemanticVersion(major: 1, minor: 0, patch: 0))
        XCTAssertTrue(SemanticVersion(major: 1, minor: 0, patch: 0) < SemanticVersion(major: 1, minor: 0, patch: 1))
    }

    func testDraftsAndPrereleasesAreNeverOffered() {
        let releases = [release("v0.2.0", draft: true), release("v0.3.0", prerelease: true), release("v0.1.7")]
        let outcome = UpdatePolicy.select(current: SemanticVersion(major: 0, minor: 1, patch: 6),
                                          releases: releases, architecture: .arm64)
        guard case .success(.available(let candidate)) = outcome else {
            return XCTFail("应当选中 0.1.7：\(outcome)")
        }
        XCTAssertEqual(candidate.version, SemanticVersion(major: 0, minor: 1, patch: 7))
        XCTAssertEqual(candidate.notes, "说明 v0.1.7")
    }

    func testTheHighestPublishedVersionWins() {
        let releases = [release("v0.1.7"), release("v0.1.10"), release("v0.1.9")]
        let outcome = UpdatePolicy.select(current: SemanticVersion(major: 0, minor: 1, patch: 6),
                                          releases: releases, architecture: .arm64)
        guard case .success(.available(let candidate)) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(candidate.version.description, "0.1.10", "10 比 9 大，不能按字符串比较")
    }

    func testNothingNewerMeansUpToDateAndNeverADowngrade() {
        let releases = [release("v0.1.7"), release("v0.1.6")]
        for current in ["0.1.7", "0.2.0"] {
            let outcome = UpdatePolicy.select(current: SemanticVersion(string: current)!,
                                              releases: releases, architecture: .arm64)
            guard case .success(.upToDate(let version)) = outcome else {
                return XCTFail("\(current) 不应被降级：\(outcome)")
            }
            XCTAssertEqual(version.description, current)
        }
    }

    func testTheAssetMatchesTheArchitectureTheProcessRunsAs() {
        let assets = [("Ring-0.1.7-apple-silicon.dmg", "sha256:" + String(repeating: "b", count: 64)),
                      ("Ring-0.1.7-intel.dmg", "sha256:" + String(repeating: "c", count: 64))]
        let releases = [release("v0.1.7", assets: assets)]

        guard case .success(.available(let arm)) = UpdatePolicy.select(current: SemanticVersion(major: 0, minor: 1, patch: 6),
                                                                      releases: releases, architecture: .arm64) else {
            return XCTFail("arm64 应当选中 apple-silicon")
        }
        XCTAssertEqual(arm.asset.name, "Ring-0.1.7-apple-silicon.dmg")

        guard case .success(.available(let intel)) = UpdatePolicy.select(current: SemanticVersion(major: 0, minor: 1, patch: 6),
                                                                        releases: releases, architecture: .x86_64) else {
            return XCTFail("x86_64 应当选中 intel")
        }
        XCTAssertEqual(intel.asset.name, "Ring-0.1.7-intel.dmg")
    }

    func testAReleaseWithoutThisArchitectureIsRefusedWithWords() {
        let releases = [release("v0.1.7", assets: [("Ring-0.1.7-intel.dmg", "sha256:" + String(repeating: "c", count: 64))])]
        guard case .failure(let failure) = UpdatePolicy.select(current: SemanticVersion(major: 0, minor: 1, patch: 6),
                                                               releases: releases, architecture: .arm64) else {
            return XCTFail("应当拒绝")
        }
        XCTAssertEqual(failure, .noAssetForArchitecture("v0.1.7"))
        XCTAssertTrue(failure.description.contains("没有适合这台 Mac"))
    }

    func testAnAssetWithoutADigestIsNotOffered() {
        let releases = [release("v0.1.7", assets: [("Ring-0.1.7-apple-silicon.dmg", nil)])]
        guard case .failure(let failure) = UpdatePolicy.select(current: SemanticVersion(major: 0, minor: 1, patch: 6),
                                                               releases: releases, architecture: .arm64) else {
            return XCTFail("没有摘要就不能提供更新")
        }
        XCTAssertEqual(failure, .missingDigest("v0.1.7"))
    }

    func testOnlySha256DigestsAreAccepted() {
        let good = "sha256:" + String(repeating: "ab", count: 32)
        XCTAssertEqual(UpdatePolicy.normalizedDigest(good), good)
        XCTAssertEqual(UpdatePolicy.expectedDigestHex(good), String(repeating: "ab", count: 32))
        for refused in [nil, "", "md5:abcd", "sha256:abc", "sha256:" + String(repeating: "z", count: 64)] {
            XCTAssertNil(UpdatePolicy.normalizedDigest(refused), refused ?? "nil")
        }
    }

    func testAnEmptyReleaseListSaysSo() {
        guard case .failure(let failure) = UpdatePolicy.select(current: SemanticVersion(major: 0, minor: 1, patch: 6),
                                                               releases: [], architecture: .arm64) else {
            return XCTFail("空列表应当失败")
        }
        XCTAssertEqual(failure, .noPublishedRelease)
    }

    // MARK: 下载包的检查

    private func facts(identifier: String = UpdatePolicy.expectedBundleIdentifier,
                       version: String = "0.1.7",
                       minimum: String = "13.0",
                       architectures: [String] = ["arm64"],
                       executable: Bool = true,
                       license: Bool = true,
                       signature: Bool = true) -> PackageFacts {
        PackageFacts(bundleIdentifier: identifier, shortVersion: version, minimumSystemVersion: minimum,
                     architectures: architectures, hasMainExecutable: executable, hasLicense: license,
                     signatureValid: signature)
    }

    func testAGoodBundlePassesEveryCheck() {
        let problems = PackageValidation.problems(in: facts(),
                                                  expectedVersion: SemanticVersion(string: "0.1.7")!,
                                                  architecture: .arm64,
                                                  macOS: (14, 5))
        XCTAssertEqual(problems, [])
    }

    func testEachBrokenPromiseIsNamed() {
        let expected = SemanticVersion(string: "0.1.7")!
        func problems(_ facts: PackageFacts) -> [String] {
            PackageValidation.problems(in: facts, expectedVersion: expected, architecture: .arm64, macOS: (14, 5))
        }
        XCTAssertTrue(problems(facts(identifier: "com.example.other")).contains { $0.contains("包标识") })
        XCTAssertTrue(problems(facts(version: "0.1.6")).contains { $0.contains("不一致") })
        XCTAssertTrue(problems(facts(architectures: ["x86_64"])).contains { $0.contains("架构") })
        XCTAssertTrue(problems(facts(minimum: "15.0")).contains { $0.contains("要求 macOS") })
        XCTAssertTrue(problems(facts(executable: false)).contains { $0.contains("主可执行") })
        XCTAssertTrue(facts(license: false).hasLicense == false)
        XCTAssertTrue(problems(facts(license: false)).contains { $0.contains("LICENSE") })
        XCTAssertTrue(problems(facts(signature: false)).contains { $0.contains("签名") })
        XCTAssertTrue(problems(facts(version: "abc")).contains { $0.contains("版本号无法识别") })
    }

    func testAMacOSNewEnoughForThePackageIsAccepted() {
        let problems = PackageValidation.problems(in: facts(minimum: "13.0"),
                                                  expectedVersion: SemanticVersion(string: "0.1.7")!,
                                                  architecture: .arm64,
                                                  macOS: (13, 0))
        XCTAssertEqual(problems, [])
    }
}

final class ControlledProcessTests: XCTestCase {
    func testAQuickCommandReturnsItsOutput() {
        switch ControlledProcess.run(executable: "/bin/echo", arguments: ["hello"], timeout: 5) {
        case .success(let outcome):
            XCTAssertEqual(outcome.status, 0)
            XCTAssertEqual(outcome.output, "hello")
        case .failure(let error):
            XCTFail("echo should succeed: \(error)")
        }
    }

    func testATimeoutTerminatesTheChildAndLeavesNoOrphan() {
        let started = Date()
        switch ControlledProcess.run(executable: "/bin/sleep", arguments: ["7.3"], timeout: 0.3) {
        case .success:
            XCTFail("sleep 7.3 must not succeed under a 0.3s deadline")
        case .failure(let error):
            guard case .timedOut = error else {
                return XCTFail("expected a timeout, got \(error)")
            }
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 4)
        let leftover = Process()
        leftover.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        leftover.arguments = ["-f", "sleep 7.3"]
        let pipe = Pipe()
        leftover.standardOutput = pipe
        try? leftover.run()
        leftover.waitUntilExit()
        let matches = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        XCTAssertEqual(matches.trimmingCharacters(in: .whitespacesAndNewlines), "")
    }

    func testCancellationStopsTheChild() {
        let started = Date()
        switch ControlledProcess.run(executable: "/bin/sleep", arguments: ["7.4"], timeout: 30,
                                     cancellation: { true }) {
        case .success:
            XCTFail("a cancelled run must not succeed")
        case .failure(let error):
            guard case .cancelled = error else {
                return XCTFail("expected cancellation, got \(error)")
            }
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 4)
    }
}


final class BundleOnDiskTests: XCTestCase {
    private var scratch: URL!

    override func setUpWithError() throws {
        scratch = testScratchDirectory()
    }

    override func tearDownWithError() throws {
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
    }

    /// A minimal bundle at <scratch>/Ring.app. A second call rewrites only the plist, so the
    /// executable keeps its file identity and the test can tell the two kinds of change apart.
    @discardableResult
    private func makeApp(version: String = "1.0", keys: [String: String] = [:]) throws -> URL {
        let app = scratch.appendingPathComponent("Ring.app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        var info: [String: Any] = ["CFBundleExecutable": "Ring", "CFBundleShortVersionString": version]
        for (key, value) in keys { info[key] = value }
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        let executable = macOS.appendingPathComponent("Ring")
        if !FileManager.default.fileExists(atPath: executable.path) {
            try Data("one".utf8).write(to: executable)
        }
        return app
    }

    private func statStamp(of file: URL) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/stat")
        process.arguments = ["-f", "%d:%i:%z:%m", file.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        let text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func testAPlistRewrittenAfterABundleReadIsSeenAsItIsOnDisk() throws {
        let app = try makeApp(version: "0.1.10", keys: ["AuditTag": "original"])
        XCTAssertEqual(Bundle(path: app.path)?.infoDictionary?["AuditTag"] as? String, "original")
        try makeApp(version: "0.1.12")
        // Bundle may cache Info.plist for the same path. The updater must read
        // the current bytes directly from disk instead.
        XCTAssertEqual(Bundle(path: app.path)?.infoDictionary?["AuditTag"] as? String, "original")
        XCTAssertNil(BundleOnDisk.string("AuditTag", of: app))
        XCTAssertEqual(BundleOnDisk.string("CFBundleShortVersionString", of: app), "0.1.12")
    }

    func testTheStampIsTheSameTextTheInstallHelperCompares() throws {
        let app = try makeApp()
        let identity = try XCTUnwrap(BundleIdentity(app: app))
        XCTAssertEqual(identity.executable, try statStamp(of: BundleOnDisk.executable(of: app)))
    }

    func testTheHelperBaselineAlsoCoversTheInfoPlist() throws {
        let app = try makeApp()
        let baseline = try XCTUnwrap(BundleOnDisk.helperBaseline(of: app))
        let expected = try statStamp(of: BundleOnDisk.executable(of: app))
            + "|" + statStamp(of: app.appendingPathComponent("Contents/Info.plist"))
        XCTAssertEqual(baseline, expected)
        // A plist-only change must be detected even if the executable is untouched.
        let executableBefore = try XCTUnwrap(BundleIdentity.executableStamp(of: app))
        try makeApp(keys: ["AuditTag": "new"])
        XCTAssertEqual(try XCTUnwrap(BundleIdentity.executableStamp(of: app)), executableBefore)
        XCTAssertNotEqual(try XCTUnwrap(BundleOnDisk.helperBaseline(of: app)), baseline)
    }

    func testAnUntouchedBundleIsStillTheBundleThisProcessStartedFrom() throws {
        let app = try makeApp()
        let launched = try XCTUnwrap(BundleIdentity(app: app))
        let current = try XCTUnwrap(BundleIdentity(app: app))
        XCTAssertEqual(UpdateTargetCheck.verdict(launched: launched, current: current), .sameBundle)
        XCTAssertNil(UpdateTargetCheck.failure(launched: launched, current: current))
    }

    func testAReplacedExecutableIsRefusedAndAsksForARestart() throws {
        let app = try makeApp()
        let launched = try XCTUnwrap(BundleIdentity(app: app))
        try Data("a different build".utf8).write(to: BundleOnDisk.executable(of: app))
        let current = try XCTUnwrap(BundleIdentity(app: app))
        XCTAssertEqual(UpdateTargetCheck.verdict(launched: launched, current: current), .replacedSinceLaunch)
        let failure = try XCTUnwrap(UpdateTargetCheck.failure(launched: launched, current: current))
        guard case .targetChanged(let reason) = failure else {
            return XCTFail("expected targetChanged, got \(failure)")
        }
        XCTAssertTrue(reason.contains("退出 Ring"), reason)
        XCTAssertFalse(failure.description.contains("迁移"), failure.description)
    }

    func testAnUnreadableTargetIsNeverTreatedAsTheSameBundle() {
        XCTAssertEqual(UpdateTargetCheck.verdict(launched: nil, current: nil), .unreadable)
        let launched = BundleIdentity(executable: "1:2:3:4", plist: "5:6:7:8")
        XCTAssertEqual(UpdateTargetCheck.verdict(launched: launched, current: nil), .unreadable)
        guard let refusal = UpdateTargetCheck.failure(launched: launched, current: nil) else {
            return XCTFail("an unreadable target must be refused, not accepted")
        }
        guard case .targetChanged(_) = refusal else {
            return XCTFail("expected targetChanged, got \(refusal)")
        }
    }

    func testPlistMutationChangesTheIdentity() throws {
        let app = try makeApp()
        let launched = try XCTUnwrap(BundleIdentity(app: app))
        try makeApp(version: "2.0", keys: ["AuditTag": "new"])
        let current = try XCTUnwrap(BundleIdentity(app: app))
        XCTAssertEqual(current.executable, launched.executable)
        XCTAssertNotEqual(current.plist, launched.plist)
        XCTAssertEqual(UpdateTargetCheck.verdict(launched: launched, current: current), .replacedSinceLaunch)
    }
}

final class StatusItemRightClickTests: XCTestCase {
    /// The menu button's frame, as measured on a real status item button.
    private let buttonBounds = CGRect(x: 0, y: 0, width: 32, height: 29)

    func testARightClickOnTheButtonBelongsToTheStatusItem() {
        XCTAssertTrue(StatusItemRightClick.belongs(windowMatches: true,
                                                   point: CGPoint(x: 16, y: 14),
                                                   buttonBounds: buttonBounds))
        XCTAssertTrue(StatusItemRightClick.belongs(windowMatches: true,
                                                   point: CGPoint(x: 0, y: 0),
                                                   buttonBounds: buttonBounds))
    }

    func testARightClickAnywhereElseKeepsItsNormalPath() {
        XCTAssertFalse(StatusItemRightClick.belongs(windowMatches: true,
                                                    point: CGPoint(x: 33, y: 14),
                                                    buttonBounds: buttonBounds),
                       "图标右侧属于别的状态项")
        XCTAssertFalse(StatusItemRightClick.belongs(windowMatches: true,
                                                    point: CGPoint(x: 16, y: -1),
                                                    buttonBounds: buttonBounds),
                       "菜单栏上的其他位置不是 Ring 的按钮")
        XCTAssertFalse(StatusItemRightClick.belongs(windowMatches: false,
                                                    point: CGPoint(x: 16, y: 14),
                                                    buttonBounds: buttonBounds),
                       "别的窗口里的右键必须原样透传")
    }
}
