import XCTest
@testable import RingCore
import CoreGraphics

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
