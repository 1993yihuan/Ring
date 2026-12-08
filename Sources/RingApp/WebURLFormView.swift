import AppKit
import RingCore
import SwiftUI

/// Shared web URL / deep-link form reused by both the top-level "网址" tab
/// and the "文件夹" child-item adder/editor.
struct WebURLFormView: View {
    @Binding var draft: WebURLDraft
    let installedBrowsers: [AppReference]
    let iconProvider: SlotIconProvider
    let metadataFetcher: WebMetadataFetcher
    @Binding var previewFavicon: NSImage?
    @Binding var fetchTask: Task<Void, Never>?
    var isURLFieldFocused: FocusState<Bool>.Binding
    var compact: Bool = false

    @State private var loadedFaviconFileName: String?

    private var urlForm: WebURLFormState {
        draft.form
    }

    private var urlValidation: WebURLValidationResult {
        urlForm.validationResult
    }

    private var availableBrowserOptions: [AppReference] {
        draft.availableBrowsers(installed: installedBrowsers)
    }

    private var selectedBrowserReference: AppReference? {
        draft.selectedBrowser(installed: installedBrowsers)
    }

    private var selectedBrowserDisplayTitle: String {
        guard let browser = selectedBrowserReference else {
            return "系统默认浏览器"
        }
        let exists = FileManager.default.fileExists(atPath: browser.path)
        return exists ? browser.displayName : "\(browser.displayName)（未找到）"
    }

    private var currentPreviewWebIcon: NSImage {
        let normalized = urlForm.resolvedNormalizedURL
        let ownsCachedIcon = (normalized != nil && urlForm.cachedIconOwnerURL == normalized)
        if ownsCachedIcon, let previewFavicon {
            return previewFavicon
        }
        let candidateURL = normalized ?? urlForm.urlInput
        let iconSide: CGFloat = compact ? 40 : 48
        let ref = WebURLReference(urlString: candidateURL,
                                  displayName: urlForm.effectiveDisplayName,
                                  preferredBrowser: selectedBrowserReference,
                                  cachedIconFileName: ownsCachedIcon ? urlForm.cachedIconFileName : nil)
        return iconProvider.icon(forWebURL: ref, size: CGSize(width: iconSide, height: iconSide))
    }

    private var canFetchWebMetadata: Bool {
        urlForm.isWebPage
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 12 : 16) {
            // 1. URL Input
            VStack(alignment: .leading, spacing: 6) {
                Text("网址或应用链接")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.75))

                TextField(
                    "例如 github.com 或 obsidian://open",
                    text: Binding(
                        get: { draft.form.urlInput },
                        set: { newValue in
                            let shouldCancel = draft.form.updateURLInput(newValue)
                            if shouldCancel {
                                fetchTask?.cancel()
                                fetchTask = nil
                            }
                            if draft.form.cachedIconFileName == nil {
                                previewFavicon = nil
                            }
                        }
                    ),
                    prompt: Text("例如 github.com 或 obsidian://open").foregroundColor(Color.black.opacity(0.35))
                )
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(HTMLSpecs.textColor)
                .focused(isURLFieldFocused)
                .padding(.horizontal, 10)
                .padding(.vertical, compact ? 6 : 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.black.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(urlBorderColor, lineWidth: 1)
                )
                .onSubmit {
                    triggerMetadataFetchIfNeeded(force: false)
                }
                .onChange(of: isURLFieldFocused.wrappedValue) { focused in
                    if !focused {
                        triggerMetadataFetchIfNeeded(force: false)
                    }
                }

