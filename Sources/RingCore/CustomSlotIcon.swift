import Foundation

/// Curated semantic palette for custom SF Symbol slot icons.
public enum CustomIconColor: String, Codable, Sendable, Equatable, CaseIterable, Identifiable {
    case blue
    case indigo
    case purple
    case pink
    case red
    case orange
    case amber
    case green
    case teal
    case slate

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .blue: return RingLocalization.text(.customColorBlue)
        case .indigo: return RingLocalization.text(.customColorIndigo)
        case .purple: return RingLocalization.text(.customColorPurple)
        case .pink: return RingLocalization.text(.customColorPink)
        case .red: return RingLocalization.text(.customColorRed)
        case .orange: return RingLocalization.text(.customColorOrange)
        case .amber: return RingLocalization.text(.customColorAmber)
        case .green: return RingLocalization.text(.customColorGreen)
        case .teal: return RingLocalization.text(.customColorTeal)
        case .slate: return RingLocalization.text(.customColorSlate)
        }
    }
}

/// Optional custom icon override for folder, file/directory, and web URL slots.
public enum CustomSlotIcon: Codable, Sendable, Equatable {
    case symbol(name: String, color: CustomIconColor)
    case image(fileName: String)

    public var cacheSignature: String {
        switch self {
        case .symbol(let name, let color):
            return "sym:\(name):\(color.rawValue)"
        case .image(let fileName):
            return "img:\(fileName)"
        }
    }

    public static func isValidImageFileName(_ fileName: String) -> Bool {
        let trimmed = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fileName.isEmpty,
              trimmed == fileName,
              !fileName.contains("/"),
              !fileName.contains("\\"),
              !fileName.contains(".."),
              fileName.lowercased().hasSuffix(".png"),
              fileName.count > 4 else {
            return false
        }
        return true
    }

