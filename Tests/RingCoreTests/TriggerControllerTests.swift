import XCTest
@testable import RingCore

final class TriggerControllerTests: XCTestCase {
    @discardableResult
    private func record(_ combination: HotKeyCombination, on controller: TriggerController) -> Bool {
        controller.record(
            keyCode: combination.keyCode,
            keyLabel: combination.keyLabel,
            command: combination.modifier == .command,
            control: combination.modifier == .control,
            option: combination.modifier == .option,
            shift: combination.modifier == .shift
        )
    }

    func testFirstRunWatchesTheOptionKeys() {
        let (controller, sink, _) = makeController(directory: testScratchDirectory())
        XCTAssertEqual(controller.binding, .standard)
        XCTAssertEqual(controller.activeBinding, .standard)
        XCTAssertEqual(sink.tapKey, .option)
        XCTAssertNil(controller.notice)
        XCTAssertFalse(controller.isFallback)
        XCTAssertNil(controller.combinationProbe)
    }

    /// Choosing a combination registers it and writes trigger.json; the next launch reads the
    /// same file back and registers the same combination.
    func testAChosenCombinationIsRegisteredWrittenAndReadBackOnTheNextLaunch() throws {
        let directory = testScratchDirectory()
        let registrar = FakeRegistrar()
        let (controller, sink, _) = makeController(directory: directory, registrar: registrar)

        XCTAssertTrue(record(commandK, on: controller))

        XCTAssertEqual(controller.binding, .combination(commandK))
        XCTAssertEqual(registrar.live, commandK)
        XCTAssertNil(sink.tapKey)
        XCTAssertNil(controller.lastError)
        XCTAssertEqual(try TriggerStore(directory: directory).load().binding, .combination(commandK))

        let restarted = FakeRegistrar()
        let (again, restartedSink, _) = makeController(directory: directory, registrar: restarted)
        XCTAssertEqual(again.binding, .combination(commandK))
        XCTAssertEqual(restarted.live, commandK)
        XCTAssertNil(restartedSink.tapKey)
        XCTAssertNil(again.notice)
    }

    /// Switching from one combination to another must never release the working one before the
    /// new one is safely on disk. When the write fails, the old one keeps working.
    func testAFailedWriteKeepsTheOldCombinationLiveAndDropsTheCandidate() throws {
        let directory = testScratchDirectory()
        let store = TriggerStore(directory: directory)
        try store.save(TriggerConfiguration(binding: .combination(commandK)))
        let registrar = FakeRegistrar()
        let (controller, sink, _) = makeController(directory: directory, registrar: registrar)
        XCTAssertEqual(registrar.live, commandK)

        // No more writes can succeed: trigger.json is a directory now.
        try FileManager.default.removeItem(at: store.fileURL)
        try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: false)

        XCTAssertFalse(record(controlJ, on: controller))

