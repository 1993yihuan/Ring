import CoreAudio
import Darwin
import Foundation
import RingCore

enum ShortcutScanError: Error, Equatable {
    case failed(String)

    var message: String {
        switch self {
        case .failed(let message):
            return message
        }
    }
}

/// Executes permission-free macOS system actions and Apple Shortcuts in the background
/// without triggering Accessibility, Input Monitoring, or Automation permission prompts.
enum SystemActionRunner {
    private static let shortcutsExecutablePath = "/usr/bin/shortcuts"
    private static let screencaptureExecutablePath = "/usr/sbin/screencapture"
    private static let pmsetExecutablePath = "/usr/bin/pmset"
    private static let skyLightFrameworkPath = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"

    private static let workerQueue = DispatchQueue(label: "com.jusda.ring.system-action-runner",
                                                   qos: .userInitiated,
                                                   attributes: .concurrent)

    private struct ProcessResult {
        let exitCode: Int32
        let stdout: String
        let stderr: String
        let timedOut: Bool
    }

    private final class DataBox: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func set(_ newData: Data) {
            lock.lock()
            data = newData
            lock.unlock()
        }

        func get() -> Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }

    // MARK: - Apple Shortcuts Scanning & Execution

    static func scanShortcuts(completion: @escaping @MainActor @Sendable (Result<[AppleShortcutCandidate], ShortcutScanError>) -> Void) {
        workerQueue.async {
            let outcome = runShortcutListSync()
            Task { @MainActor in
                completion(outcome)
            }
        }
    }

    static func runShortcut(_ reference: ShortcutReference,
                            completion: @escaping @MainActor @Sendable (String?) -> Void) {
        workerQueue.async {
            let errorMessage = runShortcutSync(reference)
            Task { @MainActor in
                completion(errorMessage)
            }
        }
    }

    private static func runShortcutListSync() -> Result<[AppleShortcutCandidate], ShortcutScanError> {
        do {
            let result = try runProcessSync(executablePath: shortcutsExecutablePath,
                                            arguments: ["list", "--show-identifiers"],
                                            timeoutSeconds: 10)
            if result.timedOut {
                return .failure(.failed(RingLocalization.text(.shortcutScanTimedOut)))
            }
            guard result.exitCode == 0 else {
                let detail = failureDetail(from: result)
                return .failure(.failed(RingLocalization.format(.shortcutScanFailed, detail)))
            }
            return .success(AppleShortcutListParser.parse(result.stdout))
        } catch {
            return .failure(.failed(RingLocalization.format(.shortcutScanStartFailed, error.localizedDescription)))
        }
    }

    private static func runShortcutSync(_ reference: ShortcutReference) -> String? {
        let name = reference.shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            return SlotActionDispatchError.shortcutNotFound(reference.displayName).description
        }

        let identifier = reference.shortcutIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
        let primaryTarget = (identifier?.isEmpty == false) ? identifier! : name

        let primaryResult: ProcessResult
        do {
            primaryResult = try runProcessSync(executablePath: shortcutsExecutablePath,
                                               arguments: ["run", primaryTarget],
                                               timeoutSeconds: 60)
        } catch {
            return SlotActionDispatchError.shortcutFailed(reference.displayName, error.localizedDescription).description
        }

        if primaryResult.timedOut {
            return SlotActionDispatchError.shortcutFailed(reference.displayName, RingLocalization.text(.actionTimedOut)).description
        }
        if primaryResult.exitCode == 0 {
            return nil
        }

        let primaryDetail = failureDetail(from: primaryResult)
        guard case .success(let installed) = runShortcutListSync() else {
            return SlotActionDispatchError.shortcutFailed(reference.displayName, primaryDetail).description
        }

        if let identifier, !identifier.isEmpty {
            if installed.contains(where: { $0.identifier?.caseInsensitiveCompare(identifier) == .orderedSame }) {
                // Identifier still exists in Shortcuts: never re-run by name to avoid duplicating side effects.
                return SlotActionDispatchError.shortcutFailed(reference.displayName, primaryDetail).description
            }
            if installed.contains(where: { $0.name == name }) {
                do {
                    let retryResult = try runProcessSync(executablePath: shortcutsExecutablePath,
                                                         arguments: ["run", name],
                                                         timeoutSeconds: 60)
                    if retryResult.timedOut {
                        return SlotActionDispatchError.shortcutFailed(reference.displayName, RingLocalization.text(.actionTimedOut)).description
                    }
                    if retryResult.exitCode == 0 {
                        return nil
                    }
                    return SlotActionDispatchError.shortcutFailed(reference.displayName, failureDetail(from: retryResult)).description
                } catch {
                    return SlotActionDispatchError.shortcutFailed(reference.displayName, error.localizedDescription).description
                }
            }
            return SlotActionDispatchError.shortcutNotFound(name).description
        }

        if !installed.contains(where: { $0.name == name }) {
            return SlotActionDispatchError.shortcutNotFound(name).description
        }
        return SlotActionDispatchError.shortcutFailed(reference.displayName, primaryDetail).description
    }

    // MARK: - System Actions

    static func executeSystemAction(_ kind: SystemActionKind,
                                    completion: @escaping @MainActor @Sendable (String?) -> Void) {
        switch kind {
        case .lockScreen:
            // Production dispatch handles `.lockScreen` in `SlotActionDispatcher` via `ScreenLocking`
            // (two-stage private framework lock with display-sleep fallback).
            Task { @MainActor in
                completion(SlotActionDispatchError.lockScreenFailed(RingLocalization.text(.lockScreenGuard)).description)
            }
        case .screenshotArea:
            workerQueue.async {
                let errorMessage: String?
                do {
                    let result = try runProcessSync(executablePath: screencaptureExecutablePath,
                                                    arguments: ["-i", "-c"],
                                                    timeoutSeconds: nil)
                    if result.exitCode == 0 {
                        errorMessage = nil
                    } else {
                        let stderrText = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                        errorMessage = stderrText.isEmpty
                            ? nil
                            : SlotActionDispatchError.systemActionFailed(.screenshotArea, stderrText).description
                    }
                } catch {
                    errorMessage = SlotActionDispatchError.systemActionFailed(.screenshotArea, error.localizedDescription).description
                }
                Task { @MainActor in
                    completion(errorMessage)
                }
            }
        case .toggleAppearance:
            Task { @MainActor in
                completion(toggleAppearanceSync())
            }
        case .toggleMute:
            workerQueue.async {
                let errorMessage = toggleMuteSync()
                Task { @MainActor in
                    completion(errorMessage)
                }
            }
        case .displaySleep:
            runPmset(argument: "displaysleepnow", kind: .displaySleep, completion: completion)
        case .sleep:
            runPmset(argument: "sleepnow", kind: .sleep, completion: completion)
        }
    }

    private static func runPmset(argument: String,
                                 kind: SystemActionKind,
                                 completion: @escaping @MainActor @Sendable (String?) -> Void) {
        workerQueue.async {
            let errorMessage: String?
            do {
                let result = try runProcessSync(executablePath: pmsetExecutablePath,
                                                arguments: [argument],
                                                timeoutSeconds: 10)
                if result.timedOut {
                    errorMessage = SlotActionDispatchError.systemActionFailed(kind, RingLocalization.text(.actionTimedOut)).description
                } else if result.exitCode == 0 {
                    errorMessage = nil
                } else {
                    errorMessage = SlotActionDispatchError.systemActionFailed(kind, failureDetail(from: result)).description
                }
            } catch {
                errorMessage = SlotActionDispatchError.systemActionFailed(kind, error.localizedDescription).description
            }
            Task { @MainActor in
                completion(errorMessage)
            }
        }
    }

    private static func toggleAppearanceSync() -> String? {
        guard let handle = dlopen(skyLightFrameworkPath, RTLD_LAZY) else {
            return SlotActionDispatchError.systemActionFailed(.toggleAppearance, RingLocalization.text(.appearanceLoadFailed)).description
        }
        guard let getSymbol = dlsym(handle, "SLSGetAppearanceThemeLegacy"),
              let setSymbol = dlsym(handle, "SLSSetAppearanceThemeLegacy") else {
            dlclose(handle)
            return SlotActionDispatchError.systemActionFailed(.toggleAppearance, RingLocalization.text(.appearanceUnsupported)).description
        }
        typealias GetAppearanceFn = @convention(c) () -> CBool
        typealias SetAppearanceFn = @convention(c) (CBool) -> Void
        let getAppearance = unsafeBitCast(getSymbol, to: GetAppearanceFn.self)
        let setAppearance = unsafeBitCast(setSymbol, to: SetAppearanceFn.self)
        let isDark = getAppearance()
        setAppearance(!isDark)
        return nil
    }

    private static func toggleMuteSync() -> String? {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != kAudioObjectUnknown else {
            return SlotActionDispatchError.systemActionFailed(.toggleMute, RingLocalization.text(.audioNoDefaultOutput)).description
        }

        let candidates: [AudioObjectPropertyElement]
        if isMuteWritable(deviceID: deviceID, element: kAudioObjectPropertyElementMain) {
            candidates = [kAudioObjectPropertyElementMain]
        } else {
            let channels = [AudioObjectPropertyElement(1), AudioObjectPropertyElement(2)].filter {
                isMuteWritable(deviceID: deviceID, element: $0)
            }
            candidates = channels
        }

        guard let primaryElement = candidates.first else {
            return SlotActionDispatchError.systemActionFailed(.toggleMute, RingLocalization.text(.audioMuteUnsupported)).description
        }

        var currentMuted: UInt32 = 0
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        var readAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: primaryElement
        )
        let readStatus = AudioObjectGetPropertyData(deviceID, &readAddress, 0, nil, &muteSize, &currentMuted)
        guard readStatus == noErr else {
            return SlotActionDispatchError.systemActionFailed(.toggleMute, RingLocalization.format(.audioReadMuteFailed, readStatus)).description
        }

        var nextMuted: UInt32 = currentMuted == 0 ? 1 : 0
        var wroteAtLeastOne = false
        for element in candidates {
            var writeAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: element
            )
            let writeStatus = AudioObjectSetPropertyData(
                deviceID,
                &writeAddress,
                0,
                nil,
                UInt32(MemoryLayout<UInt32>.size),
                &nextMuted
            )
            if writeStatus == noErr {
                wroteAtLeastOne = true
            }
        }

        if wroteAtLeastOne {
            return nil
        }
        return SlotActionDispatchError.systemActionFailed(.toggleMute, RingLocalization.text(.audioWriteMuteFailed)).description
    }

    private static func isMuteWritable(deviceID: AudioDeviceID, element: AudioObjectPropertyElement) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: element
        )
        guard AudioObjectHasProperty(deviceID, &address) else {
            return false
        }
        var isSettable = DarwinBoolean(false)
        let status = AudioObjectIsPropertySettable(deviceID, &address, &isSettable)
        return status == noErr && isSettable.boolValue
    }

    // MARK: - Subprocess Helper (Non-blocking Pipe Reads & Timeout Guard)

    private static func runProcessSync(executablePath: String,
                                       arguments: [String],
                                       timeoutSeconds: TimeInterval?) throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let terminationSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            terminationSemaphore.signal()
        }

        try process.run()

        let stdoutBox = DataBox()
        let stderrBox = DataBox()
        let readGroup = DispatchGroup()

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stdoutBox.set(readAvailableDataSafely(from: stdoutPipe.fileHandleForReading))
            readGroup.leave()
        }

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrBox.set(readAvailableDataSafely(from: stderrPipe.fileHandleForReading))
            readGroup.leave()
        }

        var timedOut = false
        if let timeoutSeconds {
            let waitResult = terminationSemaphore.wait(timeout: .now() + timeoutSeconds)
            if waitResult == .timedOut {
                timedOut = true
                process.terminate()
                if terminationSemaphore.wait(timeout: .now() + 2.0) == .timedOut {
                    kill(process.processIdentifier, SIGKILL)
                    _ = terminationSemaphore.wait(timeout: .now() + 1.0)
                }
                // Force EOF on inherited grandchild descriptors so reader threads exit cleanly.
                try? stdoutPipe.fileHandleForReading.close()
                try? stderrPipe.fileHandleForReading.close()
            }
        } else {
            terminationSemaphore.wait()
        }

        _ = readGroup.wait(timeout: .now() + 2.0)

        let stdout = String(data: stdoutBox.get(), encoding: .utf8) ?? ""
        let stderr = String(data: stderrBox.get(), encoding: .utf8) ?? ""
        return ProcessResult(exitCode: process.terminationStatus,
                             stdout: stdout,
                             stderr: stderr,
                             timedOut: timedOut)
    }

    private static func readAvailableDataSafely(from handle: FileHandle) -> Data {
        var collected = Data()
        while let chunk = try? handle.read(upToCount: 8192), !chunk.isEmpty {
            collected.append(chunk)
        }
        return collected
    }

    private static func failureDetail(from result: ProcessResult) -> String {
        let err = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if !err.isEmpty { return err }
        let out = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if !out.isEmpty { return out }
        return RingLocalization.format(.processExitCode, result.exitCode)
    }
}
