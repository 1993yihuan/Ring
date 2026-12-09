import AppKit
import CoreGraphics
import Foundation
import RingCore

/// Passive global modifier sampler for whichever double tap is configured: the two physical
/// Option keys by default, the two Command keys when that is chosen. No keyboard event tap,
/// no input monitoring permission and no accessibility permission.
@MainActor
final class OptionPollingMonitor {
    enum Health: Equatable { case stopped, running, unavailable }

    private(set) var health: Health = .stopped
    var onHealthChange: ((Health) -> Void)?
    var diagnosticFile: URL?
    var forwardsPointerMoves = false {
        didSet {
            guard forwardsPointerMoves != oldValue else { return }
            if forwardsPointerMoves {
                schedule.noteActivity(at: ProcessInfo.processInfo.systemUptime)
            }
            syncTimerCadence(anyKeyDown: false, now: ProcessInfo.processInfo.systemUptime)
        }
    }
    var onEvent: ((InputEvent, CGPoint) -> Void)?
    var onMouseDown: ((CGPoint?) -> Void)?
    var onPointerMove: ((CGPoint) -> Void)?
    var onTick: ((TimeInterval) -> Void)?
    /// The custom combination whose two keys are being held right now. Non-nil only while a
    /// session (or the tail of one) needs it, so Ring reads the keyboard only then.
    var combinationProbe: HotKeyCombination? {
        didSet {
            guard combinationProbe != oldValue else { return }
            reportedCombination = false
            syncTimerCadence(anyKeyDown: false, now: ProcessInfo.processInfo.systemUptime)
        }
    }
    /// One hardware sample of that combination: true while the modifier and the key are both down.
    var onCombinationSample: ((Bool) -> Void)?
    /// What the double tap watches. `nil` while a registered combination is the trigger: the
    /// timer pauses while idle and wakes at 120Hz only while `combinationProbe` or pointer moves run.
    public var tapKey: TapKey? = .option {
        didSet {
            guard tapKey != oldValue else { return }
            // A new target starts from a fresh baseline, so a key already held cannot count.
            pollState.reset()
            schedule.reset()
            syncTimerCadence(anyKeyDown: false, now: ProcessInfo.processInfo.systemUptime)
        }
    }
    private var timer: Timer?
    private var mouseMonitor: Any?
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var isStarted = false
    private var rateMode: PollingRateMode?
    private var schedule = OptionPollingSchedule()
    private var pollState = PollingOptionState()
    private var lastPointer: CGPoint?
    private var lastTickTime: TimeInterval = 0
    private var reportedAmbiguous = false
    private var reportedSide = false
    private var reportedCombination = false
    private let logWriter = DiagnosticLogWriter()

    private var hasFlagsMonitor: Bool { globalFlagsMonitor != nil }
    var isRunning: Bool { isStarted && mouseMonitor != nil && health == .running }

