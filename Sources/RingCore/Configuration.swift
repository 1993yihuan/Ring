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

    public init(urlString: String,
                displayName: String,
                preferredBrowser: AppReference? = nil,
                cachedIconFileName: String? = nil) {
        self.urlString = urlString
        self.displayName = displayName
        self.preferredBrowser = preferredBrowser
        self.cachedIconFileName = cachedIconFileName
    }
}

public struct FileReference: Codable, Sendable, Equatable {
    public var path: String
    public var displayName: String
    public var isDirectory: Bool
    public var bookmarkData: Data?

    public init(path: String,
                displayName: String,
                isDirectory: Bool,
                bookmarkData: Data? = nil) {
        self.path = path
        self.displayName = displayName
        self.isDirectory = isDirectory
        self.bookmarkData = bookmarkData
    }
}

public struct ShortcutReference: Codable, Sendable, Equatable {
    public var shortcutName: String
    public var shortcutIdentifier: String?
    public var displayName: String

    public init(shortcutName: String,
                shortcutIdentifier: String? = nil,
                displayName: String? = nil) {
        let trimmedName = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedID = shortcutIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedID = (trimmedID?.isEmpty == false) ? trimmedID : nil
        let trimmedDisplay = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.shortcutName = trimmedName
        self.shortcutIdentifier = normalizedID
        self.displayName = trimmedDisplay.isEmpty ? trimmedName : trimmedDisplay
    }

