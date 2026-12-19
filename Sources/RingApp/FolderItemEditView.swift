import AppKit
import RingCore
import SwiftUI
import UniformTypeIdentifiers

/// Shared file/bundle picker for both the "快捷功能" tab and "文件夹" child-item builder.
@MainActor
enum SlotFilePicker {
    static func pickLeafAction() -> LeafSlotAction? {
        let panel = NSOpenPanel()
        panel.title = RingLocalization.text(.openPanelChooseFileTitle)
        panel.prompt = RingLocalization.text(.openPanelChooseButton)
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        if url.pathExtension.lowercased() == "app" {
            let bundle = Bundle(url: url)
            let appRef = AppReference(bundleIdentifier: bundle?.bundleIdentifier,
                                      displayName: FileManager.default.displayName(atPath: url.path),
                                      path: url.path,
                                      bookmarkData: SlotPathResolver.makeBookmarkData(for: url))
            return .app(appRef)
        }

        var isDirObj: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirObj)
        let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        let ref = FileReference(path: url.path,
                                displayName: FileManager.default.displayName(atPath: url.path),
                                isDirectory: isDirObj.boolValue,
                                bookmarkData: bookmark)
        return .file(ref)
    }

    enum AppPickResult {
        case selected(AppReference)
        case invalidExtension
        case cancelled
    }

    static func pickAppResult() -> AppPickResult {
        let panel = NSOpenPanel()
        panel.title = RingLocalization.text(.openPanelChooseAppTitle)
        panel.prompt = RingLocalization.text(.openPanelChooseButton)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return .cancelled }
        guard url.pathExtension.lowercased() == "app" else { return .invalidExtension }
        let bundle = Bundle(url: url)
        return .selected(AppReference(bundleIdentifier: bundle?.bundleIdentifier,
                                      displayName: FileManager.default.displayName(atPath: url.path),
                                      path: url.path,
                                      bookmarkData: SlotPathResolver.makeBookmarkData(for: url)))
    }

    static func pickAppReference() -> AppReference? {
        if case .selected(let reference) = pickAppResult() {
            return reference
        }
        return nil
    }
}

/// Searchable 4-column app grid + Finder `.app` picker shared by folder item addition and app replacement.
struct FolderAppCandidatePicker: View {
    let iconProvider: SlotIconProvider
    let allCandidates: [QuickAppCandidate]
    @Binding var searchText: String
    let highlightedApp: AppReference?
    let onPickCandidate: (QuickAppCandidate) -> Void
    let onPickCustomApp: () -> Void
    @ObservedObject private var localization = AppLocalization.shared

    private var filteredCandidates: [QuickAppCandidate] {
        QuickAppFilter.filter(candidates: allCandidates, query: searchText)
    }

    var body: some View {
        let candidates = filteredCandidates
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(HTMLSpecs.textTertiary)
                TextField(
                    RingLocalization.text(.folderItemFilterApps),
                    text: $searchText,
                    prompt: Text(RingLocalization.text(.folderItemFilterApps)).foregroundColor(HTMLSpecs.textTertiary)
                )
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundColor(HTMLSpecs.textColor)

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(HTMLSpecs.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                }

                if !allCandidates.isEmpty {
                    Text(RingLocalization.format(.commonTotalCount, candidates.count))
                        .font(.system(size: 10.5))
                        .foregroundStyle(HTMLSpecs.textTertiary)
                }

                Button(RingLocalization.text(.folderItemCustomApp)) {
                    onPickCustomApp()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(HTMLSpecs.accentBlue)
                .pointingHandCursor()
                .help(RingLocalization.text(.folderItemCustomAppHelp))
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(HTMLSpecs.inputBackground)
            )

            if candidates.isEmpty {
                HStack(spacing: 8) {
                    Text(allCandidates.isEmpty
                         ? RingLocalization.text(.appScanning)
                         : (searchText.isEmpty ? RingLocalization.text(.appEmptyNone) : RingLocalization.format(.appEmptyNoMatch, searchText)))
                        .font(.system(size: 11.5))
                        .foregroundStyle(HTMLSpecs.textTertiary)

                    Spacer()

                    Button(RingLocalization.text(.folderItemBrowseApp)) {
                        onPickCustomApp()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .font(.system(size: 11))
                    .pointingHandCursor()
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 8)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(HTMLSpecs.nestedSurface)
                )
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(candidates) { candidate in
                        let isCurrent = isMatchingApp(candidate: candidate, target: highlightedApp)
                        Button {
                            onPickCandidate(candidate)
                        } label: {
                            HStack(spacing: 5) {
                                Image(nsImage: iconProvider.icon(for: candidate, size: CGSize(width: 18, height: 18)))
                                    .resizable()
                                    .frame(width: 18, height: 18)
                                Text(candidate.name)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isCurrent ? HTMLSpecs.accentBlue.opacity(0.12) : HTMLSpecs.itemSurface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(isCurrent ? HTMLSpecs.accentBlue.opacity(0.45) : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                    }
                }
            }
        }
    }

    private func isMatchingApp(candidate: QuickAppCandidate, target: AppReference?) -> Bool {
        guard let target else { return false }
        if let candidateBundleID = candidate.bundleIdentifier,
           let targetBundleID = target.bundleIdentifier,
           candidateBundleID == targetBundleID {
            return true
        }
        return candidate.path == target.path
    }
}

/// In-place edit form rendered below the folder item list when an item is being edited.
struct FolderItemEditSectionView: View {
    let editingItem: FolderItem
    @Binding var editor: FolderItemEditorState
    @Binding var editAppSearchText: String
    @Binding var editShortcutSearchText: String
    @Binding var editWebPreviewFavicon: NSImage?
    @Binding var editWebFetchTask: Task<Void, Never>?
    var isEditURLFieldFocused: FocusState<Bool>.Binding
    let iconProvider: SlotIconProvider
    let metadataFetcher: WebMetadataFetcher
    let allCandidates: [QuickAppCandidate]
    let installedBrowsers: [AppReference]
    let shortcutCandidates: [AppleShortcutCandidate]
    let isLoadingShortcuts: Bool
    let hasLoadedShortcuts: Bool
    let shortcutScanError: String?
    let onRefreshShortcuts: () -> Void
    let onCancelEdit: () -> Void
    let onReplaceApp: (AppReference) -> Void
    let onSaveFile: () -> Void
    let onSaveWebURL: () -> Void
    let onSaveShortcut: () -> Void
    let onClearError: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var localization = AppLocalization.shared
    @State private var isFileCustomIconExpanded: Bool = false

