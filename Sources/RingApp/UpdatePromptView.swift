import AppKit
import RingCore
import SwiftUI

@MainActor
enum AppIconLoader {
    static func currentAppIcon() -> NSImage {
        let bundlePath = Bundle.main.bundleURL.path
        if bundlePath.hasSuffix(".app") && FileManager.default.fileExists(atPath: bundlePath) {
            return NSWorkspace.shared.icon(forFile: bundlePath)
        }
        if let iconName = Bundle.main.infoDictionary?["CFBundleIconFile"] as? String {
            let cleanName = iconName.replacingOccurrences(of: ".icns", with: "")
            if let path = Bundle.main.path(forResource: cleanName, ofType: "icns"),
               let img = NSImage(contentsOfFile: path) {
                return img
            }
        }
        let candidateApp = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Ring.app").path
        if FileManager.default.fileExists(atPath: candidateApp) {
            return NSWorkspace.shared.icon(forFile: candidateApp)
        }
        if let appImg = NSApp?.applicationIconImage, appImg.isValid {
            return appImg
        }
        return NSWorkspace.shared.icon(forFile: bundlePath)
    }
}

/// Lightweight native update prompt card matching `SettingsRootView`'s dynamic appearance.
struct UpdatePromptView: View {
    @ObservedObject var update: UpdateModel
    @ObservedObject private var localization = AppLocalization.shared
    let candidate: UpdateCandidate
    let onRemindLater: () -> Void
    let onSkipVersion: () -> Void

    private var summaryText: String {
        UpdateReminderPolicy.extractReleaseSummary(from: candidate.notes, language: localization.resolvedLanguage)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header

            if !summaryText.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(RingLocalization.text(.updateReleaseNotesHeading))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(HTMLSpecs.textSecondary)

                    ScrollView(.vertical, showsIndicators: true) {
                        Text(summaryText)
                            .font(.system(size: 12.5))
                            .foregroundStyle(HTMLSpecs.textColor)
                            .lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 150)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: HTMLSpecs.cardCorner, style: .continuous)
                        .fill(HTMLSpecs.cardBackground)
                        .overlay(
                            RoundedRectangle(cornerRadius: HTMLSpecs.cardCorner, style: .continuous)
                                .strokeBorder(HTMLSpecs.cardBorder, lineWidth: 1)
                        )
                        .shadow(color: HTMLSpecs.cardShadowColor, radius: 1, x: 0, y: 1)
                )
            }

            statusAndActions
        }
        .padding(.horizontal, 22)
        .padding(.top, 28)
        .padding(.bottom, 20)
        .frame(width: 430)
        .background(HTMLSpecs.windowBackground)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(nsImage: AppIconLoader.currentAppIcon())
                .resizable()
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(RingLocalization.text(.updatePromptHeading))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(HTMLSpecs.textColor)
                HStack(spacing: 6) {
                    Text("v\(update.currentVersionText)")
                        .foregroundStyle(HTMLSpecs.textSecondary)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(HTMLSpecs.textSecondary)
                    Text("v\(candidate.version.description)")
                        .fontWeight(.semibold)
                        .foregroundStyle(HTMLSpecs.accentBlue)
                }
                .font(.system(size: 13))
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var statusAndActions: some View {
        switch update.phase {
        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 10) {
                ProgressView(value: progress)
                HStack {
                    Text(RingLocalization.format(.aboutDownloadingProgress, Int((progress * 100).rounded())))
                        .font(.system(size: 12))
                        .foregroundStyle(HTMLSpecs.textSecondary)
                    Spacer()
                    Button(RingLocalization.text(.aboutCancelDownload)) {
                        update.cancelDownload()
                    }
                    .buttonStyle(AboutButtonStyle())
                }
            }

        case .installing:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(RingLocalization.text(.aboutInstallingRestart))
                    .font(.system(size: 12.5))
                    .foregroundStyle(HTMLSpecs.textSecondary)
                Spacer()
            }
            .padding(.vertical, 4)

        case .failed(let message):
            VStack(alignment: .leading, spacing: 12) {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button(RingLocalization.text(.updateSkipVersion), action: onSkipVersion)
                        .buttonStyle(AboutButtonStyle())
                    Spacer()
                    Button(RingLocalization.text(.updateRemindLater), action: onRemindLater)
                        .buttonStyle(AboutButtonStyle())
                    Button(RingLocalization.text(.updateRetryCheck)) {
                        update.check()
                    }
                    .buttonStyle(AboutButtonStyle(prominent: true))
                }
            }

        case .checking:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(RingLocalization.text(.aboutChecking))
                    .font(.system(size: 12.5))
                    .foregroundStyle(HTMLSpecs.textSecondary)
                Spacer()
            }
            .padding(.vertical, 4)

        case .idle, .upToDate, .available:
            HStack(spacing: 8) {
                Button(RingLocalization.text(.updateSkipVersion), action: onSkipVersion)
                    .buttonStyle(AboutButtonStyle())
                Spacer()
                Button(RingLocalization.text(.updateRemindLater), action: onRemindLater)
                    .buttonStyle(AboutButtonStyle())
                Button(RingLocalization.text(.aboutUpdateNow)) {
                    update.restoreCachedCandidateIfNeeded(candidate)
                    update.downloadAndInstall()
                }
                .buttonStyle(AboutButtonStyle(prominent: true))
            }
        }
    }
}

