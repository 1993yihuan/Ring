import XCTest
@testable import RingCore

/// Executes the production `UpdateHelperScript.script()` via `/bin/sh` with the same 14-argument
/// contract as `UpdateInstaller.install(...)`, verifying live process detection, crash/no-launch
/// rollback (`restore_old`), and tricky bundle paths.
final class UpdateHelperScriptTests: XCTestCase {
    private var scratch: URL!
    private var pidFile: URL!

    override func setUpWithError() throws {
        scratch = testScratchDirectory()
        pidFile = scratch.appendingPathComponent("spawned.pids")
    }

    override func tearDownWithError() throws {
        cleanupSpawnedProcesses()
        if let scratch {
            try? FileManager.default.removeItem(at: scratch)
        }
    }

    private func cleanupSpawnedProcesses() {
        guard let pidFile,
              let contents = try? String(contentsOf: pidFile, encoding: .utf8) else { return }
        let pids = contents
            .split(whereSeparator: \.isNewline)
            .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
            .filter { $0 > 1 }
        for pid in pids {
            kill(pid, SIGTERM)
        }
        let deadline = Date().addingTimeInterval(1.0)
        for pid in pids {
            while kill(pid, 0) == 0, Date() < deadline {
                usleep(20_000)
            }
            if kill(pid, 0) == 0 {
                kill(pid, SIGKILL)
            }
        }
    }

    private func makeSignedApp(at appURL: URL, version: String) throws {
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)

