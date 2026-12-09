import CoreGraphics
import Foundation
import XCTest
@testable import RingCore

final class RingSizePresetTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let visible = CGRect(x: 0, y: 0, width: 1512, height: 950)

    func testPresetScalesDisplayNamesAndDiametersMatchSpecification() {
        XCTAssertEqual(LauncherConfiguration.defaultRingSize, .standard)
        XCTAssertEqual(RingSizePreset.allCases, [.compact, .standard, .spacious])

        XCTAssertEqual(RingSizePreset.compact.scale, 0.425, accuracy: 1e-6)
        XCTAssertEqual(RingSizePreset.compact.displayName, "紧凑")
        XCTAssertEqual(RingSizePreset.compact.plateDiameterPoints, 146)

        XCTAssertEqual(RingSizePreset.standard.scale, RingPresentation.defaultScale, accuracy: 1e-6)
        XCTAssertEqual(RingSizePreset.standard.displayName, "标准")
        XCTAssertEqual(RingSizePreset.standard.plateDiameterPoints, 172)

        XCTAssertEqual(RingSizePreset.spacious.scale, 0.6, accuracy: 1e-6)
        XCTAssertEqual(RingSizePreset.spacious.displayName, "宽松")
        XCTAssertEqual(RingSizePreset.spacious.plateDiameterPoints, 206)
    }

    func testMissingRingSizeDefaultsToStandardAndValidatesDecoding() throws {
        let legacyJSON = """
        {
          "version": 1,
          "slots": []
        }
        """.data(using: .utf8)!
        let decodedLegacy = try LauncherConfiguration.decoded(from: legacyJSON)
        XCTAssertEqual(decodedLegacy.ringSize, .standard)

        for preset in RingSizePreset.allCases {
            var config = LauncherConfiguration.empty()
            config.ringSize = preset
            let data = try config.encoded()
            let roundTripped = try LauncherConfiguration.decoded(from: data)
            XCTAssertEqual(roundTripped.ringSize, preset)
        }

        let invalidStringJSON = """
        {"version": 1, "ringSize": "huge", "slots": []}
        """.data(using: .utf8)!
        XCTAssertThrowsError(try LauncherConfiguration.decoded(from: invalidStringJSON)) { error in
            guard case ConfigurationError.decoding = error else {
                return XCTFail("Expected ConfigurationError.decoding, got \(error)")
            }
        }

        let invalidTypeJSON = """
        {"version": 1, "ringSize": 120, "slots": []}
        """.data(using: .utf8)!
        XCTAssertThrowsError(try LauncherConfiguration.decoded(from: invalidTypeJSON)) { error in
            guard case ConfigurationError.decoding = error else {
                return XCTFail("Expected ConfigurationError.decoding, got \(error)")
            }
        }
    }

    func testMainRingGeometryMatchesEachPresetScale() throws {
        let expected: [(preset: RingSizePreset, panel: CGFloat, plate: CGFloat, hole: CGFloat, icon: CGFloat)] = [
            (.compact, 180.2, 146.2, 71.4, 26.86),
            (.standard, 212.0, 172.0, 84.0, 31.6),
            (.spacious, 254.4, 206.4, 100.8, 37.92)
        ]

        for entry in expected {
            let geometry = try XCTUnwrap(RingLayout.geometry(
                slotCount: 8,
                mouse: CGPoint(x: 700, y: 500),
                screens: [screen],
                visibleFrames: [visible],
                metrics: RingMetrics(scale: entry.preset.scale)
            ))
            let plate = geometry.plateRect
            let unit = RingPresentation.unit(plateRect: plate)
            XCTAssertEqual(unit, entry.preset.scale, accuracy: 0.0001)
            XCTAssertEqual(geometry.panelFrame.width, entry.panel, accuracy: 0.01)
            XCTAssertEqual(plate.width, entry.plate, accuracy: 0.01)
            XCTAssertEqual(geometry.cancelFrame.width, entry.hole, accuracy: 0.01)
            let drawnIcon = RingPresentation.iconRect(hitFrame: geometry.iconFrames[0], isHovered: false)
            XCTAssertEqual(drawnIcon.width, entry.icon, accuracy: 0.01)
        }
    }

    func testSmallScreenClampsSpaciousPresetAndRespectsHardMinIconSize() throws {
        let constrained = CGRect(x: 0, y: 0, width: 200, height: 200)
        let geometry = try XCTUnwrap(RingLayout.geometry(
            slotCount: 8,
            mouse: CGPoint(x: 100, y: 100),
            screens: [constrained],
            visibleFrames: [constrained],
            metrics: RingMetrics(scale: RingSizePreset.spacious.scale)
        ))
        XCTAssertLessThanOrEqual(geometry.panelFrame.width, constrained.width)
        XCTAssertLessThanOrEqual(geometry.panelFrame.height, constrained.height)
        XCTAssertGreaterThanOrEqual(geometry.panelFrame.minX, constrained.minX)
        XCTAssertLessThanOrEqual(geometry.panelFrame.maxX, constrained.maxX)
        let clampedUnit = RingPresentation.unit(plateRect: geometry.plateRect)
        XCTAssertLessThan(clampedUnit, RingSizePreset.spacious.scale)

        let micro = CGRect(x: 0, y: 0, width: 30, height: 30)
        XCTAssertNil(RingLayout.geometry(
            slotCount: 8,
            mouse: CGPoint(x: 15, y: 15),
            screens: [micro],
            visibleFrames: [micro],
            metrics: RingMetrics(scale: RingSizePreset.spacious.scale)
        ))

        for invalidScale in [CGFloat(0), CGFloat(-0.5), CGFloat.nan, CGFloat.infinity] {
            let fallback = try XCTUnwrap(RingLayout.geometry(
                slotCount: 8,
                mouse: CGPoint(x: 700, y: 500),
                screens: [screen],
                visibleFrames: [visible],
                metrics: RingMetrics(scale: invalidScale)
            ))
            XCTAssertEqual(RingPresentation.unit(plateRect: fallback.plateRect),
                           RingPresentation.defaultScale,
                           accuracy: 0.0001)
        }
    }

    func testAllSlotCountsAndOuterArcScaleProportionallyAcrossPresets() throws {
        let expectedOuterRadius: [RingSizePreset: CGFloat] = [
            .compact: 111.35,
            .standard: 131.0,
            .spacious: 157.2
        ]
        let expectedChildIcon: [RingSizePreset: CGFloat] = [
            .compact: 23.8,
            .standard: 28.0,
            .spacious: 33.6
        ]

        for preset in RingSizePreset.allCases {
            for count in LauncherConfiguration.visibleSlotRange {
                let geometry = try XCTUnwrap(RingLayout.geometry(
                    slotCount: count,
                    mouse: CGPoint(x: 700, y: 500),
                    screens: [screen],
                    visibleFrames: [visible],
                    metrics: RingMetrics(scale: preset.scale)
                ))
                XCTAssertEqual(geometry.iconFrames.count, count)
                let plate = geometry.plateRect
                let unit = RingPresentation.unit(plateRect: plate)
                XCTAssertEqual(unit, preset.scale, accuracy: 0.0001)

                let centre = CGPoint(x: plate.midX, y: plate.midY)
                let inner = RingPresentation.innerRadius(plateRect: plate)
                for (slotIndex, frame) in geometry.iconFrames.enumerated() {
                    let hovered = RingPresentation.iconRect(hitFrame: frame, isHovered: true)
                    XCTAssertTrue(frame.contains(hovered))
                    let distance = hypot(frame.midX - centre.x, frame.midY - centre.y)
                    XCTAssertGreaterThan(distance - frame.width / 2, inner)
                    let slotPoint = CGPoint(x: geometry.panelFrame.minX + frame.midX,
                                            y: geometry.panelFrame.minY + frame.midY)
                    XCTAssertEqual(RingLayout.hitTest(geometry, screenPoint: slotPoint), .slot(slotIndex))
                }

                let ringCenter = CGPoint(x: geometry.panelFrame.minX + centre.x,
                                         y: geometry.panelFrame.minY + centre.y)
                XCTAssertEqual(RingLayout.hitTest(geometry, screenPoint: ringCenter), .cancel)

                let subArc = try XCTUnwrap(RingSubArcLayout.computeLayout(
                    ringCenter: ringCenter,
                    unit: unit,
                    parentSlotIndex: 0,
                    visibleSlotCount: count,
                    itemCount: 4,
                    visibleFrame: visible
                ))
                XCTAssertEqual(subArc.unit, preset.scale, accuracy: 0.0001)
                XCTAssertEqual(subArc.outerRadius, expectedOuterRadius[preset]!, accuracy: 0.01)
                XCTAssertEqual(subArc.childIconSize, expectedChildIcon[preset]!, accuracy: 0.01)
            }
        }
    }

    func testChangingOnlyRingSizeDoesNotInvalidateOrPrewarmIconCache() {
        var base = LauncherConfiguration.empty(visibleSlotCount: 4)
        base.slots[0].action = .app(AppReference(bundleIdentifier: "com.apple.Safari",
                                                 displayName: "Safari",
                                                 path: "/Applications/Safari.app"))
        base.slots[1].action = .systemAction(.lockScreen)

        for target in [RingSizePreset.compact, .spacious] {
            var resized = base
            resized.ringSize = target
            let plan = SlotIconCacheChangePolicy.plan(previous: base, next: resized)
            XCTAssertFalse(plan.shouldInvalidateAll)
            XCTAssertFalse(plan.needsPrewarm)
            XCTAssertTrue(plan.slotsToPrewarm.isEmpty)
        }
    }
}
