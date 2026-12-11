import CoreGraphics
import Foundation

public struct AppReference: Codable, Sendable, Equatable {
    public var bundleIdentifier: String?
    public var displayName: String
    public var path: String
    public var bookmarkData: Data?

    public init(bundleIdentifier: String?, displayName: String, path: String, bookmarkData: Data? = nil) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.path = path
        self.bookmarkData = bookmarkData
    }
}

public struct WebURLReference: Codable, Sendable, Equatable {
    public var urlString: String
    public var displayName: String
    public var preferredBrowser: AppReference?
    public var cachedIconFileName: String?
    public var customIcon: CustomSlotIcon?

    public init(urlString: String,
                displayName: String,
                preferredBrowser: AppReference? = nil,
                cachedIconFileName: String? = nil,
                customIcon: CustomSlotIcon? = nil) {
        self.urlString = urlString
        self.displayName = displayName
        self.preferredBrowser = preferredBrowser
        self.cachedIconFileName = cachedIconFileName
        self.customIcon = customIcon
    }
}

public struct FileReference: Codable, Sendable, Equatable {
    public var path: String
    public var displayName: String
    public var isDirectory: Bool
    public var bookmarkData: Data?
    public var customIcon: CustomSlotIcon?

    public init(path: String,
                displayName: String,
                isDirectory: Bool,
                bookmarkData: Data? = nil,
                customIcon: CustomSlotIcon? = nil) {
        self.path = path
        self.displayName = displayName
        self.isDirectory = isDirectory
        self.bookmarkData = bookmarkData
        self.customIcon = customIcon
    }
}

public struct ShortcutReference: Codable, Sendable, Equatable {
    public var shortcutName: String
    public var shortcutIdentifier: String?
    public var displayName: String
    public var customIcon: CustomSlotIcon?

    public init(shortcutName: String,
                shortcutIdentifier: String? = nil,
                displayName: String? = nil,
                customIcon: CustomSlotIcon? = nil) {
        let trimmedName = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedID = shortcutIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedID = (trimmedID?.isEmpty == false) ? trimmedID : nil
        let trimmedDisplay = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.shortcutName = trimmedName
        self.shortcutIdentifier = normalizedID
        self.displayName = trimmedDisplay.isEmpty ? trimmedName : trimmedDisplay
        self.customIcon = customIcon
    }

    private enum CodingKeys: String, CodingKey {
        case shortcutName
        case shortcutIdentifier
        case displayName
        case customIcon
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let name = try container.decode(String.self, forKey: .shortcutName)
        let identifier = try container.decodeIfPresent(String.self, forKey: .shortcutIdentifier)
        let display = try container.decodeIfPresent(String.self, forKey: .displayName)
        let customIcon = try container.decodeIfPresent(CustomSlotIcon.self, forKey: .customIcon)
        self.init(shortcutName: name, shortcutIdentifier: identifier, displayName: display, customIcon: customIcon)
    }
}

public enum SystemActionKind: String, Codable, Sendable, Equatable, CaseIterable {
    case lockScreen
    case screenshotArea
    case toggleAppearance
    case toggleMute
    case displaySleep
    case sleep

    public var defaultDisplayName: String {
        switch self {
        case .lockScreen:
            return RingLocalization.text(.systemActionLockScreen)
        case .screenshotArea:
            return RingLocalization.text(.systemActionScreenshot)
        case .toggleAppearance:
            return RingLocalization.text(.systemActionToggleAppearance)
        case .toggleMute:
            return RingLocalization.text(.systemActionToggleMute)
        case .displaySleep:
            return RingLocalization.text(.systemActionSleepDisplay)
        case .sleep:
            return RingLocalization.text(.systemActionSleepSystem)
        }
    }

    public var subtitle: String {
        switch self {
        case .lockScreen:
            return RingLocalization.text(.systemActionLockScreenDetail)
        case .screenshotArea:
            return RingLocalization.text(.systemActionScreenshotDetail)
        case .toggleAppearance:
            return RingLocalization.text(.systemActionToggleAppearanceDetail)
        case .toggleMute:
            return RingLocalization.text(.systemActionToggleMuteDetail)
        case .displaySleep:
            return RingLocalization.text(.systemActionSleepDisplayDetail)
        case .sleep:
            return RingLocalization.text(.systemActionSleepSystemDetail)
        }
    }

    public var requiresPreLaunchTriggerReset: Bool {
        switch self {
        case .lockScreen, .displaySleep, .sleep:
            return true
        case .screenshotArea, .toggleAppearance, .toggleMute:
            return false
        }
    }
}

public enum LeafSlotAction: Codable, Sendable, Equatable {
    case app(AppReference)
    case webURL(WebURLReference)
    case file(FileReference)
    case systemAction(SystemActionKind)
    case shortcut(ShortcutReference)

