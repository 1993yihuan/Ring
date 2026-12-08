import XCTest
@testable import RingCore

/// Answers like the real registrar: a candidate is held aside until it is committed, the same
/// combination is refused twice (Carbon returns -9878), and a refusal leaves the live one alone.
final class FakeRegistrar: HotKeyRegistrar {
    enum Refusal: Error, Equatable { case refused }

    private(set) var live: HotKeyCombination?
    private(set) var prepared: HotKeyCombination?
    private(set) var registrations: [HotKeyCombination] = []
    private(set) var commits = 0
    private(set) var discards = 0
    private(set) var unregisters = 0
    private(set) var renewals = 0
    /// How many upcoming registrations the "system" refuses.
    var refusals = 0

    private func refuseIfAsked() throws {
        if refusals > 0 {
            refusals -= 1
            throw Refusal.refused
        }
    }

    func prepareHotKey(_ combination: HotKeyCombination) throws {
        try refuseIfAsked()
        guard live != combination else { return }
        registrations.append(combination)
        prepared = combination
    }

    func commitPreparedHotKey() {
        commits += 1
        guard let prepared else { return }
        live = prepared
        self.prepared = nil
    }

    func discardPreparedHotKey() {
        discards += 1
        prepared = nil
    }

    func unregisterHotKey() {
        unregisters += 1
        live = nil
        prepared = nil
    }

    /// Like Carbon: the old registration goes first, because the same combination cannot be
    /// registered twice.
    func renewHotKey(_ combination: HotKeyCombination) throws {
        renewals += 1
        live = nil
        prepared = nil
        try refuseIfAsked()
        registrations.append(combination)
        prepared = combination
        commitPreparedHotKey()
    }
}

final class FakeSink: TapKeySink {
    var tapKey: TapKey? = .option
    var canSampleKeys = true
    private(set) var baselineResets = 0

    func resetSamplingBaseline() {
        baselineResets += 1
    }
}

func makeController(directory: URL,
                            registrar: FakeRegistrar = FakeRegistrar())
    -> (TriggerController, FakeSink, FakeRegistrar) {
    let sink = FakeSink()
    let controller = TriggerController(store: TriggerStore(directory: directory),
                                       registrar: registrar,
                                       sink: sink)
    return (controller, sink, registrar)
}

let commandK = HotKeyCombination(keyCode: 0x28, modifier: .command, keyLabel: "K")
let controlJ = HotKeyCombination(keyCode: 0x26, modifier: .control, keyLabel: "J")

final class TriggerConfigurationFileTests: XCTestCase {
    /// First run of this feature: the shipped gesture, and nothing written.
    func testMissingFileMeansDoubleOptionAndNoFile() {
        let directory = testScratchDirectory()
        let store = TriggerStore(directory: directory)

        let configuration = try? store.load()

        XCTAssertEqual(configuration?.binding, .standard)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    /// The file the app writes is the file it reads back, field by field.
    func testACombinationRoundTripsThroughTriggerJSON() throws {
        let directory = testScratchDirectory()
        let store = TriggerStore(directory: directory)

        try store.save(TriggerConfiguration(binding: .combination(commandK)))

        XCTAssertEqual(store.fileURL.lastPathComponent, "trigger.json")
        let loaded = try TriggerStore(directory: directory).load()
        XCTAssertEqual(loaded.binding, .combination(commandK))
        let text = try String(contentsOf: store.fileURL, encoding: .utf8)
        XCTAssertTrue(text.contains("\"modifier\" : \"command\""))
        XCTAssertTrue(text.contains("\"keyCode\" : 40"))
    }

    /// The previous file listed the modifiers as booleans. One Command plus one ordinary key is
    /// the same combination, so the user does not have to record it again.
    func testAPreviousSingleModifierFileStillLoads() throws {
        let directory = testScratchDirectory()
        let store = TriggerStore(directory: directory)
        let json = """
        {"version":1,"binding":{"kind":"combination","combination":{"keyCode":40,"command":true,"control":false,"option":false,"shift":false,"keyLabel":"K"}}}
        """
        try Data(json.utf8).write(to: store.fileURL)

        let loaded = try store.load()

        XCTAssertEqual(loaded.binding, .combination(commandK))
    }

    /// A previous file with a second modifier is refused in its own words: the caller keeps the
    /// file and asks for a new recording instead of quietly saving another combination.
    func testAPreviousMultiModifierFileIsRefusedAndKept() throws {
        let directory = testScratchDirectory()
        let store = TriggerStore(directory: directory)
        let json = """
        {"version":1,"binding":{"kind":"combination","combination":{"keyCode":40,"command":true,"control":false,"option":true,"shift":false,"keyLabel":"K"}}}
        """
        try Data(json.utf8).write(to: store.fileURL)
        let before = try Data(contentsOf: store.fileURL)

        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertEqual(error as? TriggerError, .combinationNeedsSingleModifier)
        }
        XCTAssertEqual(try Data(contentsOf: store.fileURL), before)
    }