@MainActor
final class UpdatePromptWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var displayedVersion: SemanticVersion?
    private var isProgrammaticClose = false
    private let updateModel: UpdateModel
    private let onRemindLater: (SemanticVersion) -> Void
    private let onSkipVersion: (SemanticVersion) -> Void

    init(updateModel: UpdateModel,
         onRemindLater: @escaping (SemanticVersion) -> Void,
         onSkipVersion: @escaping (SemanticVersion) -> Void) {
        self.updateModel = updateModel
        self.onRemindLater = onRemindLater
        self.onSkipVersion = onSkipVersion
        super.init()
    }

    var isVisible: Bool {
        window?.isVisible == true
    }

    func show(candidate: UpdateCandidate) {
        if let existing = window, existing.isVisible, displayedVersion == candidate.version {
            existing.orderFrontRegardless()
            return
        }

        displayedVersion = candidate.version
        let rootView = UpdatePromptView(
            update: updateModel,
            candidate: candidate,
            onRemindLater: { [weak self] in
                self?.closeProgrammatically()
                self?.onRemindLater(candidate.version)
            },
            onSkipVersion: { [weak self] in
                self?.closeProgrammatically()
                self?.onSkipVersion(candidate.version)
            }
        )

        let win: NSWindow
        if let existing = window {
            win = existing
            if let hosting = existing.contentViewController as? NSHostingController<UpdatePromptView> {
                hosting.rootView = rootView
            } else {
                existing.contentViewController = NSHostingController(rootView: rootView)
            }
        } else {
            let newWindow = makeWindow(rootView: rootView)
            window = newWindow
            win = newWindow
        }

        if let hosting = win.contentViewController as? NSHostingController<UpdatePromptView> {
            hosting.view.layoutSubtreeIfNeeded()
            let size = hosting.view.fittingSize
            if size.width > 0, size.height > 0 {
                win.setContentSize(size)
            }
        }
        win.center()
        win.orderFrontRegardless()
    }

    func dismiss() {
        closeProgrammatically()
    }

    func updateLocalizedTitle() {
        window?.title = RingLocalization.text(.updateWindowTitle)
    }

    /// Builds the update prompt window with dynamic system/app appearance inheritance (never locks `.aqua`).
    func makeWindow(rootView: UpdatePromptView) -> NSWindow {
        let hosting = NSHostingController(rootView: rootView)
        let newWindow = NSWindow(contentViewController: hosting)
        newWindow.styleMask = [.titled, .closable, .fullSizeContentView]
        newWindow.title = RingLocalization.text(.updateWindowTitle)
        newWindow.titlebarAppearsTransparent = true
        newWindow.titleVisibility = .hidden
        newWindow.backgroundColor = HTMLSpecs.windowBackgroundNS
        newWindow.isReleasedWhenClosed = false
        newWindow.collectionBehavior = [.moveToActiveSpace]
        newWindow.delegate = self
        return newWindow
    }

    private func closeProgrammatically() {
        guard let window, window.isVisible else { return }
        isProgrammaticClose = true
        window.close()
        isProgrammaticClose = false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if case .installing = updateModel.phase {
            return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        guard let version = displayedVersion else { return }
        let isActivelyUpdating: Bool
        switch updateModel.phase {
        case .downloading, .installing:
            isActivelyUpdating = true
        case .idle, .checking, .upToDate, .available, .failed:
            isActivelyUpdating = false
        }
        guard UpdateReminderPolicy.shouldRecordRemindLaterOnWindowClose(
            isProgrammaticClose: isProgrammaticClose,
            isActivelyUpdating: isActivelyUpdating
        ) else {
            return
        }
        onRemindLater(version)
    }
}