    func start() -> Bool {
        stop()
        pollState.reset()
        if let baseline = sample() {
            _ = pollState.consume(baseline) // Baseline, never an invented key press.
        }
        lastPointer = NSEvent.mouseLocation
        lastTickTime = ProcessInfo.processInfo.systemUptime
        reportedAmbiguous = false
        reportedSide = false

        // Mouse only; the overlay handles clicks delivered to Ring itself.
        guard let mouse = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown],
            handler: { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.onMouseDown?(NSEvent.mouseLocation)
                }
            }
        ) else {
            record("mouse monitor unavailable")
            setHealth(.unavailable)
            return false
        }
        mouseMonitor = mouse
        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: .flagsChanged,
            handler: { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleFlagsChanged()
                }
            }
        )
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(
            matching: .flagsChanged,
            handler: { [weak self] event in
                MainActor.assumeIsolated {
                    self?.handleFlagsChanged()
                }
                return event
            }
        )
        if globalFlagsMonitor == nil {
            record("flags monitor unavailable; falling back to 60Hz idle polling")
        }
        isStarted = true
        schedule.reset()
        rateMode = nil
        syncTimerCadence(anyKeyDown: false, now: lastTickTime)
        setHealth(.running)
        record("polling started")
        return true
    }

    func stop() {
        isStarted = false
        rateMode = nil
        schedule.reset()
        timer?.invalidate()
        timer = nil
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        if let globalFlagsMonitor { NSEvent.removeMonitor(globalFlagsMonitor) }
        globalFlagsMonitor = nil
        if let localFlagsMonitor { NSEvent.removeMonitor(localFlagsMonitor) }
        localFlagsMonitor = nil
        pollState.reset()
        lastPointer = nil
        setHealth(.stopped)
    }

    private func handleFlagsChanged() {
        guard isStarted, tapKey != nil else { return }
        let resumingFromPause = (rateMode == .paused)
        if !resumingFromPause {
            schedule.noteActivity(at: ProcessInfo.processInfo.systemUptime)
        }
        poll(resumingFromPause: resumingFromPause)
    }

    private func syncTimerCadence(anyKeyDown: Bool, now: TimeInterval) {
        guard isStarted else { return }
        let nextMode = schedule.mode(hasTapKey: tapKey != nil,
                                     hasCombinationProbe: combinationProbe != nil,
                                     forwardsPointerMoves: forwardsPointerMoves,
                                     anyKeyDown: anyKeyDown,
                                     now: now,
                                     hasFlagsMonitor: hasFlagsMonitor)
        guard nextMode != rateMode else { return }
        if rateMode == .active, nextMode == .paused {
            lastTickTime = now
            onTick?(now)
        }
        rateMode = nextMode
        timer?.invalidate()
        timer = nil
        guard let interval = nextMode.interval else { return }
        let newTimer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.poll()
            }
        }
        newTimer.tolerance = nextMode.tolerance
        RunLoop.main.add(newTimer, forMode: .common)
        self.timer = newTimer
    }

    private func setHealth(_ next: Health) {
        guard health != next else { return }
        health = next
        onHealthChange?(next)
    }

    /// Diagnostics contain listener status only, never typed characters or key codes.
    private func record(_ message: String) {
        guard let diagnosticFile else { return }
        logWriter.append(message: message, timestamp: Date(), to: diagnosticFile)
    }

    /// `nil` when the double tap is not the trigger, so no sample can be read as a press.
    private func sample() -> OptionPollSnapshot? {
        guard let tapKey else { return nil }
        let flags = NSEvent.modifierFlags
        let state = CGEventSourceStateID.combinedSessionState
        let aggregate = flags.contains(tapKey == .option ? .option : .command)
        // Any other modifier is an interruption, and so is any other key going down.
        let foreign: NSEvent.ModifierFlags = tapKey == .option
            ? [.shift, .control, .command]
            : [.shift, .control, .option]
        return OptionPollSnapshot(
            leftDown: CGEventSource.keyState(state, key: tapKey.leftKeyCode),
            rightDown: CGEventSource.keyState(state, key: tapKey.rightKeyCode),
            aggregateFlag: aggregate,
            otherModifiers: !flags.intersection(foreign).isEmpty,
            keyDownCount: UInt64(CGEventSource.counterForEventType(state, eventType: .keyDown))
        )
    }

    private func poll(resumingFromPause: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        var events: [InputEvent] = []
        var anyKeyDown = false
        if let snapshot = sample() {
            anyKeyDown = snapshot.anyDown
            if snapshot.isAmbiguous && !reportedAmbiguous {
                reportedAmbiguous = true
                record("modifier side unavailable or flags disagree; suppressed")
            }
            if snapshot.side != nil && !reportedSide {
                reportedSide = true
                record("modifier side observed (no key contents collected)")
            }
            events = pollState.consume(snapshot, resumingFromPause: resumingFromPause)
            if anyKeyDown || !events.isEmpty {
                schedule.noteActivity(at: now)
            }
        }
        if let probe = combinationProbe {
            // The keyboard is only read while a hold session is open: the same passive state
            // query the double tap uses, never a listener.
            let state = CGEventSourceStateID.combinedSessionState
            let held = CombinationHold.isHeld(keyState: CGEventSource.keyState(state, key: probe.keyCode),
                                              modifier: probe.modifier,
                                              flags: NSEvent.modifierFlags)
            if !held && !reportedCombination {
                reportedCombination = true
                record("combination session sample: a key is up")
            }
            onCombinationSample?(held)
        }
        let forwardMoves = forwardsPointerMoves
        if !events.isEmpty || forwardMoves {
            // This position is sampled, not atomic with the physical key release.
            let pointer = NSEvent.mouseLocation
            for event in events { onEvent?(event, pointer) }
            if forwardMoves && pointer != lastPointer { onPointerMove?(pointer) }
            lastPointer = pointer
        }
        if now - lastTickTime >= 0.1 {
            lastTickTime = now
            onTick?(now)
        }
        syncTimerCadence(anyKeyDown: anyKeyDown, now: now)
    }
}

extension OptionPollingMonitor: @preconcurrency TapKeySink {
    /// A sleep, a new binding or a session change starts over: the next sample is a baseline.
    public func resetSamplingBaseline() {
        pollState.reset()
        schedule.reset()
        syncTimerCadence(anyKeyDown: false, now: ProcessInfo.processInfo.systemUptime)
    }

    /// The probe needs a running timer; without it no sample could ever arrive.
    public var canSampleKeys: Bool { isRunning }
}

/// Queue-confined asynchronous diagnostic log writer that reuses a single `ISO8601DateFormatter`
/// and keeps `listen-diagnostics.log` bounded to `BoundedLogFilePolicy.defaultMaxBytes`.
private final class DiagnosticLogWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.jusda.ring.diagnostics-log", qos: .utility)
    private let formatter = ISO8601DateFormatter()

    func append(message: String, timestamp: Date, to fileURL: URL) {
        queue.async { [self] in
            let line = self.formatter.string(from: timestamp) + " polling " + message + "\n"
            let lineData = Data(line.utf8)
            let fileManager = FileManager.default
            let directory = fileURL.deletingLastPathComponent()
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

            let currentSize = (try? fileManager.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber)?.intValue ?? 0
            if currentSize + lineData.count > BoundedLogFilePolicy.defaultMaxBytes {
                var combined = (try? Data(contentsOf: fileURL)) ?? Data()
                combined.append(lineData)
                let trimmed = BoundedLogFilePolicy.trimmedTail(
                    from: combined,
                    maxBytes: BoundedLogFilePolicy.defaultMaxBytes
                )
                try? trimmed.write(to: fileURL, options: .atomic)
                return
            }

            if let handle = try? FileHandle(forWritingTo: fileURL) {
                handle.seekToEndOfFile()
                handle.write(lineData)
                try? handle.close()
            } else {
                try? lineData.write(to: fileURL)
            }
        }
    }
}
