import RingCore
import SwiftUI

/// Third tab ("快捷功能") inside QuickAppPickerView: combines Apple Shortcuts,
/// 6 permission-free macOS system actions, and local file/folder shortcuts.
struct ShortcutTabView: View {
    let iconProvider: SlotIconProvider
    let initialAction: SlotAction?
    let shortcutCandidates: [AppleShortcutCandidate]
    let isLoadingShortcuts: Bool
    let hasLoadedShortcuts: Bool
    let shortcutScanError: String?
    @Binding var shortcutDraft: ShortcutDraft
    @Binding var shortcutSearchText: String
    @Binding var selectedFilePath: String
    @Binding var selectedFileIsDirectory: Bool
    @Binding var fileDisplayName: String
    @Binding var fileBookmarkData: Data?
    @Binding var fileCustomIcon: CustomSlotIcon?
    @Binding var shortcutError: String?
    let onRefreshShortcuts: () -> Void
    let onSelectAction: (SlotAction) -> Void
    let onCancel: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var localization = AppLocalization.shared
    @State private var isChooseFileHovered: Bool = false
    @State private var isFileCustomIconExpanded: Bool = false

    private static let fileSectionAnchorID = "ShortcutTabFileSection"

    private var hasSelectedFile: Bool {
        !selectedFilePath.isEmpty
    }

    private var selectedSystemActionKind: SystemActionKind? {
        if case .systemAction(let kind) = initialAction {
            return kind
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 16) {
                        // Section 1: Apple Shortcuts
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(RingLocalization.text(.shortcutAppleTitle))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(HTMLSpecs.textPrimaryMuted)
                                Spacer()
                                Text(RingLocalization.text(.shortcutDoubleClickHint))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(HTMLSpecs.textTertiary)
                            }

                            AppleShortcutPickerView(draft: $shortcutDraft,
                                                    searchText: $shortcutSearchText,
                                                    candidates: shortcutCandidates,
                                                    isLoading: isLoadingShortcuts,
                                                    hasLoaded: hasLoadedShortcuts,
                                                    scanError: shortcutScanError,
                                                    iconProvider: iconProvider,
                                                    compact: false,
                                                    saveButtonTitle: RingLocalization.text(.commonSave),
                                                    onRefresh: onRefreshShortcuts,
                                                    onCommit: { ref in
                                                        onSelectAction(.shortcut(ref))
                                                    })
                                .padding(12)
                                .background(sectionCardBackground)
                                .overlay(sectionCardBorder)
                        }

                        // Section 2: System Actions
                        VStack(alignment: .leading, spacing: 8) {
                            Text(RingLocalization.text(.shortcutSystemActionsTitle))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(HTMLSpecs.textPrimaryMuted)

                            SystemActionGridView(iconProvider: iconProvider,
                                                 selectedKind: selectedSystemActionKind,
                                                 compact: false,
                                                 onSelect: { kind in
                                                     onSelectAction(.systemAction(kind))
                                                 })
                        }

