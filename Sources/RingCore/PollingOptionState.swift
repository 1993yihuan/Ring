import Foundation

/// A single sampled view of the two physical keys of one modifier (whichever the current
/// double tap watches). Hardware side readings and AppKit's aggregate flag must agree before
/// we generate an input event.
public struct OptionPollSnapshot: Sendable, Equatable {
    public var leftDown: Bool
    public var rightDown: Bool
    /// The aggregate modifier flag of that same modifier, never of another one.
    public var aggregateFlag: Bool
    public var otherModifiers: Bool
    public var keyDownCount: UInt64

    public init(leftDown: Bool, rightDown: Bool, aggregateFlag: Bool,
                otherModifiers: Bool = false, keyDownCount: UInt64 = 0) {
        self.leftDown = leftDown
        self.rightDown = rightDown
        self.aggregateFlag = aggregateFlag
        self.otherModifiers = otherModifiers
        self.keyDownCount = keyDownCount
    }

    public var anyDown: Bool { leftDown || rightDown || aggregateFlag }

    /// A side-less aggregate press, conflicting reads, or two sides held is
    /// deliberately unknown. Never quietly convert it into a valid double tap.
    public var isAmbiguous: Bool {
        leftDown && rightDown || aggregateFlag != (leftDown || rightDown)
    }

    public var side: OptionSide? {
        guard !isAmbiguous, aggregateFlag else { return nil }
        return leftDown ? .left : .right
    }
}

/// Conservatively converts sampled state transitions into the exact input
/// events that Ring's existing recognizer already understands. It deliberately
/// never invents missed edges or a side when the OS reports inconsistent state.
public struct PollingOptionState: Sendable {
    private var previous: OptionPollSnapshot?
    private var blockedUntilRelease = false
    private var reportedInterference = false

    public init() {}

    public mutating func reset() {
        previous = nil
        blockedUntilRelease = false
        reportedInterference = false
    }

    public mutating func consume(_ current: OptionPollSnapshot,
                                 resumingFromPause: Bool = false) -> [InputEvent] {
        defer { previous = current }
        guard let previous else {
            // Starting a listener while a key is held must not create a press.
            blockedUntilRelease = current.anyDown
            return []
        }

        // While paused (0Hz), unrelated modifier transitions (e.g. Shift, Cmd, Ctrl, Fn, CapsLock)
        // when the watched tap key is neither previously nor currently down only sync the
        // baseline without raising `.interference` or waking the 120Hz timer.
        if resumingFromPause && !previous.anyDown && !current.anyDown {
            blockedUntilRelease = false
            reportedInterference = false
            return []
        }

        // While the monitor was paused (0Hz), ordinary typing incremented `keyDownCount`.
        // Ignore that stale delta on the wakeup frame when no modifier was held before pause.
        let keyDownChanged = (resumingFromPause && !previous.anyDown)
            ? false
            : (current.keyDownCount != previous.keyDownCount)
        let interference = keyDownChanged
            || current.otherModifiers || previous.otherModifiers
            || current.isAmbiguous || previous.isAmbiguous
        if interference {
            blockedUntilRelease = current.anyDown
            // A held modifier must not repeat cancellations 120 times per second.
            guard !reportedInterference else { return [] }
            reportedInterference = true
            return [.interference]
        }
        reportedInterference = false

        if blockedUntilRelease {
            if !current.anyDown { blockedUntilRelease = false }
            return []
        }

        guard previous.side != current.side else { return [] }
        if let old = previous.side {
            if current.side != nil {
                blockedUntilRelease = true
                return [.interference] // Left and right must not exchange mid-press.
            }
            return [.optionUp(old)]
        }
        if let new = current.side { return [.optionDown(new)] }
        return []
    }
}


/// Adaptive sampling cadence for `OptionPollingMonitor` so idle states avoid unnecessary
/// 120Hz main-runloop wakeups while keeping full 120Hz responsiveness once any key or ring
/// gesture begins.
public enum PollingRateMode: Equatable, Sendable {
    /// Custom combination mode with no active hold session and no ring open: no timer needed.
    case paused
    /// Double-tap armed and idle: 60Hz with slight coalescing tolerance.
    case idle
    /// Active key gesture, ring visible with pointer tracking, or combination probe: full 120Hz.
    case active

    public var interval: TimeInterval? {
        switch self {
        case .paused: return nil
        case .idle: return 1.0 / 60.0
        case .active: return 1.0 / 120.0
        }
    }

    public var tolerance: TimeInterval {
        switch self {
        case .paused: return 0
        case .idle: return 0.002
        case .active: return 0
        }
    }
}

/// Pure cadence selector for `OptionPollingMonitor`.
public struct OptionPollingSchedule: Sendable {
    /// Covers `maxHoldDuration` (0.4s) + `maxGapBetweenTaps` (0.35s) once a tap begins.
    public static let activeTailDuration: TimeInterval = 0.6

    public private(set) var highRateUntil: TimeInterval = 0

    public init() {}

    public mutating func reset() {
        highRateUntil = 0
    }

    public mutating func noteActivity(at now: TimeInterval) {
        let target = now + Self.activeTailDuration
        if target > highRateUntil {
            highRateUntil = target
        }
    }

    public func mode(hasTapKey: Bool,
                     hasCombinationProbe: Bool,
                     forwardsPointerMoves: Bool,
                     anyKeyDown: Bool,
                     now: TimeInterval,
                     hasFlagsMonitor: Bool = false) -> PollingRateMode {
        if hasCombinationProbe || forwardsPointerMoves || anyKeyDown || now < highRateUntil {
            return .active
        }
        guard hasTapKey else { return .paused }
        return hasFlagsMonitor ? .paused : .idle
    }
}

/// Pure size-bound policy for `listen-diagnostics.log` so long-running sessions keep only
/// the most recent tail when a log grows past `maxBytes`.
public enum BoundedLogFilePolicy {
    public static let defaultMaxBytes = 256 * 1024

    public static func trimmedTail(from data: Data,
                                 maxBytes: Int = defaultMaxBytes,
                                 keepBytes: Int? = nil) -> Data {
        guard maxBytes > 0, data.count > maxBytes else {
            return data
        }
        let targetKeep = min(max(keepBytes ?? (maxBytes / 2), 1), maxBytes)
        let rawStart = data.index(data.endIndex, offsetBy: -targetKeep)
        if let newlineIndex = data[rawStart..<data.endIndex].firstIndex(of: 0x0A) {
            let nextIndex = data.index(after: newlineIndex)
            if nextIndex < data.endIndex {
                return Data(data[nextIndex..<data.endIndex])
            }
        }
        return Data(data[rawStart..<data.endIndex])
    }
}
