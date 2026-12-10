import Foundation
import RingCore

/// Extracts the downloaded disk image and installs the app it contains. Every path is checked
/// here — the app has to come out of the mounted image, the replacement is staged on the target's
/// own volume, and the swap runs in a helper that waits for this process to quit, reports what
/// happened on disk, and only reports success when the new app is still running after a short
/// confirmation window.
enum UpdateInstaller {
    struct Prepared: Sendable {
        var app: URL
        var facts: PackageFacts
        var staging: URL
    }

    /// Where a finished install leaves its outcome, and how the user is told when the app was not
    /// running any more to show it. Both paths are written by the helper, so they work even though
    /// the app has quit by then.
    struct Reporting {
        var resultFile: URL
        var notifyScript: URL?

        static func live(in directory: URL) -> Reporting {
            Reporting(resultFile: directory.appendingPathComponent("last-result.txt"),
                      notifyScript: makeNotifyScript(in: directory))
        }
    }

    /// A tiny script that shows one line of feedback with the system's own dialog. It is generated
    /// next to the result file so the helper needs nothing but /bin/sh and osascript.
    @discardableResult
    static func makeNotifyScript(in directory: URL) -> URL? {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let script = directory.appendingPathComponent("notify.sh")
        let alertTitle = RingLocalization.text(.installerAlertTitle)
        let escapedAlertTitle = alertTitle
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "'", with: "'\\''")
        let defaultMessage = alertTitle
            .replacingOccurrences(of: "'", with: "'\\''")
        let body = """
        #!/bin/sh
        message="${1:-\(defaultMessage)}"
        /usr/bin/osascript -e 'on run argv' \\
          -e 'display alert "\(escapedAlertTitle)" message (item 1 of argv) as warning' \\
          -e 'end run' "$message" >/dev/null 2>&1
        """
        do {
            try body.write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            return script
        } catch {
            return nil
        }
    }

    @discardableResult
    static func run(_ executable: String, _ arguments: [String]) -> (status: Int32, output: String) {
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

    /// Mounts the image read-only, copies the app out into our own staging directory, and unmounts.
    static func extract(dmg: URL, into staging: URL) -> Result<Prepared, UpdateFailure> {
        let fileManager = FileManager.default
        let mount = staging.appendingPathComponent("mnt", isDirectory: true)
        try? fileManager.createDirectory(at: mount, withIntermediateDirectories: true)
        let attach = run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen",
                                              "-mountpoint", mount.path, dmg.path])
        guard attach.status == 0 else {
            return .failure(.invalidPackage(RingLocalization.format(.installerMountFailed, attach.output.trimmingCharacters(in: .whitespacesAndNewlines))))
        }
        defer {
            let detach = run("/usr/bin/hdiutil", ["detach", mount.path])
            if detach.status != 0 { _ = run("/usr/bin/hdiutil", ["detach", "-force", mount.path]) }
        }
        guard let entries = try? fileManager.contentsOfDirectory(at: mount, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return .failure(.invalidPackage(RingLocalization.text(.installerImageUnreadable)))
        }
        let apps = entries.filter { $0.pathExtension == "app" }
        guard apps.count == 1, let source = apps.first else {
            return .failure(.invalidPackage(RingLocalization.format(.installerAppCountMismatch, apps.count)))
        }
        let values = try? source.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard values?.isSymbolicLink != true else {
            return .failure(.invalidPackage(RingLocalization.text(.installerAppIsSymlink)))
        }
        let destination = staging.appendingPathComponent(source.lastPathComponent, isDirectory: true)
        try? fileManager.removeItem(at: destination)
        let copy = run("/usr/bin/ditto", [source.path, destination.path])
        guard copy.status == 0 else {
            return .failure(.installFailed(RingLocalization.format(.installerCopyFromImageFailed, copy.output)))
        }
        return .success(Prepared(app: destination, facts: facts(ofApp: destination), staging: staging))
    }

    static func facts(ofApp app: URL) -> PackageFacts {
        let info = BundleOnDisk.info(of: app)
        let executableName = (info?["CFBundleExecutable"] as? String) ?? "Ring"
        let executable = app.appendingPathComponent("Contents/MacOS/\(executableName)")
        let hasExecutable = FileManager.default.isExecutableFile(atPath: executable.path)
        var architectures: [String] = []
        if hasExecutable {
            let lipo = run("/usr/bin/lipo", ["-archs", executable.path])
            architectures = lipo.output.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
        }
        let signature = run("/usr/bin/codesign", ["--verify", "--strict", app.path])
        let license = app.appendingPathComponent("Contents/Resources/LICENSE")
        return PackageFacts(bundleIdentifier: info?["CFBundleIdentifier"] as? String,
                            shortVersion: info?["CFBundleShortVersionString"] as? String,
                            minimumSystemVersion: info?["LSMinimumSystemVersion"] as? String,
                            architectures: architectures,
                            hasMainExecutable: hasExecutable,
                            hasLicense: FileManager.default.fileExists(atPath: license.path),
                            signatureValid: signature.status == 0)
    }

    /// The helper that performs the swap after this process quits.
    ///
    /// 1. Wait for the pid; if it is still alive when the wait runs out, replace nothing.
    /// 2. Back the old bundle up (a name that has never been used), move the staged new one in,
    ///    verify its signature.
    /// 3. Launch it. A non-zero launch, or a process that appears and then disappears inside the
    ///    confirmation window, means the new app is not usable: put the backup back, launch it
    ///    again, and say exactly whether that worked.
    /// Every outcome is written to the result file and, when it is not a success, shown with the
    /// system dialog, because by then Ring itself is gone.
    static func helperScript() -> String {
        UpdateHelperScript.script()
    }

    /// Starts the helper. With `waitForExit` false the caller quits right away and the helper owns
    /// the rest; its outcome is then found in the result file and, for a failure, in the system
    /// dialog the helper shows.
    static func install(prepared: Prepared,
                        target: URL,
                        launchedFrom: BundleIdentity?,
                        runningPID: pid_t,
                        launchCommand: String = "/usr/bin/open",
                        reporting: Reporting? = nil,
                        waitForExit: Bool = false,
                        waitTicks: Int = 600,
                        confirmTicks: Int = 20) -> Result<Void, UpdateFailure> {
        // The target must be proven to be the bundle this process started from before any policy
        // decision or private key is involved. A path that holds a different bundle now was
        // replaced or rebuilt under the running copy, and swapping it would write over a version
        // nobody chose. Read from disk: a Bundle object would answer with the bytes it cached.
        if let failure = UpdateTargetCheck.failure(launched: launchedFrom,
                                                   current: BundleIdentity(app: target)) {
            return .failure(failure)
        }
        let fileManager = FileManager.default
        let parent = target.deletingLastPathComponent()
        guard target.pathExtension == "app" else {
            return .failure(.invalidPackage(RingLocalization.format(.installerNotAppBundle, target.path)))
        }
        let targetValues = try? target.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        guard targetValues?.isSymbolicLink != true else {
            return .failure(.targetNotWritable(RingLocalization.format(.installerTargetIsSymlink, target.path)))
        }
        guard fileManager.isWritableFile(atPath: parent.path) else {
            return .failure(.targetNotWritable(parent.path))
        }

        let stage = parent.appendingPathComponent(".ring-update-\(UUID().uuidString.prefix(8))", isDirectory: true)
        do {
            try fileManager.createDirectory(at: stage, withIntermediateDirectories: false)
        } catch {
            return .failure(.installFailed(RingLocalization.format(.installerStageCreateFailed, error.localizedDescription)))
        }
        func discardStage() { try? fileManager.removeItem(at: stage) }

        let stagedApp = stage.appendingPathComponent("Ring.app", isDirectory: true)
        let copy = run("/usr/bin/ditto", [prepared.app.path, stagedApp.path])
        guard copy.status == 0 else {
            discardStage()
            return .failure(.installFailed(RingLocalization.format(.installerStageCopyFailed, copy.output)))
        }
        let verify = run("/usr/bin/codesign", ["--verify", "--strict", stagedApp.path])
        guard verify.status == 0 else {
            discardStage()
            return .failure(.installFailed(RingLocalization.format(.installerStageVerifyFailed, verify.output)))
        }

        // Compare the target against the launch snapshot again, immediately before
        // preparing the helper. Refuse if either executable or plist has changed.
        if let failure = UpdateTargetCheck.failure(launched: launchedFrom,
                                                   current: BundleIdentity(app: target)) {
            discardStage()
            return .failure(failure)
        }
        // The helper also verifies both file stamps immediately before replacement.
        guard let targetBaseline = BundleOnDisk.helperBaseline(of: target),
              let stagedBaseline = BundleOnDisk.helperBaseline(of: stagedApp) else {
            discardStage()
            return .failure(.installFailed(RingLocalization.text(.installerIdentityUnverified)))
        }

        let previousVersion = BundleOnDisk.string("CFBundleShortVersionString", of: target) ?? "old"
        let backupName = "\(target.lastPathComponent).pre-\(previousVersion)"
        var backup = parent.appendingPathComponent(backupName, isDirectory: true)
        if fileManager.fileExists(atPath: backup.path) {
            backup = parent.appendingPathComponent("\(backupName)-\(UUID().uuidString.prefix(8))", isDirectory: true)
        }
        guard !fileManager.fileExists(atPath: backup.path) else {
            discardStage()
            return .failure(.installFailed(RingLocalization.format(.installerBackupNameFailed, backup.path)))
        }

        let script = stage.appendingPathComponent("install.sh")
        do {
            try helperScript().write(to: script, atomically: true, encoding: .utf8)
            try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        } catch {
            discardStage()
            return .failure(.installFailed(RingLocalization.format(.installerScriptPrepareFailed, error.localizedDescription)))
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path, target.path, stagedApp.path, backup.path,
                             String(runningPID), launchCommand,
                             String(waitTicks), String(confirmTicks), stage.path,
                             reporting?.resultFile.path ?? "",
                             reporting?.notifyScript?.path ?? "",
                             BundleOnDisk.executable(of: target).path, targetBaseline,
                             BundleOnDisk.executable(of: stagedApp).path, stagedBaseline]
        let pipe = Pipe()
        if waitForExit {
            process.standardOutput = pipe
            process.standardError = pipe
        } else {
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
        }
        do {
            try process.run()
        } catch {
            discardStage()
            return .failure(.installFailed(RingLocalization.format(.installerScriptLaunchFailed, error.localizedDescription)))
        }

        guard waitForExit else { return .success(()) }
        process.waitUntilExit()
        let status = process.terminationStatus
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        if fileManager.fileExists(atPath: stage.path) { discardStage() }
        switch status {
        case 0:
            return .success(())
        case 4:
            return .failure(.installFailed(RingLocalization.text(.installerStillRunning)))
        case 7:
            return .failure(.targetChanged(RingLocalization.text(.updateTargetReplacedOnDisk)))
        default:
            return .failure(.installFailed(RingLocalization.format(.installerIncomplete, lastLine(of: output))))
        }
    }

    static func lastLine(of output: String) -> String {
        let lines = output.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        return lines.last ?? RingLocalization.text(.installerNoOutput)
    }

    /// The outcome a finished install left behind: "installed" or the failure kind, plus the words
    /// the helper showed. A later version of Ring can read this; the dialog covers the versions
    /// that predate it.
    static func lastResult(at file: URL) -> (outcome: String, message: String)? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count >= 1, !lines[0].isEmpty else { return nil }
        return (lines[0], lines.count > 1 ? lines[1] : "")
    }
}
