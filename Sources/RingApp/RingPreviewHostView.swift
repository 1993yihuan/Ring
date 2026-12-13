import AppKit
import RingCore

final class RingPreviewHostView: NSView {
    // 渲染图层结构
    private let ringBackdropLayer = CAShapeLayer()
    private let backgroundRingLayer = CAGradientLayer()
    private let ringOutlineLayer = CAShapeLayer()
    private let ringHighlightClipLayer = CALayer()
    private let ringHighlightLayer = CAShapeLayer()
    private let sectorLinesLayer = CAShapeLayer()
    let slotsContainerLayer = CALayer()
    private let centerHubLayer = CALayer()
    private let centerHubInnerShadowLayer = CAShapeLayer()

    // 拖拽与高亮图层
    let focusHighlightLayer = CAShapeLayer()
    let targetHighlightLayer = CAShapeLayer()
    let dragGhostLayer = CALayer()

    var iconProvider: SlotIconProvider?
    var slots: [Slot] = []
    var brokenSlotIDs: Set<UUID> = []
    var focusedSlotIndex: Int?
    var hoveredEnlargedSlotIndex: Int?
    var hoveredEnlargedSlotID: UUID?
    var hoveredEnlargedAction: SlotAction?
    var isPreviewAnimating: Bool = false
    var previewState = RingLaunchPreviewState()
    var pendingHoldTask: Task<Void, Never>?
    private var hasRegisteredAccessibilityObserver: Bool = false
    private var trackingArea: NSTrackingArea?
    var isHoldingSlotCursor: Bool = false
    var lastKnownMouseLocalPoint: NSPoint?

    private var lastRenderedSlots: [Slot]?
    private var lastRenderedBrokenSlotIDs: Set<UUID>?
    private var lastRenderedBoundsSize: CGSize?
    private var lastRenderedScale: CGFloat?
    private var lastRenderedIsDark: Bool?

    private var isDark: Bool {
        effectiveAppearance.ringIsDark
    }

    // 拖拽状态（4pt 阈值与内部槽位身份隔离）
    var dragCandidateIndex: Int?
    var mouseDownPoint: NSPoint = .zero
    var isDragging: Bool = false
    var isExternalDropActive: Bool = false
    var pendingClickSlotIndex: Int?
    var lastClickedSlotIndex: Int?
    var lastClickTime: TimeInterval = 0

    var onPreviewAnimatingChanged: ((Bool) -> Void)?
    var onEmptySlotClicked: ((Int, UUID) -> Void)?
    var onEditSlotClicked: ((Int, UUID) -> Void)?
    var onDeleteSlotClicked: ((Int, UUID) -> Void)?
    var onSwapSlots: ((Int, Int) -> Void)?
    var onExternalDrop: ((Int, SlotAction) -> Void)?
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
        pendingHoldTask?.cancel()
        if hasRegisteredAccessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(
                self,
                name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                object: nil
            )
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

