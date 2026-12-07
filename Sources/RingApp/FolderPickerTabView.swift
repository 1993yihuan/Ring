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

/// Shared file/bundle picker for both the "快捷功能" tab and "文件夹" child-item builder.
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
}

private enum FolderAddKind: String, CaseIterable, Identifiable {
    case app
    case webURL
    case file
    case lockScreen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .app: return "应用"
        case .webURL: return "网址"
        case .file: return "文件"
        case .lockScreen: return "锁屏"
        }
    }
}

/// Fourth tab ("文件夹") inside QuickAppPickerView: creates or edits a concentric outer-arc folder
/// containing up to 6 non-nested leaf actions.
struct FolderPickerTabView: View {
    let iconProvider: SlotIconProvider
    let allCandidates: [QuickAppCandidate]
    @Binding var folderID: UUID
    @Binding var folderName: String
    @Binding var folderItems: [FolderItem]
    let onSave: (SlotFolder) -> Void
    let onCancel: () -> Void

    @State private var addKind: FolderAddKind = .app
    @State private var appSearchText: String = ""
    @State private var webForm = WebURLFormState()
    @State private var errorMessage: String?
    @State private var draggedItemID: UUID?
    @State private var dragStartIndex: Int?
    @State private var dragTranslationY: CGFloat = 0
    @State private var hoveredItemID: UUID?

    private static let itemsListCoordinateSpace = "FolderItemsReorderSpace"
    private static let rowHeight: CGFloat = 34
    private static let rowSpacing: CGFloat = 4
    private static let rowStride: CGFloat = rowHeight + rowSpacing

    private var filteredCandidates: [QuickAppCandidate] {
        QuickAppFilter.filter(candidates: allCandidates, query: appSearchText)
    }

    private var canAddMoreItems: Bool {
        folderItems.count < SlotFolder.maxItemCount
    }

    var body: some View {
        VStack(spacing: 0) {
            folderHeader
            Rectangle().fill(Color.black.opacity(0.06)).frame(height: 1)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 10) {
                    itemsSection
                    addItemSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(Color.black.opacity(0.07)).frame(height: 1)
            footerBar
        }
        .onDisappear {
            resetDragState()
        }
        .onChange(of: folderItems.count) { _ in
            if let draggedItemID,
               !folderItems.contains(where: { $0.id == draggedItemID }) {
                resetDragState()
            }
        }
    }

