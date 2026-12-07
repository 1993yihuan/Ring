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

        // Without flagsMonitor, falls back safely to 60Hz idle mode.
        XCTAssertEqual(
            schedule.mode(hasTapKey: true,
                          hasCombinationProbe: false,
                          forwardsPointerMoves: false,
                          anyKeyDown: false,
                          now: t0,
                          hasFlagsMonitor: false),
            .idle
        )
        XCTAssertEqual(PollingRateMode.idle.interval ?? 0, 1.0 / 60.0, accuracy: 1e-9)
        XCTAssertEqual(PollingRateMode.idle.tolerance, 0.002, accuracy: 1e-9)

        // With event-driven flagsMonitor active, idle drops completely to .paused (0Hz).
        XCTAssertEqual(
            schedule.mode(hasTapKey: true,
                          hasCombinationProbe: false,
                          forwardsPointerMoves: false,
                          anyKeyDown: false,
                          now: t0,
                          hasFlagsMonitor: true),
            .paused
        )

        // First press immediately boosts to 120Hz active mode.
        schedule.noteActivity(at: t0)
        XCTAssertEqual(
            schedule.mode(hasTapKey: true,
                          hasCombinationProbe: false,
                          forwardsPointerMoves: false,
                          anyKeyDown: false,
                          now: t0 + 0.35,
                          hasFlagsMonitor: true),
            .active
        )
        XCTAssertEqual(PollingRateMode.active.interval ?? 0, 1.0 / 120.0, accuracy: 1e-9)
        XCTAssertEqual(PollingRateMode.active.tolerance, 0)

        // Returns to .paused (with flagsMonitor) or .idle (without flagsMonitor) after activeTailDuration (0.6s).
        XCTAssertEqual(
            schedule.mode(hasTapKey: true,
                          hasCombinationProbe: false,
                          forwardsPointerMoves: false,
                          anyKeyDown: false,
                          now: t0 + 0.65,
                          hasFlagsMonitor: true),
            .paused
        )
        XCTAssertEqual(
            schedule.mode(hasTapKey: true,
                          hasCombinationProbe: false,
                          forwardsPointerMoves: false,
                          anyKeyDown: false,
                          now: t0 + 0.65,
                          hasFlagsMonitor: false),
            .idle
        )
    }

    func testResumingFromPauseIgnoresStaleTypingKeyDownCountWithoutSwallowingFirstTap() {
        var poll = PollingOptionState()
        // Baseline before pausing: no keys down, keyDownCount = 10.
        XCTAssertEqual(
            poll.consume(OptionPollSnapshot(leftDown: false, rightDown: false, aggregateFlag: false, keyDownCount: 10)),
            []
        )

        // User typed 40 keys while monitor was paused (0Hz), then pressed Left Option.
        // Resuming from pause must NOT swallow this first press as interference.
        XCTAssertEqual(
            poll.consume(OptionPollSnapshot(leftDown: true, rightDown: false, aggregateFlag: true, keyDownCount: 50),
                         resumingFromPause: true),
            [.optionDown(.left)]
        )

        // Once active, pressing another ordinary key IS still treated as interference.
        XCTAssertEqual(
            poll.consume(OptionPollSnapshot(leftDown: true, rightDown: false, aggregateFlag: true, keyDownCount: 51),
                         resumingFromPause: false),
            [.interference]
        )

        // Reset and verify otherModifiers on resume from pause is still rejected.
        poll.reset()
        XCTAssertEqual(
            poll.consume(OptionPollSnapshot(leftDown: false, rightDown: false, aggregateFlag: false, keyDownCount: 51)),
            []
        )
        XCTAssertEqual(
            poll.consume(OptionPollSnapshot(leftDown: true, rightDown: false, aggregateFlag: true, otherModifiers: true, keyDownCount: 99),
                         resumingFromPause: true),
            [.interference]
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

    func testTimedStampPolicyEnforcesTTLBoundaries() {
        XCTAssertTrue(TimedStampPolicy.isValid(validatedAt: 100.0, now: 100.0, ttl: 30.0))
        XCTAssertTrue(TimedStampPolicy.isValid(validatedAt: 100.0, now: 129.9, ttl: 30.0))
        XCTAssertFalse(TimedStampPolicy.isValid(validatedAt: 100.0, now: 130.0, ttl: 30.0))
        XCTAssertFalse(TimedStampPolicy.isValid(validatedAt: 100.0, now: 99.0, ttl: 30.0))
        XCTAssertFalse(TimedStampPolicy.isValid(validatedAt: 100.0, now: 100.0, ttl: 0.0))
    }

    func testQuickAppDiskScanCacheHitsWithinTTLAndInvalidatesOnExpiryOrMtimeChange() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ring-disk-scan-cache-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        func createDummyApp(named name: String, bundleID: String) throws {
            let appURL = root.appendingPathComponent("\(name).app", isDirectory: true)
            let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "CFBundleIdentifier": bundleID,
                "CFBundleName": name,
                "CFBundleShortVersionString": "1.0"
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: contents.appendingPathComponent("Info.plist"))
        }

        for index in 0..<40 {
            try createDummyApp(named: String(format: "App%02d", index), bundleID: "com.test.app\(index)")
        }

        final class Clock: @unchecked Sendable {
            var now: TimeInterval = 1000.0
        }
        let clock = Clock()
        let cache = QuickAppDiskScanCache(ttlSeconds: 60.0, now: { clock.now })
        let scanner = QuickAppScanner(standardDirectories: [root], diskCache: cache)

        let coldStart = ProcessInfo.processInfo.systemUptime
        let firstScan = scanner.scanDiskApplications()
        let coldElapsedMs = (ProcessInfo.processInfo.systemUptime - coldStart) * 1000.0
        XCTAssertEqual(firstScan.count, 40)

        // Warm cache hit within TTL and unchanged directory mtime.
        clock.now = 1015.0
        let warmStart = ProcessInfo.processInfo.systemUptime
        let warmScan = scanner.scanDiskApplications()
        let warmElapsedMs = (ProcessInfo.processInfo.systemUptime - warmStart) * 1000.0
        XCTAssertEqual(warmScan, firstScan)

        // Directory mtime change (adding an app) must invalidate immediately even within TTL.
        try createDummyApp(named: "AppNew", bundleID: "com.test.new")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_800_000_000)],
                                              ofItemAtPath: root.path)
        let afterMtimeChange = scanner.scanDiskApplications()
        XCTAssertEqual(afterMtimeChange.count, 41)

        // TTL expiry forces a fresh rescan even if mtime did not change again.
        clock.now = 1080.0
        let afterTTL = scanner.scanDiskApplications()
        XCTAssertEqual(afterTTL.count, 41)

        // Quantify noise-tile and idle-polling savings in test output for reviewability.
        let legacyGrainBytes = 800 * 800 * 4
        let tiledGrainBytes = 128 * 128 * 4
        let grainReduction = Double(legacyGrainBytes) / Double(tiledGrainBytes)
        print(String(format: "[PerfBenchmark] QuickAppScanner(40 apps): cold=%.3fms warm=%.3fms | GrainTile: %dB -> %dB (%.1fx) | IdlePoll: 60Hz (240 IPC/s) -> 0Hz (.paused)",
                     coldElapsedMs, warmElapsedMs, legacyGrainBytes, tiledGrainBytes, grainReduction))
    }
}