                        // Section 3: Open File or Folder
                        VStack(alignment: .leading, spacing: 8) {
                            Text(RingLocalization.text(.shortcutFileFolderTitle))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(HTMLSpecs.textPrimaryMuted)

                            fileOrFolderCard
                        }
                        .id(Self.fileSectionAnchorID)
                    }
                    .padding(16)
                }
                .onAppear {
                    if case .file = initialAction {
                        DispatchQueue.main.async {
                            scrollProxy.scrollTo(Self.fileSectionAnchorID, anchor: .bottom)
                        }
                    }
                }
            }

            Rectangle()
                .fill(HTMLSpecs.footerBorder)
                .frame(height: 1)

            HStack {
                Text(RingLocalization.text(.shortcutFooterHint))
                    .font(.system(size: 10.5))
                    .foregroundStyle(HTMLSpecs.textTertiary)
                    .lineLimit(1)
                Spacer()
                Button(RingLocalization.text(.commonCancel)) {
                    onCancel()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(HTMLSpecs.textBodyMuted)
                .pointingHandCursor()
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(HTMLSpecs.subtleSurface)
        }
    }

    private var fileOrFolderCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if hasSelectedFile {
                    let previewRef = FileReference(path: selectedFilePath,
                                                   displayName: fileDisplayName,
                                                   isDirectory: selectedFileIsDirectory,
                                                   bookmarkData: fileBookmarkData,
                                                   customIcon: fileCustomIcon)
                    Image(nsImage: iconProvider.icon(forFile: previewRef,
                                                     size: CGSize(width: 36, height: 36),
                                                     isDark: colorScheme == .dark))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 36, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(HTMLSpecs.accentBlue.opacity(0.10))
                            .frame(width: 36, height: 36)
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(HTMLSpecs.accentBlue)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(hasSelectedFile ? selectedFilePath : RingLocalization.text(.shortcutFilePrompt))
                        .font(.system(size: 11.5))
                        .foregroundStyle(hasSelectedFile ? HTMLSpecs.textBodyMuted : HTMLSpecs.textSecondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }

                Spacer()

                Button {
                    chooseFileOrFolder()
                } label: {
                    Text(hasSelectedFile ? RingLocalization.text(.shortcutRechoose) : RingLocalization.text(.shortcutChoose))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(HTMLSpecs.accentBlue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(HTMLSpecs.accentBlue.opacity(isChooseFileHovered ? 0.16 : 0.10))
                        )
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .onHover { isChooseFileHovered = $0 }
            }

            if hasSelectedFile {
                VStack(alignment: .leading, spacing: 6) {
                    Text(RingLocalization.text(.commonDisplayName))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(HTMLSpecs.textBodyMuted)

                    HStack(spacing: 8) {
                        TextField(
                            RingLocalization.text(.shortcutFileDisplayNamePlaceholder),
                            text: $fileDisplayName,
                            prompt: Text(RingLocalization.text(.shortcutFileDisplayNamePlaceholder)).foregroundColor(HTMLSpecs.textTertiary)
                        )
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                            .foregroundColor(HTMLSpecs.textColor)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(HTMLSpecs.elevatedSurface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(HTMLSpecs.controlBorder, lineWidth: 1)
                            )

                        Button(RingLocalization.text(.commonSave)) {
                            saveFileShortcut()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .pointingHandCursor()
                        .disabled(fileDisplayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    let defaultRef = FileReference(path: selectedFilePath,
                                                   displayName: fileDisplayName,
                                                   isDirectory: selectedFileIsDirectory,
                                                   bookmarkData: fileBookmarkData,
                                                   customIcon: nil)
                    CustomIconDisclosureBlock(
                        customIcon: $fileCustomIcon,
                        isExpanded: $isFileCustomIconExpanded,
                        defaultPreviewImage: iconProvider.icon(forFile: defaultRef,
                                                               size: CGSize(width: 36, height: 36),
                                                               isDark: colorScheme == .dark),
                        iconProvider: iconProvider,
                        compact: true
                    )
                }
            }

            if let shortcutError {
                Text(shortcutError)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
        }
        .padding(12)
        .background(sectionCardBackground)
        .overlay(sectionCardBorder)
    }

    private var sectionCardBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(HTMLSpecs.itemSurface)
    }

    private var sectionCardBorder: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(HTMLSpecs.footerBorder, lineWidth: 1)
    }

    private func chooseFileOrFolder() {
        shortcutError = nil
        guard let leaf = SlotFilePicker.pickLeafAction() else { return }
        switch leaf {
        case .app(let appRef):
            onSelectAction(.app(appRef))
        case .file(let fileRef):
            selectedFilePath = fileRef.path
            selectedFileIsDirectory = fileRef.isDirectory
            fileDisplayName = fileRef.displayName
            fileBookmarkData = fileRef.bookmarkData
            if let importedCustomIcon = fileRef.customIcon {
                fileCustomIcon = importedCustomIcon
            }
        case .webURL, .systemAction, .shortcut:
            break
        }
    }

    private func saveFileShortcut() {
        let trimmed = fileDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selectedFilePath.isEmpty, !trimmed.isEmpty else {
            shortcutError = RingLocalization.text(.shortcutSaveFileError)
            return
        }
        let ref = FileReference(path: selectedFilePath,
                                displayName: trimmed,
                                isDirectory: selectedFileIsDirectory,
                                bookmarkData: fileBookmarkData,
                                customIcon: fileCustomIcon)
        onSelectAction(.file(ref))
    }
}