    /// A hand-edited file is an outside input: a combination with two modifiers cannot become a
    /// trigger nobody asked for.
    func testAHandWrittenTwoModifierCombinationIsRefused() throws {
        let directory = testScratchDirectory()
        let store = TriggerStore(directory: directory)
        let json = """
        {"version":1,"binding":{"kind":"combination","combination":{"keyCode":40,"modifier":"command","keyLabel":"K","control":true}}}
        """
        try Data(json.utf8).write(to: store.fileURL)

        // The stored "modifier" field wins; the stray boolean is ignored rather than merged.
        XCTAssertEqual(try store.load().binding, .combination(commandK))
    }

    func testGarbageAndUnknownVersionsAreRefused() throws {
        let directory = testScratchDirectory()
        let store = TriggerStore(directory: directory)
        try Data("not json".utf8).write(to: store.fileURL)
        XCTAssertThrowsError(try store.load())

        try Data("{\"version\":9,\"binding\":{\"kind\":\"doubleTap\",\"key\":\"option\"}}".utf8)
            .write(to: store.fileURL)
        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertEqual(error as? TriggerError, .unsupportedSchema(9))
        }
    }

    /// One enum decides the sampler's target; nothing has to ask which mode is on.
    func testTheBindingNamesItsOwnSamplingTarget() {
        XCTAssertEqual(TriggerBinding.standard.tapKey, .option)
        XCTAssertEqual(TriggerBinding.doubleTap(.command).tapKey, .command)
        XCTAssertNil(TriggerBinding.combination(commandK).tapKey)
        XCTAssertTrue(TriggerBinding.combination(commandK).isCombination)
        XCTAssertFalse(TriggerBinding.doubleTap(.command).isCombination)
    }
}

final class HotKeyCombinationRuleTests: XCTestCase {
    private func assertRefused(_ combination: HotKeyCombination,
                               _ expected: TriggerError,
                               file: StaticString = #filePath,
                               line: UInt = #line) {
        XCTAssertThrowsError(try combination.validate(), file: file, line: line) { error in
            XCTAssertEqual(error as? TriggerError, expected, file: file, line: line)
        }
    }

    /// All four modifiers are allowed on their own, and only the combinations the system really
    /// owns are refused. This machine registers ⌥Space, ⌃Tab, ⇧Space and ⇧Tab successfully
    /// (measured), so they are not refused by rule.
    func testEverySingleModifierIsAllowedAndOnlyOwnedCombinationsAreRefused() {
        for modifier in HotKeyModifier.allCases {
            XCTAssertNoThrow(try HotKeyCombination(keyCode: 0x28, modifier: modifier).validate())
            XCTAssertNoThrow(try HotKeyCombination(keyCode: 0x69, modifier: modifier).validate())
        }
        XCTAssertNoThrow(try HotKeyCombination(keyCode: 0x31, modifier: .option).validate())
        XCTAssertNoThrow(try HotKeyCombination(keyCode: 0x31, modifier: .shift).validate())
        XCTAssertNoThrow(try HotKeyCombination(keyCode: 0x30, modifier: .control).validate())
        XCTAssertNoThrow(try HotKeyCombination(keyCode: 0x30, modifier: .option).validate())
        XCTAssertNoThrow(try HotKeyCombination(keyCode: 0x30, modifier: .shift).validate())

        // Carbon masks are the four HIToolbox values, measured on this machine.
        XCTAssertEqual(HotKeyModifier.allCases.map { $0.carbonMask }, [256, 4096, 2048, 512])
        XCTAssertEqual(HotKeyModifier.allCases.map { $0.symbol }, ["⌘", "⌃", "⌥", "⇧"])
    }

    func testKnownSystemCombinationsAreRefused() {
        assertRefused(HotKeyCombination(keyCode: 0x31, modifier: .command, keyLabel: "Space"),
                      .reservedCombination("⌘Space 与 ⌃Space 由系统占用（聚焦搜索、切换输入法）"))
        assertRefused(HotKeyCombination(keyCode: 0x31, modifier: .control, keyLabel: "Space"),
                      .reservedCombination("⌘Space 与 ⌃Space 由系统占用（聚焦搜索、切换输入法）"))
        assertRefused(HotKeyCombination(keyCode: 0x30, modifier: .command, keyLabel: "Tab"),
                      .reservedCombination("⌘Tab 由系统占用（切换应用）"))
        XCTAssertNoThrow(try controlJ.validate())
    }

