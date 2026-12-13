import Foundation

/// Normalized application notification badge parsed at the LaunchServices boundary.
public enum SlotBadge: Sendable, Equatable, Hashable {
    case count(Int)
    case overflow
    case dot

    public static let maxDisplayedCount = 99

    /// Parses a raw LaunchServices `StatusLabel.label` value into a clean domain badge.
    /// Empty, whitespace-only, zero, and negative integer labels map to `nil`.
    public static func parse(rawLabel: String?) -> SlotBadge? {
        guard let rawLabel else { return nil }
        let trimmed = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let parsedInteger = parseInteger(trimmed) {
            switch parsedInteger {
            case .nonPositive:
                return nil
            case .positive(let value):
                return .count(value)
            case .integerOverflow:
                return .overflow
            }
        }

        if trimmed.hasSuffix("+") {
            let prefix = String(trimmed.dropLast())
            if !prefix.isEmpty, prefix.allSatisfy({ $0.isASCII && $0.isNumber }) {
                if let value = Int(prefix) {
                    if value >= maxDisplayedCount {
                        return .overflow
                    }
                    return value > 0 ? .count(value) : nil
                }
                return .overflow
            }
        }

        return .dot
    }

    /// Aggregates child badges inside a folder slot:
    /// - Any `.overflow` or summed count > 99 resolves to `.overflow` (`99+`).
    /// - Otherwise any positive count sums into `.count(total)`.
    /// - Otherwise any `.dot` resolves to `.dot`.
    public static func aggregate<S: Sequence>(_ badges: S) -> SlotBadge? where S.Element == SlotBadge {
        var total = 0
        var hasCount = false
        var hasOverflow = false
        var hasDot = false

        for badge in badges {
            switch badge {
            case .count(let value):
                guard value > 0 else { continue }
                hasCount = true
                if value > maxDisplayedCount || total > maxDisplayedCount - value {
                    hasOverflow = true
                } else {
                    total += value
                }
            case .overflow:
                hasOverflow = true
            case .dot:
                hasDot = true
            }
        }

        if hasOverflow {
            return .overflow
        }
        if hasCount {
            return .count(total)
        }
        if hasDot {
            return .dot
        }
        return nil
    }

    /// Formatted badge text for rendering, or `nil` when rendered as a solid red dot.
    public var displayText: String? {
        switch self {
        case .count(let value):
            guard value > 0 else { return nil }
            return value > Self.maxDisplayedCount ? "99+" : "\(value)"
        case .overflow:
            return "99+"
        case .dot:
            return nil
        }
    }

    public var isDot: Bool {
        if case .dot = self { return true }
        return false
    }

    private enum IntegerParseResult {
        case nonPositive
        case positive(Int)
        case integerOverflow
    }

    private static func parseInteger(_ text: String) -> IntegerParseResult? {
        if text.hasPrefix("-") {
            let digits = text.dropFirst()
            guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else {
                return nil
            }
            return .nonPositive
        }
        guard text.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        guard let value = Int(text) else {
            return .integerOverflow
        }
        return value > 0 ? .positive(value) : .nonPositive
    }
}

/// Snapshot entry representing a single running application with an active badge.
public struct RunningAppBadgeEntry: Sendable, Equatable {
    public let bundleIdentifier: String?
    public let bundlePath: String?
    public let badge: SlotBadge

    public init(bundleIdentifier: String?, bundlePath: String?, badge: SlotBadge) {
        self.bundleIdentifier = SlotBadgeSnapshot.normalizedBundleIdentifier(bundleIdentifier)
        self.bundlePath = SlotBadgeSnapshot.normalizedBundlePath(bundlePath)
        self.badge = badge
    }
}

/// Immutable per-open snapshot of running-application badges for O(1) lookup and folder aggregation.
public struct SlotBadgeSnapshot: Sendable, Equatable {
    public static let empty = SlotBadgeSnapshot()

