import Foundation

/// HTTP status code filter used when streaming webpage HTML and favicon payloads.
public enum BoundedHTTPResponsePolicy: Sendable, Equatable {
    public static func isAcceptableStatusCode(_ statusCode: Int) -> Bool {
        (200..<400).contains(statusCode)
    }
}

/// Chunk-oriented bounded byte accumulator that truncates at `maxBytes` and signals
/// the stream owner to cancel immediately once the prefix limit is reached.
public struct BoundedByteBuffer: Sendable, Equatable {
    public let maxBytes: Int
    public private(set) var data: Data
    public private(set) var reachedLimit: Bool

    public init(maxBytes: Int) {
        self.maxBytes = max(0, maxBytes)
        self.data = Data()
        if self.maxBytes > 0 {
            self.data.reserveCapacity(min(self.maxBytes, 32 * 1024))
        }
        self.reachedLimit = false
    }

    /// Appends `chunk`, truncating to `maxBytes` if needed.
    /// Returns `true` once `maxBytes` has been reached so the caller can cancel the underlying task.
    @discardableResult
    public mutating func append(_ chunk: Data) -> Bool {
        guard !reachedLimit else { return true }
        guard maxBytes > 0 else {
            reachedLimit = true
            return true
        }
        guard !chunk.isEmpty else { return false }

        let remaining = maxBytes - data.count
        if chunk.count >= remaining {
            data.append(chunk.prefix(remaining))
            reachedLimit = true
            return true
        }
        data.append(chunk)
        return false
    }
}
