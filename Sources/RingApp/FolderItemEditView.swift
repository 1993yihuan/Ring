import AppKit
import RingCore
import SwiftUI
import UniformTypeIdentifiers

/// Shared file/bundle picker for both the "快捷功能" tab and "文件夹" child-item builder.
@MainActor
enum SlotFilePicker {
    static func pickLeafAction() -> LeafSlotAction? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        if url.pathExtension.lowercased() == "app" {
            let bundle = Bundle(url: url)
            let appRef = AppReference(bundleIdentifier: bundle?.bundleIdentifier,
                                      displayName: FileManager.default.displayName(atPath: url.path),
                                      path: url.path)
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
                                      path: url.path))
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

    private var filteredCandidates: [QuickAppCandidate] {
        QuickAppFilter.filter(candidates: allCandidates, query: searchText)
    }

    var body: some View {
        let candidates = filteredCandidates
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.black.opacity(0.4))
                TextField(
                    "筛选应用...",
                    text: $searchText,
                    prompt: Text("筛选应用...").foregroundColor(Color.black.opacity(0.35))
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
                            .foregroundStyle(Color.black.opacity(0.35))
                    }
                    .buttonStyle(.plain)
                }

                if !allCandidates.isEmpty {
                    Text("共 \(candidates.count) 项")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.black.opacity(0.40))
                }

                Button("自选") {
                    onPickCustomApp()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(HTMLSpecs.accentBlue)
                .help("从访达浏览选择本地 .app 应用")
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.black.opacity(0.04))
            )

            if candidates.isEmpty {
                HStack(spacing: 8) {
                    Text(allCandidates.isEmpty
                         ? "正在扫描本机应用..."
                         : (searchText.isEmpty ? "未找到可用应用" : "未找到匹配“\(searchText)”的应用"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.black.opacity(0.45))

                    Spacer()

                    Button("浏览 .app…") {
                        onPickCustomApp()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .font(.system(size: 11))
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 8)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.black.opacity(0.025))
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
                                    .fill(isCurrent ? HTMLSpecs.accentBlue.opacity(0.12) : Color.black.opacity(0.035))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(isCurrent ? HTMLSpecs.accentBlue.opacity(0.45) : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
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
                if case .file(_, _, _, let displayName, _, _, _) = editor.session {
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("编辑子项")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(HTMLSpecs.accentBlue)

                Text("正在编辑：\(editingItem.displayName)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.65))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()

                if case .app = editor.session {
                    Button("取消编辑") {
                        onCancelEdit()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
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
                        Button("取消编辑") {
                            onCancelEdit()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("保存修改") {
                            onSaveWebURL()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(editWebDraftBinding.wrappedValue.form.resolvedNormalizedURL == nil)
                    }
                }
                .padding(12)
                .background(editContainerBackground)
                .overlay(editContainerBorder)

            case .file(_, _, let path, let displayName, let isDirectory, let bookmarkData, let pendingApp):
                editFileForm(path: path,
                             displayName: displayName,
                             isDirectory: isDirectory,
                             bookmarkData: bookmarkData,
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
                        Button("取消编辑") {
                            onCancelEdit()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("保存修改") {
                            onSaveShortcut()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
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
    }

    private func editFileForm(path: String,
                              displayName: String,
                              isDirectory: Bool,
                              bookmarkData: Data?,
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
                                                   bookmarkData: bookmarkData)
                    Image(nsImage: iconProvider.icon(forFile: previewRef))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 34, height: 34)
                }

                Text(pendingApp?.path ?? path)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.black.opacity(0.70))
                    .lineLimit(2)
                    .truncationMode(.middle)

                Spacer()

                Button("重新选择…") {
                    if let leaf = SlotFilePicker.pickLeafAction() {
                        editor.applyFilePickerResult(leaf)
                        onClearError()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let pendingApp {
                Text("已改选应用「\(pendingApp.displayName)」，保存后将转为应用项")
                    .font(.system(size: 11.5))
                    .foregroundStyle(HTMLSpecs.accentBlue)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text("显示名称")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.black.opacity(0.65))

                    TextField(
                        "输入显示名称",
                        text: editFileDisplayNameBinding,
                        prompt: Text("输入显示名称").foregroundColor(Color.black.opacity(0.35))
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundColor(HTMLSpecs.textColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.12), lineWidth: 1)
                    )
                }
            }

            HStack(spacing: 8) {
                Spacer()
                Button("取消编辑") {
                    onCancelEdit()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("保存修改") {
                    onSaveFile()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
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