    private enum CodingKeys: String, CodingKey {
        case shortcutName
        case shortcutIdentifier
        case displayName
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let name = try container.decode(String.self, forKey: .shortcutName)
        let identifier = try container.decodeIfPresent(String.self, forKey: .shortcutIdentifier)
        let display = try container.decodeIfPresent(String.self, forKey: .displayName)
        self.init(shortcutName: name, shortcutIdentifier: identifier, displayName: display)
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
            return "锁定屏幕"
        case .screenshotArea:
            return "区域截图"
        case .toggleAppearance:
            return "切换深浅色"
        case .toggleMute:
            return "静音切换"
        case .displaySleep:
            return "关闭显示器"
        case .sleep:
            return "系统休眠"
        }
    }

    public var subtitle: String {
        switch self {
        case .lockScreen:
            return "松手即锁屏，无需辅助功能或输入监控权限"
        case .screenshotArea:
            return "框选区域截图到剪贴板，Esc 可取消"
        case .toggleAppearance:
            return "在浅色与深色外观间快速切换，无需授权"
        case .toggleMute:
            return "切换系统默认输出静音状态"
        case .displaySleep:
            return "立即熄屏待机，唤醒后可恢复"
        case .sleep:
            return "让 Mac 立即进入系统睡眠"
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

    public init(id: UUID = UUID(), name: String, items: [FolderItem] = []) {
        self.id = id
        self.name = name
        self.items = items
    }

    public var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var displayName: String {
        trimmedName.isEmpty ? "文件夹" : trimmedName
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

public enum SlotAction: Codable, Sendable, Equatable {
    case app(AppReference)
    case webURL(WebURLReference)
    case file(FileReference)
    case systemAction(SystemActionKind)
    case shortcut(ShortcutReference)
    case folder(SlotFolder)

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
        case .folder(let folder):
            return folder.displayName
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case app
        case webURL
        case file
        case systemAction
        case shortcut
        case folder
    }

    private enum ActionType: String, Codable {
        case app
        case webURL
        case file
        case systemAction
        case shortcut
        case folder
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
        case .folder:
            self = .folder(try container.decode(SlotFolder.self, forKey: .folder))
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
        case .folder(let folder):
            try container.encode(ActionType.folder, forKey: .type)
            try container.encode(folder, forKey: .folder)
        }
    }
}

public struct Slot: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var action: SlotAction?

    public init(id: UUID = UUID(), action: SlotAction? = nil) {
        self.id = id
        self.action = action
    }

    public var isFilled: Bool {
        action != nil
    }

    public var displayName: String {
        action?.displayName ?? ""
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case action
        case app
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        if let decodedAction = try container.decodeIfPresent(SlotAction.self, forKey: .action) {
            action = decodedAction
        } else if let legacyApp = try container.decodeIfPresent(AppReference.self, forKey: .app) {
            action = .app(legacyApp)
        } else {
            action = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(action, forKey: .action)
    }
}

public enum ConfigurationError: Error, Equatable, CustomStringConvertible {
    case unsupportedSchema(Int)
    case tooManySlots(Int)
    case invalidVisibleSlotCount(Int)
    case duplicateSlotID(UUID)
    case invalidReference(String)
    case invalidEntranceDuration(Int)
    case decoding(String)

    public var description: String {
        switch self {
        case .unsupportedSchema(let version):
            return "配置版本 \(version) 不受支持"
        case .tooManySlots(let count):
            return "槽位数量 \(count) 超过上限 \(LauncherConfiguration.slotCapacity)"
        case .invalidVisibleSlotCount(let count):
            return "可见位置数 \(count) 超出 \(LauncherConfiguration.visibleSlotRange.lowerBound)…\(LauncherConfiguration.visibleSlotRange.upperBound)"
        case .duplicateSlotID(let id):
            return "槽位 ID 重复：\(id.uuidString)"
        case .invalidReference(let reason):
            return "槽位动作无效：\(reason)"
        case .invalidEntranceDuration(let milliseconds):
            return "圆环展开时长 \(milliseconds) 毫秒超出 0…\(LauncherConfiguration.entranceDurationRange.upperBound)"
        case .decoding(let reason):
            return "配置无法解析：\(reason)"
        }
    }
}

public struct LauncherConfiguration: Codable, Sendable, Equatable {
    public static let schemaVersion = 1
    /// Storage capacity: always eight slots are persisted, whatever is visible.
    public static let slotCapacity = 8
    public static let minimumVisibleSlotCount = 3
    /// Older files have no visible count; eight is exactly the old behaviour.
    public static let defaultVisibleSlotCount = LauncherConfiguration.slotCapacity
    public static let visibleSlotRange = LauncherConfiguration.minimumVisibleSlotCount...LauncherConfiguration.slotCapacity
    /// The ring's opening time in whole milliseconds; the default is the timing the ring
    /// shipped with. 0 means it appears at once.
    public static let defaultEntranceDurationMilliseconds = 140
    public static let entranceDurationRange = 0...2000
    public static let defaultHapticFeedbackEnabled = true
    public static let defaultShowCenterLabelOnHover = true
    public static let defaultReturnToPreviousAppEnabled = true
    public static let defaultShowMenuBarIcon = true
    public static let defaultRingSize = RingSizePreset.standard
    public static let defaultAppearanceMode = AppearanceMode.system

    public var version: Int
    public var slots: [Slot]
    /// How many leading slots are shown and launchable. Lowering it hides slots; it never
    /// deletes them, so raising it again restores the same actions, ids and order.
    public var visibleSlotCount: Int
    /// How long the ring takes to open, in whole milliseconds. 0 shows it at once.
    public var entranceDurationMilliseconds: Int
    /// Whether crossing into a newly highlighted configured slot triggers subtle trackpad feedback.
    public var hapticFeedbackEnabled: Bool
    /// Whether center text is displayed inside the launcher ring; when false, all center text
    /// (configured slot names, previous-app return hints, and empty-slot hints) is hidden.
    public var showCenterLabelOnHover: Bool
    /// Whether selecting an app slot that is already frontmost returns to the previous app.
    public var returnToPreviousAppEnabled: Bool
    /// Whether the Ring icon is displayed in the macOS menu bar.
    public var showMenuBarIcon: Bool
    /// Size preset applied when opening the runtime launcher ring.
    public var ringSize: RingSizePreset
    /// Appearance mode applied across settings windows, dialogs, and the launcher ring.
    public var appearanceMode: AppearanceMode

    public init(version: Int = LauncherConfiguration.schemaVersion,
                slots: [Slot],
                visibleSlotCount: Int = LauncherConfiguration.defaultVisibleSlotCount,
                entranceDurationMilliseconds: Int = LauncherConfiguration.defaultEntranceDurationMilliseconds,
                hapticFeedbackEnabled: Bool = LauncherConfiguration.defaultHapticFeedbackEnabled,
                showCenterLabelOnHover: Bool = LauncherConfiguration.defaultShowCenterLabelOnHover,
                returnToPreviousAppEnabled: Bool = LauncherConfiguration.defaultReturnToPreviousAppEnabled,
                showMenuBarIcon: Bool = LauncherConfiguration.defaultShowMenuBarIcon,
                ringSize: RingSizePreset = LauncherConfiguration.defaultRingSize,
                appearanceMode: AppearanceMode = LauncherConfiguration.defaultAppearanceMode) {
        self.version = version
        self.slots = slots
        self.visibleSlotCount = visibleSlotCount
        self.entranceDurationMilliseconds = entranceDurationMilliseconds
        self.hapticFeedbackEnabled = hapticFeedbackEnabled
        self.showCenterLabelOnHover = showCenterLabelOnHover
        self.returnToPreviousAppEnabled = returnToPreviousAppEnabled
        self.showMenuBarIcon = showMenuBarIcon
        self.ringSize = ringSize
        self.appearanceMode = appearanceMode
    }

    public static func empty(capacity: Int = LauncherConfiguration.slotCapacity,
                             visibleSlotCount: Int? = nil) -> LauncherConfiguration {
        LauncherConfiguration(slots: (0..<capacity).map { _ in Slot() },
                              visibleSlotCount: visibleSlotCount ?? capacity,
                              entranceDurationMilliseconds: LauncherConfiguration.defaultEntranceDurationMilliseconds,
                              hapticFeedbackEnabled: LauncherConfiguration.defaultHapticFeedbackEnabled,
                              showCenterLabelOnHover: LauncherConfiguration.defaultShowCenterLabelOnHover,
                              returnToPreviousAppEnabled: LauncherConfiguration.defaultReturnToPreviousAppEnabled,
                              showMenuBarIcon: LauncherConfiguration.defaultShowMenuBarIcon,
                              ringSize: LauncherConfiguration.defaultRingSize,
                              appearanceMode: LauncherConfiguration.defaultAppearanceMode)
    }

    /// The milliseconds a user's text really means, or nil when it is not a whole number
    /// inside the range. One parser for the field, the tests and the boundary: blank,
    /// signed, fractional, exponent, non-ASCII digit and out-of-range input all yield nil,
    /// so none of them can reach the file.
    public static func entranceMilliseconds(fromInput text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Int(trimmed),
              entranceDurationRange.contains(value) else { return nil }
        return value
    }

    /// The slots the ring, the settings list and the preview may use.
    public var visibleSlots: [Slot] {
        Array(slots.prefix(visibleSlotCount))
    }

    /// Brings any slot list to exactly the capacity, keeping order and ids, and keeps the
    /// visible count in range. Never drops the hidden tail.
    public func normalized() -> LauncherConfiguration {
        var result = Array(slots.prefix(LauncherConfiguration.slotCapacity))
        while result.count < LauncherConfiguration.slotCapacity {
            result.append(Slot())
        }
        let visible = min(max(visibleSlotCount, LauncherConfiguration.visibleSlotRange.lowerBound),
                          LauncherConfiguration.visibleSlotRange.upperBound)
        let entrance = min(max(entranceDurationMilliseconds,
                               LauncherConfiguration.entranceDurationRange.lowerBound),
                           LauncherConfiguration.entranceDurationRange.upperBound)
        var copy = self
        copy.version = LauncherConfiguration.schemaVersion
        copy.slots = result
        copy.visibleSlotCount = visible
        copy.entranceDurationMilliseconds = entrance
        return copy
    }

    public func validate() throws {
        guard version == LauncherConfiguration.schemaVersion else {
            throw ConfigurationError.unsupportedSchema(version)
        }
        guard slots.count <= LauncherConfiguration.slotCapacity else {
            throw ConfigurationError.tooManySlots(slots.count)
        }
        guard LauncherConfiguration.visibleSlotRange.contains(visibleSlotCount) else {
            throw ConfigurationError.invalidVisibleSlotCount(visibleSlotCount)
        }
        guard LauncherConfiguration.entranceDurationRange.contains(entranceDurationMilliseconds) else {
            throw ConfigurationError.invalidEntranceDuration(entranceDurationMilliseconds)
        }
        var seen = Set<UUID>()
        for slot in slots {
            guard seen.insert(slot.id).inserted else {
                throw ConfigurationError.duplicateSlotID(slot.id)
            }
            guard let action = slot.action else { continue }
            if let leaf = LeafSlotAction(slotAction: action) {
                try Self.validateLeafAction(leaf)
            } else if case .folder(let folder) = action {
                if folder.trimmedName.isEmpty {
                    throw ConfigurationError.invalidReference("文件夹名称为空")
                }
                if folder.items.count > SlotFolder.maxItemCount {
                    throw ConfigurationError.invalidReference("文件夹项目数量不能超过 \(SlotFolder.maxItemCount) 项")
                }
                var seenItemIDs = Set<UUID>()
                for item in folder.items {
                    guard seenItemIDs.insert(item.id).inserted else {
                        throw ConfigurationError.duplicateSlotID(item.id)
                    }
                    try Self.validateLeafAction(item.action)
                }
            }
        }
    }

    private static func validateLeafAction(_ action: LeafSlotAction) throws {
        switch action {
        case .app(let app):
            if app.path.isEmpty { throw ConfigurationError.invalidReference("路径为空") }
            if app.displayName.isEmpty { throw ConfigurationError.invalidReference("名称为空") }
        case .webURL(let web):
            if web.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw ConfigurationError.invalidReference("网址名称为空")
            }
            if case .invalid(let reason) = WebURLValidator.validate(web.urlString) {
                throw ConfigurationError.invalidReference(reason)
            }
            if let browser = web.preferredBrowser,
               browser.path.isEmpty || browser.displayName.isEmpty {
                throw ConfigurationError.invalidReference("指定浏览器无效")
            }
        case .file(let file):
            if file.path.isEmpty { throw ConfigurationError.invalidReference("文件路径为空") }
            if file.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw ConfigurationError.invalidReference("文件名称为空")
            }
        case .systemAction:
            break
        case .shortcut(let shortcut):
            if shortcut.shortcutName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw ConfigurationError.invalidReference("快捷指令名称为空")
            }
            if shortcut.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw ConfigurationError.invalidReference("快捷指令显示名称为空")
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case slots
        case visibleSlotCount
        case entranceDurationMilliseconds
        case hapticFeedbackEnabled
        case showCenterLabelOnHover
        case returnToPreviousAppEnabled
        case showMenuBarIcon
        case ringSize
        case appearanceMode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        slots = try container.decode([Slot].self, forKey: .slots)
        visibleSlotCount = try container.decodeIfPresent(Int.self, forKey: .visibleSlotCount)
            ?? LauncherConfiguration.defaultVisibleSlotCount
        // Files written before the ring could be configured have no such key: they keep the
        // timing they were built with. A wrong type still fails to decode.
        entranceDurationMilliseconds = try container.decodeIfPresent(Int.self, forKey: .entranceDurationMilliseconds)
            ?? LauncherConfiguration.defaultEntranceDurationMilliseconds
        hapticFeedbackEnabled = try container.decodeIfPresent(Bool.self, forKey: .hapticFeedbackEnabled)
            ?? LauncherConfiguration.defaultHapticFeedbackEnabled
        showCenterLabelOnHover = try container.decodeIfPresent(Bool.self, forKey: .showCenterLabelOnHover)
            ?? LauncherConfiguration.defaultShowCenterLabelOnHover
        returnToPreviousAppEnabled = try container.decodeIfPresent(Bool.self, forKey: .returnToPreviousAppEnabled)
            ?? LauncherConfiguration.defaultReturnToPreviousAppEnabled
        showMenuBarIcon = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon)
            ?? LauncherConfiguration.defaultShowMenuBarIcon
        ringSize = try container.decodeIfPresent(RingSizePreset.self, forKey: .ringSize)
            ?? LauncherConfiguration.defaultRingSize
        appearanceMode = try container.decodeIfPresent(AppearanceMode.self, forKey: .appearanceMode)
            ?? LauncherConfiguration.defaultAppearanceMode
    }

    public func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func decoded(from data: Data) throws -> LauncherConfiguration {
        let configuration: LauncherConfiguration
        do {
            configuration = try JSONDecoder().decode(LauncherConfiguration.self, from: data)
        } catch {
            throw ConfigurationError.decoding(String(describing: error))
        }
        do {
            try configuration.validate()
        } catch let error as ConfigurationError {
            throw error
        }
        return configuration.normalized()
    }
}
