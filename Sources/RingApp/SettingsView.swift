import AppKit
import RingCore
import SwiftUI

/// HTML 原型标准设计规范定义（像素级对齐 ring_macos.html 浅色模式 computed styles）
enum HTMLSpecs {
    // 窗口与画布
    static let windowBackground = Color(red: 246/255, green: 246/255, blue: 248/255) // #F6F6F8
    static let windowBackgroundNS = NSColor(red: 246/255, green: 246/255, blue: 248/255, alpha: 1.0)
    static let textColor = Color(red: 29/255, green: 29/255, blue: 31/255) // #1D1D1F
    static let textColorNS = NSColor(red: 29/255, green: 29/255, blue: 31/255, alpha: 1.0)
    static let textSecondary = Color.black.opacity(0.50)
    static let accentBlue = Color(red: 0/255, green: 122/255, blue: 255/255) // #007AFF
    static let accentBlueNS = NSColor(red: 0/255, green: 122/255, blue: 255/255, alpha: 1.0)

    // 控件卡片 (.mac-card)
    static let cardBackground = Color.white.opacity(0.92)
    static let cardBorder = Color.black.opacity(0.06)
    static let cardCorner: CGFloat = 12
    static let cardHeight: CGFloat = 60
    static let cardShadowColor = Color.black.opacity(0.03)

    // 外环与内孔 (#ringOuter & .ring-hole)
    static let ringDiameter: CGFloat = 324
    static let holeDiameter: CGFloat = 152
    static let sectorInnerRadius: CGFloat = 76
    static let sectorOuterRadius: CGFloat = 160
    static let slotRadiusPercent: CGFloat = 0.362 // 324 * 0.362 = 117.288pt
    static let sectorLineColor = Color.black.opacity(0.06)

    // 底栏 (footer) - 精准对齐 HTML computed #F9F9FA
    static let footerHeight: CGFloat = 54
    static let footerBackground = Color(red: 249/255, green: 249/255, blue: 250/255)
    static let footerBorder = Color.black.opacity(0.07)
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    let activeTrigger: TriggerBinding
    let triggerHint: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var toastMessage: String?
    @State private var showToast: Bool = false
    @State private var toastDismissWorkItem: DispatchWorkItem?

