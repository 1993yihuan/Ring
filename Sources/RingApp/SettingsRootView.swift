import AppKit
import RingCore
import SwiftUI

/// Settings are limited to launcher behavior and updates. There is no
/// keyboard monitoring permission flow or legacy listener configuration.
struct SettingsRootView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var trigger: TriggerController
    @ObservedObject var navigation: SettingsNavigationModel
    @ObservedObject private var localization = AppLocalization.shared
    @StateObject private var update: UpdateModel
    @StateObject private var loginItem: LoginItemController
    private let version: String?
    private let updateCoordinator: UpdateCoordinator?

    init(model: SettingsModel,
         trigger: TriggerController,
         initialSelection: SettingsSection = .ring,
         version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
         update: UpdateModel? = nil,
         loginItem: LoginItemController? = nil,
         navigation: SettingsNavigationModel? = nil,
         updateCoordinator: UpdateCoordinator? = nil) {
        self.model = model
        self.trigger = trigger
        self.navigation = navigation ?? SettingsNavigationModel(selection: initialSelection)
        self.version = version
        self.updateCoordinator = updateCoordinator
        _update = StateObject(wrappedValue: update ?? updateCoordinator?.updateModel ?? UpdateModel())
        _loginItem = StateObject(wrappedValue: loginItem ?? LoginItemController(service: SystemLoginItemService()))
    }

    private var page: SettingsSection { navigation.selection }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(HTMLSpecs.windowBackground)
                SettingsFooterView(model: model)
                    .padding(.horizontal, 24)
                    .background(HTMLSpecs.footerBackground)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(HTMLSpecs.footerBorder)
                            .frame(height: 1)
                            .allowsHitTesting(false)
                    }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(HTMLSpecs.windowBackground)
        .ignoresSafeArea(.container, edges: .top)
    }

    func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: self))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = RingLocalization.text(.settingsWindowTitle)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = HTMLSpecs.windowBackgroundNS
        window.isReleasedWhenClosed = false
        return window
    }

    /// 高保真通栏毛玻璃侧边栏（对齐 HTML .mac-sidebar，宽 210pt border-box，保留顶部 48pt 原生交通灯对齐留白）
    private var sidebar: some View {
        VStack(spacing: 0) {
            // 顶部 48pt 原生红黄绿交通灯对齐留白区（确保导航项从 y=48 开始，与 HTML 逐像素对齐）
            Color.clear
                .frame(height: 48)

            // 侧边栏导航列表（使用 HTML 语义的高保真导航项，每行矩形完整支持 hover 高亮与点击，选中样式优先）
            VStack(spacing: 4) {
                ForEach(SettingsSection.allCases) { section in
                    if section == .about, let updateCoordinator {
                        SidebarAboutNavItem(
                            section: section,
                            isSelected: navigation.selection == section,
                            updateCoordinator: updateCoordinator,
                            onSelect: { navigation.selection = section }
                        )
                    } else {
                        SidebarNavItem(
                            section: section,
                            isSelected: navigation.selection == section,
                            hasBadge: false,
                            onSelect: { navigation.selection = section }
                        )
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)

            Spacer()

            // 侧栏底部：低对比度版本号（源 HTML 无额外横分割线）
            HStack {
                Text("Ring")
                    .font(.system(size: 11, weight: .regular))
                Spacer()
                if let version {
                    Text("v\(version)")
                        .font(.system(size: 11, design: .monospaced))
                }
            }
            .foregroundColor(HTMLSpecs.textTertiary)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
        }
        .background(HTMLSpecs.sidebarBackground)
        .frame(width: SettingsWindowGeometry.sidebarWidth)
        .overlay(
            Rectangle()
                .fill(HTMLSpecs.sidebarBorder)
                .frame(width: 1),
            alignment: .trailing
        )
    }

    @ViewBuilder
    private var detail: some View {
        switch page {
        case .ring:
            SettingsView(model: model, activeTrigger: trigger.activeBinding, triggerHint: trigger.previewHint)
        case .triggers:
            TriggersSettingsPage(trigger: trigger)
        case .general:
            GeneralSettingsPage(model: model, loginItem: loginItem)
        case .about:
            AboutSettingsPage(update: update, version: version, updateCoordinator: updateCoordinator)
        }
    }
}

private struct SidebarAboutNavItem: View {
    let section: SettingsSection
    let isSelected: Bool
    @ObservedObject var updateCoordinator: UpdateCoordinator
    let onSelect: () -> Void

    var body: some View {
        SidebarNavItem(
            section: section,
            isSelected: isSelected,
            hasBadge: updateCoordinator.presentation.showAboutBadge,
            onSelect: onSelect
        )
    }
}

private struct SidebarNavItem: View {
    let section: SettingsSection
    let isSelected: Bool
    let hasBadge: Bool
    let onSelect: () -> Void
    @ObservedObject private var localization = AppLocalization.shared
    @State private var isHovered: Bool = false

    var body: some View {
        SidebarPointingHandRowBox {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    Image(systemName: section.symbolName)
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 18, height: 18)
                    Text(section.title)
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    if hasBadge {
                        Circle()
                            .fill(Color(red: 1.0, green: 59/255, blue: 48/255))
                            .frame(width: 7, height: 7)
                            .accessibilityLabel(RingLocalization.text(.sidebarUpdateBadgeA11y))
                    }
                }
                .foregroundColor(isSelected ? HTMLSpecs.textColor : (isHovered ? HTMLSpecs.textColor : HTMLSpecs.textBodyMuted))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .background(
                    Group {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(HTMLSpecs.sidebarSelectedBackground)
                        } else if isHovered {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(HTMLSpecs.inputBackground)
                        } else {
                            Color.clear
                        }
                    }
                )
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovered = hovering
            }
            .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : [.isButton])
            .accessibilityLabel(section.title)
            .ignoresSafeArea()
        }
    }
}

