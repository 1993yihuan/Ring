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
