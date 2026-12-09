import Foundation

/// Thread-safe single-shot gate ensuring an external completion callback runs at most once
/// and always outside the internal lock to avoid lock-order inversions or reentrancy deadlocks.
/// `lock` guards `completed`.
public final class SingleShotCompletionGate: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false

    public init() {}

    /// Claims the one-time completion slot. Returns `true` only on the first call.
    public func claim() -> Bool {
        lock.lock()
        if completed {
            lock.unlock()
            return false
        }
        completed = true
        lock.unlock()
        return true
    }

    public var hasCompleted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return completed
    }
}

/// Thread-safe lifecycle coordinator for a single in-flight operation handle (such as an active
/// update download). Eliminates attach-after-finish stale-handle retention, clears handles on
/// every terminal path (success or failure), and always invokes cancellation outside the lock.
/// `lock` guards `state`.
public final class DownloadHandleLifecycle<Handle: Sendable>: @unchecked Sendable {
    private enum State {
        case pending
        case active(Handle)
        case finished
        case cancelled
    }

    private let lock = NSLock()
    private let cancelHandle: @Sendable (Handle) -> Void
    private var state: State = .pending

    public init(cancel: @escaping @Sendable (Handle) -> Void) {
        self.cancelHandle = cancel
    }

    /// Attaches a newly created handle. If the operation already finished, the handle is dropped
    /// immediately; if cancellation was already requested, the handle is cancelled outside the lock.
    @discardableResult
    public func attach(_ handle: Handle?) -> Bool {
        guard let handle else {
            finish()
            return false
        }

        var shouldCancelImmediately = false
        var attached = false

        lock.lock()
        switch state {
        case .pending, .active:
            state = .active(handle)
            attached = true
        case .finished:
            attached = false
        case .cancelled:
            shouldCancelImmediately = true
            attached = false
        }
        lock.unlock()

        if shouldCancelImmediately {
            cancelHandle(handle)
        }
        return attached
    }

    /// Marks the operation finished (on success or any failure path) and releases any stored handle.
    public func finish() {
        lock.lock()
        switch state {
        case .pending, .active:
            state = .finished
        case .finished, .cancelled:
            break
        }
        lock.unlock()
    }

    /// Cancels the operation if not already finished. Always invokes the cancel closure outside the lock.
    public func cancel() {
        var handleToCancel: Handle?

        lock.lock()
        switch state {
        case .pending:
            state = .cancelled
        case .active(let handle):
            state = .cancelled
            handleToCancel = handle
        case .finished, .cancelled:
            break
        }
        lock.unlock()

        if let handleToCancel {
            cancelHandle(handleToCancel)
        }
    }

    public var hasActiveHandle: Bool {
        lock.lock()
        defer { lock.unlock() }
        if case .active = state {
            return true
        }
        return false
    }
}