/// 将单行导航包裹在独立的 `NSHostingView` 子类中，使整行矩形（含选中行与右侧空白）成为 AppKit
/// 的直接光标命中视图并由窗口框架接管 cursor rect 生命周期，防止外层 `NSHostingView.cursorUpdate` 覆写为箭头。
private struct SidebarPointingHandRowBox<Content: View>: NSViewRepresentable {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    func makeNSView(context: Context) -> SidebarPointingHandHostingView<Content> {
        let view = SidebarPointingHandHostingView(rootView: content)
        view.sizingOptions = [.intrinsicContentSize]
        view.layoutSubtreeIfNeeded()
        return view
    }

    func updateNSView(_ nsView: SidebarPointingHandHostingView<Content>, context: Context) {
        nsView.rootView = content
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SidebarPointingHandHostingView<Content>, context: Context) -> CGSize? {
        let intrinsic = nsView.fittingSize
        return CGSize(width: proposal.width ?? intrinsic.width, height: intrinsic.height)
    }
}

final class SidebarPointingHandHostingView<Content: View>: NSHostingView<Content> {
    // 子 NSHostingView 不参与透明标题栏 .fullSizeContentView 的安全区叠加，避免首次打开首帧行高被撑大 32pt。
    override var safeAreaInsets: NSEdgeInsets { NSEdgeInsets() }

    override func resetCursorRects() {
        super.resetCursorRects()
        discardCursorRects()
        guard !bounds.isEmpty else { return }
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.pointingHand.set()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            window?.invalidateCursorRects(for: self)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.invalidateCursorRects(for: self)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        if changed {
            window?.invalidateCursorRects(for: self)
        }
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        let changed = frame.origin != newOrigin
        super.setFrameOrigin(newOrigin)
        if changed {
            window?.invalidateCursorRects(for: self)
        }
    }
}

struct SettingsPageHeading: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(HTMLSpecs.textColor)
                .frame(height: 27)
            Text(subtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(HTMLSpecs.textSecondary)
                .frame(minHeight: 19, alignment: .topLeading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 4)
    }
}

