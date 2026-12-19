import AppKit
import RingCore
import SwiftUI

@MainActor
final class RingPreviewAnimationBridge: ObservableObject {
    weak var hostView: RingPreviewHostView?

    func play(entranceMilliseconds: Int, reduceMotion: Bool) {
        hostView?.playPreviewAnimation(entranceMilliseconds: entranceMilliseconds,
                                       reduceMotion: reduceMotion)
    }

    func cancelAndReset() {
        hostView?.cancelPreviewAnimation()
    }
}

// MARK: - AppKit 原生高保真交互宿主（融合全套键盘/拖拽/点击与 HTML 视觉材质）

struct SlotRingPreview: View {
    let slots: [Slot]
    let iconProvider: SlotIconProvider
    var brokenSlotIDs: Set<UUID> = []
    @Binding var selectedSlotIndex: Int?
    @ObservedObject private var localization = AppLocalization.shared
    var isPreviewAnimating: Bool = false
    var clearEnlargementTrigger: UUID?
    var previewBridge: RingPreviewAnimationBridge? = nil
    var onPreviewAnimatingChanged: ((Bool) -> Void)?
    var onEmptySlotClicked: ((Int, UUID) -> Void)?
    var onEditSlotClicked: ((Int, UUID) -> Void)?
    var onDeleteSlotClicked: ((Int, UUID) -> Void)?
    var onSwapSlots: ((Int, Int) -> Void)?
    var onExternalDrop: ((Int, SlotAction) -> Void)?

    init(slots: [Slot],
         iconProvider: SlotIconProvider,
         brokenSlotIDs: Set<UUID> = [],
         selectedSlotIndex: Binding<Int?>? = nil,
         isPreviewAnimating: Bool = false,
         clearEnlargementTrigger: UUID? = nil,
         previewBridge: RingPreviewAnimationBridge? = nil,
         onPreviewAnimatingChanged: ((Bool) -> Void)? = nil,
         onEmptySlotClicked: ((Int, UUID) -> Void)? = nil,
         onEditSlotClicked: ((Int, UUID) -> Void)? = nil,
         onDeleteSlotClicked: ((Int, UUID) -> Void)? = nil,
         onSwapSlots: ((Int, Int) -> Void)? = nil,
         onExternalDrop: ((Int, SlotAction) -> Void)? = nil) {
        self.slots = slots
        self.iconProvider = iconProvider
        self.brokenSlotIDs = brokenSlotIDs
        self._selectedSlotIndex = selectedSlotIndex ?? .constant(nil)
        self.isPreviewAnimating = isPreviewAnimating
        self.clearEnlargementTrigger = clearEnlargementTrigger
        self.previewBridge = previewBridge
        self.onPreviewAnimatingChanged = onPreviewAnimatingChanged
        self.onEmptySlotClicked = onEmptySlotClicked
        self.onEditSlotClicked = onEditSlotClicked
        self.onDeleteSlotClicked = onDeleteSlotClicked
        self.onSwapSlots = onSwapSlots
        self.onExternalDrop = onExternalDrop
    }

    private var activeSelectedSlot: (index: Int, slot: Slot, action: SlotAction)? {
        guard let idx = selectedSlotIndex,
              slots.indices.contains(idx),
              let action = slots[idx].action else {
            return nil
        }
        return (idx, slots[idx], action)
    }

    private func primaryButtonTitle(for action: SlotAction) -> String {
        switch action {
        case .webURL, .file, .folder, .shortcut:
            return RingLocalization.text(.previewEdit)
        case .app, .systemAction:
            return RingLocalization.text(.previewReplace)
        }
    }

    private func centerSummary(for action: SlotAction) -> String {
        if case .folder(let folder) = action {
            return RingLocalization.format(.previewFolderSummary, folder.displayName, folder.items.count)
        }
        return action.displayName
    }

    var body: some View {
        ZStack {
            RingPreviewHostRepresentable(slots: slots,
                                         iconProvider: iconProvider,
                                         brokenSlotIDs: brokenSlotIDs,
                                         selectedSlotIndex: $selectedSlotIndex,
                                         isPreviewAnimating: isPreviewAnimating,
                                         clearEnlargementTrigger: clearEnlargementTrigger,
                                         previewBridge: previewBridge,
                                         onPreviewAnimatingChanged: onPreviewAnimatingChanged,
                                         onEmptySlotClicked: onEmptySlotClicked,
                                         onEditSlotClicked: onEditSlotClicked,
                                         onDeleteSlotClicked: onDeleteSlotClicked,
                                         onSwapSlots: onSwapSlots,
                                         onExternalDrop: onExternalDrop)
                .frame(width: HTMLSpecs.ringDiameter, height: HTMLSpecs.ringDiameter)

            // 中心 Hub 控件与可访问性按钮（仅当选中有效已填槽且未处于动画预览中时显示详情）
            centerHub
                .opacity(isPreviewAnimating ? 0 : 1)
                .allowsHitTesting(!isPreviewAnimating)
        }
        .frame(width: HTMLSpecs.ringDiameter, height: HTMLSpecs.ringDiameter)
    }