    public var displayName: String {
        switch self {
        case .app(let reference):
            return reference.displayName
        case .webURL(let reference):
            return reference.displayName
        case .file(let reference):
            return reference.displayName
        case .systemAction(let kind):
            return kind.defaultDisplayName
        case .shortcut(let reference):
            return reference.displayName
        }
    }

    public var asSlotAction: SlotAction {
        switch self {
        case .app(let reference):
            return .app(reference)
        case .webURL(let reference):
            return .webURL(reference)
        case .file(let reference):
            return .file(reference)
        case .systemAction(let kind):
            return .systemAction(kind)
        case .shortcut(let reference):
            return .shortcut(reference)
        }
    }

    public init?(slotAction: SlotAction) {
        switch slotAction {
        case .app(let reference):
            self = .app(reference)
        case .webURL(let reference):
            self = .webURL(reference)
        case .file(let reference):
            self = .file(reference)
        case .systemAction(let kind):
            self = .systemAction(kind)
        case .shortcut(let reference):
            self = .shortcut(reference)
        case .folder:
            return nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case app
        case webURL
        case file
        case systemAction
        case shortcut
    }

    private enum ActionType: String, Codable {
        case app
        case webURL
        case file
        case systemAction
        case shortcut
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(ActionType.self, forKey: .type)
        switch type {
        case .app:
            self = .app(try container.decode(AppReference.self, forKey: .app))
        case .webURL:
            self = .webURL(try container.decode(WebURLReference.self, forKey: .webURL))
        case .file:
            self = .file(try container.decode(FileReference.self, forKey: .file))
        case .systemAction:
            self = .systemAction(try container.decode(SystemActionKind.self, forKey: .systemAction))
        case .shortcut:
            self = .shortcut(try container.decode(ShortcutReference.self, forKey: .shortcut))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .app(let reference):
            try container.encode(ActionType.app, forKey: .type)
            try container.encode(reference, forKey: .app)
        case .webURL(let reference):
            try container.encode(ActionType.webURL, forKey: .type)
            try container.encode(reference, forKey: .webURL)
        case .file(let reference):
            try container.encode(ActionType.file, forKey: .type)
            try container.encode(reference, forKey: .file)
        case .systemAction(let kind):
            try container.encode(ActionType.systemAction, forKey: .type)
            try container.encode(kind, forKey: .systemAction)
        case .shortcut(let reference):
            try container.encode(ActionType.shortcut, forKey: .type)
            try container.encode(reference, forKey: .shortcut)
        }
    }
}

public struct FolderItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var action: LeafSlotAction

    public init(id: UUID = UUID(), action: LeafSlotAction) {
        self.id = id
        self.action = action
    }

    public var displayName: String {
        action.displayName
    }
}

public struct SlotFolder: Codable, Sendable, Equatable, Identifiable {
    public static let maxItemCount = 6

    public var id: UUID
    public var name: String
    public var items: [FolderItem]
    public var customIcon: CustomSlotIcon?

    public init(id: UUID = UUID(), name: String, items: [FolderItem] = [], customIcon: CustomSlotIcon? = nil) {
        self.id = id
        self.name = name
        self.items = items
        self.customIcon = customIcon
    }

    public var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var displayName: String {
        trimmedName.isEmpty ? RingLocalization.text(.folderFallbackName) : trimmedName
    }
}

public enum FolderItemReorder {
    /// Computes the clamped destination index when dragging an item starting at `startIndex`
    /// vertically by `translationY` across rows spaced by `rowStride`.
    public static func targetIndex(startIndex: Int,
                                   translationY: CGFloat,
                                   rowStride: CGFloat,
                                   count: Int) -> Int {
        guard count > 0 else { return 0 }
        let clampedStart = min(max(startIndex, 0), count - 1)
        guard rowStride > 0, translationY.isFinite, rowStride.isFinite else {
            return clampedStart
        }
        let stepDelta = Int((translationY / rowStride).rounded())
        return min(max(clampedStart + stepDelta, 0), count - 1)
    }

    /// Computes the residual Y offset for a dragged item whose array slot has already moved from
    /// `startIndex` to `currentIndex`, keeping its visual position continuous under the pointer.
    public static func visualOffsetY(startIndex: Int,
                                     currentIndex: Int,
                                     translationY: CGFloat,
                                     rowStride: CGFloat) -> CGFloat {
        guard translationY.isFinite, rowStride.isFinite else { return 0 }
        return translationY - CGFloat(currentIndex - startIndex) * rowStride
    }

    /// Safely moves an item from `source` to `destination` when both indices are valid and distinct.
    public static func move(_ items: inout [FolderItem], from source: Int, to destination: Int) {
        guard items.indices.contains(source),
              items.indices.contains(destination),
              source != destination else {
            return
        }
        let moved = items.remove(at: source)
        items.insert(moved, at: destination)
    }
}
