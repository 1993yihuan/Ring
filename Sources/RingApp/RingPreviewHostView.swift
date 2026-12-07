import AppKit
import RingCore
import SwiftUI

struct RingPreviewHostRepresentable: NSViewRepresentable {
    let slots: [Slot]
    let iconProvider: SlotIconProvider
    @Binding var selectedSlotIndex: Int?
    var isPreviewAnimating: Bool
    var clearEnlargementTrigger: UUID?
    var previewBridge: RingPreviewAnimationBridge?
    var onPreviewAnimatingChanged: ((Bool) -> Void)?
    var onEmptySlotClicked: ((Int, UUID) -> Void)?
    var onEditSlotClicked: ((Int, UUID) -> Void)?
    var onDeleteSlotClicked: ((Int, UUID) -> Void)?
    var onSwapSlots: ((Int, Int) -> Void)?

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
        view.onSelectedSlotChanged = { idx in
            DispatchQueue.main.async {
                self.selectedSlotIndex = idx
            }
        }
        view.setPreviewAnimating(isPreviewAnimating)
        view.update(slots: slots)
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
        nsView.update(slots: slots)
    }
}

final class RingPreviewHostView: NSView {
    // 渲染图层结构
    private let ringBackdropLayer = CAShapeLayer()
    private let backgroundRingLayer = CAGradientLayer()
    private let ringOutlineLayer = CAShapeLayer()
    private let ringHighlightClipLayer = CALayer()
    private let ringHighlightLayer = CAShapeLayer()
    private let sectorLinesLayer = CAShapeLayer()
    private let slotsContainerLayer = CALayer()
    private let centerHubLayer = CALayer()
    private let centerHubInnerShadowLayer = CAShapeLayer()

    // 拖拽与高亮图层
    private let focusHighlightLayer = CAShapeLayer()
    private let targetHighlightLayer = CAShapeLayer()
    private let dragGhostLayer = CALayer()

    var iconProvider: SlotIconProvider?
    private(set) var slots: [Slot] = []
    private(set) var focusedSlotIndex: Int?
    private(set) var hoveredEnlargedSlotIndex: Int?
    private(set) var hoveredEnlargedSlotID: UUID?
    private(set) var hoveredEnlargedAction: SlotAction?
    private(set) var isPreviewAnimating: Bool = false
    private var previewState = RingLaunchPreviewState()
    private var pendingHoldWorkItem: DispatchWorkItem?
    private var accessibilityObserver: NSObjectProtocol?
    private var trackingArea: NSTrackingArea?
    private var isHoldingSlotCursor: Bool = false
    private var lastKnownMouseLocalPoint: NSPoint?

    private var lastRenderedSlots: [Slot]?
    private var lastRenderedBoundsSize: CGSize?
    private var lastRenderedScale: CGFloat?

    // 拖拽状态（4pt 阈值与内部槽位身份隔离）
    private var dragCandidateIndex: Int?
    private var mouseDownPoint: NSPoint = .zero
    private(set) var isDragging: Bool = false
    private var pendingClickSlotIndex: Int?
    private var lastClickedSlotIndex: Int?
    private var lastClickTime: TimeInterval = 0

    var onPreviewAnimatingChanged: ((Bool) -> Void)?
    var onEmptySlotClicked: ((Int, UUID) -> Void)?
    var onEditSlotClicked: ((Int, UUID) -> Void)?
    var onDeleteSlotClicked: ((Int, UUID) -> Void)?
    var onSwapSlots: ((Int, Int) -> Void)?
    var onSelectedSlotChanged: ((Int?) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupLayers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupLayers()
    }

    deinit {
        pendingHoldWorkItem?.cancel()
        if let accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
        }
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    func setFocusedSlotIndex(_ index: Int?) {
        if let index, slots.indices.contains(index) {
            focusedSlotIndex = index
        } else {
            focusedSlotIndex = nil
        }
        updateFocusAndHub()
    }

    func setPreviewAnimating(_ animating: Bool) {
        guard isPreviewAnimating != animating else { return }
        isPreviewAnimating = animating
        if animating {
            clearHoverEnlargement(animated: false)
        }
    }

    func playPreviewAnimation(entranceMilliseconds: Int,
                              reduceMotion: Bool) {
        pendingHoldWorkItem?.cancel()
        pendingHoldWorkItem = nil
        clearHoverEnlargement(animated: false)

        let spec = RingLaunchAnimation.spec(
            entranceMilliseconds: entranceMilliseconds,
            reduceMotion: reduceMotion)

        switch previewState.start(spec: spec) {
        case .immediateReset:
            resetPreviewLayer()
            setPreviewAnimating(false)
            onPreviewAnimatingChanged?(false)
        case .playEntrance(let generation):
            setPreviewAnimating(true)
            onPreviewAnimatingChanged?(true)
            resetPreviewLayer()
            playPreviewEntrance(spec: spec, generation: generation)
        }
    }

