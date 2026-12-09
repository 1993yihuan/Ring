import AppKit
import RingCore
import SwiftUI

/// Settings are limited to launcher behavior and updates. There is no
/// keyboard monitoring permission flow or legacy listener configuration.
struct SettingsRootView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var trigger: TriggerController
    @ObservedObject var navigation: SettingsNavigationModel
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
        window.title = "Ring 设置"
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
                            .accessibilityLabel("有可用更新")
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

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                SettingsPageHeading(title: "通用设置", subtitle: "外观模式、本地配置文件、开机自启动、菜单栏运行方式与触控反馈偏好")

                SettingsCard {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("外观模式")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                Text("跟随 macOS 系统深浅色，或固定为浅色、深色界面与圆环。")
                                    .font(.system(size: 12))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            HStack(spacing: 0) {
                                ForEach(AppearanceMode.allCases, id: \.self) { mode in
                                    let isSelected = mode == model.appearanceMode
                                    Button(action: {
                                        model.setAppearanceMode(mode)
                                    }) {
                                        Text(mode.displayName)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(isSelected ? .white : HTMLSpecs.textBodyMuted)
                                            .frame(width: 64, height: 24)
                                            .background(
                                                Group {
                                                    if isSelected {
                                                        RoundedRectangle(cornerRadius: 6, style: .circular)
                                                            .fill(HTMLSpecs.accentBlue)
                                                    } else {
                                                        Color.clear
                                                    }
                                                }
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("外观模式 \(mode.displayName)")
                                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                                }
                            }
                            .padding(2)
                            .frame(width: 196, height: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(HTMLSpecs.controlTrackBackground)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(HTMLSpecs.controlTrackBorder, lineWidth: 1)
                            )
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("配置文件存储")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                Text("槽位与触发配置保存在本地 JSON 文件中，支持直接在访达中查阅或备份。")
                                    .font(.system(size: 12))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            Button("在访达中显示") {
                                model.revealConfiguration()
                            }
                            .controlSize(.small)
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("运行模式")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                Text("Dock 栏常驻运行，菜单栏图标可按需开启或隐藏；关闭设置窗口后继续在后台待命。")
                                    .font(.system(size: 12))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            Text("Dock 常驻")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(HTMLSpecs.textBodyMuted)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(HTMLSpecs.badgeBackground))
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("在菜单栏显示图标")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                Text("在顶部菜单栏显示 Ring 图标；关闭后仍可通过 Dock 图标打开设置")
                                    .font(.system(size: 12))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            Toggle(isOn: Binding(
                                get: { model.showMenuBarIcon },
                                set: { model.setShowMenuBarIcon($0) }
                            )) {
                                Text("在菜单栏显示图标")
                            }
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(HTMLSpecs.accentBlue)
                            .accessibilityLabel("在菜单栏显示图标")
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .center) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("开机自启动")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(HTMLSpecs.textColor)
                                    Text("登录 macOS 时自动在菜单栏启动 Ring")
                                        .font(.system(size: 12))
                                        .foregroundColor(HTMLSpecs.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 16)
                                Toggle(isOn: Binding(
                                    get: { loginItem.isEnabled },
                                    set: { loginItem.setEnabled($0) }
                                )) {
                                    Text("开机自启动")
                                }
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(HTMLSpecs.accentBlue)
                                .accessibilityLabel("开机自启动")
                            }

                            if loginItem.requiresApproval {
                                HStack(alignment: .center, spacing: 12) {
                                    Text(loginItem.statusNotice ?? "已在系统登录项登记，请在「系统设置 → 通用 → 登录项与扩展」中允许 Ring 后才会开机自启动。")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(HTMLSpecs.warningText)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 8)
                                    Button("打开系统设置") {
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
                                Text("触控板切档触感反馈")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                Text("指针划过不同主环槽位或外弧文件夹子项时触发 Force Touch 切档触感反馈")
                                    .font(.system(size: 12))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            Toggle(isOn: Binding(
                                get: { model.hapticFeedbackEnabled },
                                set: { model.setHapticFeedbackEnabled($0) }
                            )) {
                                Text("触控板切档触感反馈")
                            }
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(HTMLSpecs.accentBlue)
                            .accessibilityLabel("触控板切档触感反馈")
                        }

                        Rectangle()
                            .fill(HTMLSpecs.divider)
                            .frame(height: 1)

                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("前台应用再选时返回上一个应用")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(HTMLSpecs.textColor)
                                Text("当前应用已在最前台时，悬停显示返回图标，松手切回上一个应用")
                                    .font(.system(size: 12))
                                    .foregroundColor(HTMLSpecs.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            Toggle(isOn: Binding(
                                get: { model.returnToPreviousAppEnabled },
                                set: { model.setReturnToPreviousAppEnabled($0) }
                            )) {
                                Text("前台应用再选时返回上一个应用")
                            }
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(HTMLSpecs.accentBlue)
                            .accessibilityLabel("前台应用再选时返回上一个应用")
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
