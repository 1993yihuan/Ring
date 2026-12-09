import AppKit
import RingCore
import SwiftUI

enum PickerTab: String, CaseIterable, Identifiable {
    case apps
    case webURL
    case shortcut
    case folder

    var id: String { rawValue }

    var title: String {
        switch self {
        case .apps: return "应用"
        case .webURL: return "网址"
        case .shortcut: return "快捷功能"
        case .folder: return "文件夹"
        }
    }
}

private enum FolderAddKind: String, CaseIterable, Identifiable {
    case app
    case webURL
    case file
    case shortcut
    case systemAction

    var id: String { rawValue }

    var title: String {
        switch self {
        case .app: return "应用"
        case .webURL: return "网址"
        case .file: return "文件"
        case .shortcut: return "快捷指令"
        case .systemAction: return "系统"
        }
    }
}

/// Fourth tab ("文件夹") inside QuickAppPickerView: creates or edits a concentric outer-arc folder
/// containing up to 6 non-nested leaf actions.
struct FolderPickerTabView: View {
    let iconProvider: SlotIconProvider
    let metadataFetcher: WebMetadataFetcher
    let allCandidates: [QuickAppCandidate]
    let installedBrowsers: [AppReference]
    let onNeedInstalledBrowsers: () -> Void
    let shortcutCandidates: [AppleShortcutCandidate]
    let isLoadingShortcuts: Bool
    let hasLoadedShortcuts: Bool
    let shortcutScanError: String?
    let onNeedShortcuts: () -> Void
    let onRefreshShortcuts: () -> Void
    @Binding var folderID: UUID
    @Binding var folderName: String
    @Binding var folderItems: [FolderItem]
    let onSave: (SlotFolder) -> Void
    let onCancel: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    @State private var addKind: FolderAddKind = .app
    @State private var appSearchText: String = ""
    @State private var editAppSearchText: String = ""
    @State private var addShortcutDraft = ShortcutDraft()
    @State private var addShortcutSearchText: String = ""
    @State private var editShortcutSearchText: String = ""
    @State private var addWebDraft = WebURLDraft()
    @State private var addWebPreviewFavicon: NSImage?
    @State private var addWebFetchTask: Task<Void, Never>?
    @State private var editWebPreviewFavicon: NSImage?
    @State private var editWebFetchTask: Task<Void, Never>?
    @State private var editor = FolderItemEditorState()
    @State private var errorMessage: String?
    @State private var draggedItemID: UUID?
    @State private var dragStartIndex: Int?
    @State private var dragTranslationY: CGFloat = 0
    @State private var hoveredItemID: UUID?

    @FocusState private var isAddURLFieldFocused: Bool
    @FocusState private var isEditURLFieldFocused: Bool

    private static let itemsListCoordinateSpace = "FolderItemsReorderSpace"
    private static let editSectionAnchorID = "FolderItemEditSectionAnchor"
    private static let rowHeight: CGFloat = 34
    private static let rowSpacing: CGFloat = 4
    private static let rowStride: CGFloat = rowHeight + rowSpacing

    private var canAddMoreItems: Bool {
        folderItems.count < SlotFolder.maxItemCount
    }

    private var currentEditingItem: FolderItem? {
        guard let editingID = editor.editingItemID else { return nil }
        return folderItems.first(where: { $0.id == editingID })
    }

