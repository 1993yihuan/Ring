import AppKit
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
    @Binding var shortcutError: String?
    let onRefreshShortcuts: () -> Void
    let onSelectAction: (SlotAction) -> Void
    let onCancel: () -> Void

    @State private var isChooseFileHovered: Bool = false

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
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 16) {
                    // Section 1: Apple Shortcuts
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Apple 快捷指令")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(HTMLSpecs.textPrimaryMuted)
                            Spacer()
                            Text("双击指令可快速保存")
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
                                                saveButtonTitle: "保存",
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
                        Text("系统快捷动作")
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
                        Text("打开文件或文件夹")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(HTMLSpecs.textPrimaryMuted)

                        fileOrFolderCard
                    }
                }
                .padding(16)
            }

            Rectangle()
                .fill(HTMLSpecs.footerBorder)
                .frame(height: 1)

            HStack {
                Text("支持快捷指令、免权限系统动作及文件/文件夹（.app 自动转为应用）")
                    .font(.system(size: 10.5))
                    .foregroundStyle(HTMLSpecs.textTertiary)
                    .lineLimit(1)
                Spacer()
                Button("取消") {
                    onCancel()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(HTMLSpecs.textBodyMuted)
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
                                                   bookmarkData: fileBookmarkData)
                    Image(nsImage: iconProvider.icon(forFile: previewRef))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 36, height: 36)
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
                    Text(hasSelectedFile ? selectedFilePath : "选择常用项目目录、文档或任意文件夹")
                        .font(.system(size: 11.5))
                        .foregroundStyle(hasSelectedFile ? HTMLSpecs.textBodyMuted : HTMLSpecs.textSecondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }

                Spacer()

                Button {
                    chooseFileOrFolder()
                } label: {
                    Text(hasSelectedFile ? "重新选择…" : "选择…")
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
                .onHover { isChooseFileHovered = $0 }
            }

            if hasSelectedFile {
                VStack(alignment: .leading, spacing: 6) {
                    Text("显示名称")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(HTMLSpecs.textBodyMuted)

                    HStack(spacing: 8) {
                        TextField("输入槽位名称", text: $fileDisplayName)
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

                        Button("保存") {
                            saveFileShortcut()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(fileDisplayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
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
        case .webURL, .systemAction, .shortcut:
            break
        }
    }

    private func saveFileShortcut() {
        let trimmed = fileDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selectedFilePath.isEmpty, !trimmed.isEmpty else {
            shortcutError = "请先选择文件或文件夹并填写名称"
            return
        }
        let ref = FileReference(path: selectedFilePath,
                                displayName: trimmed,
                                isDirectory: selectedFileIsDirectory,
                                bookmarkData: fileBookmarkData)
        onSelectAction(.file(ref))
    }
}
