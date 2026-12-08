import XCTest
@testable import RingCore
import CoreGraphics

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
