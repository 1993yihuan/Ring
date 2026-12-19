import AppKit
import RingCore
import SwiftUI

private enum CustomIconMode: String, CaseIterable, Hashable {
    case defaultIcon
    case symbol
    case image

    var title: String {
        switch self {
        case .defaultIcon: return RingLocalization.text(.customIconModeDefault)
        case .symbol: return RingLocalization.text(.customIconModeSymbol)
        case .image: return RingLocalization.text(.customIconModeImage)
        }
    }
}

/// Reusable compact picker for customizing a slot/item icon with curated SF Symbols + semantic
/// colors or a locally imported 256×256 PNG image, with instant fallback and reset to default.
struct CustomIconPickerView: View {
    @Binding var customIcon: CustomSlotIcon?
    let defaultPreviewImage: NSImage
    let iconProvider: SlotIconProvider
    var compact: Bool = false
    var onDone: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var localization = AppLocalization.shared
    @State private var selectedMode: CustomIconMode
    @State private var selectedSymbolName: String
    @State private var selectedColor: CustomIconColor
    @State private var lastImportedFileName: String?
    @State private var importError: String?

    private let symbolColumns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 9)

    init(customIcon: Binding<CustomSlotIcon?>,
         defaultPreviewImage: NSImage,
         iconProvider: SlotIconProvider,
         compact: Bool = false,
         onDone: (() -> Void)? = nil) {
        self._customIcon = customIcon
        self.defaultPreviewImage = defaultPreviewImage
        self.iconProvider = iconProvider
        self.compact = compact
        self.onDone = onDone

        switch customIcon.wrappedValue {
        case .symbol(let name, let color):
            self._selectedMode = State(initialValue: .symbol)
            self._selectedSymbolName = State(initialValue: name)
            self._selectedColor = State(initialValue: color)
            self._lastImportedFileName = State(initialValue: nil)
        case .image(let fileName):
            self._selectedMode = State(initialValue: .image)
            self._selectedSymbolName = State(initialValue: CustomIconCatalog.defaultSymbolName)
            self._selectedColor = State(initialValue: CustomIconCatalog.defaultColor)
            self._lastImportedFileName = State(initialValue: fileName)
        case .none:
            self._selectedMode = State(initialValue: .defaultIcon)
            self._selectedSymbolName = State(initialValue: CustomIconCatalog.defaultSymbolName)
            self._selectedColor = State(initialValue: CustomIconCatalog.defaultColor)
            self._lastImportedFileName = State(initialValue: nil)
        }
    }

    private var currentPreviewImage: NSImage {
        let side: CGFloat = compact ? 36 : 42
        if let customIcon,
           let rendered = iconProvider.customIconImage(customIcon,
                                                       size: CGSize(width: side, height: side),
                                                       isDark: colorScheme == .dark) {
            return rendered
        }
        return defaultPreviewImage
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 10) {
            headerBar

            switch selectedMode {
            case .defaultIcon:
                HStack(spacing: 6) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HTMLSpecs.textTertiary)
                    Text(RingLocalization.text(.customIconDefaultDescription))
                        .font(.system(size: 11))
                        .foregroundStyle(HTMLSpecs.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)

            case .symbol:
                symbolEditor

            case .image:
                imageEditor
            }

            if let importError {
                Text(importError)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
        }
        .padding(compact ? 10 : 12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(HTMLSpecs.nestedSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(HTMLSpecs.hairlineBorder, lineWidth: 1)
        )
        .onChange(of: customIcon) { newValue in
            syncState(from: newValue)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            let previewSide: CGFloat = compact ? 34 : 38
            Image(nsImage: currentPreviewImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: previewSide, height: previewSide)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(HTMLSpecs.hairlineBorder, lineWidth: 1)
                )

            SettingsSegmentedControl(
                options: CustomIconMode.allCases,
                selection: selectedMode,
                itemWidth: 54,
                trackWidth: 166,
                label: { $0.title },
                accessibilityLabel: { RingLocalization.format(.customIconModeA11y, $0.title) },
                onSelect: { mode in
                    selectMode(mode)
                }
            )

            Spacer(minLength: 4)

            if customIcon != nil {
                Button(RingLocalization.text(.webRestoreDefault)) {
                    restoreDefault()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(HTMLSpecs.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(HTMLSpecs.badgeBackground)
                )
                .pointingHandCursor()
            }

            if let onDone {
                Button(RingLocalization.text(.customIconDone)) {
                    onDone()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .font(.system(size: 11))
                .pointingHandCursor()
            }
        }
    }

    private var symbolEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(RingLocalization.text(.customIconColorTitle))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(HTMLSpecs.textSecondary)

                ForEach(CustomIconCatalog.colors) { color in
                    let isSelected = (selectedColor == color)
                    let palette = color.badgeGradientColors
                    Button {
                        selectedColor = color
                        importError = nil
                        customIcon = .symbol(name: selectedSymbolName, color: color)
                    } label: {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(nsColor: palette.top), Color(nsColor: palette.bottom)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 16, height: 16)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.white.opacity(isSelected ? 0.95 : 0.25), lineWidth: isSelected ? 2 : 1)
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(isSelected ? HTMLSpecs.accentBlue : Color.clear, lineWidth: 1.5)
                                    .padding(-2)
                            )
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .help(color.displayName)
                    .accessibilityLabel(color.displayName)
                }

                Spacer()
            }

            LazyVGrid(columns: symbolColumns, spacing: 6) {
                ForEach(CustomIconCatalog.symbols) { preset in
                    let isSelected = (selectedSymbolName == preset.name)
                    Button {
                        selectedSymbolName = preset.name
                        importError = nil
                        customIcon = .symbol(name: preset.name, color: selectedColor)
                    } label: {
                        Image(systemName: preset.name)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(isSelected ? HTMLSpecs.accentBlue : HTMLSpecs.textPrimaryMuted)
                            .frame(maxWidth: .infinity)
                            .frame(height: compact ? 26 : 28)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? HTMLSpecs.accentBlue.opacity(0.14) : HTMLSpecs.itemSurface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(isSelected ? HTMLSpecs.accentBlue.opacity(0.55) : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .help(preset.label)
                    .accessibilityLabel(preset.label)
                }
            }
        }
    }

    private var imageEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    chooseLocalImage()
                } label: {
                    Label(lastImportedFileName == nil ? RingLocalization.text(.customIconChooseImage) : RingLocalization.text(.customIconChangeImage), systemImage: "photo.badge.plus")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(HTMLSpecs.accentBlue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(HTMLSpecs.accentBlue.opacity(0.10))
                        )
                }
                .buttonStyle(.plain)
                .pointingHandCursor()

                if case .image = customIcon {
                    Text(RingLocalization.text(.customIconImageApplied))
                        .font(.system(size: 11))
                        .foregroundStyle(HTMLSpecs.successText)
                } else {
                    Text(RingLocalization.text(.customIconImageUnselected))
                        .font(.system(size: 11))
                        .foregroundStyle(HTMLSpecs.textTertiary)
                }

                Spacer()
            }

            Text(RingLocalization.text(.customIconImageSpec))
                .font(.system(size: 10.5))
                .foregroundStyle(HTMLSpecs.textTertiary)
        }
    }

    private func selectMode(_ mode: CustomIconMode) {
        importError = nil
        selectedMode = mode
        switch mode {
        case .defaultIcon:
            customIcon = nil
        case .symbol:
            customIcon = .symbol(name: selectedSymbolName, color: selectedColor)
        case .image:
            if let existing = lastImportedFileName,
               CustomSlotIcon.isValidImageFileName(existing) {
                customIcon = .image(fileName: existing)
            } else {
                customIcon = nil
            }
        }
    }

    private func restoreDefault() {
        importError = nil
        selectedMode = .defaultIcon
        customIcon = nil
    }

    private func chooseLocalImage() {
        guard let url = CustomIconImageStore.pickLocalImageFile() else { return }
        switch CustomIconImageStore.importImage(from: url, into: iconProvider.dataDirectory) {
        case .success(let fileName):
            importError = nil
            lastImportedFileName = fileName
            selectedMode = .image
            customIcon = .image(fileName: fileName)
        case .failure(let error):
            importError = error.message
        }
    }

    private func syncState(from value: CustomSlotIcon?) {
        switch value {
        case .symbol(let name, let color):
            selectedMode = .symbol
            selectedSymbolName = name
            selectedColor = color
        case .image(let fileName):
            selectedMode = .image
            lastImportedFileName = fileName
        case .none:
            if selectedMode == .symbol {
                selectedMode = .defaultIcon
            }
        }
    }
}