    private func setupLayers() {
        wantsLayer = true
        layer?.masksToBounds = false

        let scale = window?.backingScaleFactor ?? 2.0

        // 0. 外环底盘层（不透明底色阻隔阴影透入盘面，外阴影向下方扩散，避免 isFlipped 下向上溢入上方卡片）
        ringBackdropLayer.shadowOpacity = 1.0
        ringBackdropLayer.shadowRadius = 18.0
        ringBackdropLayer.shadowOffset = RingPreviewLayoutHelper.downwardShadowOffset(verticalDistance: 14.0, isFlipped: isFlipped)
        layer?.addSublayer(ringBackdropLayer)

        // 1. 外环渐变图层（145°）
        let angle = 145.0 * CGFloat.pi / 180.0
        let direction = CGPoint(x: sin(angle), y: -cos(angle))
        let extent = (abs(direction.x) + abs(direction.y)) / 2
        backgroundRingLayer.startPoint = CGPoint(x: 0.5 - direction.x * extent, y: 0.5 - direction.y * extent)
        backgroundRingLayer.endPoint = CGPoint(x: 0.5 + direction.x * extent, y: 0.5 + direction.y * extent)
        backgroundRingLayer.cornerRadius = HTMLSpecs.ringDiameter / 2
        layer?.addSublayer(backgroundRingLayer)

        ringOutlineLayer.fillRule = .evenOdd
        layer?.addSublayer(ringOutlineLayer)

        // CSS inset 0 1px 1px: cast from outside the circle and clip to the plate.
        ringHighlightClipLayer.cornerRadius = HTMLSpecs.ringDiameter / 2
        ringHighlightClipLayer.masksToBounds = true
        ringHighlightLayer.fillRule = .evenOdd
        ringHighlightLayer.shadowRadius = 0.5
        ringHighlightLayer.shadowOffset = CGSize(width: 0, height: -1)
        ringHighlightClipLayer.addSublayer(ringHighlightLayer)
        layer?.addSublayer(ringHighlightClipLayer)

        // 2. 放射状扇区分割线图层
        sectorLinesLayer.lineWidth = 1.0
        layer?.addSublayer(sectorLinesLayer)

        // 3. 中心圆孔 Hub 材质层（置于槽位层之下，确保 1.5× 放大图标不被中心盘边缘遮挡；上层交互由 SwiftUI centerHub 托管）
        centerHubLayer.cornerRadius = HTMLSpecs.holeDiameter / 2
        centerHubLayer.borderWidth = 1.0
        centerHubLayer.masksToBounds = true
        layer?.addSublayer(centerHubLayer)

        // 内阴影
        centerHubInnerShadowLayer.fillColor = NSColor.black.cgColor
        centerHubInnerShadowLayer.fillRule = .evenOdd
        centerHubInnerShadowLayer.shadowRadius = 4
        centerHubInnerShadowLayer.shadowOffset = CGSize(width: 0, height: 2)
        centerHubLayer.addSublayer(centerHubInnerShadowLayer)

        // 4. 槽位图标容器层（保持外部阴影与 1.5× 放大图标不被裁剪或遮挡）
        slotsContainerLayer.masksToBounds = false
        layer?.addSublayer(slotsContainerLayer)

        // 5. 选中态发光轮廓层
        focusHighlightLayer.fillColor = nil
        focusHighlightLayer.lineWidth = 2.5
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

        applyAppearanceTheme()
        registerForDraggedTypes([.fileURL, .URL, .string])

        if !hasRegisteredAccessibilityObserver {
            hasRegisteredAccessibilityObserver = true
            NSWorkspace.shared.notificationCenter.addObserver(
                self,
                selector: #selector(handleAccessibilityDisplayOptionsChanged),
                name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                object: nil
            )
        }
    }

    @objc private func handleAccessibilityDisplayOptionsChanged() {
        guard NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        cancelPreviewAnimation()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            cancelPreviewAnimation()
            clearHoverEnlargement(animated: false)
            clearExternalDropHighlight()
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

    private func applyAppearanceTheme() {
        let dark = isDark
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)

            let windowBG = HTMLSpecs.windowBackgroundNS.cgColor
            ringBackdropLayer.fillColor = windowBG
            ringBackdropLayer.shadowColor = dark
                ? NSColor.black.withAlphaComponent(0.45).cgColor
                : NSColor(red: 15/255, green: 23/255, blue: 42/255, alpha: 0.12).cgColor

            backgroundRingLayer.colors = dark
                ? [
                    NSColor(srgbRed: 54/255, green: 54/255, blue: 58/255, alpha: 0.94).cgColor,
                    NSColor(srgbRed: 38/255, green: 38/255, blue: 42/255, alpha: 0.88).cgColor
                ]
                : [
                    NSColor(white: 1.0, alpha: 0.85).cgColor,
                    NSColor(red: 235/255, green: 237/255, blue: 242/255, alpha: 0.72).cgColor
                ]

            ringOutlineLayer.fillColor = (dark ? NSColor(white: 1, alpha: 0.10) : NSColor(white: 0, alpha: 0.06)).cgColor

            ringHighlightLayer.fillColor = (dark ? NSColor(white: 1, alpha: 0.14) : NSColor.white).cgColor
            ringHighlightLayer.shadowColor = (dark ? NSColor(white: 1, alpha: 0.16) : NSColor.white).cgColor
            ringHighlightLayer.shadowOpacity = dark ? 0.65 : 0.9

            sectorLinesLayer.strokeColor = (dark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.06)).cgColor