    private var isToastVisible: Bool {
        showToast && toastMessage != nil
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollView(.vertical, showsIndicators: false) {
                MinimumHeightContainerLayout(minHeight: viewport.size.height) {
                    page
                        .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HTMLSpecs.windowBackground)
        .overlay(alignment: .bottom) {
            // 固定在滚动视口底部安全区上方，确保 880×600 与 800×560 最小窗口下均完整可见且不遮挡圆环中心
            if showToast, let toast = toastMessage {
                Text(toast)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(Color(red: 24/255, green: 24/255, blue: 27/255).opacity(0.92))
                            .shadow(color: Color.black.opacity(0.15), radius: 6, x: 0, y: 2)
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: model.visibleSlotCount)
        .onDisappear {
            toastDismissWorkItem?.cancel()
            toastDismissWorkItem = nil
        }
        .sheet(item: $model.activePickerTarget) { target in
            QuickAppPickerView(
                target: target,
                iconProvider: model.iconProvider,
                metadataFetcher: model.metadataFetcher,
                onSelectAction: { action in
                    model.assignAction(action, toSlotID: target.slotID)
                    model.activePickerTarget = nil
                },
                onBrowseCustomApp: {
                    model.activePickerTarget = nil
                    model.chooseAppCustom(forSlotID: target.slotID)
                },
                onCancel: {
                    model.activePickerTarget = nil
                }
            )
        }
    }

    private var page: some View {
        RingMainCard(model: model,
                     activeTrigger: activeTrigger,
                     triggerHint: triggerHint,
                     isToastVisible: isToastVisible,
                     onShowToast: presentToast)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func presentToast(_ message: String) {
        toastDismissWorkItem?.cancel()
        toastMessage = message
        showToast = true
        let workItem = DispatchWorkItem {
            withAnimation(.easeOut(duration: 0.18)) { showToast = false }
        }
        toastDismissWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: workItem)
    }
}

/// Proposes at least `minHeight` to a single child inside a `ScrollView` so equal `Spacer`s expand
/// when the viewport is taller than the child's intrinsic height, while falling back to scrolling on smaller screens.
private struct MinimumHeightContainerLayout: Layout {
    let minHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else {
            return CGSize(width: proposal.width ?? 0, height: minHeight)
        }
        let natural = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? natural.width, height: max(natural.height, minHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        child.place(at: bounds.origin,
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

// MARK: - 主设置内容卡（对齐 HTML view-ring）

private struct RingMainCard: View {
    @ObservedObject var model: SettingsModel
    let activeTrigger: TriggerBinding
    let triggerHint: String
    let isToastVisible: Bool
    let onShowToast: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var durationFieldFocused: Bool
    @State private var selectedSlotIndex: Int? = nil
    @State private var durationDraft: Double = Double(LauncherConfiguration.defaultEntranceDurationMilliseconds)
    @StateObject private var previewBridge = RingPreviewAnimationBridge()
    @State private var isPreviewAnimating: Bool = false
    @State private var clearEnlargementTrigger: UUID = UUID()
    @State private var suppressNextDurationCancel: Bool = false

    private var filledCount: Int {
        model.visibleSlots.filter(\.isFilled).count
    }

    private var shortTriggerKey: String {
        switch activeTrigger {
        case .doubleTap(.command): return "双击 ⌘"
        case .doubleTap(.option): return "双击 ⌥"
        case .combination(let combination): return combination.displayText
        }
    }

    private var previewButtonHelp: String {
        "按当前展开时长预览轻盈开合动画"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            controls
            if let message = model.entranceDurationError {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
                    .padding(.top, 6)
            }
            Spacer(minLength: 12)
            preview
            Spacer(minLength: 12)
        }
        .onAppear {
            durationDraft = Double(model.entranceDurationMilliseconds)
        }
        .onChange(of: model.entranceDurationMilliseconds) { _ in
            if suppressNextDurationCancel {
                suppressNextDurationCancel = false
            } else {
                previewBridge.cancelAndReset()
            }
        }
        .onChange(of: model.visibleSlotCount) { _ in
            previewBridge.cancelAndReset()
        }
        .onDisappear {
            previewBridge.cancelAndReset()
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("环形槽位")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(HTMLSpecs.textColor)
            Spacer(minLength: 8)

            // 动态状态胶囊（已配置 X / Y）
            HStack(spacing: 6) {
                Circle()
                    .fill(filledCount == model.visibleSlotCount ? Color(red: 16/255, green: 185/255, blue: 129/255) : Color(red: 245/255, green: 158/255, blue: 11/255))
                    .frame(width: 6, height: 6)
                Text("已配置 \(filledCount) / \(model.visibleSlotCount)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color.black.opacity(0.70))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.05))
            )

            // 预览动画按钮（白底微阴影，播放图标）
            Button(action: {
                playRingAnimation()
            }) {
                HStack(spacing: 5) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 9))
                        .foregroundColor(HTMLSpecs.accentBlue)
                    Text("预览动画")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(HTMLSpecs.textColor)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.08), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.03), radius: 1, x: 0, y: 1)
            }
            .buttonStyle(.plain)
            .help(previewButtonHelp)
        }
        .frame(height: 28)
        .padding(.bottom, 12)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 0) {
                // 左列：按内容自然占宽并禁止标签截断，确保 800×560 下「可见位置数」完整显示
                HStack(alignment: .center, spacing: 10) {
                    Text("可见位置数")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Color.black.opacity(0.80))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 68, alignment: .leading)