        let info: [String: Any] = [
            "CFBundleExecutable": "Ring",
            "CFBundleIdentifier": UpdatePolicy.expectedBundleIdentifier,
            "CFBundleShortVersionString": version
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))
        try version.write(to: resources.appendingPathComponent("version.txt"), atomically: true, encoding: .utf8)

        // Use a real Mach-O binary so `/bin/ps -axo comm=` reports `<app>/Contents/MacOS/Ring`
        // rather than `/bin/sh`, matching production behavior.
        let executable = macOS.appendingPathComponent("Ring")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/sleep"), to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let sign = runCommand("/usr/bin/codesign", ["--force", "--sign", "-", appURL.path])
        XCTAssertEqual(sign.status, 0, "ad-hoc codesign 失败：\(sign.output)")
        let verify = runCommand("/usr/bin/codesign", ["--verify", "--strict", appURL.path])
        XCTAssertEqual(verify.status, 0, "codesign 校验失败：\(verify.output)")
    }

    private enum LaunchBehavior {
        case fakeNewAndKeepOldAlive
        case crashNewAndKeepOldAlive
        case keepNewAlive(resolvePhysicalExecutable: Bool)
    }

    private func makeLaunchScript(behavior: LaunchBehavior, logFile: URL) throws -> URL {
        let scriptURL = scratch.appendingPathComponent("launch.sh")
        let body: String
        switch behavior {
        case .fakeNewAndKeepOldAlive:
            body = """
            #!/bin/sh
            app="$1"
            ver="$(cat "$app/Contents/Resources/version.txt" 2>/dev/null)"
            echo "launch:$ver:$app" >> "\(logFile.path)"
            if [ "$ver" = "2.0.0" ]; then
              exit 0
            fi
            "$app/Contents/MacOS/Ring" 30 >/dev/null 2>&1 </dev/null &
            echo $! >> "\(pidFile.path)"
            exit 0
            """
        case .crashNewAndKeepOldAlive:
            body = """
            #!/bin/sh
            app="$1"
            ver="$(cat "$app/Contents/Resources/version.txt" 2>/dev/null)"
            echo "launch:$ver:$app" >> "\(logFile.path)"
            if [ "$ver" = "2.0.0" ]; then
              "$app/Contents/MacOS/Ring" 0.55 >/dev/null 2>&1 </dev/null &
              echo $! >> "\(pidFile.path)"
              /bin/sleep 0.05
              exit 0
            fi
            "$app/Contents/MacOS/Ring" 30 >/dev/null 2>&1 </dev/null &
            echo $! >> "\(pidFile.path)"
            exit 0
            """
        case .keepNewAlive(let resolvePhysical):
            let execLine = resolvePhysical
                ? #"execPath="$(CDPATH="" cd -- "$app" && /bin/pwd -P)/Contents/MacOS/Ring""#
                : #"execPath="$app/Contents/MacOS/Ring""#
            body = """
            #!/bin/sh
            app="$1"
            ver="$(cat "$app/Contents/Resources/version.txt" 2>/dev/null)"
            echo "launch:$ver:$app" >> "\(logFile.path)"
            \(execLine)
            "$execPath" 30 >/dev/null 2>&1 </dev/null &
            echo $! >> "\(pidFile.path)"
            exit 0
            """
        }
        try body.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        return scriptURL
    }

    private func deadPID() throws -> pid_t {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()
        return process.processIdentifier
    }

    private func runHelperScript(target: URL,
                                 staged: URL,
                                 backup: URL,
                                 stageDir: URL,
                                 launchScript: URL,
                                 resultFile: URL,
                                 confirmTicks: Int) throws -> (status: Int32, output: String) {
        let scriptFile = stageDir.appendingPathComponent("install.sh")
        try UpdateHelperScript.script().write(to: scriptFile, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptFile.path)

        let targetBaseline = try XCTUnwrap(BundleOnDisk.helperBaseline(of: target))
        let stagedBaseline = try XCTUnwrap(BundleOnDisk.helperBaseline(of: staged))
        let exitedPID = try deadPID()

        let arguments = [
            scriptFile.path,
            target.path,
            staged.path,
            backup.path,
            String(exitedPID),
            launchScript.path,
            "4",
            String(confirmTicks),
            stageDir.path,
            resultFile.path,
            "",
            BundleOnDisk.executable(of: target).path,
            targetBaseline,
            BundleOnDisk.executable(of: staged).path,
            stagedBaseline
        ]
        return runCommand("/bin/sh", arguments)
    }

    @discardableResult
    private func runCommand(_ executable: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return (-1, error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    private func readResultFile(_ file: URL) throws -> (outcome: String, message: String) {
        let text = try String(contentsOf: file, encoding: .utf8)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        XCTAssertFalse(lines.isEmpty, "结果文件不应为空")
        return (lines[0], lines.count > 1 ? lines[1] : "")
    }

    func testHelperRollsBackWhenFakeLaunchProducesNoProcess() throws {
        let target = scratch.appendingPathComponent("Ring.app", isDirectory: true)
        let stageDir = scratch.appendingPathComponent(".ring-update-stage", isDirectory: true)
        let staged = stageDir.appendingPathComponent("Ring.app", isDirectory: true)
        let backup = scratch.appendingPathComponent("Ring.app.pre-1.0.0", isDirectory: true)
        let resultFile = scratch.appendingPathComponent("last-result.txt")
        let logFile = scratch.appendingPathComponent("launch.log")

        try makeSignedApp(at: target, version: "1.0.0")
        try makeSignedApp(at: staged, version: "2.0.0")
        let launchScript = try makeLaunchScript(behavior: .fakeNewAndKeepOldAlive, logFile: logFile)

        let runResult = try runHelperScript(target: target,
                                            staged: staged,
                                            backup: backup,
                                            stageDir: stageDir,
                                            launchScript: launchScript,
                                            resultFile: resultFile,
                                            confirmTicks: 2)

        XCTAssertEqual(runResult.status, 6, "假启动未出现进程必须返回退出码 6：\(runResult.output)")
        let parsed = try readResultFile(resultFile)
        XCTAssertEqual(parsed.outcome, "not-running")
        XCTAssertTrue(parsed.message.contains("已恢复并重新启动了旧版本"), parsed.message)
        XCTAssertEqual(BundleOnDisk.string("CFBundleShortVersionString", of: target), "1.0.0")
        XCTAssertFalse(FileManager.default.fileExists(atPath: backup.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stageDir.path))
    }

    func testHelperRollsBackWhenNewVersionExitsWithinObservationWindow() throws {
        let target = scratch.appendingPathComponent("Ring.app", isDirectory: true)
        let stageDir = scratch.appendingPathComponent(".ring-update-stage", isDirectory: true)
        let staged = stageDir.appendingPathComponent("Ring.app", isDirectory: true)
        let backup = scratch.appendingPathComponent("Ring.app.pre-1.0.0", isDirectory: true)
        let resultFile = scratch.appendingPathComponent("last-result.txt")
        let logFile = scratch.appendingPathComponent("launch.log")

        try makeSignedApp(at: target, version: "1.0.0")
        try makeSignedApp(at: staged, version: "2.0.0")
        let launchScript = try makeLaunchScript(behavior: .crashNewAndKeepOldAlive, logFile: logFile)

        let runResult = try runHelperScript(target: target,
                                            staged: staged,
                                            backup: backup,
                                            stageDir: stageDir,
                                            launchScript: launchScript,
                                            resultFile: resultFile,
                                            confirmTicks: 6)

        XCTAssertEqual(runResult.status, 6, "启动后秒退必须触发回滚并返回退出码 6：\(runResult.output)")
        let parsed = try readResultFile(resultFile)
        XCTAssertEqual(parsed.outcome, "crashed")
        XCTAssertTrue(parsed.message.contains("已恢复并重新启动了旧版本"), parsed.message)
        XCTAssertEqual(BundleOnDisk.string("CFBundleShortVersionString", of: target), "1.0.0")
        XCTAssertFalse(FileManager.default.fileExists(atPath: backup.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stageDir.path))
    }

    func testHelperSucceedsWhenNewVersionStaysAlive() throws {
        let target = scratch.appendingPathComponent("Ring.app", isDirectory: true)
        let stageDir = scratch.appendingPathComponent(".ring-update-stage", isDirectory: true)
        let staged = stageDir.appendingPathComponent("Ring.app", isDirectory: true)
        let backup = scratch.appendingPathComponent("Ring.app.pre-1.0.0", isDirectory: true)
        let resultFile = scratch.appendingPathComponent("last-result.txt")
        let logFile = scratch.appendingPathComponent("launch.log")

        try makeSignedApp(at: target, version: "1.0.0")
        try makeSignedApp(at: staged, version: "2.0.0")
        let launchScript = try makeLaunchScript(behavior: .keepNewAlive(resolvePhysicalExecutable: false),
                                                logFile: logFile)

        let runResult = try runHelperScript(target: target,
                                            staged: staged,
                                            backup: backup,
                                            stageDir: stageDir,
                                            launchScript: launchScript,
                                            resultFile: resultFile,
                                            confirmTicks: 6)

        XCTAssertEqual(runResult.status, 0, "正常存活应成功安装：\(runResult.output)")
        let parsed = try readResultFile(resultFile)
        XCTAssertEqual(parsed.outcome, "installed")
        XCTAssertEqual(BundleOnDisk.string("CFBundleShortVersionString", of: target), "2.0.0")
        XCTAssertFalse(FileManager.default.fileExists(atPath: stageDir.path))
    }

    func testHelperHandlesSpacesRegexMetacharactersAndSymlinkedParentInTargetPath() throws {
        // 1. Fake launch on path with spaces and regex metacharacters must still roll back.
        let trickyName = "Ring Test+1[v2].app"
        let fakeCaseDir = scratch.appendingPathComponent("fake case", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeCaseDir, withIntermediateDirectories: true)
        let fakeTarget = fakeCaseDir.appendingPathComponent(trickyName, isDirectory: true)
        let fakeStage = fakeCaseDir.appendingPathComponent(".ring-update-stage", isDirectory: true)
        let fakeStaged = fakeStage.appendingPathComponent("Ring.app", isDirectory: true)
        let fakeBackup = fakeCaseDir.appendingPathComponent("\(trickyName).pre-1.0.0", isDirectory: true)
        let fakeResult = fakeCaseDir.appendingPathComponent("last-result.txt")
        let fakeLog = fakeCaseDir.appendingPathComponent("launch.log")

        try makeSignedApp(at: fakeTarget, version: "1.0.0")
        try makeSignedApp(at: fakeStaged, version: "2.0.0")
        let fakeLaunch = try makeLaunchScript(behavior: .fakeNewAndKeepOldAlive, logFile: fakeLog)

        let fakeRun = try runHelperScript(target: fakeTarget,
                                          staged: fakeStaged,
                                          backup: fakeBackup,
                                          stageDir: fakeStage,
                                          launchScript: fakeLaunch,
                                          resultFile: fakeResult,
                                          confirmTicks: 2)

        XCTAssertEqual(fakeRun.status, 6, "含空格与正则元字符路径在假启动时必须回滚：\(fakeRun.output)")
        XCTAssertEqual(try readResultFile(fakeResult).outcome, "not-running")
        XCTAssertEqual(BundleOnDisk.string("CFBundleShortVersionString", of: fakeTarget), "1.0.0")

        // 2. Real launch through a symlinked parent (analogous to /tmp -> /private/tmp)
        //    must match the physical executable path and pass codesign verification.
        let realParent = scratch.appendingPathComponent("real dir", isDirectory: true)
        let linkParent = scratch.appendingPathComponent("link dir", isDirectory: true)
        try FileManager.default.createDirectory(at: realParent, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: linkParent, withDestinationURL: realParent)

        let liveTarget = linkParent.appendingPathComponent(trickyName, isDirectory: true)
        let liveStage = linkParent.appendingPathComponent(".ring-update-stage", isDirectory: true)
        let liveStaged = liveStage.appendingPathComponent("Ring.app", isDirectory: true)
        let liveBackup = linkParent.appendingPathComponent("\(trickyName).pre-1.0.0", isDirectory: true)
        let liveResult = scratch.appendingPathComponent("live-result.txt")
        let liveLog = scratch.appendingPathComponent("live-launch.log")

        try makeSignedApp(at: liveTarget, version: "1.0.0")
        try makeSignedApp(at: liveStaged, version: "2.0.0")
        let liveLaunch = try makeLaunchScript(behavior: .keepNewAlive(resolvePhysicalExecutable: true),
                                                logFile: liveLog)

        let liveRun = try runHelperScript(target: liveTarget,
                                          staged: liveStaged,
                                          backup: liveBackup,
                                          stageDir: liveStage,
                                          launchScript: liveLaunch,
                                          resultFile: liveResult,
                                          confirmTicks: 6)

        XCTAssertEqual(liveRun.status, 0, "符号链接父目录 + 空格/正则元字符路径应正常识别并安装：\(liveRun.output)")
        XCTAssertEqual(try readResultFile(liveResult).outcome, "installed")
        XCTAssertEqual(BundleOnDisk.string("CFBundleShortVersionString", of: liveTarget), "2.0.0")
        let verify = runCommand("/usr/bin/codesign", ["--verify", "--strict", liveTarget.path])
        XCTAssertEqual(verify.status, 0, "最终安装的 bundle 签名校验应通过：\(verify.output)")
    }
}