            centerHubLayer.backgroundColor = windowBG
            centerHubLayer.borderColor = (dark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.05)).cgColor

            centerHubInnerShadowLayer.shadowColor = dark
                ? NSColor.black.cgColor
                : NSColor(red: 15/255, green: 23/255, blue: 42/255, alpha: 1).cgColor
            centerHubInnerShadowLayer.shadowOpacity = dark ? 0.35 : 0.07

            let accent = HTMLSpecs.accentBlueNS
            focusHighlightLayer.strokeColor = accent.cgColor
            focusHighlightLayer.shadowColor = accent.withAlphaComponent(dark ? 0.50 : 0.38).cgColor

            CATransaction.commit()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyAppearanceTheme()
        registerForDraggedTypes([.fileURL, .URL, .string])
        lastRenderedIsDark = nil
        needsLayout = true
        window?.invalidateCursorRects(for: self)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearanceTheme()
        registerForDraggedTypes([.fileURL, .URL, .string])
        lastRenderedIsDark = nil
        needsLayout = true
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

    func update(slots: [Slot], brokenSlotIDs: Set<UUID> = []) {
        let slotsChanged = self.slots != slots
        let brokenChanged = self.brokenSlotIDs != brokenSlotIDs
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
        self.brokenSlotIDs = brokenSlotIDs
        if let focused = focusedSlotIndex, !slots.indices.contains(focused) {
            focusedSlotIndex = nil
        }
        let scale = window?.backingScaleFactor ?? 2.0
        let currentIsDark = isDark
        let needsRebuild = lastRenderedIsDark != currentIsDark
            || lastRenderedBrokenSlotIDs != brokenSlotIDs
            || RingPreviewLayoutHelper.shouldRebuildSlotLayers(
                previousSlots: lastRenderedSlots,
                currentSlots: slots,
                previousSize: lastRenderedBoundsSize,
                currentSize: bounds.size,
                previousScale: lastRenderedScale,
                currentScale: scale)
        if needsRebuild {
            needsLayout = true
        }
        if slotsChanged || brokenChanged {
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
        let currentIsDark = isDark
        let needsRebuild = lastRenderedIsDark != currentIsDark
            || lastRenderedBrokenSlotIDs != brokenSlotIDs
            || RingPreviewLayoutHelper.shouldRebuildSlotLayers(
                previousSlots: lastRenderedSlots,
                currentSlots: slots,
                previousSize: lastRenderedBoundsSize,
                currentSize: bounds.size,
                previousScale: lastRenderedScale,
                currentScale: scale)
        if needsRebuild {
            applyAppearanceTheme()
        registerForDraggedTypes([.fileURL, .URL, .string])
            layoutSlotLayers(cx: cx, cy: cy, count: count)
            lastRenderedSlots = slots
            lastRenderedBrokenSlotIDs = brokenSlotIDs
            lastRenderedBoundsSize = bounds.size
            lastRenderedScale = scale
            lastRenderedIsDark = currentIsDark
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
                iconLayer.contentsGravity = .resizeAspect
                iconLayer.contentsScale = scale
                let resolver = iconProvider ?? SlotIconProvider(dataDirectory: FileManager.default.homeDirectoryForCurrentUser)
                let iconImage = resolver.icon(for: action,
                                              size: CGSize(width: 64, height: 64),
                                              allowStale: true,
                                              isDark: isDark)
                iconLayer.contents = resolver.cgImage(for: iconImage) ?? iconImage
                slotLayer.addSublayer(iconLayer)
                if brokenSlotIDs.contains(slots[i].id) {
                    slotLayer.addSublayer(Self.makeBrokenBadgeLayer(iconSize: iconSize, isDark: isDark, scale: scale))
                }
            } else {
                // 呼应桌面真实圆环空槽：轻盈圆形虚线凹槽 + 柔和居中加号
                slotLayer.backgroundColor = nil
                let dark = isDark
                let wellRect = CGRect(origin: .zero, size: CGSize(width: iconSize, height: iconSize))
                let wellLayer = CAShapeLayer()
                wellLayer.frame = wellRect
                wellLayer.path = CGPath(ellipseIn: wellRect.insetBy(dx: 0.75, dy: 0.75), transform: nil)
                wellLayer.fillColor = (dark ? NSColor(white: 1.0, alpha: 0.05) : NSColor(white: 0.0, alpha: 0.03)).cgColor
                wellLayer.strokeColor = (dark ? NSColor(white: 1.0, alpha: 0.22) : NSColor(white: 0.0, alpha: 0.18)).cgColor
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
                plusLayer.strokeColor = (dark ? NSColor(white: 1.0, alpha: 0.42) : NSColor(white: 0.0, alpha: 0.30)).cgColor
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

    func slotIndex(at localPoint: NSPoint) -> Int? {
        let count = max(slots.count, 1)
        for i in 0..<count {
            if slotHitRect(for: i).contains(localPoint) {
                return i
            }
        }
        return nil
    }

    func isPointOverOccupiedSlot(_ localPoint: NSPoint) -> Bool {
        guard bounds.contains(localPoint),
              let index = slotIndex(at: localPoint),
              slots.indices.contains(index),
              slots[index].isFilled else {
            return false
        }
        return true
    }

    func currentLocalMousePoint() -> NSPoint? {
        guard let window else { return nil }
        return convert(window.mouseLocationOutsideOfEventStream, from: nil)
    }

    func syncCursor(at localPoint: NSPoint) {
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

    func reconcileCursorAfterLayoutOrSlotsChange() {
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

    func updateFocusAndHub() {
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
}