    private var editShortcutDraftBinding: Binding<ShortcutDraft> {
        Binding(
            get: {
                if case .shortcut(_, let draft) = editor.session {
                    return draft
                }
                return ShortcutDraft()
            },
            set: { newDraft in
                guard case .shortcut(let itemID, _) = editor.session else { return }
                onClearError()
                editor.session = .shortcut(itemID: itemID, draft: newDraft)
            }
        )
    }

    private var editWebDraftBinding: Binding<WebURLDraft> {
        Binding(
            get: {
                if case .webURL(_, let draft) = editor.session {
                    return draft
                }
                return WebURLDraft()
            },
            set: { newDraft in
                guard case .webURL(let itemID, _) = editor.session else { return }
                editor.session = .webURL(itemID: itemID, draft: newDraft)
            }
        )
    }

    private var editFileDisplayNameBinding: Binding<String> {
        Binding(
            get: {
                if case .file(_, _, _, let displayName, _, _, _, _) = editor.session {
                    return displayName
                }
                return ""
            },
            set: { newValue in
                onClearError()
                editor.updateFileDisplayName(newValue)
            }
        )
    }

    private var editFileCustomIconBinding: Binding<CustomSlotIcon?> {
        Binding(
            get: {
                if case .file(_, _, _, _, _, _, let customIcon, _) = editor.session {
                    return customIcon
                }
                return nil
            },
            set: { newValue in
                onClearError()
                editor.updateFileCustomIcon(newValue)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(RingLocalization.text(.folderItemEditTitle))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(HTMLSpecs.accentBlue)

                Text(RingLocalization.format(.folderItemEditingName, editingItem.displayName))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(HTMLSpecs.textBodyMuted)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()

                if case .app = editor.session {
                    Button(RingLocalization.text(.folderItemCancelEdit)) {
                        onCancelEdit()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointingHandCursor()
                }
            }

            switch editor.session {
            case .webURL(let itemID, _):
                VStack(alignment: .leading, spacing: 10) {
                    WebURLFormView(draft: editWebDraftBinding,
                                   installedBrowsers: installedBrowsers,
                                   iconProvider: iconProvider,
                                   metadataFetcher: metadataFetcher,
                                   previewFavicon: $editWebPreviewFavicon,
                                   fetchTask: $editWebFetchTask,
                                   isURLFieldFocused: isEditURLFieldFocused,
                                   compact: true)
                        .id(itemID)

                    HStack(spacing: 8) {
                        Spacer()
                        Button(RingLocalization.text(.folderItemCancelEdit)) {
                            onCancelEdit()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointingHandCursor()

                        Button(RingLocalization.text(.folderItemSaveChanges)) {
                            onSaveWebURL()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .pointingHandCursor()
                        .disabled(editWebDraftBinding.wrappedValue.form.resolvedNormalizedURL == nil)
                    }
                }
                .padding(12)
                .background(editContainerBackground)
                .overlay(editContainerBorder)

            case .file(_, _, let path, let displayName, let isDirectory, let bookmarkData, let customIcon, let pendingApp):
                editFileForm(path: path,
                             displayName: displayName,
                             isDirectory: isDirectory,
                             bookmarkData: bookmarkData,
                             customIcon: customIcon,
                             pendingApp: pendingApp)

            case .app(_, let currentApp):
                FolderAppCandidatePicker(iconProvider: iconProvider,
                                         allCandidates: allCandidates,
                                         searchText: $editAppSearchText,
                                         highlightedApp: currentApp,
                                         onPickCandidate: { candidate in
                                             onReplaceApp(candidate.toAppReference())
                                         },
                                         onPickCustomApp: {
                                             if let appRef = SlotFilePicker.pickAppReference() {
                                                 onReplaceApp(appRef)
                                             }
                                         })
                    .padding(10)
                    .background(editContainerBackground)
                    .overlay(editContainerBorder)

            case .shortcut(let itemID, _):
                VStack(alignment: .leading, spacing: 10) {
                    AppleShortcutPickerView(draft: editShortcutDraftBinding,
                                            searchText: $editShortcutSearchText,
                                            candidates: shortcutCandidates,
                                            isLoading: isLoadingShortcuts,
                                            hasLoaded: hasLoadedShortcuts,
                                            scanError: shortcutScanError,
                                            iconProvider: iconProvider,
                                            compact: true,
                                            saveButtonTitle: nil,
                                            onRefresh: onRefreshShortcuts,
                                            onCommit: { _ in
                                                onSaveShortcut()
                                            })
                        .id(itemID)

                    HStack(spacing: 8) {
                        Spacer()
                        Button(RingLocalization.text(.folderItemCancelEdit)) {
                            onCancelEdit()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointingHandCursor()

                        Button(RingLocalization.text(.folderItemSaveChanges)) {
                            onSaveShortcut()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .pointingHandCursor()
                        .disabled(!editShortcutDraftBinding.wrappedValue.isValid)
                    }
                }
                .padding(12)
                .background(editContainerBackground)
                .overlay(editContainerBorder)

            case .none:
                EmptyView()
            }
        }
        .onChange(of: editingItem.id) { _ in
            isFileCustomIconExpanded = false
        }
    }

    private func editFileForm(path: String,
                              displayName: String,
                              isDirectory: Bool,
                              bookmarkData: Data?,
                              customIcon: CustomSlotIcon?,
                              pendingApp: AppReference?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let pendingApp {
                    Image(nsImage: iconProvider.icon(forApp: pendingApp, size: CGSize(width: 34, height: 34)))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 34, height: 34)
                } else {
                    let previewRef = FileReference(path: path,
                                                   displayName: displayName,
                                                   isDirectory: isDirectory,
                                                   bookmarkData: bookmarkData,
                                                   customIcon: customIcon)
                    Image(nsImage: iconProvider.icon(forFile: previewRef,
                                                     size: CGSize(width: 34, height: 34),
                                                     isDark: colorScheme == .dark))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 34, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                Text(pendingApp?.path ?? path)
                    .font(.system(size: 11.5))
                    .foregroundStyle(HTMLSpecs.textBodyMuted)
                    .lineLimit(2)
                    .truncationMode(.middle)

                Spacer()

                Button(RingLocalization.text(.folderItemRechoose)) {
                    if let leaf = SlotFilePicker.pickLeafAction() {
                        editor.applyFilePickerResult(leaf)
                        onClearError()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .pointingHandCursor()
            }

            if let pendingApp {
                Text(RingLocalization.format(.folderItemConvertedToApp, pendingApp.displayName))
                    .font(.system(size: 11.5))
                    .foregroundStyle(HTMLSpecs.accentBlue)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text(RingLocalization.text(.commonDisplayName))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(HTMLSpecs.textBodyMuted)

                    TextField(
                        RingLocalization.text(.folderItemDisplayNamePlaceholder),
                        text: editFileDisplayNameBinding,
                        prompt: Text(RingLocalization.text(.folderItemDisplayNamePlaceholder)).foregroundColor(HTMLSpecs.textTertiary)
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
                }

                let defaultRef = FileReference(path: path,
                                               displayName: displayName,
                                               isDirectory: isDirectory,
                                               bookmarkData: bookmarkData,
                                               customIcon: nil)
                CustomIconDisclosureBlock(
                    customIcon: editFileCustomIconBinding,
                    isExpanded: $isFileCustomIconExpanded,
                    defaultPreviewImage: iconProvider.icon(forFile: defaultRef,
                                                           size: CGSize(width: 34, height: 34),
                                                           isDark: colorScheme == .dark),
                    iconProvider: iconProvider,
                    compact: true
                )
            }

            HStack(spacing: 8) {
                Spacer()
                Button(RingLocalization.text(.folderItemCancelEdit)) {
                    onCancelEdit()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .pointingHandCursor()

                Button(RingLocalization.text(.folderItemSaveChanges)) {
                    onSaveFile()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .pointingHandCursor()
                .disabled(!editor.canSaveFileEdit)
            }
        }
        .padding(12)
        .background(editContainerBackground)
        .overlay(editContainerBorder)
    }

    private var editContainerBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(HTMLSpecs.accentBlue.opacity(0.04))
    }

    private var editContainerBorder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(HTMLSpecs.accentBlue.opacity(0.22), lineWidth: 1)
    }
}
