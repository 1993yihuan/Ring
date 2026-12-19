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

    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var localization = AppLocalization.shared
    @State private var loadedFaviconFileName: String?
    @State private var isCustomIconExpanded: Bool = false
    @State private var selectedBrowserExists: Bool = true
    @State private var browserExistsByPath: [String: Bool] = [:]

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
            return RingLocalization.text(.webDefaultBrowser)
        }
        return selectedBrowserExists
            ? browser.displayName
            : RingLocalization.format(.webBrowserMissing, browser.displayName)
    }

    private var defaultPreviewWebIcon: NSImage {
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
        return iconProvider.icon(forWebURL: ref,
                                 size: CGSize(width: iconSide, height: iconSide),
                                 allowStale: true,
                                 isDark: colorScheme == .dark)
    }

    private var currentPreviewWebIcon: NSImage {
        let iconSide: CGFloat = compact ? 40 : 48
        if let customIcon = urlForm.customIcon,
           let rendered = iconProvider.customIconImage(customIcon,
                                                       size: CGSize(width: iconSide, height: iconSide),
                                                       allowStale: true,
                                                       isDark: colorScheme == .dark) {
            return rendered
        }
        return defaultPreviewWebIcon
    }

    private var canFetchWebMetadata: Bool {
        urlForm.isWebPage
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 12 : 16) {
            // 1. URL Input
            VStack(alignment: .leading, spacing: 6) {
                Text(RingLocalization.text(.webURLFieldTitle))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(HTMLSpecs.textPrimaryMuted)

                TextField(
                    RingLocalization.text(.webURLPlaceholder),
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
                    prompt: Text(RingLocalization.text(.webURLPlaceholder)).foregroundColor(HTMLSpecs.textTertiary)
                )
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(HTMLSpecs.textColor)
                .focused(isURLFieldFocused)
                .padding(.horizontal, 10)
                .padding(.vertical, compact ? 6 : 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(HTMLSpecs.inputBackground)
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
                Text(RingLocalization.text(.webIconAndNameTitle))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(HTMLSpecs.textPrimaryMuted)

                HStack(alignment: .center, spacing: 12) {
                    let previewSide: CGFloat = compact ? 38 : 44
                    Image(nsImage: currentPreviewWebIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: previewSide, height: previewSide)
                        .clipShape(RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                                .strokeBorder(HTMLSpecs.hairlineBorder, lineWidth: 1)
                        )

                    VStack(alignment: .leading, spacing: 6) {
                        TextField(
                            RingLocalization.text(.webNamePlaceholder),
                            text: Binding(
                                get: { draft.form.displayName },
                                set: { newValue in
                                    draft.form.updateDisplayName(newValue)
                                }
                            ),
                            prompt: Text(RingLocalization.text(.webNamePlaceholder)).foregroundColor(HTMLSpecs.textTertiary)
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundColor(HTMLSpecs.textColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, compact ? 5 : 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(HTMLSpecs.inputBackground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(HTMLSpecs.popoverBorder, lineWidth: 1)
                        )

                        HStack(spacing: 10) {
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
                                    Text(urlForm.isFetchingMetadata ? RingLocalization.text(.webFetching) : RingLocalization.text(.webRefetchIcon))
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(canFetchWebMetadata ? HTMLSpecs.accentBlue : HTMLSpecs.textQuaternary)
                            .pointingHandCursor()
                            .disabled(!canFetchWebMetadata || urlForm.isFetchingMetadata)

                            Button {
                                isCustomIconExpanded.toggle()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: isCustomIconExpanded ? "chevron.up" : "paintbrush")
                                        .font(.system(size: 10.5))
                                    Text(isCustomIconExpanded ? RingLocalization.text(.webCollapseIcon) : RingLocalization.text(.webCustomIcon))
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(HTMLSpecs.accentBlue)
                            .pointingHandCursor()

                            if urlForm.customIcon != nil {
                                Button(RingLocalization.text(.webRestoreDefault)) {
                                    draft.form.customIcon = nil
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(HTMLSpecs.textSecondary)
                                .pointingHandCursor()
                            }

                            Spacer()
                        }
                    }
                }

                if isCustomIconExpanded {
                    CustomIconPickerView(
                        customIcon: Binding(
                            get: { draft.form.customIcon },
                            set: { draft.form.customIcon = $0 }
                        ),
                        defaultPreviewImage: defaultPreviewWebIcon,
                        iconProvider: iconProvider,
                        compact: compact,
                        onDone: { isCustomIconExpanded = false }
                    )
                }
            }

            // 3. Preferred Browser
            VStack(alignment: .leading, spacing: 6) {
                Text(RingLocalization.text(.webOpenWithTitle))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(HTMLSpecs.textPrimaryMuted)

                Menu {
                    Button {
                        draft.selectedBrowserPath = ""
                    } label: {
                        if draft.selectedBrowserPath.isEmpty {
                            Label(RingLocalization.text(.webDefaultBrowser), systemImage: "checkmark")
                        } else {
                            Text(RingLocalization.text(.webDefaultBrowser))
                        }
                    }
                    if !availableBrowserOptions.isEmpty {
                        Divider()
                    }
                    ForEach(availableBrowserOptions, id: \.path) { browser in
                        let exists = browserExistsByPath[browser.path] ?? true
                        let title = exists ? browser.displayName : RingLocalization.format(.webBrowserMissing, browser.displayName)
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
                            .foregroundStyle(HTMLSpecs.textTertiary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, compact ? 6 : 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(HTMLSpecs.inputBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(HTMLSpecs.popoverBorder, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .pointingHandCursor()
            }
        }
        .onAppear {
            refreshBrowserExistence()
            syncCachedFaviconPreviewIfNeeded()
        }
        .onChange(of: selectedBrowserReference?.path) { _ in
            refreshBrowserExistence()
        }
        .onChange(of: availableBrowserOptions.map(\.path)) { _ in
            refreshBrowserExistence()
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
        if trimmed.isEmpty { return HTMLSpecs.popoverBorder }
        switch urlValidation {
        case .valid: return HTMLSpecs.controlBorder
        case .invalid: return Color.red.opacity(0.65)
        }
    }

    @ViewBuilder
    private var urlValidationCaption: some View {
        let trimmed = urlForm.urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            Text(RingLocalization.text(.webFormatHelp))
                .font(.system(size: 11))
                .foregroundStyle(HTMLSpecs.textTertiary)
        } else {
            switch urlValidation {
            case .valid(let normalized, let isWebPage):
                if isWebPage && normalized != trimmed {
                    Text(RingLocalization.format(.webNormalizedPreview, normalized))
                        .font(.system(size: 11))
                        .foregroundStyle(HTMLSpecs.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    Text(isWebPage ? RingLocalization.text(.webValidPageURL) : RingLocalization.text(.webValidAppLink))
                        .font(.system(size: 11))
                        .foregroundStyle(HTMLSpecs.successText)
                }
            case .invalid(let message):
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
        }
    }

    private func refreshBrowserExistence() {
        if let selected = selectedBrowserReference {
            selectedBrowserExists = FileManager.default.fileExists(atPath: selected.path)
        } else {
            selectedBrowserExists = true
        }
        var nextStates: [String: Bool] = [:]
        nextStates.reserveCapacity(availableBrowserOptions.count)
        for browser in availableBrowserOptions {
            nextStates[browser.path] = FileManager.default.fileExists(atPath: browser.path)
        }
        browserExistsByPath = nextStates
    }

    private func syncCachedFaviconPreviewIfNeeded() {
        guard let iconFile = draft.form.cachedIconFileName,
              draft.form.cachedIconOwnerURL == draft.form.resolvedNormalizedURL else {
            return
        }
        if previewFavicon != nil && loadedFaviconFileName == iconFile {
            return
        }
        previewFavicon = iconProvider.cachedFavicon(fileName: iconFile, allowStale: true)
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