                    HStack(spacing: 0) {
                        ForEach(LauncherConfiguration.visibleSlotRange, id: \.self) { count in
                            let isSelected = count == model.visibleSlotCount
                            Button(action: {
                                model.setVisibleSlotCount(count)
                                sanitizeSelection()
                            }) {
                                Text("\(count)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(isSelected ? .white : Color.black.opacity(0.65))
                                    .frame(width: 28, height: 24)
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
                        }
                    }
                    .padding(2)
                    .frame(width: 174, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.black.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.04), lineWidth: 1)
                    )
                }
                .padding(.trailing, 14)

                // 中间垂直分割线（对齐 HTML lg:border-r border-black/[0.06]）
                Rectangle()
                    .fill(Color.black.opacity(0.06))
                    .frame(width: 1, height: 28)

                // 右列：展开时长（弹性占用剩余宽度，滑块自适应伸缩）
                HStack(alignment: .center, spacing: 8) {
                    HStack(spacing: 4) {
                        Text("展开时长")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Color.black.opacity(0.80))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        ZStack {
                            Circle()
                                .fill(Color.black.opacity(0.07))
                                .frame(width: 16, height: 16)
                            Text("?")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(Color.black.opacity(0.55))
                        }
                        .help("0 表示立即显示（范围 0–2000 毫秒）")
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 10) {
                        NativeCleanSlider(value: Binding(get: { durationDraft },
                                                        set: { durationDraft = $0 }),
                                         inRange: 0...2000,
                                         step: 50,
                                         onEditingChanged: { editing in
                                             if !editing {
                                                 let intVal = Int(durationDraft)
                                                 model.updateEntranceDurationText(String(intVal))
                                                 model.commitEntranceDuration()
                                             }
                                         })
                            .frame(minWidth: 50, maxWidth: 140)

                        // 整个内嵌字段外框宽严格固定 70pt，ms 在右侧边框内
                        HStack(spacing: 0) {
                            TextField("200", text: Binding(get: { model.entranceDurationText },
                                                           set: { text in
                                                               model.updateEntranceDurationText(text)
                                                               if let v = Double(text), v >= 0, v <= 2000 {
                                                                   durationDraft = v
                                                               }
                                                           }))
                                .textFieldStyle(.plain)
                                .font(.system(size: 12, weight: .medium))
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: .infinity)
                                .focused($durationFieldFocused)
                                .onSubmit {
                                    model.commitEntranceDuration()
                                    durationDraft = Double(model.entranceDurationMilliseconds)
                                }
                                .onChange(of: durationFieldFocused) { focused in
                                    if !focused {
                                        model.commitEntranceDuration()
                                        durationDraft = Double(model.entranceDurationMilliseconds)
                                    }
                                }
                            Text("ms")
                                .font(.system(size: 11))
                                .foregroundColor(Color.black.opacity(0.45))
                                .padding(.leading, 3)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .frame(width: 70, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.white)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.black.opacity(0.12), lineWidth: 1)
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 14)
            }
            .padding(.horizontal, 16)
            .frame(height: 50)

            Rectangle()
                .fill(Color.black.opacity(0.06))
                .frame(height: 1)

            HStack(alignment: .center, spacing: 0) {
                // 左列：圆环尺寸三档分段胶囊（视觉与首行「可见位置数」对齐，保持卡片总高度不变）
                HStack(alignment: .center, spacing: 10) {
                    Text("圆环尺寸")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Color.black.opacity(0.80))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 68, alignment: .leading)

                    HStack(spacing: 0) {
                        ForEach(RingSizePreset.allCases, id: \.self) { preset in
                            let isSelected = preset == model.ringSize
                            Button(action: {
                                guard model.ringSize != preset else { return }
                                model.setRingSize(preset)
                                if model.lastError == nil {
                                    onShowToast("圆环尺寸已设为「\(preset.displayName)」（外径 \(preset.plateDiameterPoints) pt）")
                                }
                            }) {
                                Text(preset.displayName)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(isSelected ? .white : Color.black.opacity(0.65))
                                    .frame(width: 56, height: 24)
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
                            .accessibilityLabel("圆环尺寸 \(preset.displayName)")
                            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                        }
                    }
                    .padding(2)
                    .frame(width: 174, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.black.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.04), lineWidth: 1)
                    )
                }
                .padding(.trailing, 14)

                Rectangle()
                    .fill(Color.black.opacity(0.06))
                    .frame(width: 1, height: 28)

                // 右列：圆环中心显示文字（标题 + ? 提示气泡 + 开关，确保 800×560 下不截断）
                HStack(alignment: .center, spacing: 8) {
                    HStack(spacing: 4) {
                        Text("圆环中心显示文字")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Color.black.opacity(0.80))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        ZStack {
                            Circle()
                                .fill(Color.black.opacity(0.07))
                                .frame(width: 16, height: 16)
                            Text("?")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(Color.black.opacity(0.55))
                        }
                        .help("关闭后一并隐藏应用名、空位等所有环心文字")
                    }

                    Spacer(minLength: 8)

                    Toggle(isOn: Binding(
                        get: { model.showCenterLabelOnHover },
                        set: { model.setShowCenterLabelOnHover($0) }
                    )) {
                        Text("圆环中心显示文字")
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(HTMLSpecs.accentBlue)
                    .accessibilityLabel("圆环中心显示文字")
                }
                .frame(maxWidth: .infinity)
                .padding(.leading, 14)
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
        }
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: HTMLSpecs.cardCorner, style: .continuous)
                .fill(HTMLSpecs.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: HTMLSpecs.cardCorner, style: .continuous)
                .strokeBorder(HTMLSpecs.cardBorder, lineWidth: 1)
        )
        .shadow(color: HTMLSpecs.cardShadowColor, radius: 1, x: 0, y: 1)
    }

    private var preview: some View {
        VStack(spacing: 14) {
            SlotRingPreview(slots: model.visibleSlots,
                            iconProvider: model.iconProvider,
                            selectedSlotIndex: $selectedSlotIndex,
                            isPreviewAnimating: isPreviewAnimating,
                            clearEnlargementTrigger: clearEnlargementTrigger,
                            previewBridge: previewBridge,
                            onPreviewAnimatingChanged: { animating in
                                isPreviewAnimating = animating
                            },
                            onEmptySlotClicked: { index, _ in
                                selectedSlotIndex = nil
                                model.openPicker(at: index)
                            },
                            onEditSlotClicked: { index, _ in
                                model.openPicker(at: index)
                            },
                            onDeleteSlotClicked: { index, _ in
                                model.removeAction(at: index)
                                if selectedSlotIndex == index {
                                    selectedSlotIndex = nil
                                }
                                sanitizeSelection()
                            },
                            onSwapSlots: { source, target in
                                model.swapSlots(at: source, and: target)
                                if let current = selectedSlotIndex {
                                    if current == source {
                                        selectedSlotIndex = target
                                    } else if current == target {
                                        selectedSlotIndex = source
                                    }
                                }
                                sanitizeSelection()
                            })
                .onChange(of: model.visibleSlots) { _ in
                    sanitizeSelection()
                }
                .onChange(of: model.visibleSlotCount) { _ in
                    sanitizeSelection()
                }
                .frame(width: HTMLSpecs.ringDiameter, height: HTMLSpecs.ringDiameter)
                .frame(maxWidth: .infinity, alignment: .center)

            // 4. 极简快捷键提示行（短键帽 + help 完整气泡；视口底部浮层提示显示时淡出避免重叠）
            HStack(spacing: 12) {
                Text("拖拽重排")
                Text("·").opacity(0.4)
                HStack(spacing: 4) {
                    MacKbdText(key: "↵")
                    Text("编辑/更换")
                }
                Text("·").opacity(0.4)
                HStack(spacing: 4) {
                    MacKbdText(key: "⌫")
                    Text("移除")
                }
                Text("·").opacity(0.4)
                HStack(spacing: 4) {
                    Text("当前触发：")
                    MacKbdText(key: shortTriggerKey)
                }
                .help(triggerHint)
            }
            .font(.system(size: 11.5))
            .foregroundColor(HTMLSpecs.textSecondary)
            .lineLimit(1)
            .opacity(isToastVisible ? 0 : 1)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity)
    }

    private func sanitizeSelection() {
        guard let sel = selectedSlotIndex else { return }
        let visible = model.visibleSlots
        guard visible.indices.contains(sel), visible[sel].isFilled else {
            selectedSlotIndex = nil
            return
        }
    }

    private func playRingAnimation() {
        if model.entranceDurationText != String(model.entranceDurationMilliseconds) {
            let previousMs = model.entranceDurationMilliseconds
            model.commitEntranceDuration()
            durationDraft = Double(model.entranceDurationMilliseconds)
            if model.entranceDurationMilliseconds != previousMs {
                suppressNextDurationCancel = true
            }
        }

        // 点「预览动画」立即无动画清掉悬停放大（含 0ms / 减弱动态与 >0ms 路径），播放期间严格抑制悬停放大，结束后不自动跳变
        clearEnlargementTrigger = UUID()

        let durationMs = model.entranceDurationMilliseconds
        let effectiveReduceMotion = reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if durationMs == 0 {
            onShowToast("展开时长为 0 ms（立即显示）")
        } else if effectiveReduceMotion {
            onShowToast("已开启「减弱动态效果」（立即显示）")
        } else {
            onShowToast("正在预览「轻盈开合」（\(durationMs) ms）")
        }

        previewBridge.play(entranceMilliseconds: durationMs,
                           reduceMotion: effectiveReduceMotion)
    }
}

