import AppKit
import RingCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var localization = AppLocalization.shared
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
                            .fill(HTMLSpecs.toastBackground)
                            .shadow(color: HTMLSpecs.cardShadowColor, radius: 6, x: 0, y: 2)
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
    @ObservedObject private var localization = AppLocalization.shared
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
        case .doubleTap(.command): return RingLocalization.text(.ringTriggerDoubleCmd)
        case .doubleTap(.option): return RingLocalization.text(.ringTriggerDoubleOpt)
        case .combination(let combination): return combination.displayText
        }
    }

    private var previewButtonHelp: String {
        RingLocalization.text(.ringPreviewAnimationHelp)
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
            Text(RingLocalization.text(.ringPageTitle))
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(HTMLSpecs.textColor)
            Spacer(minLength: 8)

            // 动态状态胶囊（已配置 X / Y）
            HStack(spacing: 6) {
                Circle()
                    .fill(filledCount == model.visibleSlotCount ? Color(red: 16/255, green: 185/255, blue: 129/255) : Color(red: 245/255, green: 158/255, blue: 11/255))
                    .frame(width: 6, height: 6)
                Text(RingLocalization.format(.ringConfiguredCount, filledCount, model.visibleSlotCount))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(HTMLSpecs.textBodyMuted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(HTMLSpecs.badgeBackground)
            )

            // 预览动画按钮（微阴影，播放图标）
            Button(action: {
                playRingAnimation()
            }) {
                HStack(spacing: 5) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 9))
                        .foregroundColor(HTMLSpecs.accentBlue)
                    Text(RingLocalization.text(.ringPreviewAnimation))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(HTMLSpecs.textColor)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(HTMLSpecs.elevatedSurface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(HTMLSpecs.hairlineBorder, lineWidth: 1)
                )
                .shadow(color: HTMLSpecs.cardShadowColor, radius: 1, x: 0, y: 1)
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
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
                    Text(RingLocalization.text(.ringVisibleSlots))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(HTMLSpecs.textPrimaryMuted)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 68, alignment: .leading)

                    SettingsSegmentedControl(
                        options: Array(LauncherConfiguration.visibleSlotRange),
                        selection: model.visibleSlotCount,
                        itemWidth: 28,
                        trackWidth: 174,
                        label: { "\($0)" },
                        accessibilityLabel: { RingLocalization.format(.ringVisibleSlotsA11y, $0) },
                        onSelect: { count in
                            model.setVisibleSlotCount(count)
                            sanitizeSelection()
                        }
                    )
                }
                .padding(.trailing, 14)

                // 中间垂直分割线（对齐 HTML lg:border-r border-black/[0.06]）
                Rectangle()
                    .fill(HTMLSpecs.divider)
                    .frame(width: 1, height: 28)

                // 右列：展开时长（弹性占用剩余宽度，滑块自适应伸缩）
                HStack(alignment: .center, spacing: 8) {
                    HStack(spacing: 4) {
                        Text(RingLocalization.text(.ringEntranceDuration))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(HTMLSpecs.textPrimaryMuted)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        ZStack {
                            Circle()
                                .fill(HTMLSpecs.badgeBackground)
                                .frame(width: 16, height: 16)
                            Text("?")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(HTMLSpecs.textSecondary)
                        }
                        .help(RingLocalization.text(.ringEntranceDurationHelp))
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
                                .foregroundColor(HTMLSpecs.textTertiary)
                                .padding(.leading, 3)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .frame(width: 70, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(HTMLSpecs.elevatedSurface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(HTMLSpecs.controlBorder, lineWidth: 1)
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 14)
            }
            .padding(.horizontal, 16)
            .frame(height: 50)

            Rectangle()
                .fill(HTMLSpecs.divider)
                .frame(height: 1)

            HStack(alignment: .center, spacing: 0) {
                // 左列：圆环尺寸三档分段胶囊（视觉与首行「可见位置数」对齐，保持卡片总高度不变）
                HStack(alignment: .center, spacing: 10) {
                    Text(RingLocalization.text(.ringSizeTitle))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(HTMLSpecs.textPrimaryMuted)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 68, alignment: .leading)

                    SettingsSegmentedControl(
                        options: RingSizePreset.allCases,
                        selection: model.ringSize,
                        itemWidth: 60,
                        trackWidth: 184,
                        label: { $0.displayName },
                        accessibilityLabel: { RingLocalization.format(.ringSizeA11y, $0.displayName) },
                        onSelect: { preset in
                            guard model.ringSize != preset else { return }
                            model.setRingSize(preset)
                            if model.lastError == nil {
                                onShowToast(RingLocalization.format(.ringSizeToast, preset.displayName, preset.plateDiameterPoints))
                            }
                        }
                    )
                }
                .padding(.trailing, 14)

                Rectangle()
                    .fill(HTMLSpecs.divider)
                    .frame(width: 1, height: 28)

                // 右列：圆环中心显示文字（标题 + ? 提示气泡 + 开关，确保 800×560 下不截断）
                HStack(alignment: .center, spacing: 8) {
                    HStack(spacing: 4) {
                        Text(RingLocalization.text(.ringCenterLabelTitle))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(HTMLSpecs.textPrimaryMuted)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        ZStack {
                            Circle()
                                .fill(HTMLSpecs.badgeBackground)
                                .frame(width: 16, height: 16)
                            Text("?")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(HTMLSpecs.textSecondary)
                        }
                        .help(RingLocalization.text(.ringCenterLabelHelp))
                    }

                    Spacer(minLength: 8)

                    Toggle(isOn: Binding(
                        get: { model.showCenterLabelOnHover },
                        set: { model.setShowCenterLabelOnHover($0) }
                    )) {
                        Text(RingLocalization.text(.ringCenterLabelTitle))
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(HTMLSpecs.accentBlue)
                    .pointingHandCursor()
                    .accessibilityLabel(RingLocalization.text(.ringCenterLabelTitle))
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
                            brokenSlotIDs: model.brokenSlotIDs,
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
                            },
                            onExternalDrop: { targetIndex, action in
                                handleExternalDrop(at: targetIndex, action: action)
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
                Text(RingLocalization.text(.ringFooterDragReorder))
                Text("·").opacity(0.4)
                HStack(spacing: 4) {
                    MacKbdText(key: "↵")
                    Text(RingLocalization.text(.ringFooterEditOrReplace))
                }
                Text("·").opacity(0.4)
                HStack(spacing: 4) {
                    MacKbdText(key: "⌫")
                    Text(RingLocalization.text(.ringFooterRemove))
                }
                Text("·").opacity(0.4)
                HStack(spacing: 4) {
                    Text(RingLocalization.text(.ringFooterCurrentTrigger))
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

    private func handleExternalDrop(at targetIndex: Int, action: SlotAction) {
        guard model.visibleSlots.indices.contains(targetIndex) else { return }
        let targetSlot = model.visibleSlots[targetIndex]
        let wasFilled = targetSlot.isFilled
        model.assignAction(action, toSlotID: targetSlot.id)
        guard model.lastError == nil else { return }
        selectedSlotIndex = targetIndex
        sanitizeSelection()
        let toast = wasFilled
            ? RingLocalization.format(.ringToastDropReplaced, action.displayName, targetIndex + 1)
            : RingLocalization.format(.ringToastDropAssigned, action.displayName, targetIndex + 1)
        onShowToast(toast)
        if case .webURL(let webRef) = action,
           WebURLValidator.isWebPageURL(webRef.urlString) {
            model.enrichDroppedWebMetadataIfNeeded(slotID: targetSlot.id, expectedReference: webRef)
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
            onShowToast(RingLocalization.text(.ringToastZeroMs))
        } else if effectiveReduceMotion {
            onShowToast(RingLocalization.text(.ringToastReduceMotion))
        } else {
            onShowToast(RingLocalization.format(.ringToastPreviewing, durationMs))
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
            .foregroundColor(HTMLSpecs.textPrimaryMuted)
            .padding(.horizontal, 5)
            .frame(minWidth: 20)
            .frame(height: 19)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(HTMLSpecs.elevatedSurfaceSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(HTMLSpecs.controlBorder, lineWidth: 1)
            )
            .shadow(color: HTMLSpecs.cardShadowColor, radius: 0, x: 0, y: 1)
    }
}

// MARK: - Footer 底栏（对齐 HTML footer）

struct SettingsFooterView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var localization = AppLocalization.shared

    var body: some View {
        HStack(spacing: 12) {
            Button {
                model.revealConfiguration()
            } label: {
                Label(RingLocalization.text(.ringFooterOpenConfigDir), systemImage: "folder")
            }
            .buttonStyle(.link)
            .font(.system(size: 12.5, weight: .medium))
            .help(RingLocalization.text(.ringFooterOpenConfigDirHelp))

            Spacer(minLength: 8)

            if let error = model.lastError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
                    .lineLimit(1)
                    .help(error)
            } else {
                Text(RingLocalization.text(.ringFooterAllSaved))
                    .font(.system(size: 12))
                    .foregroundColor(HTMLSpecs.textTertiary)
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