                urlValidationCaption
            }

            // 2. Icon Preview + Display Name
            VStack(alignment: .leading, spacing: 6) {
                Text("图标与显示名称")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.75))

                HStack(alignment: .center, spacing: 12) {
                    let previewSide: CGFloat = compact ? 38 : 44
                    Image(nsImage: currentPreviewWebIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: previewSide, height: previewSide)
                        .clipShape(RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                                .strokeBorder(Color.black.opacity(0.08), lineWidth: 1)
                        )

                    VStack(alignment: .leading, spacing: 6) {
                        TextField(
                            "显示名称（默认使用网页标题或域名）",
                            text: Binding(
                                get: { draft.form.displayName },
                                set: { newValue in
                                    draft.form.updateDisplayName(newValue)
                                }
                            ),
                            prompt: Text("显示名称（默认使用网页标题或域名）").foregroundColor(Color.black.opacity(0.35))
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundColor(HTMLSpecs.textColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, compact ? 5 : 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.black.opacity(0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.black.opacity(0.10), lineWidth: 1)
                        )

                        HStack(spacing: 6) {
                            Button {
                                triggerMetadataFetchIfNeeded(force: true)
                            } label: {
                                HStack(spacing: 4) {
                                    if urlForm.isFetchingMetadata {
                                        ProgressView()
                                            .controlSize(.mini)
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 10.5))
                                    }
                                    Text(urlForm.isFetchingMetadata ? "正在获取…" : "重新获取图标")
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(canFetchWebMetadata ? HTMLSpecs.accentBlue : Color.black.opacity(0.30))
                            .disabled(!canFetchWebMetadata || urlForm.isFetchingMetadata)

                            Spacer()
                        }
                    }
                }
            }

            // 3. Preferred Browser
            VStack(alignment: .leading, spacing: 6) {
                Text("打开方式")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.75))

                Menu {
                    Button {
                        draft.selectedBrowserPath = ""
                    } label: {
                        if draft.selectedBrowserPath.isEmpty {
                            Label("系统默认浏览器", systemImage: "checkmark")
                        } else {
                            Text("系统默认浏览器")
                        }
                    }
                    if !availableBrowserOptions.isEmpty {
                        Divider()
                    }
                    ForEach(availableBrowserOptions, id: \.path) { browser in
                        let exists = FileManager.default.fileExists(atPath: browser.path)
                        let title = exists ? browser.displayName : "\(browser.displayName)（未找到）"
                        Button {
                            draft.selectedBrowserPath = browser.path
                        } label: {
                            if draft.selectedBrowserPath == browser.path {
                                Label(title, systemImage: "checkmark")
                            } else {
                                Text(title)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(selectedBrowserDisplayTitle)
                            .font(.system(size: 13))
                            .foregroundStyle(HTMLSpecs.textColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.black.opacity(0.45))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, compact ? 6 : 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.black.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.10), lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            syncCachedFaviconPreviewIfNeeded()
        }
        .onChange(of: draft.form.cachedIconFileName) { newValue in
            if newValue == nil {
                previewFavicon = nil
                loadedFaviconFileName = nil
            } else {
                syncCachedFaviconPreviewIfNeeded()
            }
        }
    }

    private var urlBorderColor: Color {
        let trimmed = urlForm.urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return Color.black.opacity(0.10) }
        switch urlValidation {
        case .valid: return Color.black.opacity(0.14)
        case .invalid: return Color.red.opacity(0.65)
        }
    }

    @ViewBuilder
    private var urlValidationCaption: some View {
        let trimmed = urlForm.urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            Text("支持裸域名自动补全（如 github.com）、https:// 及自定义应用链接")
                .font(.system(size: 11))
                .foregroundStyle(Color.black.opacity(0.45))
        } else {
            switch urlValidation {
            case .valid(let normalized, let isWebPage):
                if isWebPage && normalized != trimmed {
                    Text("将保存为：\(normalized)")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.black.opacity(0.50))
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    Text(isWebPage ? "网页地址格式有效" : "应用链接格式有效")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(red: 16/255, green: 145/255, blue: 95/255))
                }
            case .invalid(let message):
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
        }
    }

    private func syncCachedFaviconPreviewIfNeeded() {
        guard let iconFile = draft.form.cachedIconFileName,
              draft.form.cachedIconOwnerURL == draft.form.resolvedNormalizedURL else {
            return
        }
        if previewFavicon != nil && loadedFaviconFileName == iconFile {
            return
        }
        previewFavicon = iconProvider.cachedFavicon(fileName: iconFile)
        loadedFaviconFileName = iconFile
    }

    private func triggerMetadataFetchIfNeeded(force: Bool) {
        if !force,
           let normalized = draft.form.resolvedNormalizedURL,
           draft.form.cachedIconOwnerURL == normalized,
           previewFavicon != nil {
            return
        }
        guard let request = draft.form.beginMetadataFetch(force: force) else {
            return
        }
        fetchTask?.cancel()
        let generation = request.generation
        let requestedNormalizedURL = request.normalizedURL
        fetchTask = metadataFetcher.fetch(for: requestedNormalizedURL) { completedURL, metadata in
            guard completedURL == requestedNormalizedURL else { return }
            guard let metadata, metadata.requestedURL == requestedNormalizedURL else {
                self.draft.form.finishFailedFetch(generation: generation, requestedURL: requestedNormalizedURL)
                return
            }
            let applied = self.draft.form.applyFetchedMetadata(generation: generation,
                                                               requestedURL: requestedNormalizedURL,
                                                               title: metadata.title,
                                                               cachedIconFileName: metadata.cachedIconFileName)
            guard applied else { return }
            if let fileName = metadata.cachedIconFileName {
                self.previewFavicon = metadata.previewImage ?? self.iconProvider.cachedFavicon(fileName: fileName)
                self.loadedFaviconFileName = fileName
            }
        }
    }
}
