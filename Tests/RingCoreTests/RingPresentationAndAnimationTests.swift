import XCTest
@testable import RingCore
import CoreGraphics

private let start: TimeInterval = 1_000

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
