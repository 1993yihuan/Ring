import XCTest
@testable import RingCore

final class PerformanceOptimizationTests: XCTestCase {
    func testPollingSchedulePausesWhenCustomCombinationIsIdle() {
        let schedule = OptionPollingSchedule()
        let t0: TimeInterval = 1000.0

        XCTAssertEqual(
            schedule.mode(hasTapKey: false,
                          hasCombinationProbe: false,
                          forwardsPointerMoves: false,
                          anyKeyDown: false,
                          now: t0),
            .paused
        )
        XCTAssertNil(PollingRateMode.paused.interval)

        XCTAssertEqual(
            schedule.mode(hasTapKey: false,
                          hasCombinationProbe: true,
                          forwardsPointerMoves: false,
                          anyKeyDown: false,
                          now: t0),
            .active
        )
        XCTAssertEqual(
            schedule.mode(hasTapKey: false,
                          hasCombinationProbe: false,
                          forwardsPointerMoves: true,
                          anyKeyDown: false,
                          now: t0),
            .active
        )
    }

    func testPollingScheduleDropsToIdleAndBoostsImmediatelyOnTapActivity() {
        var schedule = OptionPollingSchedule()
        let t0: TimeInterval = 500.0

        XCTAssertEqual(
            schedule.mode(hasTapKey: true,
                          hasCombinationProbe: false,
                          forwardsPointerMoves: false,
                          anyKeyDown: false,
                          now: t0),
            .idle
        )
        XCTAssertEqual(PollingRateMode.idle.interval ?? 0, 1.0 / 60.0, accuracy: 1e-9)
        XCTAssertEqual(PollingRateMode.idle.tolerance, 0.002, accuracy: 1e-9)

        // First press immediately boosts to 120Hz active mode.
        schedule.noteActivity(at: t0)
        XCTAssertEqual(
            schedule.mode(hasTapKey: true,
                          hasCombinationProbe: false,
                          forwardsPointerMoves: false,
                          anyKeyDown: false,
                          now: t0 + 0.35),
            .active
        )
        XCTAssertEqual(PollingRateMode.active.interval ?? 0, 1.0 / 120.0, accuracy: 1e-9)
        XCTAssertEqual(PollingRateMode.active.tolerance, 0)

        // Remains active past maxGapBetweenTaps (0.35s) and returns to idle after activeTailDuration (0.6s).
        XCTAssertEqual(
            schedule.mode(hasTapKey: true,
                          hasCombinationProbe: false,
                          forwardsPointerMoves: false,
                          anyKeyDown: false,
                          now: t0 + 0.65),
            .idle
        )
    }

    func testAdaptiveSamplingCatchesFastDoubleTapAtFull120HzSecondTapLatency() {
        // Simulates a fast 30ms first tap, 100ms gap, 150ms second hold across adaptive intervals.
        var schedule = OptionPollingSchedule()
        var pollState = PollingOptionState()
        var recognizer = OptionDoubleTapRecognizer()

        var now: TimeInterval = 100.0
        var secondTapDetectedAt: TimeInterval?
        var releaseDetectedAt: TimeInterval?

        let tap1Start: TimeInterval = 100.025
        let tap1End: TimeInterval = 100.055
        let tap2Start: TimeInterval = 100.155
        let tap2End: TimeInterval = 100.305

        while now <= 100.400 {
            let down = (now >= tap1Start && now < tap1End) || (now >= tap2Start && now < tap2End)
            let snap = OptionPollSnapshot(leftDown: down, rightDown: false, aggregateFlag: down)
            let events = pollState.consume(snap)
            if snap.anyDown || !events.isEmpty {
                schedule.noteActivity(at: now)
            }
            for event in events {
                switch recognizer.handle(event, at: now) {
                case .triggered(.left):
                    secondTapDetectedAt = now
                case .released(.left):
                    releaseDetectedAt = now
                default:
                    break
                }
            }
            let mode = schedule.mode(hasTapKey: true,
                                     hasCombinationProbe: false,
                                     forwardsPointerMoves: secondTapDetectedAt != nil && releaseDetectedAt == nil,
                                     anyKeyDown: snap.anyDown,
                                     now: now)
            now += mode.interval ?? (1.0 / 60.0)
        }

        XCTAssertNotNil(secondTapDetectedAt)
        XCTAssertNotNil(releaseDetectedAt)
        // Because first tap boosted to 120Hz, second tap detection delay is <= 1/120s (~8.4ms).
        if let secondTapDetectedAt {
            XCTAssertLessThanOrEqual(secondTapDetectedAt - tap2Start, 0.009)
        }
    }

    func testRingSessionFilledSlotsStayInSyncWithMutations() {
        var config = LauncherConfiguration.empty(visibleSlotCount: 4)
        let app = AppReference(bundleIdentifier: "com.example.A", displayName: "A", path: "/Applications/A.app")
        config.slots[0].action = .app(app)
        config.slots[2].action = .systemAction(.lockScreen)

        let session = RingSession(config: config)
        XCTAssertEqual(session.filledSlots, [true, false, true, false])

        session.setAction(.app(app), at: 1)
        XCTAssertEqual(session.filledSlots, [true, true, true, false])

        session.setAction(nil, at: 0)
        XCTAssertEqual(session.filledSlots, [false, true, true, false])

        var nextConfig = LauncherConfiguration.empty(visibleSlotCount: 3)
        nextConfig.slots[1].action = .systemAction(.lockScreen)
        session.update(config: nextConfig)
        XCTAssertEqual(session.filledSlots, [false, true, false])
    }

    func testQuickAppFilterMatchesPathSlicesWithoutURLAllocationRegressions() {
        let trailingSlash = QuickAppCandidate(name: "工具", path: "/Applications/MyTool.app/", bundleIdentifier: "com.test.tool")
        let nested = QuickAppCandidate(name: "代码编辑器", path: "/Users/dev/Applications/Sub/CodeEdit.app", bundleIdentifier: "com.test.code")

        XCTAssertTrue(QuickAppFilter.matches(candidate: trailingSlash, query: "MyTool"))
        XCTAssertTrue(QuickAppFilter.matches(candidate: trailingSlash, query: "MyTool.app"))
        XCTAssertTrue(QuickAppFilter.matches(candidate: nested, query: "codeedit"))
        XCTAssertTrue(QuickAppFilter.matches(candidate: nested, query: "com.test.code"))
        XCTAssertFalse(QuickAppFilter.matches(candidate: nested, query: "Sub"))
    }
}
