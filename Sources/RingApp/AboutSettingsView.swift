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
        let base = "版本 \(currentVersionText)"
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
                        Button("在访达中显示") {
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
            Text("专为 macOS 打造的极速环形应用启动器，让高频应用切换如肌肉记忆般顺滑。")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.black.opacity(0.60))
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
            Button("检查更新") { update.check() }
                .buttonStyle(AboutButtonStyle(prominent: true))
        case .upToDate:
            Button("重新检查") { update.check() }
                .buttonStyle(AboutButtonStyle())
        case .available:
            Button("立即更新") { update.downloadAndInstall() }
                .buttonStyle(AboutButtonStyle(prominent: true))
        case .downloading:
            Button("取消下载") { update.cancelDownload() }
                .buttonStyle(AboutButtonStyle())
        case .failed:
            Button("重新检查") { update.check() }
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
                Text("正在检查…").font(.system(size: 12.5))
            }
        case .upToDate(let version):
            Text("已是最新版本（\(version.description)）")
                .font(.system(size: 12.5))
                .foregroundColor(Color.black.opacity(0.50))
        case .available(let candidate):
            Text("有新版本 \(candidate.version.description)").font(.system(size: 13, weight: .medium))
            if !candidate.notes.isEmpty {
                Text(candidate.notes)
                    .font(.system(size: 11.5))
                    .foregroundColor(Color.black.opacity(0.55))
                    .frame(maxWidth: 360)
            }
        case .downloading(let progress):
            ProgressView(value: progress)
                .frame(maxWidth: 240)
            Text("正在下载 \(Int((progress * 100).rounded()))%").font(.system(size: 12))
        case .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在安装，完成后将自动重启。").font(.system(size: 12))
            }
        case .failed(let message):
            Text(message).font(.system(size: 12)).foregroundColor(.red)
        }
    }
}

private struct AboutReminderControlsView: View {
    @ObservedObject var coordinator: UpdateCoordinator

    var body: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("自动检查更新")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(HTMLSpecs.textColor)
                        Text("每 24 小时在后台静默检查新版本")
                            .font(.system(size: 12))
                            .foregroundColor(Color.black.opacity(0.50))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 16)
                    Toggle(isOn: Binding(
                        get: { coordinator.autoCheckEnabled },
                        set: { coordinator.setAutoCheckEnabled($0) }
                    )) {
                        Text("自动检查更新")
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(HTMLSpecs.accentBlue)
                    .accessibilityLabel("自动检查更新")
                }

                if let skipped = coordinator.skippedVersion {
                    Rectangle()
                        .fill(Color.black.opacity(0.06))
                        .frame(height: 1)

                    HStack(alignment: .center) {
                        Text("已跳过版本 v\(skipped.description)")
                            .font(.system(size: 12.5))
                            .foregroundColor(Color.black.opacity(0.65))
                        Spacer(minLength: 16)
                        Button("恢复提醒") {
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
            .background(prominent ? HTMLSpecs.accentBlue : Color.white, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                if !prominent {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.black.opacity(0.10), lineWidth: 1)
                }
            }
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}