/// Compact toggle row + expandable `CustomIconPickerView` shared by file/directory editors.
struct CustomIconDisclosureBlock: View {
    @Binding var customIcon: CustomSlotIcon?
    @Binding var isExpanded: Bool
    let defaultPreviewImage: NSImage
    let iconProvider: SlotIconProvider
    var compact: Bool = false
    @ObservedObject private var localization = AppLocalization.shared

    private var statusSummary: String {
        switch customIcon {
        case .symbol:
            return RingLocalization.text(.customIconSummarySymbol)
        case .image:
            return RingLocalization.text(.customIconSummaryImage)
        case .none:
            return RingLocalization.text(.customIconSummaryDefault)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(RingLocalization.text(.customIconLabel))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(HTMLSpecs.textBodyMuted)

                Text(statusSummary)
                    .font(.system(size: 11))
                    .foregroundStyle(customIcon == nil ? HTMLSpecs.textTertiary : HTMLSpecs.accentBlue)

                Spacer()

                if customIcon != nil {
                    Button(RingLocalization.text(.webRestoreDefault)) {
                        customIcon = nil
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(HTMLSpecs.textSecondary)
                    .pointingHandCursor()
                }

                Button {
                    isExpanded.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isExpanded ? "chevron.up" : "paintbrush")
                            .font(.system(size: 10, weight: .medium))
                        Text(isExpanded ? RingLocalization.text(.folderIconCollapse) : RingLocalization.text(.webCustomIcon))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(HTMLSpecs.accentBlue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(HTMLSpecs.accentBlue.opacity(0.10))
                    )
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
            }

            if isExpanded {
                CustomIconPickerView(
                    customIcon: $customIcon,
                    defaultPreviewImage: defaultPreviewImage,
                    iconProvider: iconProvider,
                    compact: compact,
                    onDone: { isExpanded = false }
                )
            }
        }
    }
}