    var body: some View {
        VStack(spacing: 0) {
            folderHeader
            Rectangle().fill(HTMLSpecs.divider).frame(height: 1)

            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 10) {
                        itemsSection(scrollProxy: scrollProxy)

                        if let editingItem = currentEditingItem {
                            FolderItemEditSectionView(editingItem: editingItem,
                                                      editor: $editor,
                                                      editAppSearchText: $editAppSearchText,
                                                      editShortcutSearchText: $editShortcutSearchText,
                                                      editWebPreviewFavicon: $editWebPreviewFavicon,
                                                      editWebFetchTask: $editWebFetchTask,
                                                      isEditURLFieldFocused: $isEditURLFieldFocused,
                                                      iconProvider: iconProvider,
                                                      metadataFetcher: metadataFetcher,
                                                      allCandidates: allCandidates,
                                                      installedBrowsers: installedBrowsers,
                                                      shortcutCandidates: shortcutCandidates,
                                                      isLoadingShortcuts: isLoadingShortcuts,
                                                      hasLoadedShortcuts: hasLoadedShortcuts,
                                                      shortcutScanError: shortcutScanError,
                                                      onRefreshShortcuts: onRefreshShortcuts,
                                                      onCancelEdit: { cancelEditing() },
                                                      onReplaceApp: { replaceEditingApp($0) },
                                                      onSaveFile: { saveEditedFileItem() },
                                                      onSaveWebURL: { saveEditedWebItem() },
                                                      onSaveShortcut: { saveEditedShortcutItem() },
                                                      onClearError: { errorMessage = nil })
                                .id(Self.editSectionAnchorID)
                        } else {
                            addItemSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Rectangle().fill(HTMLSpecs.footerBorder).frame(height: 1)
            footerBar
        }
        .onAppear {
            if addKind == .webURL {
                onNeedInstalledBrowsers()
            } else if addKind == .shortcut {
                onNeedShortcuts()
            }
        }
        .onChange(of: addKind) { newKind in
            errorMessage = nil
            if newKind == .webURL {
                onNeedInstalledBrowsers()
            } else {
                addWebFetchTask?.cancel()
                addWebFetchTask = nil
                addWebDraft.form.cancelActiveFetch()
            }
            if newKind == .shortcut {
                onNeedShortcuts()
            }
        }
        .onDisappear {
            resetDragState()
            cancelAllWebFetches()
            editor.cancelEditing()
        }
        .onChange(of: folderItems.map(\.id)) { _ in
            if let draggedItemID,
               !folderItems.contains(where: { $0.id == draggedItemID }) {
                resetDragState()
            }
            if editor.reconcile(with: folderItems) {
                cancelEditWebFetch()
            }
        }
    }

    private var folderHeader: some View {
        HStack(spacing: 10) {
            Image(nsImage: iconProvider.icon(for: SlotFolder(id: folderID, name: folderName, items: folderItems),
                                             size: CGSize(width: 28, height: 28),
                                             isDark: colorScheme == .dark))
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            TextField(
                "输入文件夹名称（如：工作流）",
                text: $folderName,
                prompt: Text("输入文件夹名称（如：工作流）").foregroundColor(HTMLSpecs.textTertiary)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13.5, weight: .medium))
            .foregroundColor(HTMLSpecs.textColor)
            .onChange(of: folderName) { _ in
                errorMessage = nil
            }

            Text("\(folderItems.count) / \(SlotFolder.maxItemCount) 项")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(canAddMoreItems ? HTMLSpecs.textTertiary : HTMLSpecs.accentBlue)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(canAddMoreItems ? HTMLSpecs.badgeBackground : HTMLSpecs.accentBlue.opacity(0.12))
                )
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    private func itemsSection(scrollProxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("文件夹内项目（拖动排序，顺时针沿外弧排列）")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(HTMLSpecs.textSecondary)

            if folderItems.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.system(size: 12))
                        .foregroundStyle(HTMLSpecs.textTertiary)
                    Text("暂无项目，可从下方添加最多 \(SlotFolder.maxItemCount) 项")
                        .font(.system(size: 12))
                        .foregroundStyle(HTMLSpecs.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
                .padding(.horizontal, 10)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(HTMLSpecs.nestedSurface)
                )
            } else {
                VStack(spacing: Self.rowSpacing) {
                    ForEach(folderItems) { item in
                        itemRow(item: item, scrollProxy: scrollProxy)
                    }
                }
                .coordinateSpace(name: Self.itemsListCoordinateSpace)
            }
        }
    }

    private func itemRow(item: FolderItem, scrollProxy: ScrollViewProxy) -> some View {
        let canReorder = folderItems.count > 1
        let isDragging = (draggedItemID == item.id)
        let isEditing = (editor.editingItemID == item.id)
        let isHovered = (hoveredItemID == item.id)
        let currentIndex = folderItems.firstIndex(where: { $0.id == item.id }) ?? 0

        let visualOffsetY: CGFloat
        if isDragging, let startIndex = dragStartIndex {
            let rawOffset = FolderItemReorder.visualOffsetY(startIndex: startIndex,
                                                            currentIndex: currentIndex,
                                                            translationY: dragTranslationY,
                                                            rowStride: Self.rowStride)
            let minOffset = -CGFloat(currentIndex) * Self.rowStride - Self.rowStride * 0.45
            let maxOffset = CGFloat(max(folderItems.count - 1 - currentIndex, 0)) * Self.rowStride + Self.rowStride * 0.45
            visualOffsetY = min(max(rawOffset, minOffset), maxOffset)
        } else {
            visualOffsetY = 0
        }

        let rowFill: Color = if isDragging {
            HTMLSpecs.elevatedSurface
        } else if isEditing {
            HTMLSpecs.accentBlue.opacity(0.08)
        } else if isHovered && canReorder {
            HTMLSpecs.hoverBackground
        } else {
            HTMLSpecs.itemSurface
        }

        let borderColor: Color = if isDragging {
            HTMLSpecs.accentBlue.opacity(0.45)
        } else if isEditing {
            HTMLSpecs.accentBlue.opacity(0.55)
        } else {
            Color.clear
        }

        let dragGesture = DragGesture(minimumDistance: 4,
                                      coordinateSpace: .named(Self.itemsListCoordinateSpace))
            .onChanged { value in
                guard folderItems.count > 1 else { return }
                if draggedItemID == nil {
                    guard let initialIdx = folderItems.firstIndex(where: { $0.id == item.id }) else { return }
                    draggedItemID = item.id
                    dragStartIndex = initialIdx
                }
                guard draggedItemID == item.id,
                      let startIdx = dragStartIndex,
                      let activeIdx = folderItems.firstIndex(where: { $0.id == item.id }) else {
                    return
                }
                let translationY = value.location.y - value.startLocation.y
                dragTranslationY = translationY
                let targetIdx = FolderItemReorder.targetIndex(startIndex: startIdx,
                                                              translationY: translationY,
                                                              rowStride: Self.rowStride,
                                                              count: folderItems.count)
                if targetIdx != activeIdx {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        FolderItemReorder.move(&folderItems, from: activeIdx, to: targetIdx)
                    }
                }
            }
            .onEnded { _ in
                guard draggedItemID == item.id || draggedItemID == nil else { return }
                withAnimation(.easeOut(duration: 0.14)) {
                    resetDragState()
                }
            }

        return HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(canReorder ? (isDragging ? HTMLSpecs.textBodyMuted : HTMLSpecs.textTertiary) : HTMLSpecs.textQuaternary)
                .frame(width: 14)

            Image(nsImage: iconProvider.icon(for: item.action, size: CGSize(width: 22, height: 22)))
                .resizable()
                .interpolation(.high)
                .frame(width: 22, height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

            Text(item.displayName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(HTMLSpecs.textColor)
                .lineLimit(1)
                .truncationMode(.tail)

            Text(typeLabel(for: item.action))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(HTMLSpecs.textSecondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(HTMLSpecs.badgeBackground)
                )

            if isEditing {
                Text("编辑中")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(HTMLSpecs.accentBlue)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(HTMLSpecs.accentBlue.opacity(0.14))
                    )
            }

            Spacer(minLength: 4)

            if item.action.isEditableInFolder {
                Button {
                    startEditing(item: item, scrollProxy: scrollProxy)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(isEditing ? HTMLSpecs.accentBlue : HTMLSpecs.textTertiary)
                .help("编辑此子项")
            }

            Button {
                if draggedItemID == item.id {
                    resetDragState()
                }
                if editor.deleteItem(id: item.id, from: &folderItems) {
                    cancelEditWebFetch()
                }
                errorMessage = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(HTMLSpecs.textTertiary)
            .help("删除此子项")
        }
        .padding(.horizontal, 8)
        .frame(height: Self.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(rowFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1)
        )
        .shadow(color: isDragging ? HTMLSpecs.cardShadowColor : .clear,
                radius: isDragging ? 6 : 0,
                x: 0,
                y: isDragging ? 3 : 0)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                hoveredItemID = item.id
            } else if hoveredItemID == item.id {
                hoveredItemID = nil
            }
        }
        .offset(y: visualOffsetY)
        .zIndex(isDragging ? 10 : 0)
        .gesture(dragGesture, including: canReorder ? .all : .subviews)
    }

    private var addItemSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("添加子项")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(HTMLSpecs.textSecondary)

                Picker("", selection: $addKind) {
                    ForEach(FolderAddKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }

            if !canAddMoreItems {
                Text("已达到上限 \(SlotFolder.maxItemCount) 项，可编辑、删除或拖动调整已有项目顺序")
                    .font(.system(size: 11.5))
                    .foregroundStyle(HTMLSpecs.textTertiary)
                    .padding(.vertical, 6)
            } else {
                switch addKind {
                case .app:
                    FolderAppCandidatePicker(iconProvider: iconProvider,
                                             allCandidates: allCandidates,
                                             searchText: $appSearchText,
                                             highlightedApp: nil,
                                             onPickCandidate: { candidate in
                                                 appendItem(.app(candidate.toAppReference()))
                                             },
                                             onPickCustomApp: {
                                                 if let appRef = SlotFilePicker.pickAppReference() {
                                                     appendItem(.app(appRef))
                                                 }
                                             })
                case .webURL:
                    inlineWebAdder
                case .file:
                    inlineFileAdder
                case .shortcut:
                    inlineShortcutAdder
                case .systemAction:
                    inlineSystemActionAdder
                }
            }
        }
    }

    private var inlineWebAdder: some View {
        VStack(alignment: .leading, spacing: 10) {
            WebURLFormView(draft: $addWebDraft,
                           installedBrowsers: installedBrowsers,
                           iconProvider: iconProvider,
                           metadataFetcher: metadataFetcher,
                           previewFavicon: $addWebPreviewFavicon,
                           fetchTask: $addWebFetchTask,
                           isURLFieldFocused: $isAddURLFieldFocused,
                           compact: true)

            HStack {
                Spacer()
                Button("添加") {
                    addWebItem()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(addWebDraft.form.resolvedNormalizedURL == nil)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(HTMLSpecs.nestedSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(HTMLSpecs.footerBorder, lineWidth: 1)
        )
    }

    private var inlineFileAdder: some View {
        Button {
            if let leaf = SlotFilePicker.pickLeafAction() {
                appendItem(leaf)
            }
        } label: {
            Label("选择文件、文件夹或应用...", systemImage: "folder.badge.plus")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(HTMLSpecs.accentBlue)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(HTMLSpecs.accentBlue.opacity(0.10))
                )
        }
        .buttonStyle(.plain)
    }

    private var inlineShortcutAdder: some View {
        AppleShortcutPickerView(draft: $addShortcutDraft,
                                searchText: $addShortcutSearchText,
                                candidates: shortcutCandidates,
                                isLoading: isLoadingShortcuts,
                                hasLoaded: hasLoadedShortcuts,
                                scanError: shortcutScanError,
                                iconProvider: iconProvider,
                                compact: true,
                                saveButtonTitle: "添加",
                                onRefresh: onRefreshShortcuts,
                                onCommit: { ref in
                                    appendItem(.shortcut(ref))
                                    addShortcutDraft.reset()
                                    addShortcutSearchText = ""
                                })
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(HTMLSpecs.nestedSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(HTMLSpecs.footerBorder, lineWidth: 1)
            )
    }

    private var inlineSystemActionAdder: some View {
        SystemActionGridView(iconProvider: iconProvider,
                             selectedKind: nil,
                             compact: true,
                             onSelect: { kind in
                                 appendItem(.systemAction(kind))
                             })
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.red)
                    .lineLimit(1)
            } else {
                Text("仅支持单层子项，不可嵌套文件夹")
                    .font(.system(size: 11.5))
                    .foregroundStyle(HTMLSpecs.textTertiary)
            }

            Spacer()

            Button("取消") {
                cancelAllWebFetches()
                editor.cancelEditing()
                onCancel()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(HTMLSpecs.textBodyMuted)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)

            Button("保存文件夹") {
                saveFolder()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(HTMLSpecs.accentBlue)
            )
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(HTMLSpecs.subtleSurface)
    }

    // MARK: - Actions

    private func startEditing(item: FolderItem, scrollProxy: ScrollViewProxy) {
        errorMessage = nil
        cancelAllWebFetches()
        addWebDraft.form.cancelActiveFetch()
        editAppSearchText = ""
        editShortcutSearchText = ""

        guard editor.beginEditing(item: item) else { return }

        if case .shortcut = editor.session {
            onNeedShortcuts()
        }

        if case .webURL(_, let draft) = editor.session {
            onNeedInstalledBrowsers()
            if let iconFile = draft.form.cachedIconFileName,
               draft.form.cachedIconOwnerURL == draft.form.resolvedNormalizedURL {
                editWebPreviewFavicon = iconProvider.cachedFavicon(fileName: iconFile)
            } else {
                editWebPreviewFavicon = nil
            }
            let targetItemID = item.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                if self.editor.editingItemID == targetItemID {
                    self.isEditURLFieldFocused = true
                }
            }
        } else {
            isEditURLFieldFocused = false
        }

        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.18)) {
                scrollProxy.scrollTo(Self.editSectionAnchorID, anchor: .top)
            }
        }
    }

    private func cancelEditing() {
        cancelEditWebFetch()
        editor.cancelEditing()
        editAppSearchText = ""
        editShortcutSearchText = ""
        errorMessage = nil
    }

    private func replaceEditingApp(_ appRef: AppReference) {
        editor.applyAppReplacement(appRef, to: &folderItems)
        editAppSearchText = ""
        errorMessage = nil
    }

    private func saveEditedFileItem() {
        switch editor.saveFileEdit(to: &folderItems) {
        case .success:
            errorMessage = nil
        case .failure(let error):
            errorMessage = error.message
        }
    }

    private func saveEditedWebItem() {
        cancelEditWebFetch()
        switch editor.saveWebURLEdit(installedBrowsers: installedBrowsers, to: &folderItems) {
        case .success:
            errorMessage = nil
        case .failure(let error):
            errorMessage = error.message
        }
    }

    private func saveEditedShortcutItem() {
        switch editor.saveShortcutEdit(to: &folderItems) {
        case .success:
            editShortcutSearchText = ""
            errorMessage = nil
        case .failure(let error):
            errorMessage = error.message
        }
    }

    private func appendItem(_ action: LeafSlotAction) {
        guard canAddMoreItems else {
            errorMessage = "最多支持 \(SlotFolder.maxItemCount) 个项目"
            return
        }
        folderItems.append(FolderItem(action: action))
        errorMessage = nil
    }

    private func addWebItem() {
        guard let ref = addWebDraft.buildReference(installedBrowsers: installedBrowsers) else {
            errorMessage = "请输入有效网址"
            return
        }
        addWebFetchTask?.cancel()
        addWebFetchTask = nil
        appendItem(.webURL(ref))
        addWebDraft.reset()
        addWebPreviewFavicon = nil
    }

    private func cancelEditWebFetch() {
        editWebFetchTask?.cancel()
        editWebFetchTask = nil
        editWebPreviewFavicon = nil
    }

    private func cancelAllWebFetches() {
        addWebFetchTask?.cancel()
        addWebFetchTask = nil
        addWebPreviewFavicon = nil
        cancelEditWebFetch()
    }

    private func resetDragState() {
        draggedItemID = nil
        dragStartIndex = nil
        dragTranslationY = 0
    }

    private func saveFolder() {
        let trimmed = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "请先填写文件夹名称"
            return
        }
        cancelAllWebFetches()
        editor.cancelEditing()
        let folder = SlotFolder(id: folderID,
                                name: trimmed,
                                items: Array(folderItems.prefix(SlotFolder.maxItemCount)))
        onSave(folder)
    }

    private func typeLabel(for action: LeafSlotAction) -> String {
        switch action {
        case .app: return "应用"
        case .webURL: return "网址"
        case .file(let file): return file.isDirectory ? "目录" : "文件"
        case .systemAction: return "系统"
        case .shortcut: return "指令"
        }
    }
}