        XCTAssertEqual(controller.binding, .combination(commandK))
        XCTAssertEqual(controller.activeBinding, .combination(commandK))
        XCTAssertEqual(registrar.live, commandK)     // the working combination was never released
        XCTAssertEqual(registrar.discards, 1)        // the candidate was dropped
        XCTAssertNil(sink.tapKey)
        XCTAssertTrue(controller.lastError?.hasPrefix("未保存") == true)
    }

    /// A write failure keeps the previous binding and never commits the candidate.
    func testAFailedWriteRegistersNothingAndKeepsTheWorkingBinding() {
        let container = testScratchDirectory()
        let blocked = container.appendingPathComponent("not-a-directory")
        XCTAssertTrue(FileManager.default.createFile(atPath: blocked.path, contents: Data()))
        let registrar = FakeRegistrar()
        let (controller, sink, _) = makeController(directory: blocked, registrar: registrar)

        XCTAssertFalse(record(commandK, on: controller))

        XCTAssertEqual(controller.binding, .standard)
        XCTAssertEqual(controller.activeBinding, .standard)
        XCTAssertNil(registrar.live)
        XCTAssertEqual(registrar.commits, 0)
        XCTAssertEqual(registrar.discards, 1)
        XCTAssertEqual(sink.tapKey, .option)
        XCTAssertTrue(controller.lastError?.hasPrefix("未保存") == true)
    }

    /// A combination the system refuses at launch leaves the saved choice in place, falls back to
    /// the double Option for this run, and the status item describes what really fires.
    func testARefusedCombinationAtLaunchFallsBackAndSaysWhatIsActive() throws {
        let directory = testScratchDirectory()
        let store = TriggerStore(directory: directory)
        try store.save(TriggerConfiguration(binding: .combination(commandK)))
        let before = try Data(contentsOf: store.fileURL)

        let registrar = FakeRegistrar()
        registrar.refusals = 1
        let (controller, sink, _) = makeController(directory: directory, registrar: registrar)

        XCTAssertEqual(controller.binding, .combination(commandK))
        XCTAssertEqual(controller.activeBinding, .standard)
        XCTAssertTrue(controller.isFallback)
        XCTAssertEqual(controller.activeTitle, "双击 Option")
        XCTAssertTrue(controller.previewHint.contains("Option"))
        XCTAssertFalse(controller.previewHint.contains("⌘K"))
        XCTAssertEqual(sink.tapKey, .option)
        XCTAssertNil(registrar.live)
        XCTAssertNotNil(controller.notice)
        XCTAssertEqual(try Data(contentsOf: store.fileURL), before)
    }

    /// The multi-modifier file from the previous version falls back with its own message and is
    /// never rewritten.
    func testAMultiModifierFileFallsBackAndAsksForANewRecording() throws {
        let directory = testScratchDirectory()
        let store = TriggerStore(directory: directory)
        let json = """
        {"version":1,"binding":{"kind":"combination","combination":{"keyCode":40,"command":true,"control":false,"option":true,"shift":false,"keyLabel":"K"}}}
        """
        try Data(json.utf8).write(to: store.fileURL)
        let before = try Data(contentsOf: store.fileURL)

        let (controller, sink, _) = makeController(directory: directory)

        XCTAssertEqual(controller.activeBinding, .standard)
        XCTAssertEqual(sink.tapKey, .option)
        XCTAssertNotNil(controller.notice)
        XCTAssertTrue(controller.notice?.contains("重新录制") == true)
        XCTAssertTrue(controller.savedTriggerUnreadable)
        XCTAssertEqual(try Data(contentsOf: store.fileURL), before)

        // The file survives every launch; only an explicit choice replaces it.
        controller.select(.standard)
        XCTAssertFalse(controller.savedTriggerUnreadable)
        XCTAssertNotEqual(try Data(contentsOf: store.fileURL), before)
        XCTAssertEqual(try TriggerStore(directory: directory).load().binding, .standard)
    }

    /// The refusal keeps the old binding registered and the file untouched.
    func testARefusedSwitchKeepsTheWorkingBindingAndTheFile() throws {
        let directory = testScratchDirectory()
        let store = TriggerStore(directory: directory)
        try store.save(TriggerConfiguration(binding: .combination(commandK)))
        let registrar = FakeRegistrar()
        let (controller, _, _) = makeController(directory: directory, registrar: registrar)
        let before = try Data(contentsOf: store.fileURL)

        registrar.refusals = 1
        record(controlJ, on: controller)

        XCTAssertEqual(controller.binding, .combination(commandK))
        XCTAssertEqual(registrar.live, commandK)
        XCTAssertNotNil(controller.lastError)
        XCTAssertEqual(try Data(contentsOf: store.fileURL), before)
    }

    /// Asking for the choice that is already active must not register twice.
    func testTheSameChoiceAgainIsIdempotent() {
        let registrar = FakeRegistrar()
        let (controller, _, _) = makeController(directory: testScratchDirectory(), registrar: registrar)

        XCTAssertTrue(record(commandK, on: controller))
        XCTAssertTrue(record(commandK, on: controller))

        XCTAssertEqual(registrar.registrations, [commandK])
        XCTAssertNil(controller.lastError)
    }

    /// The recorder's own entry point refuses a second modifier before anything is registered or
    /// written — a mixed combination never reaches the file.
    func testRecordingAMixedCombinationIsRefused() {
        let registrar = FakeRegistrar()
        let (controller, sink, _) = makeController(directory: testScratchDirectory(), registrar: registrar)

        controller.beginRecording()
        XCTAssertFalse(controller.record(keyCode: 0x28, keyLabel: "K",
                                         command: true, control: false, option: false, shift: true))
        controller.endRecording(awaitingRelease: false)

        XCTAssertEqual(controller.lastError, "\(TriggerError.combinationNeedsSingleModifier)")
        XCTAssertEqual(controller.binding, .standard)
        XCTAssertTrue(registrar.registrations.isEmpty)
        XCTAssertEqual(sink.tapKey, .option)
    }

    /// Recording keeps the registration and only stops the sampler: a press is ignored while the
    /// settings window records.
    func testRecordingStopsTheSamplerAndKeepsTheRegistration() {
        let directory = testScratchDirectory()
        XCTAssertNoThrow(try TriggerStore(directory: directory).save(TriggerConfiguration(binding: .combination(commandK))))
        let registrar = FakeRegistrar()
        let (controller, sink, _) = makeController(directory: directory, registrar: registrar)
        let unregistersBefore = registrar.unregisters

        controller.beginRecording()
        XCTAssertTrue(controller.isSuspended)
        XCTAssertEqual(registrar.live, commandK)
        XCTAssertEqual(registrar.unregisters, unregistersBefore)
        XCTAssertNil(sink.tapKey)
        XCTAssertFalse(controller.hotKeyPressed())
        XCTAssertNil(controller.combinationProbe)

        controller.endRecording(awaitingRelease: false)
        XCTAssertFalse(controller.isSuspended)
        XCTAssertEqual(registrar.live, commandK)
        XCTAssertNil(sink.tapKey)
    }

    func testCancellingRecordingOfTheDoubleOptionRestoresTheSampler() {
        let (controller, sink, _) = makeController(directory: testScratchDirectory())

        controller.beginRecording()
        XCTAssertNil(sink.tapKey)

        controller.endRecording(awaitingRelease: false)
        XCTAssertEqual(sink.tapKey, .option)
    }

    /// A recording that ended while its keys may still be down waits for proof, not for a press
    /// count: presses are ignored until the system releases the combination or one sample finds it
    /// incomplete. Then the very first real press opens — nothing is swallowed without reason.
    func testARecordingThatEndedWhileHeldWaitsForProof() {
        let (controller, _, _) = makeController(directory: testScratchDirectory())

        controller.beginRecording()
        XCTAssertTrue(record(commandK, on: controller))
        controller.endRecording(awaitingRelease: true)

        XCTAssertEqual(controller.combinationProbe, commandK)   // proof has to come from somewhere
        XCTAssertFalse(controller.hotKeyPressed())              // the held pair repeating
        XCTAssertFalse(controller.hotKeyPressed())              // still no proof: still ignored

        controller.hotKeyReleased()                             // the system says it came up
        XCTAssertNil(controller.combinationProbe)
        XCTAssertTrue(controller.hotKeyPressed())               // the first real press opens
    }

    /// A sample proves the release only when it finds the pair incomplete; while both keys are
    /// down the wait continues.
    func testASampleOnlyProvesTheReleaseWhenAKeyIsUp() {
        let (controller, _, _) = makeController(directory: testScratchDirectory())
        controller.beginRecording()
        XCTAssertTrue(record(commandK, on: controller))
        controller.endRecording(awaitingRelease: true)

        XCTAssertFalse(controller.hotKeySample(held: true))
        XCTAssertEqual(controller.combinationProbe, commandK)
        XCTAssertFalse(controller.hotKeyPressed())

        XCTAssertFalse(controller.hotKeySample(held: false))   // proof, not a finish
        XCTAssertNil(controller.combinationProbe)
        XCTAssertTrue(controller.hotKeyPressed())
    }

    /// A recording whose release was actually observed never arms the wait.
    func testAnObservedReleaseAtRecordingEndDoesNotWait() {
        let (controller, _, _) = makeController(directory: testScratchDirectory())
        controller.beginRecording()
        XCTAssertTrue(record(commandK, on: controller))
        controller.endRecording(awaitingRelease: false)

        XCTAssertNil(controller.combinationProbe)
        XCTAssertTrue(controller.hotKeyPressed())
    }

    /// Without a running sampler no sample can prove anything, so the wait is not armed: a trigger
    /// must never be blocked by proof that cannot arrive.
    func testTheWaitIsNotArmedWhenTheSamplerCannotRun() {
        let sink = FakeSink()
        sink.canSampleKeys = false
        let controller = TriggerController(store: TriggerStore(directory: testScratchDirectory()),
                                           registrar: FakeRegistrar(),
                                           sink: sink)
        controller.beginRecording()
        XCTAssertTrue(record(commandK, on: controller))
        controller.endRecording(awaitingRelease: true)

        XCTAssertNil(controller.combinationProbe)
        XCTAssertTrue(controller.hotKeyPressed())
    }

    /// Every reset path clears the wait, so it can never outlive the situation it was armed for.
    func testTheWaitIsClearedByWakeAndByANewChoice() {
        let registrar = FakeRegistrar()
        let (controller, _, _) = makeController(directory: testScratchDirectory(), registrar: registrar)
        controller.beginRecording()
        XCTAssertTrue(record(commandK, on: controller))
        controller.endRecording(awaitingRelease: true)
        XCTAssertEqual(controller.combinationProbe, commandK)

        controller.handleSystemWake()
        XCTAssertNil(controller.combinationProbe)
        XCTAssertTrue(controller.hotKeyPressed())

        controller.hotKeyCancelled()
        controller.beginRecording()
        controller.endRecording(awaitingRelease: true)
        XCTAssertEqual(controller.combinationProbe, commandK)
        controller.select(.standard)
        XCTAssertNil(controller.combinationProbe)
    }

    /// The hold itself: the pair down opens the ring, the first sample that finds a key up
    /// finishes it exactly once, and the sampler is off again immediately afterwards.
    func testTheHoldOpensOnceFinishesOnceAndStopsSampling() {
        let (controller, _, _) = makeController(directory: testScratchDirectory())
        XCTAssertTrue(record(commandK, on: controller))

        XCTAssertTrue(controller.hotKeyPressed())
        XCTAssertEqual(controller.combinationProbe, commandK)
        XCTAssertFalse(controller.hotKeyPressed())              // auto-repeat
        XCTAssertFalse(controller.hotKeySample(held: true))     // both keys are still down
        XCTAssertTrue(controller.hotKeySample(held: false))     // a key came up: finish, once
        XCTAssertNil(controller.combinationProbe)               // no more keyboard reads
        XCTAssertFalse(controller.hotKeySample(held: false))
        XCTAssertTrue(controller.hotKeyPressed())               // a new session, no barrier
    }

    /// The system's release and the hardware sample are the same fact: whichever arrives first
    /// finishes, and the app is told exactly once.
    func testReleaseAndSampleCannotBothFinishTheSession() {
        let (controller, _, _) = makeController(directory: testScratchDirectory())
        var finishes = 0
        controller.onFinish = { finishes += 1 }
        XCTAssertTrue(record(commandK, on: controller))

        XCTAssertTrue(controller.hotKeyPressed())
        controller.hotKeyReleased()

        XCTAssertEqual(finishes, 1)
        XCTAssertNil(controller.combinationProbe)
        controller.hotKeyReleased()
        controller.hotKeySample(held: false)
        XCTAssertEqual(finishes, 1)
    }

    /// A release that starts a new order — the sample sees it first, the system's release arrives
    /// afterwards — is still one finish.
    func testTheSampleFinishesBeforeTheReleaseArrives() {
        let (controller, _, _) = makeController(directory: testScratchDirectory())
        var finishes = 0
        controller.onFinish = { finishes += 1 }
        XCTAssertTrue(record(commandK, on: controller))
        XCTAssertTrue(controller.hotKeyPressed())

        XCTAssertTrue(controller.hotKeySample(held: false))
        controller.hotKeyReleased()

        XCTAssertEqual(finishes, 1)
        XCTAssertNil(controller.combinationProbe)
    }

    /// Closing the ring without a launch ends the session, stops the sampler and does not launch
    /// from a later sample.
    func testCancellingTheHoldStopsSamplingAndDoesNotFinish() {
        let (controller, _, _) = makeController(directory: testScratchDirectory())
        var finishes = 0
        controller.onFinish = { finishes += 1 }
        XCTAssertTrue(record(commandK, on: controller))
        XCTAssertTrue(controller.hotKeyPressed())

        controller.hotKeyCancelled()

        XCTAssertNil(controller.combinationProbe)
        XCTAssertFalse(controller.hotKeySample(held: false))
        XCTAssertEqual(finishes, 0)
        XCTAssertTrue(controller.hotKeyPressed())
    }

    /// Re-pressing a custom combination while A's exit animation and async launch are still
    /// in flight opens a new hold session immediately and launches B on release.
    func testCustomCombinationReopensAndLaunchesBWhilePreviousLaunchInFlight() {
        var config = LauncherConfiguration.empty()
        config.slots[0].action = .app(AppReference(bundleIdentifier: "com.a", displayName: "AppA", path: "/Applications/AppA.app"))
        config.slots[1].action = .app(AppReference(bundleIdentifier: "com.b", displayName: "AppB", path: "/Applications/AppB.app"))
        let ringSession = RingSession(config: config)
        var launchState = RingLaunchState()

        let (controller, _, _) = makeController(directory: testScratchDirectory())
        XCTAssertTrue(record(commandK, on: controller))

        var selectedSlot = 0
        var activeLaunchGenerations: [UInt64] = []
        controller.onFinish = {
            if case .launch = ringSession.click(slot: selectedSlot) {
                activeLaunchGenerations.append(ringSession.launchGeneration)
                _ = launchState.closing()
            }
        }

        // Round 1: press ⌘K -> open ring -> release launches A.
        XCTAssertTrue(controller.hotKeyPressed())
        XCTAssertTrue(ringSession.trigger())
        XCTAssertEqual(launchState.opening(), .playEntrance(generation: 1))
        XCTAssertEqual(controller.combinationProbe, commandK)

        controller.hotKeyReleased()
        XCTAssertNil(controller.combinationProbe)
        XCTAssertEqual(activeLaunchGenerations.count, 1)
        let genA = activeLaunchGenerations[0]
        XCTAssertEqual(launchState.phase, .exiting)

        // Round 2: while A is still launching and exit animation is still running, press ⌘K again.
        selectedSlot = 1
        XCTAssertTrue(controller.hotKeyPressed())
        XCTAssertTrue(ringSession.trigger())
        XCTAssertEqual(launchState.opening(), .playEntrance(generation: 2))
        XCTAssertEqual(controller.combinationProbe, commandK)
        XCTAssertTrue(ringSession.isVisible)

        // Stale exit completion and late A error arrive while holding ⌘K: neither breaks Round 2.
        XCTAssertEqual(launchState.exitFinished(generation: 1), .ignored)
        XCTAssertEqual(launchState.phase, .entering)
        XCTAssertFalse(ringSession.launchFinished(generation: genA, error: "AppA 延迟错误"))
        XCTAssertTrue(ringSession.isVisible)
        XCTAssertNil(ringSession.lastError)

        // Release via sample (and duplicate Carbon release) launches B exactly once.
        XCTAssertTrue(controller.hotKeySample(held: false))
        controller.hotKeyReleased()
        XCTAssertNil(controller.combinationProbe)
        XCTAssertEqual(activeLaunchGenerations.count, 2)
        let genB = activeLaunchGenerations[1]
        XCTAssertEqual(ringSession.launchCount, 2)

        // B completes normally.
        XCTAssertEqual(launchState.exitFinished(generation: 2), .settled)
        XCTAssertTrue(ringSession.launchFinished(generation: genB, error: nil))
        XCTAssertEqual(ringSession.phase, .hidden)
    }

    /// Restoring the default keeps working no matter what was active before.
    func testRestoringTheDefaultUnregistersTheCombination() throws {
        let directory = testScratchDirectory()
        let registrar = FakeRegistrar()
        let (controller, sink, _) = makeController(directory: directory, registrar: registrar)
        XCTAssertTrue(record(commandK, on: controller))

        controller.resetToDefault()

        XCTAssertEqual(controller.binding, .standard)
        XCTAssertNil(registrar.live)
        XCTAssertEqual(sink.tapKey, .option)
        XCTAssertEqual(try TriggerStore(directory: directory).load().binding, .standard)
    }

    /// A system release for the combination that is live is a real release, so it ends the
    /// recording even when this window never saw the key-up.
    func testTheRegisteredCombinationsReleaseEndsTheRecording() {
        let (controller, _, _) = makeController(directory: testScratchDirectory())
        var releases = 0
        controller.onRecordedKeyReleased = { releases += 1 }

        controller.beginRecording()
        controller.hotKeyReleased()          // nothing recorded yet: no release to report
        XCTAssertEqual(releases, 0)

        XCTAssertTrue(record(commandK, on: controller))
        controller.hotKeyReleased()          // the combination that is live went up
        XCTAssertEqual(releases, 1)
    }

    /// Becoming active again with an unchanged binding keeps a hold that is really open: its
    /// release still has to find the session, otherwise the ring would stay on screen forever.
    func testReapplyingKeepsAnOpenSessionAndItsReleaseStillFinishes() {
        let (controller, _, _) = makeController(directory: testScratchDirectory())
        var finishes = 0
        controller.onFinish = { finishes += 1 }
        XCTAssertTrue(record(commandK, on: controller))
        XCTAssertTrue(controller.hotKeyPressed())

        controller.reapply()

        XCTAssertEqual(controller.combinationProbe, commandK)   // the session is still open
        controller.hotKeyReleased()
        XCTAssertEqual(finishes, 1)
        XCTAssertNil(controller.combinationProbe)
    }

    /// A reapply that has to fall back drops the session with the binding, so nothing waits for a
    /// release that can no longer finish anything.
    func testReapplyingIntoAFallbackDropsTheSession() {
        let registrar = FakeRegistrar()
        let (controller, _, _) = makeController(directory: testScratchDirectory(), registrar: registrar)
        XCTAssertTrue(record(commandK, on: controller))
        XCTAssertTrue(controller.hotKeyPressed())

        registrar.refusals = 1      // the re-registration during reapply
        controller.reapply()

        XCTAssertEqual(controller.activeBinding, .standard)
        XCTAssertNil(controller.combinationProbe)
        XCTAssertTrue(controller.isFallback)
    }

    /// A wake drops an open session and registers the combination under a new id, so a key that
    /// is still down after the sleep cannot open the ring.
    func testWakeDropsTheSessionAndRenewsTheRegistration() {
        let registrar = FakeRegistrar()
        let (controller, _, _) = makeController(directory: testScratchDirectory(), registrar: registrar)
        XCTAssertTrue(record(commandK, on: controller))
        XCTAssertTrue(controller.hotKeyPressed())

        controller.handleSystemWake()

        XCTAssertEqual(registrar.renewals, 1)
        XCTAssertEqual(registrar.live, commandK)
        XCTAssertNil(controller.combinationProbe)
        XCTAssertTrue(controller.hotKeyPressed())   // a fresh press opens a new session
    }

    /// If the combination cannot be registered again after a wake, the run falls back to the
    /// double Option and says so — never a trigger that silently stopped listening.
    func testWakeFallsBackToOptionWhenTheCombinationCannotBeRegisteredAgain() {
        let directory = testScratchDirectory()
        let registrar = FakeRegistrar()
        let (controller, sink, _) = makeController(directory: directory, registrar: registrar)
        XCTAssertTrue(record(commandK, on: controller))

        registrar.refusals = 2      // the renew, and the repair attempt after it
        controller.handleSystemWake()

        XCTAssertEqual(controller.activeBinding, .standard)
        XCTAssertTrue(controller.isFallback)
        XCTAssertEqual(controller.activeTitle, "双击 Option")
        XCTAssertEqual(sink.tapKey, .option)
        XCTAssertNotNil(controller.notice)
        XCTAssertEqual(controller.binding, .combination(commandK))
    }

    /// Clicking while holding a custom combination consumes the hold immediately: auto-repeat and
    /// releasing the keys afterwards cannot reopen or trigger onFinish, and a fresh press after
    /// release opens normally again.
    func testClickConsumptionDuringCombinationHoldBlocksAutoRepeatAndReleaseRetrigger() {
        let (controller, _, _) = makeController(directory: testScratchDirectory())
        var finishes = 0
        controller.onFinish = { finishes += 1 }
        XCTAssertTrue(record(commandK, on: controller))
        XCTAssertTrue(controller.hotKeyPressed())

        controller.hotKeyCancelled(awaitingRelease: true)

        XCTAssertEqual(controller.combinationProbe, commandK)
        XCTAssertFalse(controller.hotKeyPressed(), "按住未松开期间重复 pressed 不得再次唤环")
        XCTAssertFalse(controller.hotKeySample(held: true))
        XCTAssertEqual(finishes, 0)

        // Release via sample ends the wait without calling onFinish.
        XCTAssertFalse(controller.hotKeySample(held: false))
        controller.hotKeyReleased()
        XCTAssertNil(controller.combinationProbe)
        XCTAssertEqual(finishes, 0)

        // Releasing directly via system event also clears the gate safely.
        XCTAssertTrue(controller.hotKeyPressed())
        controller.hotKeyCancelled(awaitingRelease: true)
        XCTAssertFalse(controller.hotKeyPressed())
        controller.hotKeyReleased()
        XCTAssertNil(controller.combinationProbe)
        XCTAssertEqual(finishes, 0)
        XCTAssertTrue(controller.hotKeyPressed())
    }

    /// Consuming a double-tap hold via reset prevents key release (or an immediate single tap)
    /// from re-triggering, while a complete new double tap opens normally.
    func testDoubleTapConsumptionPreventsReleaseAndSingleTapRetrigger() {
        var recognizer = OptionDoubleTapRecognizer()
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: 1.00), .none)
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: 1.10), .none)
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: 1.20), .triggered(.left))

        // Simulated click consumption while key is still held down.
        recognizer.reset()

        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: 1.40), .none)
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: 1.45), .none)
        XCTAssertEqual(recognizer.handle(.optionUp(.left), at: 1.50), .none)
        XCTAssertEqual(recognizer.handle(.optionDown(.left), at: 1.58), .triggered(.left))
    }

    /// Cancelling mid-hold (for example right-click while hovering a configured slot) consumes the
    /// session, blocks subsequent key release or auto-repeat from launching, and allows the next
    /// complete hold gesture afterwards.
    func testRightClickCancelWhileSelectedConsumesHoldWithoutLaunchOnRelease() {
        var config = LauncherConfiguration.empty()
        config.slots[0].action = .app(AppReference(bundleIdentifier: "com.apple.Safari", displayName: "Safari", path: "/Applications/Safari.app"))
        let ringSession = RingSession(config: config)
        let (controller, _, _) = makeController(directory: testScratchDirectory())
        var finishes = 0
        controller.onFinish = { finishes += 1 }
        XCTAssertTrue(record(commandK, on: controller))

        XCTAssertTrue(controller.hotKeyPressed())
        XCTAssertTrue(ringSession.trigger())
        // Simulated right-click cancel while slot 0 is highlighted: consumes session and arms gate.
        controller.hotKeyCancelled(awaitingRelease: true)
        ringSession.cancel()

        XCTAssertFalse(ringSession.isVisible)
        XCTAssertFalse(controller.hotKeyPressed())
        controller.hotKeyReleased()
        XCTAssertEqual(finishes, 0)
        XCTAssertNil(controller.combinationProbe)
    }
}
