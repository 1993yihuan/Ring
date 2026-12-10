import AppKit
import RingCore
import SwiftUI

/// Shared navigation selection state so status-menu shortcuts can jump straight to a section
/// even when the Settings window was already created.
final class SettingsNavigationModel: ObservableObject {
    @Published var selection: SettingsSection

    init(selection: SettingsSection = .ring) {
        self.selection = selection
    }
}

/// 关于页面展示当前版本、手动更新操作及自动检查提醒偏好。
struct AboutSettingsPage: View {
    @ObservedObject var update: UpdateModel
    @ObservedObject private var localization = AppLocalization.shared
    let version: String?
    var updateCoordinator: UpdateCoordinator?

    init(update: UpdateModel, version: String? = nil, updateCoordinator: UpdateCoordinator? = nil) {
        self.update = update
        self.version = version
        self.updateCoordinator = updateCoordinator
    }

    private var currentVersionText: String {
        version ?? update.currentVersionText
    }

    private var versionSubtitleText: String {
        let base = RingLocalization.format(.aboutVersionLine, currentVersionText)
        if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String, !build.isEmpty {
            return "\(base) (\(build))"
        }
        return base
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    identity
                    HStack(spacing: 10) {
                        actionButton
                        Button(RingLocalization.text(.generalRevealInFinder)) {
                            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        }
                        .buttonStyle(AboutButtonStyle())
                    }
                    .padding(.top, 24)

                    if !updateIsIdle {
                        content.padding(.top, 12)
                    }

                    if let updateCoordinator {
                        AboutReminderControlsView(coordinator: updateCoordinator)
                            .frame(maxWidth: 420)
                            .padding(.top, 24)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: viewport.size.height)
            }
        }
        .background(HTMLSpecs.windowBackground)
    }

    private var identity: some View {
        VStack(spacing: 0) {
            Image(nsImage: AppIconLoader.currentAppIcon())
                .resizable()
                .frame(width: 80, height: 80)
                .accessibilityHidden(true)
                .padding(.bottom, 16)

            Text("Ring")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(HTMLSpecs.textColor)
                .frame(height: 30)
            Text(versionSubtitleText)
                .font(.system(size: 13))
                .foregroundStyle(HTMLSpecs.textSecondary)
                .frame(minHeight: 19.5)
                .padding(.top, 4)
            Text(RingLocalization.text(.aboutTagline))
                .font(.system(size: 12.5))
                .foregroundStyle(HTMLSpecs.textBodyMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
                .padding(.top, 12)
        }
    }

    private var updateIsIdle: Bool {
        if case .idle = update.phase { return true }
        return false
    }

    @ViewBuilder
    private var actionButton: some View {
        switch update.phase {
        case .idle:
            Button(RingLocalization.text(.aboutCheckUpdates)) { update.check() }
                .buttonStyle(AboutButtonStyle(prominent: true))
        case .upToDate:
            Button(RingLocalization.text(.aboutRecheck)) { update.check() }
                .buttonStyle(AboutButtonStyle())
        case .available:
            Button(RingLocalization.text(.aboutUpdateNow)) { update.downloadAndInstall() }
                .buttonStyle(AboutButtonStyle(prominent: true))
        case .downloading:
            Button(RingLocalization.text(.aboutCancelDownload)) { update.cancelDownload() }
                .buttonStyle(AboutButtonStyle())
        case .failed:
            Button(RingLocalization.text(.aboutRecheck)) { update.check() }
                .buttonStyle(AboutButtonStyle())
        case .checking, .installing:
            EmptyView()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch update.phase {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(RingLocalization.text(.aboutChecking)).font(.system(size: 12.5))
            }
        case .upToDate(let version):
            Text(RingLocalization.format(.aboutUpToDate, version.description))
                .font(.system(size: 12.5))
                .foregroundColor(HTMLSpecs.textSecondary)
        case .available(let candidate):
            Text(RingLocalization.format(.aboutNewVersionAvailable, candidate.version.description)).font(.system(size: 13, weight: .medium))
            if !candidate.notes.isEmpty {
                Text(UpdateReminderPolicy.extractReleaseSummary(from: candidate.notes, language: localization.resolvedLanguage))
                    .font(.system(size: 11.5))
                    .foregroundColor(HTMLSpecs.textSecondary)
                    .frame(maxWidth: 360)
            }
        case .downloading(let progress):
            ProgressView(value: progress)
                .frame(maxWidth: 240)
            Text(RingLocalization.format(.aboutDownloadingProgress, Int((progress * 100).rounded()))).font(.system(size: 12))
        case .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(RingLocalization.text(.aboutInstallingRestart)).font(.system(size: 12))
            }
        case .failed(let message):
            Text(message).font(.system(size: 12)).foregroundColor(.red)
        }
    }
}

private struct AboutReminderControlsView: View {
    @ObservedObject var coordinator: UpdateCoordinator
    @ObservedObject private var localization = AppLocalization.shared

    var body: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(RingLocalization.text(.aboutAutoCheckTitle))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(HTMLSpecs.textColor)
                        Text(RingLocalization.text(.aboutAutoCheckSubtitle))
                            .font(.system(size: 12))
                            .foregroundColor(HTMLSpecs.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 16)
                    Toggle(isOn: Binding(
                        get: { coordinator.autoCheckEnabled },
                        set: { coordinator.setAutoCheckEnabled($0) }
                    )) {
                        Text(RingLocalization.text(.aboutAutoCheckTitle))
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(HTMLSpecs.accentBlue)
                    .accessibilityLabel(RingLocalization.text(.aboutAutoCheckTitle))
                }

                if let skipped = coordinator.skippedVersion {
                    Rectangle()
                        .fill(HTMLSpecs.divider)
                        .frame(height: 1)

                    HStack(alignment: .center) {
                        Text(RingLocalization.format(.aboutSkippedVersion, skipped.description))
                            .font(.system(size: 12.5))
                            .foregroundColor(HTMLSpecs.textBodyMuted)
                        Spacer(minLength: 16)
                        Button(RingLocalization.text(.aboutRestoreReminder)) {
                            coordinator.restoreSkippedVersion()
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }
}

struct AboutButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(prominent ? Color.white : HTMLSpecs.textColor)
            .padding(.horizontal, 16)
            .frame(height: 32)
            .background(prominent ? HTMLSpecs.accentBlue : HTMLSpecs.elevatedSurface, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                if !prominent {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(HTMLSpecs.popoverBorder, lineWidth: 1)
                }
            }
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}