    func cancelPreviewAnimation() {
        pendingHoldWorkItem?.cancel()
        pendingHoldWorkItem = nil
        previewState.cancel()
        resetPreviewLayer()
        if isPreviewAnimating {
            setPreviewAnimating(false)
            onPreviewAnimatingChanged?(false)
            reconcileCursorAfterLayoutOrSlotsChange()
        }
    }

    private func resetPreviewLayer() {
        guard let hostLayer = layer else { return }
        RingLaunchLayerDriver.resetLayer(hostLayer)
    }

    private func playPreviewEntrance(spec: RingLaunchAnimationSpec, generation: Int) {
        guard let hostLayer = layer else {
            cancelPreviewAnimation()
            return
        }
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        RingLaunchLayerDriver.playGentleEntrance(on: hostLayer, centre: centre, spec: spec) { [weak self] in
            self?.previewEntranceFinished(spec: spec, generation: generation)
        }
    }

    private func previewEntranceFinished(spec: RingLaunchAnimationSpec, generation: Int) {
        guard previewState.entranceFinished(generation: generation) == .advance(generation: generation) else { return }
        let workItem = DispatchWorkItem { [weak self] in
            self?.previewHoldFinished(spec: spec, generation: generation)
        }
        pendingHoldWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + spec.previewHoldDuration, execute: workItem)
    }

    private func previewHoldFinished(spec: RingLaunchAnimationSpec, generation: Int) {
        pendingHoldWorkItem = nil
        guard previewState.holdFinished(generation: generation) == .advance(generation: generation),
              let hostLayer = layer else { return }
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        RingLaunchLayerDriver.playGentleExit(on: hostLayer, centre: centre, spec: spec) { [weak self] in
            self?.previewExitFinished(generation: generation)
        }
    }

    private func previewExitFinished(generation: Int) {
        guard previewState.exitFinished(generation: generation) == .advance(generation: generation) else { return }
        resetPreviewLayer()
        setPreviewAnimating(false)
        onPreviewAnimatingChanged?(false)
        reconcileCursorAfterLayoutOrSlotsChange()
    }

    func clearHoverEnlargement(animated: Bool = true) {
        guard hoveredEnlargedSlotIndex != nil || hoveredEnlargedSlotID != nil || hoveredEnlargedAction != nil else { return }
        hoveredEnlargedSlotIndex = nil
        hoveredEnlargedSlotID = nil
        hoveredEnlargedAction = nil
        applyEnlargement(animated: animated)
    }

    private func setHoveredEnlargedSlotIndex(_ index: Int?) {
        guard !isDragging, !isPreviewAnimating,
              let index, slots.indices.contains(index), let action = slots[index].action else {
            clearHoverEnlargement(animated: true)
            return
        }
        if hoveredEnlargedSlotIndex == index && hoveredEnlargedSlotID == slots[index].id && hoveredEnlargedAction == action {
            return
        }
        hoveredEnlargedSlotIndex = index
        hoveredEnlargedSlotID = slots[index].id
        hoveredEnlargedAction = action
        applyEnlargement(animated: true)
    }

    private func applyEnlargement(animated: Bool = true) {
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(0.18)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        } else {
            CATransaction.setDisableActions(true)
        }

        let count = max(slots.count, 1)
        for i in 0..<count {
            guard let sublayers = slotsContainerLayer.sublayers,
                  i < sublayers.count else { continue }
            let slotLayer = sublayers[i]
            if let enlarged = hoveredEnlargedSlotIndex, enlarged == i {
                slotLayer.zPosition = 10
                slotLayer.transform = CATransform3DMakeScale(1.5, 1.5, 1.0)
            } else {
                slotLayer.zPosition = 0
                slotLayer.transform = CATransform3DIdentity
            }
        }
        CATransaction.commit()
    }

    private func setupLayers() {
        wantsLayer = true
        layer?.masksToBounds = false

        let scale = window?.backingScaleFactor ?? 2.0

        // 0. 外环底盘层（不透明 #F6F6F8 阻隔阴影透入盘面，外阴影向下方扩散，避免 isFlipped 下向上溢入上方卡片）
        ringBackdropLayer.fillColor = HTMLSpecs.windowBackgroundNS.cgColor
        ringBackdropLayer.shadowColor = NSColor(red: 15/255, green: 23/255, blue: 42/255, alpha: 0.12).cgColor
        ringBackdropLayer.shadowOpacity = 1.0
        ringBackdropLayer.shadowRadius = 18.0
        ringBackdropLayer.shadowOffset = RingPreviewLayoutHelper.downwardShadowOffset(verticalDistance: 14.0, isFlipped: isFlipped)
        layer?.addSublayer(ringBackdropLayer)

        // 1. 外环渐变图层（145°，左上 #FFFFFF 85% 到右下 #EBEDF2 72%）
        backgroundRingLayer.colors = [
            NSColor(white: 1.0, alpha: 0.85).cgColor,
            NSColor(red: 235/255, green: 237/255, blue: 242/255, alpha: 0.72).cgColor
        ]
        let angle = 145.0 * CGFloat.pi / 180.0
        let direction = CGPoint(x: sin(angle), y: -cos(angle))
        let extent = (abs(direction.x) + abs(direction.y)) / 2
        backgroundRingLayer.startPoint = CGPoint(x: 0.5 - direction.x * extent, y: 0.5 - direction.y * extent)
        backgroundRingLayer.endPoint = CGPoint(x: 0.5 + direction.x * extent, y: 0.5 + direction.y * extent)
        backgroundRingLayer.cornerRadius = HTMLSpecs.ringDiameter / 2
        layer?.addSublayer(backgroundRingLayer)

        ringOutlineLayer.fillColor = NSColor(white: 0, alpha: 0.06).cgColor
        ringOutlineLayer.fillRule = .evenOdd
        layer?.addSublayer(ringOutlineLayer)

        // CSS inset 0 1px 1px: cast from outside the circle and clip to the plate.
        ringHighlightClipLayer.cornerRadius = HTMLSpecs.ringDiameter / 2
        ringHighlightClipLayer.masksToBounds = true
        ringHighlightLayer.fillColor = NSColor.white.cgColor
        ringHighlightLayer.fillRule = .evenOdd
        ringHighlightLayer.shadowColor = NSColor.white.cgColor
        ringHighlightLayer.shadowOpacity = 0.9
        ringHighlightLayer.shadowRadius = 0.5
        ringHighlightLayer.shadowOffset = CGSize(width: 0, height: -1)
        ringHighlightClipLayer.addSublayer(ringHighlightLayer)
        layer?.addSublayer(ringHighlightClipLayer)

        // 2. 放射状扇区分割线图层
        sectorLinesLayer.strokeColor = NSColor(white: 0.0, alpha: 0.06).cgColor
        sectorLinesLayer.lineWidth = 1.0
        layer?.addSublayer(sectorLinesLayer)

        // 3. 中心圆孔 Hub 材质层（置于槽位层之下，确保 1.5× 放大图标不被中心盘边缘遮挡；上层交互由 SwiftUI centerHub 托管）
        centerHubLayer.backgroundColor = HTMLSpecs.windowBackgroundNS.cgColor
        centerHubLayer.cornerRadius = HTMLSpecs.holeDiameter / 2
        centerHubLayer.borderColor = NSColor(white: 0.0, alpha: 0.05).cgColor
        centerHubLayer.borderWidth = 1.0
        centerHubLayer.masksToBounds = true
        layer?.addSublayer(centerHubLayer)

        // 内阴影
        centerHubInnerShadowLayer.fillColor = NSColor.black.cgColor
        centerHubInnerShadowLayer.fillRule = .evenOdd
        centerHubInnerShadowLayer.shadowColor = NSColor(red: 15/255, green: 23/255, blue: 42/255, alpha: 1).cgColor
        centerHubInnerShadowLayer.shadowOpacity = 0.07
        centerHubInnerShadowLayer.shadowRadius = 4
        centerHubInnerShadowLayer.shadowOffset = CGSize(width: 0, height: 2)
        centerHubLayer.addSublayer(centerHubInnerShadowLayer)

        // 4. 槽位图标容器层（保持外部阴影与 1.5× 放大图标不被裁剪或遮挡）
        slotsContainerLayer.masksToBounds = false
        layer?.addSublayer(slotsContainerLayer)

        // 5. 选中态发光轮廓层
        focusHighlightLayer.fillColor = nil
        focusHighlightLayer.strokeColor = HTMLSpecs.accentBlueNS.cgColor
        focusHighlightLayer.lineWidth = 2.5
        focusHighlightLayer.shadowColor = HTMLSpecs.accentBlueNS.withAlphaComponent(0.38).cgColor
        focusHighlightLayer.shadowOpacity = 1.0
        focusHighlightLayer.shadowRadius = 8.0
        focusHighlightLayer.shadowOffset = CGSize(width: 0, height: -4.0)
        focusHighlightLayer.isHidden = true
        layer?.addSublayer(focusHighlightLayer)

        // 6. 目标高亮层（拖拽悬浮）
        targetHighlightLayer.fillColor = nil
        targetHighlightLayer.strokeColor = NSColor(red: 52/255, green: 199/255, blue: 89/255, alpha: 1.0).cgColor
        targetHighlightLayer.lineWidth = 2.5
        targetHighlightLayer.shadowColor = NSColor(red: 52/255, green: 199/255, blue: 89/255, alpha: 0.35).cgColor
        targetHighlightLayer.shadowOpacity = 1.0
        targetHighlightLayer.shadowRadius = 8.0
        targetHighlightLayer.shadowOffset = CGSize(width: 0, height: -4.0)
        targetHighlightLayer.isHidden = true
        layer?.addSublayer(targetHighlightLayer)

        // 拖拽影子
        dragGhostLayer.contentsScale = scale
        dragGhostLayer.opacity = 0.85
        dragGhostLayer.shadowColor = NSColor.black.cgColor
        dragGhostLayer.shadowOpacity = 0.3
        dragGhostLayer.shadowRadius = 8.0
        dragGhostLayer.shadowOffset = CGSize(width: 0, height: -4)
        dragGhostLayer.isHidden = true
        layer?.addSublayer(dragGhostLayer)

        if accessibilityObserver == nil {
            accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
                self?.cancelPreviewAnimation()
            }
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            cancelPreviewAnimation()
            clearHoverEnlargement(animated: false)
            lastKnownMouseLocalPoint = nil
            if isDragging {
                isDragging = false
                dragCandidateIndex = nil
                dragGhostLayer.isHidden = true
                targetHighlightLayer.isHidden = true
                NSCursor.arrow.set()
            } else if isHoldingSlotCursor {
                NSCursor.arrow.set()
            }
            isHoldingSlotCursor = false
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
            reconcileCursorAfterLayoutOrSlotsChange()
        }
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        let changed = frame.origin != newOrigin
        super.setFrameOrigin(newOrigin)
        if changed {
            window?.invalidateCursorRects(for: self)
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        discardCursorRects()
        guard !bounds.isEmpty, !isDragging else { return }
        for i in 0..<slots.count where slots[i].isFilled {
            let rect = slotHitRect(for: i).intersection(bounds)
            if !rect.isNull && !rect.isEmpty {
                addCursorRect(rect, cursor: .pointingHand)
            }
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        lastKnownMouseLocalPoint = bounds.contains(localPoint) ? localPoint : nil
        syncCursor(at: localPoint)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingArea { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    func update(slots: [Slot]) {
        let slotsChanged = self.slots != slots
        // 检查当前悬停放大的 slot 是否依然有效（未被删除、未位移、动作未改变）
        if let id = hoveredEnlargedSlotID, let idx = hoveredEnlargedSlotIndex, let action = hoveredEnlargedAction {
            if slots.indices.contains(idx) && slots[idx].id == id && slots[idx].action == action {
                // 保持当前悬停放大
            } else {
                // 槽位被移除、位移或更换了动作，立即清理放大，绝不让另一槽位继承
                hoveredEnlargedSlotIndex = nil
                hoveredEnlargedSlotID = nil
                hoveredEnlargedAction = nil
            }
        }
        self.slots = slots
        if let focused = focusedSlotIndex, !slots.indices.contains(focused) {
            focusedSlotIndex = nil
        }
        let scale = window?.backingScaleFactor ?? 2.0
        let needsRebuild = RingPreviewLayoutHelper.shouldRebuildSlotLayers(
            previousSlots: lastRenderedSlots,
            currentSlots: slots,
            previousSize: lastRenderedBoundsSize,
            currentSize: bounds.size,
            previousScale: lastRenderedScale,
            currentScale: scale)
        if needsRebuild {
            needsLayout = true
        }
        if slotsChanged {
            window?.invalidateCursorRects(for: self)
            reconcileCursorAfterLayoutOrSlotsChange()
        }
    }

    override func layout() {
        super.layout()
        let side = HTMLSpecs.ringDiameter
        let ringOrigin = CGPoint(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2)
        let ringRect = CGRect(origin: ringOrigin, size: CGSize(width: side, height: side))

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // 0. 底盘与外阴影（底盘不透明覆盖内部阴影，阴影向外扩散）
        ringBackdropLayer.frame = ringRect
        let ringPath = CGPath(ellipseIn: ringBackdropLayer.bounds, transform: nil)
        ringBackdropLayer.path = ringPath
        ringBackdropLayer.shadowPath = CGPath(ellipseIn: ringBackdropLayer.bounds.insetBy(dx: 8, dy: 8), transform: nil)

        // 1. 渐变外环（无自身阴影透底）
        backgroundRingLayer.frame = ringRect

        let plateBounds = ringBackdropLayer.bounds
        ringOutlineLayer.frame = ringRect
        let outline = CGMutablePath()
        outline.addEllipse(in: plateBounds.insetBy(dx: -1, dy: -1))
        outline.addPath(ringPath)
        ringOutlineLayer.path = outline

        ringHighlightClipLayer.frame = ringRect
        ringHighlightLayer.frame = plateBounds
        let highlight = CGMutablePath()
        highlight.addRect(plateBounds.insetBy(dx: -4, dy: -4))
        highlight.addPath(ringPath)
        ringHighlightLayer.path = highlight

        // 扇区分割线
        let count = max(slots.count, 1)
        let cx = ringOrigin.x + side / 2
        let cy = ringOrigin.y + side / 2
        let path = CGMutablePath()
        for i in 0..<count {
            let angleDeg = (360.0 / Double(count)) * (Double(i) + 0.5) - 90.0
            let rad = angleDeg * .pi / 180.0
            let x1 = cx + HTMLSpecs.sectorInnerRadius * CGFloat(cos(rad))
            let y1 = cy + HTMLSpecs.sectorInnerRadius * CGFloat(sin(rad))
            let x2 = cx + HTMLSpecs.sectorOuterRadius * CGFloat(cos(rad))
            let y2 = cy + HTMLSpecs.sectorOuterRadius * CGFloat(sin(rad))
            path.move(to: CGPoint(x: x1, y: y1))
            path.addLine(to: CGPoint(x: x2, y: y2))
        }
        sectorLinesLayer.path = path

        // 中心 Hub 几何与内阴影闭合路径
        let hubSide = HTMLSpecs.holeDiameter
        let hubRect = CGRect(x: cx - hubSide / 2, y: cy - hubSide / 2, width: hubSide, height: hubSide)
        centerHubLayer.frame = hubRect
        let hubBounds = CGRect(origin: .zero, size: CGSize(width: hubSide, height: hubSide))
        let innerShadowPath = CGMutablePath()
        innerShadowPath.addRect(hubBounds.insetBy(dx: -12, dy: -12))
        innerShadowPath.addEllipse(in: hubBounds)
        centerHubInnerShadowLayer.path = innerShadowPath
        centerHubInnerShadowLayer.frame = hubBounds

        let scale = window?.backingScaleFactor ?? 2.0
        let needsRebuild = RingPreviewLayoutHelper.shouldRebuildSlotLayers(
            previousSlots: lastRenderedSlots,
            currentSlots: slots,
            previousSize: lastRenderedBoundsSize,
            currentSize: bounds.size,
            previousScale: lastRenderedScale,
            currentScale: scale)
        if needsRebuild {
            layoutSlotLayers(cx: cx, cy: cy, count: count)
            lastRenderedSlots = slots
            lastRenderedBoundsSize = bounds.size
            lastRenderedScale = scale
        }
        updateFocusAndHub()

        CATransaction.commit()
        window?.invalidateCursorRects(for: self)
        reconcileCursorAfterLayoutOrSlotsChange()
    }

    private func layoutSlotLayers(cx: CGFloat, cy: CGFloat, count: Int) {
        slotsContainerLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        let radius = HTMLSpecs.ringDiameter * HTMLSpecs.slotRadiusPercent
        let iconSize: CGFloat = count >= 7 ? 44.0 : 52.0
        let cornerRadius: CGFloat = count >= 7 ? 12.0 : 13.0
        let scale = window?.backingScaleFactor ?? 2.0

        for i in 0..<count {
            let angleDeg = (360.0 / Double(count)) * Double(i) - 90.0
            let rad = angleDeg * .pi / 180.0
            let posX = cx + radius * CGFloat(cos(rad))
            let posY = cy + radius * CGFloat(sin(rad))

            let slotLayer = CALayer()
            slotLayer.bounds = CGRect(x: 0, y: 0, width: iconSize, height: iconSize)
            slotLayer.position = CGPoint(x: posX, y: posY)
            slotLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            slotLayer.cornerRadius = iconSize / 2
            slotLayer.masksToBounds = false // 保留外部阴影不被裁剪
            slotLayer.name = "slot_\(i)"

            if i < slots.count, let action = slots[i].action {
                // 仅设置页环形槽位移除有图标背后的外加白方底和选中蓝描边
                slotLayer.cornerRadius = cornerRadius
                slotLayer.backgroundColor = nil
                slotLayer.shadowOpacity = 0.0

                let iconLayer = CALayer()
                let innerSide = iconSize - 6
                iconLayer.frame = CGRect(x: 3, y: 3, width: innerSide, height: innerSide)
                iconLayer.cornerRadius = 10.0
                iconLayer.masksToBounds = true
                iconLayer.contentsScale = scale
                let resolver = iconProvider ?? SlotIconProvider(dataDirectory: FileManager.default.homeDirectoryForCurrentUser)
                iconLayer.contents = resolver.icon(for: action, size: CGSize(width: innerSide, height: innerSide))
                slotLayer.addSublayer(iconLayer)
            } else {
                // 呼应桌面真实圆环空槽：轻盈圆形虚线凹槽 + 柔和居中加号
                slotLayer.backgroundColor = nil
                let wellRect = CGRect(origin: .zero, size: CGSize(width: iconSize, height: iconSize))
                let wellLayer = CAShapeLayer()
                wellLayer.frame = wellRect
                wellLayer.path = CGPath(ellipseIn: wellRect.insetBy(dx: 0.75, dy: 0.75), transform: nil)
                wellLayer.fillColor = NSColor(white: 0.0, alpha: 0.03).cgColor
                wellLayer.strokeColor = NSColor(white: 0.0, alpha: 0.18).cgColor
                wellLayer.lineWidth = 1.25
                wellLayer.lineDashPattern = [3.5, 3.0]
                wellLayer.lineCap = .round
                slotLayer.addSublayer(wellLayer)

                let mid = iconSize / 2
                let arm = iconSize * 0.15
                let plusPath = CGMutablePath()
                plusPath.move(to: CGPoint(x: mid - arm, y: mid))
                plusPath.addLine(to: CGPoint(x: mid + arm, y: mid))
                plusPath.move(to: CGPoint(x: mid, y: mid - arm))
                plusPath.addLine(to: CGPoint(x: mid, y: mid + arm))

                let plusLayer = CAShapeLayer()
                plusLayer.frame = wellRect
                plusLayer.path = plusPath
                plusLayer.fillColor = nil
                plusLayer.strokeColor = NSColor(white: 0.0, alpha: 0.30).cgColor
                plusLayer.lineWidth = 1.6
                plusLayer.lineCap = .round
                slotLayer.addSublayer(plusLayer)
            }
            slotsContainerLayer.addSublayer(slotLayer)
        }
        applyEnlargement(animated: false)
    }

    func pointForSlot(at index: Int) -> NSPoint {
        let count = max(slots.count, 1)
        let side = HTMLSpecs.ringDiameter
        let cx = (bounds.width - side) / 2 + side / 2
        let cy = (bounds.height - side) / 2 + side / 2
        let radius = HTMLSpecs.ringDiameter * HTMLSpecs.slotRadiusPercent
        let angleDeg = (360.0 / Double(count)) * Double(index) - 90.0
        let rad = angleDeg * .pi / 180.0
        return NSPoint(x: cx + radius * CGFloat(cos(rad)), y: cy + radius * CGFloat(sin(rad)))
    }

    var centerHubInnerShadowLayerForTesting: CAShapeLayer {
        centerHubInnerShadowLayer
    }

    var slotLayerMasksToBoundsForTesting: Bool {
        slotsContainerLayer.sublayers?.first?.masksToBounds ?? false
    }

    func slotHitRect(for index: Int) -> CGRect {
        let count = max(slots.count, 1)
        let hitSize: CGFloat = count >= 7 ? 44.0 : 52.0
        let pt = pointForSlot(at: index)
        return CGRect(x: pt.x - hitSize / 2, y: pt.y - hitSize / 2, width: hitSize, height: hitSize)
    }

    private func slotIndex(at localPoint: NSPoint) -> Int? {
        let count = max(slots.count, 1)
        for i in 0..<count {
            if slotHitRect(for: i).contains(localPoint) {
                return i
            }
        }
        return nil
    }

    private func isPointOverOccupiedSlot(_ localPoint: NSPoint) -> Bool {
        guard bounds.contains(localPoint),
              let index = slotIndex(at: localPoint),
              slots.indices.contains(index),
              slots[index].isFilled else {
            return false
        }
        return true
    }

    private func currentLocalMousePoint() -> NSPoint? {
        guard let window else { return nil }
        return convert(window.mouseLocationOutsideOfEventStream, from: nil)
    }

    private func syncCursor(at localPoint: NSPoint) {
        if isDragging {
            NSCursor.closedHand.set()
            isHoldingSlotCursor = false
            return
        }
        if isPointOverOccupiedSlot(localPoint) {
            NSCursor.pointingHand.set()
            isHoldingSlotCursor = true
        } else {
            if isHoldingSlotCursor || bounds.contains(localPoint) {
                NSCursor.arrow.set()
            }
            isHoldingSlotCursor = false
        }
    }

    private func reconcileCursorAfterLayoutOrSlotsChange() {
        guard !isDragging else { return }
        if let realPoint = currentLocalMousePoint(), bounds.contains(realPoint) {
            lastKnownMouseLocalPoint = realPoint
            syncCursor(at: realPoint)
            return
        }

        if let window,
           window.isVisible,
           let contentView = window.contentView {
            let contentPoint = contentView.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if contentView.bounds.contains(contentPoint) {
                lastKnownMouseLocalPoint = nil
                if isHoldingSlotCursor {
                    NSCursor.arrow.set()
                    isHoldingSlotCursor = false
                }
                return
            }
        }

        if let lastPoint = lastKnownMouseLocalPoint {
            syncCursor(at: lastPoint)
        } else if isHoldingSlotCursor {
            NSCursor.arrow.set()
            isHoldingSlotCursor = false
        }
    }

    private func updateFocusAndHub() {
        guard let idx = focusedSlotIndex, slots.indices.contains(idx) else {
            focusHighlightLayer.isHidden = true
            return
        }

        // 仅设置页环形槽位移除有图标背后的外加白方底和选中蓝描边
        if slots[idx].isFilled {
            focusHighlightLayer.isHidden = true
            return
        }

        let count = max(slots.count, 1)
        let side = HTMLSpecs.ringDiameter
        let cx = (bounds.width - side) / 2 + side / 2
        let cy = (bounds.height - side) / 2 + side / 2
        let radius = HTMLSpecs.ringDiameter * HTMLSpecs.slotRadiusPercent
        let iconSize: CGFloat = count >= 7 ? 44.0 : 52.0

        let angleDeg = (360.0 / Double(count)) * Double(idx) - 90.0
        let rad = angleDeg * .pi / 180.0
        let posX = cx + radius * CGFloat(cos(rad))
        let posY = cy + radius * CGFloat(sin(rad))
        let rect = CGRect(x: posX - iconSize / 2, y: posY - iconSize / 2, width: iconSize, height: iconSize)

        focusHighlightLayer.frame = bounds
        focusHighlightLayer.path = CGPath(ellipseIn: rect, transform: nil)
        focusHighlightLayer.isHidden = false
    }

    // MARK: - 键盘导航全覆盖 (方向键/Tab/回车/Delete/Esc，支持 Tab 离环)

    override func keyDown(with event: NSEvent) {
        let count = slots.count
        guard count > 0 else {
            super.keyDown(with: event)
            return
        }

        switch event.keyCode {
        case 53: // Esc：清除焦点及点击选中详情回到空白
            if isDragging {
                cancelDrag()
            } else {
                focusedSlotIndex = nil
                onSelectedSlotChanged?(nil)
                updateFocusAndHub()
            }
        case 48: // Tab（仅移动键盘焦点，不触碰点击选中详情）
            let shift = event.modifierFlags.contains(.shift)
            let cur = focusedSlotIndex ?? 0
            if shift {
                if cur == 0 {
                    window?.selectPreviousKeyView(self)
                    return
                }
                let prev = cur - 1
                focusedSlotIndex = prev
                updateFocusAndHub()
            } else {
                if focusedSlotIndex == nil {
                    focusedSlotIndex = 0
                    updateFocusAndHub()
                    return
                }
                if cur >= count - 1 {
                    window?.selectNextKeyView(self)
                    return
                }
                let next = cur + 1
                focusedSlotIndex = next
                updateFocusAndHub()
            }
        case 123, 126: // Left / Up (圆环内循环，仅移动焦点)
            let cur = focusedSlotIndex ?? 0
            let prev = (cur - 1 + count) % count
            focusedSlotIndex = prev
            updateFocusAndHub()
        case 124, 125: // Right / Down (圆环内循环，仅移动焦点)
            let cur = focusedSlotIndex
            let next = cur.map { ($0 + 1) % count } ?? 0
            focusedSlotIndex = next
            updateFocusAndHub()
        case 36, 76, 49: // Return / Enter / Space
            if let idx = focusedSlotIndex, slots.indices.contains(idx) {
                if slots[idx].isFilled {
                    onEditSlotClicked?(idx, slots[idx].id)
                } else {
                    onEmptySlotClicked?(idx, slots[idx].id)
                }
            }
        case 51, 117: // Backspace / Delete
            if let idx = focusedSlotIndex, slots.indices.contains(idx), slots[idx].isFilled {
                onDeleteSlotClicked?(idx, slots[idx].id)
            }
        default:
            super.keyDown(with: event)
        }
    }

    // MARK: - 悬停 1.5× 放大与未放大图标命中

    private func iconHitRect(for index: Int) -> CGRect {
        let pt = pointForSlot(at: index)
        let iconInnerSize = (slots.count >= 7 ? 44.0 : 52.0) - 6.0
        return CGRect(x: pt.x - iconInnerSize / 2, y: pt.y - iconInnerSize / 2, width: iconInnerSize, height: iconInnerSize)
    }

    private func hoveredFilledIconIndex(at localPoint: NSPoint) -> Int? {
        guard !isDragging, !isPreviewAnimating, bounds.contains(localPoint) else { return nil }
        for i in 0..<slots.count where slots[i].isFilled {
            if iconHitRect(for: i).contains(localPoint) {
                return i
            }
        }
        return nil
    }

    private func updateHoverEnlargement(at localPoint: NSPoint) {
        if let target = hoveredFilledIconIndex(at: localPoint) {
            setHoveredEnlargedSlotIndex(target)
        } else {
            clearHoverEnlargement(animated: true)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        lastKnownMouseLocalPoint = bounds.contains(localPoint) ? localPoint : nil
        updateHoverEnlargement(at: localPoint)
        syncCursor(at: localPoint)
    }

    override func mouseMoved(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        lastKnownMouseLocalPoint = bounds.contains(localPoint) ? localPoint : nil
        updateHoverEnlargement(at: localPoint)
        syncCursor(at: localPoint)
    }

    override func mouseExited(with event: NSEvent) {
        clearHoverEnlargement(animated: true)
        lastKnownMouseLocalPoint = nil
        if !isDragging && isHoldingSlotCursor {
            NSCursor.arrow.set()
            isHoldingSlotCursor = false
        }
    }

    // MARK: - 鼠标点击与安全拖拽

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let localPoint = convert(event.locationInWindow, from: nil)
        mouseDownPoint = localPoint
        isDragging = false

        if let clicked = slotIndex(at: localPoint) {
            focusedSlotIndex = clicked
            updateFocusAndHub()
            dragCandidateIndex = clicked
            pendingClickSlotIndex = clicked

            let now = ProcessInfo.processInfo.systemUptime
            // 严格同一槽位双击校验，彻底避免跨槽快速点击误触发双击
            if event.clickCount == 2 && lastClickedSlotIndex == clicked {
                if slots[clicked].isFilled {
                    onEditSlotClicked?(clicked, slots[clicked].id)
                } else {
                    onSelectedSlotChanged?(nil)
                    onEmptySlotClicked?(clicked, slots[clicked].id)
                }
                lastClickedSlotIndex = nil
                lastClickTime = 0
                return
            }
            lastClickedSlotIndex = clicked
            lastClickTime = now
        } else {
            dragCandidateIndex = nil
            pendingClickSlotIndex = nil
            lastClickedSlotIndex = nil
            focusedSlotIndex = nil
            updateFocusAndHub()
            onSelectedSlotChanged?(nil)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        // 空槽直接守卫，不激活拖拽状态
        guard let source = dragCandidateIndex,
              slots.indices.contains(source),
              slots[source].isFilled else { return }
        let localPoint = convert(event.locationInWindow, from: nil)

        if !isDragging {
            let dist = hypot(localPoint.x - mouseDownPoint.x, localPoint.y - mouseDownPoint.y)
            if dist > 4.0 { // 严格 4pt 拖拽阈值
                isDragging = true
                clearHoverEnlargement(animated: false)
                focusHighlightLayer.isHidden = true
                if let action = slots[source].action {
                    let resolver = iconProvider ?? SlotIconProvider(dataDirectory: FileManager.default.homeDirectoryForCurrentUser)
                    dragGhostLayer.contents = resolver.icon(for: action, size: CGSize(width: 52, height: 52))
                }
                dragGhostLayer.frame = CGRect(x: localPoint.x - 26, y: localPoint.y - 26, width: 52, height: 52)
                dragGhostLayer.isHidden = false
                isHoldingSlotCursor = false
                NSCursor.closedHand.set()
                window?.invalidateCursorRects(for: self)
            }
        }

        if isDragging {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dragGhostLayer.position = localPoint
            if let target = slotIndex(at: localPoint), target != source {
                let count = max(slots.count, 1)
                let side = HTMLSpecs.ringDiameter
                let cx = (bounds.width - side) / 2 + side / 2
                let cy = (bounds.height - side) / 2 + side / 2
                let radius = HTMLSpecs.ringDiameter * HTMLSpecs.slotRadiusPercent
                let iconSize: CGFloat = count >= 7 ? 44.0 : 52.0
                let cornerRadius: CGFloat = count >= 7 ? 12.0 : 13.0

                let angleDeg = (360.0 / Double(count)) * Double(target) - 90.0
                let rad = angleDeg * .pi / 180.0
                let posX = cx + radius * CGFloat(cos(rad))
                let posY = cy + radius * CGFloat(sin(rad))
                let rect = CGRect(x: posX - iconSize / 2, y: posY - iconSize / 2, width: iconSize, height: iconSize)

                targetHighlightLayer.frame = bounds
                targetHighlightLayer.path = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
                targetHighlightLayer.isHidden = false
            } else {
                targetHighlightLayer.isHidden = true
            }
            CATransaction.commit()
        }
    }

    override func mouseUp(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        lastKnownMouseLocalPoint = bounds.contains(localPoint) ? localPoint : nil
        if isDragging {
            let source = dragCandidateIndex
            let target = slotIndex(at: localPoint)
            cancelDrag(restoringCursorAt: localPoint)
            if let s = source, let t = target, s != t {
                clearHoverEnlargement(animated: false)
                onSwapSlots?(s, t)
                focusedSlotIndex = t
                updateFocusAndHub()
            }
            return
        }

        // 仅主动点击已填槽图标才选中并在中央显示详情（不维持放大）；空槽点击清空选中并直启选择器
        if let clicked = pendingClickSlotIndex, clicked == slotIndex(at: localPoint) {
            if slots[clicked].isFilled {
                if iconHitRect(for: clicked).contains(localPoint) {
                    onSelectedSlotChanged?(clicked)
                } else {
                    onSelectedSlotChanged?(nil)
                }
            } else {
                onSelectedSlotChanged?(nil)
                onEmptySlotClicked?(clicked, slots[clicked].id)
            }
        }
        pendingClickSlotIndex = nil
        dragCandidateIndex = nil
    }

    func cancelDrag() {
        let restorePoint = currentLocalMousePoint().flatMap { bounds.contains($0) ? $0 : nil } ?? lastKnownMouseLocalPoint
        cancelDrag(restoringCursorAt: restorePoint)
    }

    private func cancelDrag(restoringCursorAt localPoint: NSPoint?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isDragging = false
        dragCandidateIndex = nil
        dragGhostLayer.isHidden = true
        targetHighlightLayer.isHidden = true
        CATransaction.commit()
        if let localPoint, isPointOverOccupiedSlot(localPoint) {
            NSCursor.pointingHand.set()
            isHoldingSlotCursor = true
        } else {
            NSCursor.arrow.set()
            isHoldingSlotCursor = false
        }
        window?.invalidateCursorRects(for: self)
        updateFocusAndHub()
    }
}
