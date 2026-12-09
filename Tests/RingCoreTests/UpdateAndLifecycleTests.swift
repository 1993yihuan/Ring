import XCTest
@testable import RingCore
import CoreGraphics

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

final class UpdateDownloadLifecycleTests: XCTestCase {
    private final class MockDownloadHandle: @unchecked Sendable {
        private let lock = NSLock()
        private var _cancelCount = 0
        private let onCancel: (@Sendable () -> Void)?

        init(onCancel: (@Sendable () -> Void)? = nil) {
            self.onCancel = onCancel
        }

        func cancel() {
            lock.lock()
            _cancelCount += 1
            lock.unlock()
            onCancel?()
        }

        var cancelCount: Int {
            lock.lock()
            defer { lock.unlock() }
            return _cancelCount
        }
    }

    func testSingleShotCompletionGateClaimsOnceAndReleasesLockBeforeCallback() {
        let gate = SingleShotCompletionGate()
        XCTAssertFalse(gate.hasCompleted)
        XCTAssertTrue(gate.claim())
        XCTAssertTrue(gate.hasCompleted)
        // Re-entering claim() immediately proves no lock is held after claim() returns.
        XCTAssertFalse(gate.claim())
    }

    func testDownloadLifecycleReleasesHandleOnFinishAndIgnoresSubsequentCancel() {
        let handle = MockDownloadHandle()
        let lifecycle = DownloadHandleLifecycle<MockDownloadHandle> { $0.cancel() }

        XCTAssertTrue(lifecycle.attach(handle))
        XCTAssertTrue(lifecycle.hasActiveHandle)

        lifecycle.finish()
        XCTAssertFalse(lifecycle.hasActiveHandle)

        lifecycle.cancel()
        XCTAssertEqual(handle.cancelCount, 0)
    }

    func testDownloadLifecycleDropsStaleHandleWhenFinishPrecedesAttach() {
        let handle = MockDownloadHandle()
        let lifecycle = DownloadHandleLifecycle<MockDownloadHandle> { $0.cancel() }

        // Simulates an ultra-fast completion (or synchronous failure) arriving before attach.
        lifecycle.finish()
        XCTAssertFalse(lifecycle.attach(handle))
        XCTAssertFalse(lifecycle.hasActiveHandle)

        lifecycle.cancel()
        XCTAssertEqual(handle.cancelCount, 0)
    }

    private final class LockedLifecycleRef: @unchecked Sendable {
        private let lock = NSLock()
        private var value: DownloadHandleLifecycle<MockDownloadHandle>?

        func set(_ newValue: DownloadHandleLifecycle<MockDownloadHandle>?) {
            lock.lock()
            value = newValue
            lock.unlock()
        }

        func get() -> DownloadHandleLifecycle<MockDownloadHandle>? {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    func testDownloadLifecycleCancelsOutsideLockAndHandlesCancelBeforeAttach() {
        let lifecycleRef = LockedLifecycleRef()
        let handle = MockDownloadHandle {
            // Re-entering hasActiveHandle inside cancel() would deadlock if cancel ran under lock.
            XCTAssertEqual(lifecycleRef.get()?.hasActiveHandle, false)
        }
        let lifecycle = DownloadHandleLifecycle<MockDownloadHandle> { $0.cancel() }
        lifecycleRef.set(lifecycle)

        lifecycle.cancel()
        XCTAssertFalse(lifecycle.attach(handle))
        XCTAssertFalse(lifecycle.hasActiveHandle)
        XCTAssertEqual(handle.cancelCount, 1)

        // Repeated cancellation stays idempotent.
        lifecycle.cancel()
        XCTAssertEqual(handle.cancelCount, 1)
    }

    func testDownloadLifecycleAttachNilMarksFinishedWithoutRetaining() {
        let lifecycle = DownloadHandleLifecycle<MockDownloadHandle> { $0.cancel() }
        XCTAssertFalse(lifecycle.attach(nil))
        XCTAssertFalse(lifecycle.hasActiveHandle)

        let lateHandle = MockDownloadHandle()
        XCTAssertFalse(lifecycle.attach(lateHandle))
        XCTAssertEqual(lateHandle.cancelCount, 0)
    }

    func testDownloadLifecycleActiveCancelRunsOnceAndReleasesHandle() {
        let handle = MockDownloadHandle()
        let lifecycle = DownloadHandleLifecycle<MockDownloadHandle> { $0.cancel() }

        XCTAssertTrue(lifecycle.attach(handle))
        lifecycle.cancel()
        XCTAssertFalse(lifecycle.hasActiveHandle)
        XCTAssertEqual(handle.cancelCount, 1)

        lifecycle.cancel()
        lifecycle.finish()
        XCTAssertEqual(handle.cancelCount, 1)
    }

    func testDownloadLifecycleConcurrentRaceNeverCancelsMoreThanOnce() {
        for _ in 0..<40 {
            let handle = MockDownloadHandle()
            let lifecycle = DownloadHandleLifecycle<MockDownloadHandle> { $0.cancel() }
            let group = DispatchGroup()

            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                lifecycle.attach(handle)
                group.leave()
            }
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                lifecycle.finish()
                group.leave()
            }
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                lifecycle.cancel()
                group.leave()
            }

            XCTAssertEqual(group.wait(timeout: .now() + 5), .success)
            XCTAssertFalse(lifecycle.hasActiveHandle)
            XCTAssertLessThanOrEqual(handle.cancelCount, 1)
        }
    }
}