    private let badgesByBundleID: [String: SlotBadge]
    private let badgesByPath: [String: SlotBadge]

    public init(entries: [RunningAppBadgeEntry] = []) {
        var byBundleID: [String: [SlotBadge]] = [:]
        var byPath: [String: [SlotBadge]] = [:]
        for entry in entries {
            if let bundleID = entry.bundleIdentifier {
                byBundleID[bundleID, default: []].append(entry.badge)
            }
            if let path = entry.bundlePath {
                byPath[path, default: []].append(entry.badge)
            }
        }
        self.badgesByBundleID = byBundleID.compactMapValues { SlotBadge.aggregate($0) }
        self.badgesByPath = byPath.compactMapValues { SlotBadge.aggregate($0) }
    }

    public func badge(for app: AppReference) -> SlotBadge? {
        if let bundleID = Self.normalizedBundleIdentifier(app.bundleIdentifier),
           let matched = badgesByBundleID[bundleID] {
            return matched
        }
        if let path = Self.normalizedBundlePath(app.path),
           let matched = badgesByPath[path] {
            return matched
        }
        return nil
    }

    public func badge(for leafAction: LeafSlotAction) -> SlotBadge? {
        guard case .app(let app) = leafAction else { return nil }
        return badge(for: app)
    }

    public func badge(for slotAction: SlotAction) -> SlotBadge? {
        switch slotAction {
        case .app(let app):
            return badge(for: app)
        case .folder(let folder):
            return aggregatedBadge(for: folder)
        case .webURL, .file, .systemAction, .shortcut:
            return nil
        }
    }

    public func aggregatedBadge(for folder: SlotFolder) -> SlotBadge? {
        var seenBundleIDs = Set<String>()
        var seenPaths = Set<String>()
        var uniqueBadges: [SlotBadge] = []
        uniqueBadges.reserveCapacity(folder.items.count)

        for item in folder.items {
            guard case .app(let app) = item.action else { continue }
            let bundleID = Self.normalizedBundleIdentifier(app.bundleIdentifier)
            let path = Self.normalizedBundlePath(app.path)
            if let bundleID, seenBundleIDs.contains(bundleID) {
                continue
            }
            if let path, seenPaths.contains(path) {
                continue
            }
            if let bundleID {
                seenBundleIDs.insert(bundleID)
            }
            if let path {
                seenPaths.insert(path)
            }
            if let badge = badge(for: app) {
                uniqueBadges.append(badge)
            }
        }
        return SlotBadge.aggregate(uniqueBadges)
    }

    public static func normalizedBundleIdentifier(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed: String
        if let first = value.first, let last = value.last,
           first.isASCII, !first.isWhitespace,
           last.isASCII, !last.isWhitespace {
            trimmed = value
        } else {
            trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !trimmed.isEmpty else { return nil }
        return trimmed.lowercased()
    }

    public static func normalizedBundlePath(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed: String
        if let first = value.first, let last = value.last,
           first.isASCII, !first.isWhitespace,
           last.isASCII, !last.isWhitespace {
            trimmed = value
        } else {
            trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !trimmed.isEmpty else { return nil }
        if isAlreadyCanonicalAbsolutePath(trimmed) {
            return trimmed
        }
        return URL(fileURLWithPath: trimmed).standardizedFileURL.path
    }

    private static func isAlreadyCanonicalAbsolutePath(_ path: String) -> Bool {
        let bytes = Array(path.utf8)
        guard let first = bytes.first, first == 0x2F else { return false }
        if bytes.count == 1 { return true }
        if bytes[bytes.count - 1] == 0x2F { return false }
        var previousWasSlash = true
        for index in 1..<bytes.count {
            let byte = bytes[index]
            if previousWasSlash && (byte == 0x2F || byte == 0x2E) {
                return false
            }
            previousWasSlash = (byte == 0x2F)
        }
        return true
    }
}