/// macOS 经典小键帽
struct MacKbdText: View {
    let key: String

    var body: some View {
        Text(key)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(Color.black.opacity(0.75))
            .padding(.horizontal, 5)
            .frame(minWidth: 20)
            .frame(height: 19)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white.opacity(0.85))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 0, x: 0, y: 1)
    }
}

// MARK: - Footer 底栏（对齐 HTML footer）

struct SettingsFooterView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        HStack(spacing: 12) {
            Button {
                model.revealConfiguration()
            } label: {
                Label("打开配置目录", systemImage: "folder")
            }
            .buttonStyle(.link)
            .font(.system(size: 12.5, weight: .medium))
            .help("在访达中显示 configuration.json")

            Spacer(minLength: 8)

            if let error = model.lastError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
                    .lineLimit(1)
                    .help(error)
            } else {
                Text("所有更改已保存")
                    .font(.system(size: 12))
                    .foregroundColor(Color.black.opacity(0.45))
            }
        }
        .frame(minHeight: HTMLSpecs.footerHeight)
    }
}

// MARK: - 通用卡片外观（对齐 HTML .mac-card）

struct SettingsCard<Content: View>: View {
    var horizontalPadding: CGFloat = 16
    var verticalPadding: CGFloat = 14
    var stretchesVertically: Bool = false
    @ViewBuilder var content: Content

    init(padding: CGFloat = 16, stretchesVertically: Bool = false, @ViewBuilder content: () -> Content) {
        self.horizontalPadding = padding
        self.verticalPadding = padding
        self.stretchesVertically = stretchesVertically
        self.content = content()
    }

    init(horizontalPadding: CGFloat = 16, verticalPadding: CGFloat = 14, stretchesVertically: Bool = false, @ViewBuilder content: () -> Content) {
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.stretchesVertically = stretchesVertically
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity,
                   maxHeight: stretchesVertically ? .infinity : nil,
                   alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: HTMLSpecs.cardCorner, style: .continuous)
                    .fill(HTMLSpecs.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: HTMLSpecs.cardCorner, style: .continuous)
                    .strokeBorder(HTMLSpecs.cardBorder, lineWidth: 1)
            )
            .shadow(color: HTMLSpecs.cardShadowColor, radius: 1, x: 0, y: 1)
    }
}