    public static func validate(_ icon: CustomSlotIcon) throws {
        switch icon {
        case .symbol(let name, _):
            if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw ConfigurationError.invalidReference(RingLocalization.text(.configEmptyCustomSymbol))
            }
        case .image(let fileName):
            if !isValidImageFileName(fileName) {
                throw ConfigurationError.invalidReference(RingLocalization.text(.configInvalidCustomImageFileName))
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case name
        case color
        case fileName
    }

    private enum IconType: String, Codable {
        case symbol
        case image
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(IconType.self, forKey: .type)
        switch type {
        case .symbol:
            let name = try container.decode(String.self, forKey: .name)
            let color = try container.decode(CustomIconColor.self, forKey: .color)
            self = .symbol(name: name, color: color)
        case .image:
            let fileName = try container.decode(String.self, forKey: .fileName)
            self = .image(fileName: fileName)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .symbol(let name, let color):
            try container.encode(IconType.symbol, forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encode(color, forKey: .color)
        case .image(let fileName):
            try container.encode(IconType.image, forKey: .type)
            try container.encode(fileName, forKey: .fileName)
        }
    }
}

/// Curated catalog of SF Symbols and semantic colors for custom slot icons.
public struct CustomIconSymbolPreset: Sendable, Equatable, Identifiable {
    public let name: String
    public let label: String

    public var id: String { name }

    public init(name: String, label: String) {
        self.name = name
        self.label = label
    }
}

public enum CustomIconCatalog {
    public static let defaultSymbolName = "folder.fill"
    public static let defaultColor = CustomIconColor.blue

    public static let colors: [CustomIconColor] = CustomIconColor.allCases

    public static var symbols: [CustomIconSymbolPreset] {
        [
            // 文件夹与存储
            CustomIconSymbolPreset(name: "folder.fill", label: RingLocalization.text(.customSymbolFolder)),
            CustomIconSymbolPreset(name: "tray.full.fill", label: RingLocalization.text(.customSymbolTray)),
            CustomIconSymbolPreset(name: "archivebox.fill", label: RingLocalization.text(.customSymbolArchive)),
            CustomIconSymbolPreset(name: "externaldrive.fill", label: RingLocalization.text(.customSymbolDrive)),
            CustomIconSymbolPreset(name: "icloud.fill", label: RingLocalization.text(.customSymbolCloud)),
            CustomIconSymbolPreset(name: "doc.on.doc.fill", label: RingLocalization.text(.customSymbolCollection)),
            // 开发与技术
            CustomIconSymbolPreset(name: "hammer.fill", label: RingLocalization.text(.customSymbolBuild)),
            CustomIconSymbolPreset(name: "wrench.and.screwdriver.fill", label: RingLocalization.text(.customSymbolTools)),
            CustomIconSymbolPreset(name: "terminal.fill", label: RingLocalization.text(.customSymbolTerminal)),
            CustomIconSymbolPreset(name: "chevron.left.forwardslash.chevron.right", label: RingLocalization.text(.customSymbolCode)),
            CustomIconSymbolPreset(name: "cpu.fill", label: RingLocalization.text(.customSymbolCompute)),
            CustomIconSymbolPreset(name: "server.rack", label: RingLocalization.text(.customSymbolServer)),
            // 文档与笔记
            CustomIconSymbolPreset(name: "doc.text.fill", label: RingLocalization.text(.customSymbolDocs)),
            CustomIconSymbolPreset(name: "book.fill", label: RingLocalization.text(.customSymbolManual)),
            CustomIconSymbolPreset(name: "note.text", label: RingLocalization.text(.customSymbolNotes)),
            CustomIconSymbolPreset(name: "list.bullet.rectangle.fill", label: RingLocalization.text(.customSymbolList)),
            CustomIconSymbolPreset(name: "bookmark.fill", label: RingLocalization.text(.customSymbolBookmark)),
            CustomIconSymbolPreset(name: "tag.fill", label: RingLocalization.text(.customSymbolTag)),
            // 工作与效率
            CustomIconSymbolPreset(name: "briefcase.fill", label: RingLocalization.text(.customSymbolWork)),
            CustomIconSymbolPreset(name: "calendar", label: RingLocalization.text(.customSymbolCalendar)),
            CustomIconSymbolPreset(name: "clock.fill", label: RingLocalization.text(.customSymbolRecent)),
            CustomIconSymbolPreset(name: "chart.bar.fill", label: RingLocalization.text(.customSymbolData)),
            CustomIconSymbolPreset(name: "checkmark.seal.fill", label: RingLocalization.text(.customSymbolDone)),
            CustomIconSymbolPreset(name: "bolt.fill", label: RingLocalization.text(.customSymbolQuick)),
            // 网页与联络
            CustomIconSymbolPreset(name: "globe", label: RingLocalization.text(.customSymbolWeb)),
            CustomIconSymbolPreset(name: "link", label: RingLocalization.text(.customSymbolLink)),
            CustomIconSymbolPreset(name: "safari.fill", label: RingLocalization.text(.customSymbolBrowser)),
            CustomIconSymbolPreset(name: "paperplane.fill", label: RingLocalization.text(.customSymbolSend)),
            CustomIconSymbolPreset(name: "sparkles", label: RingLocalization.text(.customSymbolFrequent)),
            CustomIconSymbolPreset(name: "star.fill", label: RingLocalization.text(.customSymbolFavorite)),
            // 媒体与系统
            CustomIconSymbolPreset(name: "photo.fill", label: RingLocalization.text(.customSymbolPhotos)),
            CustomIconSymbolPreset(name: "music.note", label: RingLocalization.text(.customSymbolMusic)),
            CustomIconSymbolPreset(name: "film.fill", label: RingLocalization.text(.customSymbolVideo)),
            CustomIconSymbolPreset(name: "gearshape.fill", label: RingLocalization.text(.customSymbolSettings)),
            CustomIconSymbolPreset(name: "shield.fill", label: RingLocalization.text(.customSymbolSecurity)),
            CustomIconSymbolPreset(name: "house.fill", label: RingLocalization.text(.customSymbolHome))
        ]
    }
}
