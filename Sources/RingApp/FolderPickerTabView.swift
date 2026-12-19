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
        case .apps: return RingLocalization.text(.tabApps)
        case .webURL: return RingLocalization.text(.tabWebURL)
        case .shortcut: return RingLocalization.text(.tabShortcuts)
        case .folder: return RingLocalization.text(.tabFolder)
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
        case .app: return RingLocalization.text(.typeApp)
        case .webURL: return RingLocalization.text(.typeWebURL)
        case .file: return RingLocalization.text(.typeFile)
        case .shortcut: return RingLocalization.text(.typeShortcut)
        case .systemAction: return RingLocalization.text(.typeSystem)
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
    @Binding var folderCustomIcon: CustomSlotIcon?
    let onSave: (SlotFolder) -> Void
    let onCancel: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var localization = AppLocalization.shared

    @State private var isEditingFolderIcon: Bool = false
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
                        if isEditingFolderIcon {
                            let defaultFolder = SlotFolder(id: folderID, name: folderName, items: folderItems, customIcon: nil)
                            CustomIconPickerView(
                                customIcon: $folderCustomIcon,
                                defaultPreviewImage: iconProvider.icon(for: defaultFolder,
                                                                       size: CGSize(width: 38, height: 38),
                                                                       isDark: colorScheme == .dark),
                                iconProvider: iconProvider,
                                compact: true,
                                onDone: { isEditingFolderIcon = false }
                            )
                        }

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
            Button {
                isEditingFolderIcon.toggle()
            } label: {
                Image(nsImage: iconProvider.icon(for: SlotFolder(id: folderID,
                                                                 name: folderName,
                                                                 items: folderItems,
                                                                 customIcon: folderCustomIcon),
                                                 size: CGSize(width: 28, height: 28),
                                                 isDark: colorScheme == .dark))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(isEditingFolderIcon ? HTMLSpecs.accentBlue : Color.clear, lineWidth: 1.5)
                    )
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help(RingLocalization.text(.folderIconHelp))

            TextField(
                RingLocalization.text(.folderNamePlaceholder),
                text: $folderName,
                prompt: Text(RingLocalization.text(.folderNamePlaceholder)).foregroundColor(HTMLSpecs.textTertiary)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13.5, weight: .medium))
            .foregroundColor(HTMLSpecs.textColor)
            .onChange(of: folderName) { _ in
                errorMessage = nil
            }

            Button {
                isEditingFolderIcon.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: isEditingFolderIcon ? "chevron.up" : "paintbrush")
                        .font(.system(size: 10, weight: .medium))
                    Text(isEditingFolderIcon ? RingLocalization.text(.folderIconCollapse) : RingLocalization.text(.folderIconButton))
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(isEditingFolderIcon || folderCustomIcon != nil ? HTMLSpecs.accentBlue : HTMLSpecs.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(isEditingFolderIcon || folderCustomIcon != nil ? HTMLSpecs.accentBlue.opacity(0.12) : HTMLSpecs.badgeBackground)
                )
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help(RingLocalization.text(.folderIconButtonHelp))

            Text(RingLocalization.format(.folderCountRatio, folderItems.count, SlotFolder.maxItemCount))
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
            Text(RingLocalization.text(.folderItemsHeader))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(HTMLSpecs.textSecondary)

            if folderItems.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.system(size: 12))
                        .foregroundStyle(HTMLSpecs.textTertiary)
                    Text(RingLocalization.format(.folderEmptyHint, SlotFolder.maxItemCount))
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
        FolderItemRowView(
            item: item,
            folderItems: $folderItems,
            iconProvider: iconProvider,
            isDark: colorScheme == .dark,
            isEditing: editor.editingItemID == item.id,
            draggedItemID: $draggedItemID,
            dragStartIndex: $dragStartIndex,
            dragTranslationY: $dragTranslationY,
            hoveredItemID: $hoveredItemID,
            coordinateSpaceName: Self.itemsListCoordinateSpace,
            rowHeight: Self.rowHeight,
            rowStride: Self.rowStride,
            onEdit: {
                startEditing(item: item, scrollProxy: scrollProxy)
            },
            onDelete: {
                if draggedItemID == item.id {
                    resetDragState()
                }
                if editor.deleteItem(id: item.id, from: &folderItems) {
                    cancelEditWebFetch()
                }
                errorMessage = nil
            },
            onResetDrag: {
                resetDragState()
            }
        )
    }

    private var addItemSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(RingLocalization.text(.folderAddItemTitle))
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
                .pointingHandCursor()
            }

            if !canAddMoreItems {
                Text(RingLocalization.format(.folderMaxReachedHint, SlotFolder.maxItemCount))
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
                Button(RingLocalization.text(.commonAdd)) {
                    addWebItem()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .pointingHandCursor()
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
            Label(RingLocalization.text(.folderChooseFileAppButton), systemImage: "folder.badge.plus")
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
        .pointingHandCursor()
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
                                saveButtonTitle: RingLocalization.text(.commonAdd),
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
                Text(RingLocalization.text(.folderSingleLayerHint))
                    .font(.system(size: 11.5))
                    .foregroundStyle(HTMLSpecs.textTertiary)
            }

            Spacer()

            Button(RingLocalization.text(.commonCancel)) {
                cancelAllWebFetches()
                editor.cancelEditing()
                onCancel()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(HTMLSpecs.textBodyMuted)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .pointingHandCursor()

            Button(RingLocalization.text(.folderSaveButton)) {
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
            .pointingHandCursor()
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
            errorMessage = RingLocalization.format(.folderErrorMaxItems, SlotFolder.maxItemCount)
            return
        }
        folderItems.append(FolderItem(action: action))
        errorMessage = nil
    }

    private func addWebItem() {
        guard let ref = addWebDraft.buildReference(installedBrowsers: installedBrowsers) else {
            errorMessage = RingLocalization.text(.folderErrorInvalidURL)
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
            errorMessage = RingLocalization.text(.folderErrorMissingName)
            return
        }
        cancelAllWebFetches()
        editor.cancelEditing()
        let folder = SlotFolder(id: folderID,
                                name: trimmed,
                                items: Array(folderItems.prefix(SlotFolder.maxItemCount)),
                                customIcon: folderCustomIcon)
        onSave(folder)
    }
}
