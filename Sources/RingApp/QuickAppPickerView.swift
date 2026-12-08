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
    @State private var filteredCandidates: [QuickAppCandidate] = []
    @State private var selectedIndex: Int = 0
    @State private var hoveredCandidateID: String?
    @State private var isLoadingApps: Bool = true
    @State private var keyMonitor: Any?

    // Web URL tab state
    @State private var urlDraft: WebURLDraft
    @State private var previewFavicon: NSImage?
    @State private var fetchTask: Task<Void, Never>?
    @State private var installedBrowsers: [AppReference] = []
    @State private var isLoadingInstalledBrowsers: Bool = false

    // Shortcut (Apple Shortcuts / System Actions / File & Folder) tab state
    @State private var shortcutDraft: ShortcutDraft
    @State private var shortcutSearchText: String = ""
    @State private var shortcutCandidates: [AppleShortcutCandidate] = []
    @State private var isLoadingShortcuts: Bool = false
    @State private var hasLoadedShortcuts: Bool = false
    @State private var shortcutScanError: String?
    @State private var selectedFilePath: String = ""
    @State private var selectedFileIsDirectory: Bool = false
    @State private var fileDisplayName: String = ""
    @State private var fileBookmarkData: Data?
    @State private var shortcutError: String?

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
         scanner: QuickAppScanner = .live(),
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
            self._filteredCandidates = State(initialValue: QuickAppFilter.filter(candidates: initial, query: ""))
            self._isLoadingApps = State(initialValue: false)
        }

        switch target.initialAction {
        case .webURL(let web):
            self._selectedTab = State(initialValue: .webURL)
            self._urlDraft = State(initialValue: WebURLDraft(initialReference: web))
            self._shortcutDraft = State(initialValue: ShortcutDraft())
        case .file(let file):
            self._selectedTab = State(initialValue: .shortcut)
            self._urlDraft = State(initialValue: WebURLDraft())
            self._shortcutDraft = State(initialValue: ShortcutDraft())
            self._selectedFilePath = State(initialValue: file.path)
            self._selectedFileIsDirectory = State(initialValue: file.isDirectory)
            self._fileDisplayName = State(initialValue: file.displayName)
            self._fileBookmarkData = State(initialValue: file.bookmarkData)
        case .shortcut(let ref):
            self._selectedTab = State(initialValue: .shortcut)
            self._urlDraft = State(initialValue: WebURLDraft())
            self._shortcutDraft = State(initialValue: ShortcutDraft(initialReference: ref))
        case .systemAction:
            self._selectedTab = State(initialValue: .shortcut)
            self._urlDraft = State(initialValue: WebURLDraft())
            self._shortcutDraft = State(initialValue: ShortcutDraft())
        case .folder(let folder):
            self._selectedTab = State(initialValue: .folder)
            self._urlDraft = State(initialValue: WebURLDraft())
            self._shortcutDraft = State(initialValue: ShortcutDraft())
            self._folderID = State(initialValue: folder.id)
            self._folderName = State(initialValue: folder.name)
            self._folderItems = State(initialValue: folder.items)
        case .app, .none:
            self._selectedTab = State(initialValue: .apps)
            self._urlDraft = State(initialValue: WebURLDraft())
            self._shortcutDraft = State(initialValue: ShortcutDraft())
        }
    }

    private func updateFilteredCandidates(for query: String, candidates: [QuickAppCandidate], resetSelection: Bool) {
        let updated = QuickAppFilter.filter(candidates: candidates, query: query)
        filteredCandidates = updated
        if resetSelection || updated.isEmpty {
            selectedIndex = 0
        } else {
            selectedIndex = min(max(selectedIndex, 0), updated.count - 1)
        }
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
                ShortcutTabView(iconProvider: iconProvider,
                                initialAction: target.initialAction,
                                shortcutCandidates: shortcutCandidates,
                                isLoadingShortcuts: isLoadingShortcuts,
                                hasLoadedShortcuts: hasLoadedShortcuts,
                                shortcutScanError: shortcutScanError,
                                shortcutDraft: $shortcutDraft,
                                shortcutSearchText: $shortcutSearchText,
                                selectedFilePath: $selectedFilePath,
                                selectedFileIsDirectory: $selectedFileIsDirectory,
                                fileDisplayName: $fileDisplayName,
                                fileBookmarkData: $fileBookmarkData,
                                shortcutError: $shortcutError,
                                onRefreshShortcuts: { loadShortcutsIfNeeded(force: true) },
                                onSelectAction: { action in
                                    removeMonitor()
                                    onSelectAction(action)
                                },
                                onCancel: { closePicker() })
            case .folder:
                FolderPickerTabView(iconProvider: iconProvider,
                                    metadataFetcher: metadataFetcher,
                                    allCandidates: allCandidates,
                                    installedBrowsers: installedBrowsers,
                                    onNeedInstalledBrowsers: { loadInstalledBrowsers() },
                                    shortcutCandidates: shortcutCandidates,
                                    isLoadingShortcuts: isLoadingShortcuts,
                                    hasLoadedShortcuts: hasLoadedShortcuts,
                                    shortcutScanError: shortcutScanError,
                                    onNeedShortcuts: { loadShortcutsIfNeeded() },
                                    onRefreshShortcuts: { loadShortcutsIfNeeded(force: true) },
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
            } else if selectedTab == .shortcut {
                loadShortcutsIfNeeded()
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
            } else if newTab == .shortcut {
                loadShortcutsIfNeeded()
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
                .onChange(of: searchText) { newQuery in
                    updateFilteredCandidates(for: newQuery, candidates: allCandidates, resetSelection: true)
                }

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                    updateFilteredCandidates(for: "", candidates: allCandidates, resetSelection: true)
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

    // MARK: - Data Loaders

    private func loadShortcutsIfNeeded(force: Bool = false) {
        guard force || (!isLoadingShortcuts && !hasLoadedShortcuts) else { return }
        isLoadingShortcuts = true
        shortcutScanError = nil
        SystemActionRunner.scanShortcuts { result in
            self.isLoadingShortcuts = false
            switch result {
            case .success(let list):
                self.shortcutCandidates = list
                self.hasLoadedShortcuts = true
                self.shortcutScanError = nil
            case .failure(let error):
                self.shortcutScanError = error.message
            }
        }
    }

    private func loadCandidates() {
        guard allCandidates.isEmpty else { return }
        let runningItems = scanner.scanRunningApplications()
        let initialCandidates = scanner.processDiscovered(running: runningItems, installed: [])
        if !initialCandidates.isEmpty {
            self.allCandidates = initialCandidates
            self.updateFilteredCandidates(for: self.searchText, candidates: initialCandidates, resetSelection: false)
        }

        let scanner = self.scanner
        let iconProvider = self.iconProvider
        DispatchQueue.global(qos: .userInitiated).async {
            let fullCandidates = scanner.scan(running: runningItems)
            iconProvider.prewarm(candidates: Array(fullCandidates.prefix(18)))
            DispatchQueue.main.async {
                self.allCandidates = fullCandidates
                self.updateFilteredCandidates(for: self.searchText, candidates: fullCandidates, resetSelection: false)
                self.isLoadingApps = false
            }
        }
    }

    private func loadInstalledBrowsers() {
        guard !isLoadingInstalledBrowsers && installedBrowsers.isEmpty else { return }
        isLoadingInstalledBrowsers = true
        DispatchQueue.global(qos: .userInitiated).async {
            let browsers = Launcher.installedBrowsers()
            DispatchQueue.main.async {
                self.isLoadingInstalledBrowsers = false
                if self.installedBrowsers.isEmpty && !browsers.isEmpty {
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
