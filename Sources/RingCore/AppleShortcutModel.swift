import Foundation

/// A single Apple Shortcut discovered on the local Mac via `/usr/bin/shortcuts list --show-identifiers`.
public struct AppleShortcutCandidate: Sendable, Equatable, Identifiable {
    public let name: String
    public let identifier: String?

    public var id: String {
        identifier ?? "name:\(name)"
    }

    public init(name: String, identifier: String? = nil) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedID = identifier?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmedName
        self.identifier = (trimmedID?.isEmpty == false) ? trimmedID : nil
    }

    public func toShortcutReference(customDisplayName: String? = nil,
                                    customIcon: CustomSlotIcon? = nil) -> ShortcutReference {
        ShortcutReference(shortcutName: name,
                          shortcutIdentifier: identifier,
                          displayName: customDisplayName,
                          customIcon: customIcon)
    }
}

/// Pure parser for `/usr/bin/shortcuts list --show-identifiers` stdout lines.
/// Lines normally end with ` (<UUID>)`; shortcut names containing parentheses such as
/// `Foo (Bar) (12345678-...)` split only on the trailing UUID suffix.
public enum AppleShortcutListParser {
    public static func parse(_ output: String) -> [AppleShortcutCandidate] {
        var result: [AppleShortcutCandidate] = []
        var seenKeys = Set<String>()

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            let candidate = parseLine(line)
            guard !candidate.name.isEmpty else { continue }

            let dedupKey = candidate.identifier.map { "id:\($0.uppercased())" } ?? "name:\(candidate.name)"
            if seenKeys.insert(dedupKey).inserted {
                result.append(candidate)
            }
        }

        return result
    }

    private static func parseLine(_ line: String) -> AppleShortcutCandidate {
        if line.hasSuffix(")"),
           let openRange = line.range(of: " (", options: .backwards) {
            let idStart = openRange.upperBound
            let idEnd = line.index(before: line.endIndex)
            if idStart < idEnd {
                let idCandidate = String(line[idStart..<idEnd]).trimmingCharacters(in: .whitespacesAndNewlines)
                if UUID(uuidString: idCandidate) != nil {
                    let prefix = String(line[..<openRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !prefix.isEmpty {
                        return AppleShortcutCandidate(name: prefix, identifier: idCandidate)
                    }
                }
            }
        }
        return AppleShortcutCandidate(name: line, identifier: nil)
    }
}

/// Case- and diacritic-insensitive substring filter for Apple Shortcut candidates.
public enum AppleShortcutFilter {
    public static func filter(_ candidates: [AppleShortcutCandidate], query: String) -> [AppleShortcutCandidate] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return candidates }
        return candidates.filter {
            $0.name.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}

/// Shared draft model for picking or editing an Apple Shortcut across top-level slots and folder items.
public struct ShortcutDraft: Sendable, Equatable {
    public var shortcutName: String
    public var shortcutIdentifier: String?
    public var displayName: String
    public var customIcon: CustomSlotIcon?
    public private(set) var hasEditedDisplayName: Bool

    public init(initialReference: ShortcutReference? = nil) {
        if let initialReference {
            let name = initialReference.shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
            let display = initialReference.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            self.shortcutName = name
            self.shortcutIdentifier = initialReference.shortcutIdentifier
            self.displayName = display.isEmpty ? name : display
            self.customIcon = initialReference.customIcon
            self.hasEditedDisplayName = !display.isEmpty && display != name
        } else {
            self.shortcutName = ""
            self.shortcutIdentifier = nil
            self.displayName = ""
            self.customIcon = nil
            self.hasEditedDisplayName = false
        }
    }

    public mutating func reset(initialReference: ShortcutReference? = nil) {
        self = ShortcutDraft(initialReference: initialReference)
    }

    public mutating func selectCandidate(_ candidate: AppleShortcutCandidate) {
        shortcutName = candidate.name
        shortcutIdentifier = candidate.identifier
        let trimmedDisplay = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hasEditedDisplayName || trimmedDisplay.isEmpty {
            displayName = candidate.name
            hasEditedDisplayName = false
        }
    }

    public mutating func updateDisplayName(_ newValue: String) {
        displayName = newValue
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        hasEditedDisplayName = !trimmed.isEmpty && trimmed != shortcutName
    }

    public var trimmedShortcutName: String {
        shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var effectiveDisplayName: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? trimmedShortcutName : trimmed
    }

    public var isValid: Bool {
        !trimmedShortcutName.isEmpty && !effectiveDisplayName.isEmpty
    }

    public func buildReference() -> ShortcutReference? {
        guard isValid else { return nil }
        return ShortcutReference(shortcutName: trimmedShortcutName,
                                 shortcutIdentifier: shortcutIdentifier,
                                 displayName: effectiveDisplayName,
                                 customIcon: customIcon)
    }

    public func matches(candidate: AppleShortcutCandidate) -> Bool {
        if let id = shortcutIdentifier,
           let candidateID = candidate.identifier {
            return id.caseInsensitiveCompare(candidateID) == .orderedSame
        }
        return shortcutIdentifier == nil && candidate.name == trimmedShortcutName
    }

    public func isMissingFromInstalled(_ candidates: [AppleShortcutCandidate]) -> Bool {
        guard isValid else { return false }
        if let id = shortcutIdentifier {
            if candidates.contains(where: { $0.identifier?.caseInsensitiveCompare(id) == .orderedSame }) {
                return false
            }
        }
        return !candidates.contains(where: { $0.name == trimmedShortcutName })
    }
}