    @ViewBuilder
    private var centerHub: some View {
        if let selected = activeSelectedSlot {
            let primaryTitle = primaryButtonTitle(for: selected.action)
            let isBroken = brokenSlotIDs.contains(selected.slot.id)
            VStack(spacing: 0) {
                if isBroken {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text(RingLocalization.text(.previewBrokenTarget))
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .foregroundColor(HTMLSpecs.warningText)
                    .frame(maxWidth: 128)
                    .frame(height: 16)
                    .padding(.bottom, 2)
                } else {
                    Text(RingLocalization.format(.previewSlotIndex, selected.index + 1))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(HTMLSpecs.textTertiary)
                        .frame(height: 16)
                        .padding(.bottom, 2)
                }

                Text(centerSummary(for: selected.action))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HTMLSpecs.textColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 120)
                    .frame(height: 22)
                    .padding(.bottom, 10)

                HStack(spacing: 6) {
                    CenterHubCapsuleButton(
                        title: primaryTitle,
                        foregroundColor: HTMLSpecs.accentBlue,
                        normalFill: HTMLSpecs.accentBlue.opacity(0.10),
                        hoverFill: HTMLSpecs.accentBlue.opacity(0.18),
                        isCursorEnabled: !isPreviewAnimating,
                        accessibilityLabel: RingLocalization.format(.previewActionSlotA11y, primaryTitle),
                        accessibilityHint: RingLocalization.format(.previewActionSlotHint, primaryTitle, selected.index + 1)
                    ) {
                        onEditSlotClicked?(selected.index, selected.slot.id)
                    }

                    CenterHubCapsuleButton(
                        title: RingLocalization.text(.previewRemove),
                        foregroundColor: HTMLSpecs.textBodyMuted,
                        normalFill: HTMLSpecs.badgeBackground,
                        hoverFill: HTMLSpecs.hoverBackground,
                        isCursorEnabled: !isPreviewAnimating,
                        accessibilityLabel: RingLocalization.text(.previewRemoveA11y),
                        accessibilityHint: RingLocalization.format(.previewRemoveHint, selected.index + 1)
                    ) {
                        onDeleteSlotClicked?(selected.index, selected.slot.id)
                    }
                }
            }
            .frame(width: 128, height: 75)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(
                isBroken
                    ? RingLocalization.format(.previewBrokenTargetA11y, selected.index + 1)
                    : RingLocalization.format(.previewSlotDetailA11y, selected.index + 1)
            )
        } else {
            VStack(spacing: 4) {
                Text(RingLocalization.text(.previewEmptyPrimary))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(HTMLSpecs.textTertiary)
                Text(RingLocalization.text(.previewEmptySecondary))
                    .font(.system(size: 11, weight: .regular))
                    .foregroundColor(HTMLSpecs.textQuaternary)
            }
            .multilineTextAlignment(.center)
            .frame(width: 124)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(RingLocalization.text(.previewEmptyA11y))
        }
    }
}

private struct CenterHubCapsuleButton: View {
    let title: String
    let foregroundColor: Color
    let normalFill: Color
    let hoverFill: Color
    var isCursorEnabled: Bool = true
    let accessibilityLabel: String
    let accessibilityHint: String
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(foregroundColor)
                .padding(.horizontal, 10)
                .frame(height: 25)
                .background(
                    Capsule()
                        .fill(isHovered ? hoverFill : normalFill)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointingHandCursor(enabled: isCursorEnabled)
        .onHover { isHovered = $0 }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(accessibilityHint)
    }
}

struct RingPreviewHostRepresentable: NSViewRepresentable {
    let slots: [Slot]
    let iconProvider: SlotIconProvider
    let brokenSlotIDs: Set<UUID>
    @Binding var selectedSlotIndex: Int?
    var isPreviewAnimating: Bool
    var clearEnlargementTrigger: UUID?
    var previewBridge: RingPreviewAnimationBridge?
    var onPreviewAnimatingChanged: ((Bool) -> Void)?
    var onEmptySlotClicked: ((Int, UUID) -> Void)?
    var onEditSlotClicked: ((Int, UUID) -> Void)?
    var onDeleteSlotClicked: ((Int, UUID) -> Void)?
    var onSwapSlots: ((Int, Int) -> Void)?
    var onExternalDrop: ((Int, SlotAction) -> Void)?

    class Coordinator {
        var lastClearTrigger: UUID?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> RingPreviewHostView {
        let view = RingPreviewHostView()
        view.iconProvider = iconProvider
        previewBridge?.hostView = view
        view.onPreviewAnimatingChanged = onPreviewAnimatingChanged
        view.onEmptySlotClicked = onEmptySlotClicked
        view.onEditSlotClicked = onEditSlotClicked
        view.onDeleteSlotClicked = onDeleteSlotClicked
        view.onSwapSlots = onSwapSlots
        view.onExternalDrop = onExternalDrop
        view.onSelectedSlotChanged = { idx in
            DispatchQueue.main.async {
                self.selectedSlotIndex = idx
            }
        }
        view.setPreviewAnimating(isPreviewAnimating)
        view.update(slots: slots, brokenSlotIDs: brokenSlotIDs)
        return view
    }

    func updateNSView(_ nsView: RingPreviewHostView, context: Context) {
        nsView.iconProvider = iconProvider
        previewBridge?.hostView = nsView
        nsView.onPreviewAnimatingChanged = onPreviewAnimatingChanged
        nsView.onEmptySlotClicked = onEmptySlotClicked
        nsView.onEditSlotClicked = onEditSlotClicked
        nsView.onDeleteSlotClicked = onDeleteSlotClicked
        nsView.onSwapSlots = onSwapSlots
        nsView.onExternalDrop = onExternalDrop
        nsView.onSelectedSlotChanged = { idx in
            DispatchQueue.main.async {
                self.selectedSlotIndex = idx
            }
        }
        nsView.setPreviewAnimating(isPreviewAnimating)
        if let trigger = clearEnlargementTrigger, trigger != context.coordinator.lastClearTrigger {
            context.coordinator.lastClearTrigger = trigger
            nsView.clearHoverEnlargement(animated: false)
        }
        nsView.update(slots: slots, brokenSlotIDs: brokenSlotIDs)
    }
}