/// 通用设置页（对齐 HTML #view-general：统一底色与卡片风格）
struct GeneralSettingsPage: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var loginItem: LoginItemController
    @ObservedObject private var localization = AppLocalization.shared

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                SettingsPageHeading(
                    title: RingLocalization.text(.generalHeadingTitle),
                    subtitle: RingLocalization.text(.generalHeadingSubtitle)
                )

                SettingsCard {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(RingLocalization.text(.generalAppearanceTitle))
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                Text(RingLocalization.text(.generalAppearanceSubtitle))
                                    .font(.system(size: 12))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            SettingsSegmentedControl(
                                options: AppearanceMode.allCases,
                                selection: model.appearanceMode,
                                itemWidth: 64,
                                trackWidth: 196,
                                label: { $0.displayName },
                                accessibilityLabel: { RingLocalization.format(.generalAppearanceA11y, $0.displayName) },
                                onSelect: { mode in
                                    model.setAppearanceMode(mode)
                                }
                            )
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(RingLocalization.text(.generalLanguageTitle))
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                Text(RingLocalization.text(.generalLanguageSubtitle))
                                    .font(.system(size: 12))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            SettingsSegmentedControl(
                                options: AppLanguage.allCases,
                                selection: model.appLanguage,
                                itemWidth: 72,
                                trackWidth: 220,
                                label: { $0.displayName },
                                accessibilityLabel: { RingLocalization.format(.generalLanguageA11y, $0.displayName) },
                                onSelect: { language in
                                    model.setAppLanguage(language)
                                }
                            )
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(RingLocalization.text(.generalConfigStorageTitle))
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                Text(RingLocalization.text(.generalConfigStorageSubtitle))
                                    .font(.system(size: 12))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            Button(RingLocalization.text(.generalRevealInFinder)) {
                                model.revealConfiguration()
                            }
                            .controlSize(.small)
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .center) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(RingLocalization.text(.generalShowDockIconTitle))
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(HTMLSpecs.textColor)
                                    Text(RingLocalization.text(.generalShowDockIconSubtitle))
                                        .font(.system(size: 12))
                                        .foregroundColor(HTMLSpecs.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 16)
                                Toggle(isOn: Binding(
                                    get: { model.showDockIcon },
                                    set: { model.setShowDockIcon($0) }
                                )) {
                                    Text(RingLocalization.text(.generalShowDockIconTitle))
                                }
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(HTMLSpecs.accentBlue)
                                .disabled(model.isDockIconToggleDisabled)
                                .accessibilityLabel(RingLocalization.text(.generalShowDockIconTitle))
                            }

                            if model.isDockIconToggleDisabled {
                                Text(RingLocalization.text(.generalShowDockIconDisabledHint))
                                    .font(.system(size: 11.5))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .center) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(RingLocalization.text(.generalShowMenuBarTitle))
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(HTMLSpecs.textColor)
                                    Text(RingLocalization.text(.generalShowMenuBarSubtitle))
                                        .font(.system(size: 12))
                                        .foregroundColor(HTMLSpecs.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 16)
                                Toggle(isOn: Binding(
                                    get: { model.showMenuBarIcon },
                                    set: { model.setShowMenuBarIcon($0) }
                                )) {
                                    Text(RingLocalization.text(.generalShowMenuBarTitle))
                                }
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(HTMLSpecs.accentBlue)
                                .disabled(model.isMenuBarIconToggleDisabled)
                                .accessibilityLabel(RingLocalization.text(.generalShowMenuBarTitle))
                            }

                            if model.isMenuBarIconToggleDisabled {
                                Text(RingLocalization.text(.generalShowMenuBarDisabledHint))
                                    .font(.system(size: 11.5))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .center) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(RingLocalization.text(.generalLaunchAtLoginTitle))
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(HTMLSpecs.textColor)
                                    Text(RingLocalization.text(.generalLaunchAtLoginSubtitle))
                                        .font(.system(size: 12))
                                        .foregroundColor(HTMLSpecs.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 16)
                                Toggle(isOn: Binding(
                                    get: { loginItem.isEnabled },
                                    set: { loginItem.setEnabled($0) }
                                )) {
                                    Text(RingLocalization.text(.generalLaunchAtLoginTitle))
                                }
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(HTMLSpecs.accentBlue)
                                .accessibilityLabel(RingLocalization.text(.generalLaunchAtLoginTitle))
                            }

                            if loginItem.requiresApproval {
                                HStack(alignment: .center, spacing: 12) {
                                    Text(loginItem.statusNotice ?? RingLocalization.text(.generalLaunchAtLoginApprovalFallback))
                                        .font(.system(size: 11.5))
                                        .foregroundColor(HTMLSpecs.warningText)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 8)
                                    Button(RingLocalization.text(.generalOpenSystemSettings)) {
                                        loginItem.openSystemSettingsLoginItems()
                                    }
                                    .controlSize(.small)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color(red: 245/255, green: 158/255, blue: 11/255).opacity(0.10))
                                )
                            } else if let notice = loginItem.statusNotice {
                                Text(notice)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if let error = loginItem.lastError {
                                Text(error)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(.red)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(RingLocalization.text(.generalHapticTitle))
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                Text(RingLocalization.text(.generalHapticSubtitle))
                                    .font(.system(size: 12))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            Toggle(isOn: Binding(
                                get: { model.hapticFeedbackEnabled },
                                set: { model.setHapticFeedbackEnabled($0) }
                            )) {
                                Text(RingLocalization.text(.generalHapticTitle))
                            }
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(HTMLSpecs.accentBlue)
                            .accessibilityLabel(RingLocalization.text(.generalHapticTitle))
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(RingLocalization.text(.generalReturnPreviousTitle))
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                Text(RingLocalization.text(.generalReturnPreviousSubtitle))
                                    .font(.system(size: 12))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            Toggle(isOn: Binding(
                                get: { model.returnToPreviousAppEnabled },
                                set: { model.setReturnToPreviousAppEnabled($0) }
                            )) {
                                Text(RingLocalization.text(.generalReturnPreviousTitle))
                            }
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(HTMLSpecs.accentBlue)
                            .accessibilityLabel(RingLocalization.text(.generalReturnPreviousTitle))
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(RingLocalization.text(.generalShowAppBadgesTitle))
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                Text(RingLocalization.text(.generalShowAppBadgesSubtitle))
                                    .font(.system(size: 12))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            Toggle(isOn: Binding(
                                get: { model.showAppBadges },
                                set: { model.setShowAppBadges($0) }
                            )) {
                                Text(RingLocalization.text(.generalShowAppBadgesTitle))
                            }
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(HTMLSpecs.accentBlue)
                            .accessibilityLabel(RingLocalization.text(.generalShowAppBadgesTitle))
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(HTMLSpecs.windowBackground)
        .onAppear {
            loginItem.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }
}