    /// Exactly one of the four modifiers, and an ordinary key. Shift alone is a valid modifier
    /// now; a bare key and two modifiers are refused with their own messages.
    func testExactlyOneOfTheFourModifiersIsAllowed() throws {
        XCTAssertEqual(try CombinationRule.modifier(command: true, control: false, option: false, shift: false), .command)
        XCTAssertEqual(try CombinationRule.modifier(command: false, control: true, option: false, shift: false), .control)
        XCTAssertEqual(try CombinationRule.modifier(command: false, control: false, option: true, shift: false), .option)
        XCTAssertEqual(try CombinationRule.modifier(command: false, control: false, option: false, shift: true), .shift)
        for flags in [(true, true, false, false), (true, false, true, false), (false, true, false, true),
                      (true, false, false, true), (false, true, true, false), (false, false, true, true)] {
            XCTAssertThrowsError(try CombinationRule.modifier(command: flags.0, control: flags.1,
                                                              option: flags.2, shift: flags.3)) { error in
                XCTAssertEqual(error as? TriggerError, .combinationNeedsSingleModifier)
            }
        }
        // A bare key has no modifier at all, which is its own message.
        XCTAssertThrowsError(try CombinationRule.modifier(command: false, control: false,
                                                          option: false, shift: false)) { error in
            XCTAssertEqual(error as? TriggerError, .needsModifier)
        }
    }

    func testAModifierKeyIsNotAnOrdinaryKey() {
        assertRefused(HotKeyCombination(keyCode: 0x37, modifier: .command), .notAnOrdinaryKey(0x37))
    }

    /// The recorded combination is shown as it was pressed, and registered with exactly the
    /// Carbon mask HIToolbox expects.
    func testDisplayAndCarbonMaskFollowTheModifier() {
        XCTAssertEqual(commandK.displayText, "⌘K")
        XCTAssertEqual(commandK.carbonModifiers, 256)
        XCTAssertEqual(controlJ.displayText, "⌃J")
        XCTAssertEqual(controlJ.carbonModifiers, 4096)
        XCTAssertEqual(HotKeyCombination(keyCode: 0x28, modifier: .command, keyLabel: "").displayText, "⌘键码 40")
    }
}

final class KeyLabelTests: XCTestCase {
    /// The label is the base key, not what the modifier turns it into: Shift+1 is "1", not "!".
    func testTheLabelIsTheBaseKeyWithoutTheModifier() {
        XCTAssertEqual(KeyLabel.base("1"), "1")
        XCTAssertEqual(KeyLabel.base("!"), "!")     // what AppKit hands over if Shift were applied
        XCTAssertEqual(KeyLabel.base("k"), "K")
        XCTAssertEqual(KeyLabel.base(" "), "")      // a bare space is no name; the row shows a code
        XCTAssertEqual(KeyLabel.base(nil), "")
        XCTAssertEqual(HotKeyCombination(keyCode: 0x69, modifier: .option, keyLabel: "").displayText,
                       "⌥键码 105")
    }
}

final class RecordingReleaseTests: XCTestCase {
    /// The regression the review reproduced: the release was seen, so the combination must not be
    /// latched — the next press opens the ring straight away.
    func testAnObservedReleaseNeverArmsTheLatch() {
        XCTAssertFalse(RecordingRelease.awaitingRelease(waitingForRelease: true, releaseObserved: true))
        XCTAssertFalse(RecordingRelease.awaitingRelease(waitingForRelease: false, releaseObserved: false))
        // A page that lost focus mid-press must latch: the keys are still down.
        XCTAssertTrue(RecordingRelease.awaitingRelease(waitingForRelease: true, releaseObserved: false))
    }
}

final class CombinationSessionTests: XCTestCase {
    /// The pair going down opens once; the first finish wins and every later one changes nothing;
    /// Carbon only reports a press for a pair that is pressed again, so a new press opens a new
    /// session without waiting for anything.
    func testHoldOpensOnceFinshesOnceAndReopens() {
        var session = CombinationSession()

        XCTAssertEqual(session.press(), .opened)
        XCTAssertTrue(session.needsSamples)
        XCTAssertEqual(session.press(), .none)          // auto-repeat while held
        XCTAssertEqual(session.finish(), .finished)
        XCTAssertFalse(session.needsSamples)
        XCTAssertEqual(session.finish(), .none)         // the same end is never reported twice
        XCTAssertEqual(session.press(), .opened)        // a new press is a new session
    }

    /// Cancelling the ring ends the session without finishing it, and does not block the next
    /// press: no extra "wait for both keys" rule is added.
    func testCancelEndsWithoutFinishingAndDoesNotBlock() {
        var session = CombinationSession()
        _ = session.press()

        session.cancel()

        XCTAssertFalse(session.needsSamples)
        XCTAssertEqual(session.finish(), .none)
        XCTAssertEqual(session.press(), .opened)
    }

    func testFinishingWithoutAnOpenSessionChangesNothing() {
        var session = CombinationSession()
        XCTAssertEqual(session.finish(), .none)
        XCTAssertFalse(session.needsSamples)
    }
}