    private var folderHeader: some View {
        HStack(spacing: 10) {
            Image(nsImage: iconProvider.icon(for: SlotFolder(id: folderID, name: folderName, items: folderItems),
                                             size: CGSize(width: 28, height: 28)))
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            TextField(
                "输入文件夹名称（如：工作流）",
                text: $folderName,
                prompt: Text("输入文件夹名称（如：工作流）").foregroundColor(Color.black.opacity(0.35))
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13.5, weight: .medium))
            .foregroundColor(HTMLSpecs.textColor)
            .onChange(of: folderName) { _ in
                errorMessage = nil
            }

            Text("\(folderItems.count) / \(SlotFolder.maxItemCount) 项")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(canAddMoreItems ? Color.black.opacity(0.45) : HTMLSpecs.accentBlue)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(canAddMoreItems ? Color.black.opacity(0.05) : HTMLSpecs.accentBlue.opacity(0.12))
                )
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    private var itemsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("文件夹内项目（拖动排序，顺时针沿外弧排列）")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.55))

            if folderItems.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.black.opacity(0.35))
                    Text("暂无项目，可从下方添加最多 \(SlotFolder.maxItemCount) 项")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.black.opacity(0.42))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
                .padding(.horizontal, 10)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.black.opacity(0.025))
                )
            } else {
                VStack(spacing: Self.rowSpacing) {
                    ForEach(folderItems) { item in
                        itemRow(item: item)
                    }
                }
                .coordinateSpace(name: Self.itemsListCoordinateSpace)
            }
        }
    }

    private func itemRow(item: FolderItem) -> some View {
        let canReorder = folderItems.count > 1
        let isDragging = (draggedItemID == item.id)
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
            Color.white
        } else if isHovered && canReorder {
            Color.black.opacity(0.06)
        } else {
            Color.black.opacity(0.035)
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
                .foregroundStyle(canReorder ? Color.black.opacity(isDragging ? 0.68 : 0.36) : Color.black.opacity(0.16))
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
                .foregroundStyle(Color.black.opacity(0.50))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.black.opacity(0.05))
                )

            Spacer(minLength: 4)

            Button {
                if draggedItemID == item.id {
                    resetDragState()
                }
                folderItems.removeAll { $0.id == item.id }
                errorMessage = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.black.opacity(0.38))
        }
        .padding(.horizontal, 8)
        .frame(height: Self.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(rowFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isDragging ? HTMLSpecs.accentBlue.opacity(0.45) : Color.clear, lineWidth: 1)
        )
        .shadow(color: isDragging ? Color.black.opacity(0.12) : .clear,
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
                    .foregroundStyle(Color.black.opacity(0.55))

                Picker("", selection: $addKind) {
                    ForEach(FolderAddKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 260)
            }

            if !canAddMoreItems {
                Text("已达到上限 \(SlotFolder.maxItemCount) 项，可先删除或调整已有项目顺序")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.black.opacity(0.45))
                    .padding(.vertical, 6)
            } else {
                switch addKind {
                case .app:
                    inlineAppAdder
                case .webURL:
                    inlineWebAdder
                case .file:
                    inlineFileAdder
                case .lockScreen:
                    inlineLockScreenAdder
                }
            }
        }
    }

    private var inlineAppAdder: some View {
        let candidates = filteredCandidates
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.black.opacity(0.4))
                TextField(
                    "筛选应用...",
                    text: $appSearchText,
                    prompt: Text("筛选应用...").foregroundColor(Color.black.opacity(0.35))
                )
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundColor(HTMLSpecs.textColor)

                if !appSearchText.isEmpty {
                    Button {
                        appSearchText = ""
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
                    if let leaf = SlotFilePicker.pickLeafAction() {
                        appendItem(leaf)
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(HTMLSpecs.accentBlue)
                .help("从访达浏览选择本地应用")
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
                         : (appSearchText.isEmpty ? "未找到可用应用" : "未找到匹配“\(appSearchText)”的应用"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.black.opacity(0.45))

                    Spacer()

                    Button("浏览 .app…") {
                        if let leaf = SlotFilePicker.pickLeafAction() {
                            appendItem(leaf)
                        }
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
                        Button {
                            appendItem(.app(candidate.toAppReference()))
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
                                    .fill(Color.black.opacity(0.035))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var inlineWebAdder: some View {
        HStack(spacing: 6) {
            TextField(
                "网址（例如 apple.com）",
                text: Binding(
                    get: { webForm.urlInput },
                    set: { webForm.updateURLInput($0) }
                ),
                prompt: Text("网址（例如 apple.com）").foregroundColor(Color.black.opacity(0.35))
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12))

            TextField(
                "名称（可选）",
                text: Binding(
                    get: { webForm.displayName },
                    set: { webForm.updateDisplayName($0) }
                ),
                prompt: Text("名称（可选）").foregroundColor(Color.black.opacity(0.35))
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12))
            .frame(width: 120)

            Button("添加") {
                addWebItem()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(webForm.resolvedNormalizedURL == nil)
        }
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

    private var inlineLockScreenAdder: some View {
        Button {
            appendItem(.systemAction(.lockScreen))
        } label: {
            Label("添加「锁屏」动作", systemImage: "lock.fill")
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
                    .foregroundStyle(Color.black.opacity(0.42))
            }

            Spacer()

            Button("取消") {
                onCancel()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.black.opacity(0.65))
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
        .background(Color.black.opacity(0.015))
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
        guard let ref = webForm.buildReference(preferredBrowser: nil) else {
            errorMessage = "请输入有效网址"
            return
        }
        appendItem(.webURL(ref))
        webForm = WebURLFormState()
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
        case .systemAction: return "快捷"
        }
    }
}
