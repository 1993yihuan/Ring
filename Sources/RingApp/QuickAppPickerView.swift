import AppKit
import RingCore
import SwiftUI
import UniformTypeIdentifiers

/// Target slot information captured when opening the unified slot action picker.
struct PickerTarget: Identifiable, Equatable {
    let slotID: UUID
    let slotIndex: Int
    let initialAction: SlotAction?
    var id: UUID { slotID }
}

/// Unified 4-tab slot action picker ("应用" | "网址" | "快捷功能" | "文件夹").
/// Preserves the 520pt Spotlight-style light card aesthetic and full keyboard/IME support.
struct QuickAppPickerView: View {
    let target: PickerTarget
    let scanner: QuickAppScanner
    let iconProvider: SlotIconProvider
    let metadataFetcher: WebMetadataFetcher
    let onSelectAction: (SlotAction) -> Void
    let onBrowseCustomApp: () -> Void
    let onCancel: () -> Void

    @State private var selectedTab: PickerTab

    // Apps tab state
    @State private var searchText: String = ""
    @State private var allCandidates: [QuickAppCandidate] = []
    @State private var selectedIndex: Int = 0
    @State private var hoveredCandidateID: String?
    @State private var isLoadingApps: Bool = true
    @State private var keyMonitor: Any?

    // Web URL tab state
    @State private var urlDraft: WebURLDraft
    @State private var previewFavicon: NSImage?
    @State private var fetchTask: Task<Void, Never>?
    @State private var installedBrowsers: [AppReference] = []
    @State private var hasRequestedInstalledBrowsers: Bool = false

    // Shortcut (File / Folder / Lock Screen) tab state
    @State private var selectedFilePath: String = ""
    @State private var selectedFileIsDirectory: Bool = false
    @State private var fileDisplayName: String = ""
    @State private var fileBookmarkData: Data?
    @State private var shortcutError: String?
    @State private var isChooseFileHovered: Bool = false
    @State private var isLockScreenHovered: Bool = false

    // Folder tab state
    @State private var folderID: UUID = UUID()
    @State private var folderName: String = ""
    @State private var folderItems: [FolderItem] = []

    @FocusState private var isSearchFocused: Bool
    @FocusState private var isURLFieldFocused: Bool

    static let panelSize = CGSize(width: 520, height: 460)

    private static let gridColumnCount = 4
    private static let gridColumnSpacing: CGFloat = 8
    private static let footerHeight: CGFloat = 44
    private static let footerHorizontalPadding: CGFloat = 16

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: gridColumnSpacing),
        count: gridColumnCount
    )

    init(target: PickerTarget,
         scanner: QuickAppScanner = QuickAppScanner(),
         iconProvider: SlotIconProvider,
         metadataFetcher: WebMetadataFetcher,
         initialCandidates: [QuickAppCandidate]? = nil,
         onSelectAction: @escaping (SlotAction) -> Void,
         onBrowseCustomApp: @escaping () -> Void,
         onCancel: @escaping () -> Void) {
        self.target = target
        self.scanner = scanner
        self.iconProvider = iconProvider
        self.metadataFetcher = metadataFetcher
        self.onSelectAction = onSelectAction
        self.onBrowseCustomApp = onBrowseCustomApp
        self.onCancel = onCancel

        if let initial = initialCandidates {
            self._allCandidates = State(initialValue: initial)
            self._isLoadingApps = State(initialValue: false)
        }

        switch target.initialAction {
        case .webURL(let web):
            self._selectedTab = State(initialValue: .webURL)
            self._urlDraft = State(initialValue: WebURLDraft(initialReference: web))
        case .file(let file):
            self._selectedTab = State(initialValue: .shortcut)
            self._urlDraft = State(initialValue: WebURLDraft())
            self._selectedFilePath = State(initialValue: file.path)
            self._selectedFileIsDirectory = State(initialValue: file.isDirectory)
            self._fileDisplayName = State(initialValue: file.displayName)
            self._fileBookmarkData = State(initialValue: file.bookmarkData)
        case .systemAction:
            self._selectedTab = State(initialValue: .shortcut)
            self._urlDraft = State(initialValue: WebURLDraft())
        case .folder(let folder):
            self._selectedTab = State(initialValue: .folder)
            self._urlDraft = State(initialValue: WebURLDraft())
            self._folderID = State(initialValue: folder.id)
            self._folderName = State(initialValue: folder.name)
            self._folderItems = State(initialValue: folder.items)
        case .app, .none:
            self._selectedTab = State(initialValue: .apps)
            self._urlDraft = State(initialValue: WebURLDraft())
        }
    }

    private var filteredCandidates: [QuickAppCandidate] {
        QuickAppFilter.filter(candidates: allCandidates, query: searchText)
    }

    var body: some View {
        VStack(spacing: 0) {
            tabHeader
            Rectangle()
                .fill(Color.black.opacity(0.07))
                .frame(height: 1)

            switch selectedTab {
            case .apps:
                appsTabContent
            case .webURL:
                webURLTabContent
            case .shortcut:
                shortcutTabContent
            case .folder:
                FolderPickerTabView(iconProvider: iconProvider,
                                    metadataFetcher: metadataFetcher,
                                    allCandidates: allCandidates,
                                    installedBrowsers: installedBrowsers,
                                    onNeedInstalledBrowsers: { loadInstalledBrowsers() },
                                    folderID: $folderID,
                                    folderName: $folderName,
                                    folderItems: $folderItems,
                                    onSave: { folder in
                                        removeMonitor()
                                        onSelectAction(.folder(folder))
                                    },
                                    onCancel: { closePicker() })
            }
        }
        .padding(1)
        .frame(width: Self.panelSize.width, height: Self.panelSize.height)
        .background(Color.white.opacity(0.95))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.black.opacity(0.10), lineWidth: 1)
        )
        .preferredColorScheme(.light)
        .onAppear {
            setupMonitor()
            loadCandidates()
            if selectedTab == .webURL {
                loadInstalledBrowsers()
            }
            if let iconFile = urlDraft.form.cachedIconFileName,
               urlDraft.form.cachedIconOwnerURL == urlDraft.form.resolvedNormalizedURL {
                previewFavicon = iconProvider.cachedFavicon(fileName: iconFile)
            }
            focusActiveFieldForCurrentTab()
        }
        .onChange(of: selectedTab) { newTab in
            if newTab == .webURL {
                loadInstalledBrowsers()
            }
            focusActiveFieldForCurrentTab()
        }
        .onDisappear {
            fetchTask?.cancel()
            fetchTask = nil
            removeMonitor()
        }
    }

    private func focusActiveFieldForCurrentTab() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            switch selectedTab {
            case .apps:
                isSearchFocused = true
            case .webURL:
                isURLFieldFocused = true
            case .shortcut, .folder:
                isSearchFocused = false
                isURLFieldFocused = false
            }
        }
    }

    // MARK: - Top Tab Header

    private var tabHeader: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                ForEach(PickerTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        selectedTab = tab
                    } label: {
                        Text(tab.title)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? HTMLSpecs.textColor : Color.black.opacity(0.55))
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(
                                Group {
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(Color.white)
                                            .shadow(color: Color.black.opacity(0.08), radius: 1.5, x: 0, y: 1)
                                    } else {
                                        Color.clear
                                    }
                                }
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.black.opacity(0.06))
            )

            Button {
                closePicker()
            } label: {
                Text("ESC")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.black.opacity(0.50))
                    .frame(width: 34, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.black.opacity(0.06))
                    )
            }
            .buttonStyle(.plain)
            .help("按 ESC 键取消")
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
    }

    // MARK: - Tab 1: Apps

    private var appsTabContent: some View {
        VStack(spacing: 0) {
            searchBar
            Rectangle()
                .fill(Color.black.opacity(0.06))
                .frame(height: 1)
            appsGrid
            Rectangle()
                .fill(Color.black.opacity(0.07))
                .frame(height: 1)
            appsFooter
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13.5, weight: .medium))
                .frame(width: 16, height: 16)
                .foregroundStyle(Color.black.opacity(0.40))

            TextField(
                "搜索要分配的 Mac 应用...",
                text: $searchText,
                prompt: Text("搜索要分配的 Mac 应用...").foregroundColor(Color.black.opacity(0.35))
            )
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .font(.system(size: 13))
                .onChange(of: searchText) { _ in
                    selectedIndex = 0
                }

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                    selectedIndex = 0
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.black.opacity(0.35))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
    }

    private var appsGrid: some View {
        Group {
            if isLoadingApps && allCandidates.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在扫描已安装与运行中的应用…")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.black.opacity(0.45))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let candidates = filteredCandidates
                if candidates.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "questionmark.app.dashed")
                            .font(.system(size: 28))
                            .foregroundStyle(Color.black.opacity(0.30))
                        Text(searchText.isEmpty ? "未找到可用应用" : "未找到匹配“\(searchText)”的应用")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.black.opacity(0.45))
                        Button("使用访达浏览自选 .app…") {
                            removeMonitor()
                            onBrowseCustomApp()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .font(.system(size: 11.5))
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            LazyVGrid(columns: columns, spacing: 8) {
                                ForEach(Array(candidates.enumerated()), id: \.element.id) { index, candidate in
                                    Button {
                                        removeMonitor()
                                        onSelectAction(.app(candidate.toAppReference()))
                                    } label: {
                                        candidateGridItem(candidate: candidate, isSelected: index == selectedIndex)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(index == selectedIndex ? .isSelected : [])
                                    .onHover { inside in
                                        if inside {
                                            hoveredCandidateID = candidate.id
                                        } else if hoveredCandidateID == candidate.id {
                                            hoveredCandidateID = nil
                                        }
                                    }
                                    .id(candidate.id)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                        .onChange(of: selectedIndex) { newIndex in
                            if candidates.indices.contains(newIndex) {
                                proxy.scrollTo(candidates[newIndex].id, anchor: .center)
                            }
                        }
                    }
                    .overlay(alignment: .bottom) {
                        LinearGradient(
                            colors: [Color.white.opacity(0.0), Color.white.opacity(0.92)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 14)
                        .allowsHitTesting(false)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func candidateGridItem(candidate: QuickAppCandidate, isSelected: Bool) -> some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: iconProvider.icon(for: candidate, size: CGSize(width: 44, height: 44)))
                    .resizable()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                if candidate.isRunning {
                    Circle()
                        .fill(Color(red: 52/255, green: 199/255, blue: 89/255))
                        .frame(width: 7.5, height: 7.5)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                        .offset(x: 2, y: -2)
                }
            }

            Text(candidate.name)
                .font(.system(size: 12, weight: .medium))
                .frame(height: 18)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .foregroundStyle(HTMLSpecs.textColor)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? HTMLSpecs.accentBlue.opacity(0.07) : hoverColor(for: candidate))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(isSelected ? HTMLSpecs.accentBlue.opacity(0.42) : Color.clear, lineWidth: 1)
                .padding(-1)
        )
        .contentShape(Rectangle())
    }

    private func hoverColor(for candidate: QuickAppCandidate) -> Color {
        hoveredCandidateID == candidate.id ? Color.black.opacity(0.05) : .clear
    }

    private var appsFooter: some View {
        HStack(spacing: 8) {
            Text("↑↓←→ 导航，Return 选定")
                .font(.system(size: 11))
                .foregroundStyle(Color.black.opacity(0.45))
            Spacer()
            Button("自选 .app…") {
                removeMonitor()
                onBrowseCustomApp()
            }
            .font(.system(size: 11.5, weight: .medium))
            .buttonStyle(.plain)
            .foregroundStyle(HTMLSpecs.accentBlue)
            .help("从访达选择任意 .app 文件")
        }
        .padding(.horizontal, Self.footerHorizontalPadding)
        .frame(height: Self.footerHeight)
        .background(Color.black.opacity(0.015))
    }

    // MARK: - Tab 2: Web URL

    private var webURLTabContent: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                WebURLFormView(draft: $urlDraft,
                               installedBrowsers: installedBrowsers,
                               iconProvider: iconProvider,
                               metadataFetcher: metadataFetcher,
                               previewFavicon: $previewFavicon,
                               fetchTask: $fetchTask,
                               isURLFieldFocused: $isURLFieldFocused)
                    .padding(20)
            }

            Rectangle()
                .fill(Color.black.opacity(0.07))
                .frame(height: 1)

            HStack(spacing: 10) {
                Spacer()
                Button("取消") {
                    closePicker()
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Button("保存") {
                    saveWebURL()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(urlDraft.form.resolvedNormalizedURL == nil)
            }
            .padding(.horizontal, Self.footerHorizontalPadding)
            .frame(height: Self.footerHeight)
            .background(Color.black.opacity(0.015))
        }
    }

    private func saveWebURL() {
        guard let ref = urlDraft.buildReference(installedBrowsers: installedBrowsers) else {
            return
        }
        fetchTask?.cancel()
        fetchTask = nil
        removeMonitor()
        onSelectAction(.webURL(ref))
    }

    // MARK: - Tab 3: Shortcut (File/Folder & System Actions)

    private var hasSelectedFile: Bool {
        !selectedFilePath.isEmpty
    }

    private var isLockScreenSelected: Bool {
        if case .systemAction(.lockScreen) = target.initialAction {
            return true
        }
        return false
    }

    private var shortcutTabContent: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    // Section 1: File or Folder
                    VStack(alignment: .leading, spacing: 8) {
                        Text("打开文件或文件夹")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.black.opacity(0.75))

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
                                        .foregroundStyle(Color.black.opacity(hasSelectedFile ? 0.70 : 0.50))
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
                                        .foregroundStyle(Color.black.opacity(0.65))

                                    HStack(spacing: 8) {
                                        TextField("输入槽位名称", text: $fileDisplayName)
                                            .textFieldStyle(.plain)
                                            .font(.system(size: 12.5))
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
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.black.opacity(0.035))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.black.opacity(0.07), lineWidth: 1)
                        )
                    }

                    // Section 2: System Actions
                    VStack(alignment: .leading, spacing: 8) {
                        Text("系统快捷动作")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.black.opacity(0.75))

                        Button {
                            removeMonitor()
                            onSelectAction(.systemAction(.lockScreen))
                        } label: {
                            HStack(spacing: 12) {
                                Image(nsImage: iconProvider.lockScreenIcon(size: CGSize(width: 40, height: 40)))
                                    .resizable()
                                    .frame(width: 40, height: 40)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("锁定屏幕")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(HTMLSpecs.textColor)
                                    Text("松手即锁屏，无需「辅助功能」或「输入监控」权限")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color.black.opacity(0.50))
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Spacer()

                                Text(isLockScreenSelected ? "已选" : "选用")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(isLockScreenSelected ? .white : HTMLSpecs.accentBlue)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule()
                                            .fill(isLockScreenSelected ? HTMLSpecs.accentBlue : HTMLSpecs.accentBlue.opacity(0.10))
                                    )
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(
                                        isLockScreenSelected
                                            ? HTMLSpecs.accentBlue.opacity(isLockScreenHovered ? 0.08 : 0.05)
                                            : Color.black.opacity(isLockScreenHovered ? 0.055 : 0.035)
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(
                                        isLockScreenSelected
                                            ? HTMLSpecs.accentBlue.opacity(0.45)
                                            : Color.black.opacity(isLockScreenHovered ? 0.13 : 0.07),
                                        lineWidth: 1
                                    )
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { isLockScreenHovered = $0 }
                    }
                }
                .padding(20)
            }

            Rectangle()
                .fill(Color.black.opacity(0.07))
                .frame(height: 1)

            HStack {
                Text("支持文件夹、文档、应用包（自动转为应用槽位）")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.black.opacity(0.45))
                Spacer()
                Button("取消") {
                    closePicker()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.black.opacity(0.65))
            }
            .padding(.horizontal, Self.footerHorizontalPadding)
            .frame(height: Self.footerHeight)
            .background(Color.black.opacity(0.015))
        }
    }

    private func chooseFileOrFolder() {
        shortcutError = nil
        guard let leaf = SlotFilePicker.pickLeafAction() else { return }
        switch leaf {
        case .app(let appRef):
            removeMonitor()
            onSelectAction(.app(appRef))
        case .file(let fileRef):
            selectedFilePath = fileRef.path
            selectedFileIsDirectory = fileRef.isDirectory
            fileDisplayName = fileRef.displayName
            fileBookmarkData = fileRef.bookmarkData
        case .webURL, .systemAction:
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
        removeMonitor()
        onSelectAction(.file(ref))
    }

    // MARK: - Data Loaders

    private func loadCandidates() {
        guard allCandidates.isEmpty else { return }
        let runningItems = scanner.scanRunningApplications()
        let initialCandidates = scanner.processDiscovered(running: runningItems, installed: [])
        if !initialCandidates.isEmpty {
            self.allCandidates = initialCandidates
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let fullCandidates = self.scanner.scan(running: runningItems)
            self.iconProvider.prewarm(candidates: Array(fullCandidates.prefix(18)))
            DispatchQueue.main.async {
                self.allCandidates = fullCandidates
                self.isLoadingApps = false
            }
        }
    }

    private func loadInstalledBrowsers() {
        guard !hasRequestedInstalledBrowsers && installedBrowsers.isEmpty else { return }
        hasRequestedInstalledBrowsers = true
        DispatchQueue.global(qos: .userInitiated).async {
            let browsers = Launcher.installedBrowsers()
            DispatchQueue.main.async {
                if self.installedBrowsers.isEmpty {
                    self.installedBrowsers = browsers
                }
            }
        }
    }

    // MARK: - Keyboard Monitor

    private func closePicker() {
        fetchTask?.cancel()
        fetchTask = nil
        removeMonitor()
        onCancel()
    }

    private func isComposingText() -> Bool {
        guard let keyWindow = NSApp.keyWindow,
              let firstResponder = keyWindow.firstResponder else {
            return false
        }
        if let textInput = firstResponder as? NSTextInputClient {
            return textInput.hasMarkedText()
        }
        if let textView = firstResponder as? NSTextView {
            return textView.hasMarkedText()
        }
        return false
    }

    private func setupMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if isComposingText() {
                return event
            }

            // Escape closes from any tab
            if event.keyCode == 53 {
                closePicker()
                return nil
            }

            // Grid navigation & Return selection only apply to the Apps tab
            guard selectedTab == .apps else {
                return event
            }

            let count = filteredCandidates.count
            switch event.keyCode {
            case 123 where count > 0:
                selectedIndex = max(selectedIndex - 1, 0)
                return nil
            case 124 where count > 0:
                selectedIndex = min(selectedIndex + 1, count - 1)
                return nil
            case 125 where count > 0:
                selectedIndex = min(selectedIndex + Self.gridColumnCount, count - 1)
                return nil
            case 126 where count > 0:
                selectedIndex = max(selectedIndex - Self.gridColumnCount, 0)
                return nil
            case 36, 76:
                if filteredCandidates.indices.contains(selectedIndex) {
                    let chosen = filteredCandidates[selectedIndex]
                    removeMonitor()
                    onSelectAction(.app(chosen.toAppReference()))
                }
                return nil
            default:
                return event
            }
        }
    }

    private func removeMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}
