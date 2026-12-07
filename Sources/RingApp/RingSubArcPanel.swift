import AppKit
import QuartzCore
import RingCore

/// Non-activating borderless floating panel displaying a folder's concentric outer arc.
/// Keeps `ignoresMouseEvents = true` so global/overlay pointer tracking continues uninterrupted.
final class RingSubArcPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Renders the concentric outer-arc plate using Ring's warm ceramic styling, sector hover highlight,
/// and scaled child item icons.
final class RingSubArcView: NSView {
    struct Item: Equatable {
        let name: String
        let icon: NSImage?
        let hoverIcon: NSImage?

        static func == (lhs: Item, rhs: Item) -> Bool {
            lhs.name == rhs.name &&
                lhs.icon === rhs.icon &&
                lhs.hoverIcon === rhs.hoverIcon
        }
    }

    private enum Palette {
        static let bandTop = NSColor(srgbRed: 0xF6 / 255, green: 0xF2 / 255, blue: 0xEC / 255, alpha: 1)
        static let bandMid = NSColor(srgbRed: 0xEE / 255, green: 0xE9 / 255, blue: 0xE1 / 255, alpha: 1)
        static let bandBottom = NSColor(srgbRed: 0xE3 / 255, green: 0xDD / 255, blue: 0xD4 / 255, alpha: 1)
        static let bezel = NSColor(srgbRed: 0xC9 / 255, green: 0xC3 / 255, blue: 0xB9 / 255, alpha: 1)
        static let shadow = NSColor(srgbRed: 48 / 255, green: 42 / 255, blue: 36 / 255, alpha: 1)
    }

    private let contentRoot = CALayer()
    private let farShadow = CAShapeLayer()
    private let nearShadow = CAShapeLayer()
    private let material = CALayer()
    private let materialMask = CAShapeLayer()
    private let tint = CAGradientLayer()
    private let grain = CALayer()
    private let washHost = CALayer()
    private let washMask = CAShapeLayer()
    private let wash = CAShapeLayer()
    private let outerBezel = CAShapeLayer()
    private let innerHighlight = CAShapeLayer()
    private let iconHost = CALayer()

    private var geometry: RingSubArcGeometry?
    private var panelOrigin: CGPoint = .zero
    private var items: [Item] = []
    private var iconLayers: [CALayer] = []
    private var resolvedContents: [(idle: CGImage?, hover: CGImage?)] = []
    private var grainScale: CGFloat = 0
    private var preparedGeometry: RingSubArcGeometry?
    private var preparedItems: [Item] = []
    private var preparedScale: CGFloat = 0

    private static let transitionKey = "ring.subarc.transition"
    private static let washFadeKey = "ring.subarc.wash.opacity"
    private static let expandDuration: CFTimeInterval = 0.11

    var focusedItemIndex: Int? {
        didSet {
            guard oldValue != focusedItemIndex else { return }
            updateHoverState(from: oldValue, to: focusedItemIndex)
            layoutWash(animate: true)
        }
    }

    override var isFlipped: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        build()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        build()
    }

    private var allLayers: [CALayer] {
        [contentRoot, farShadow, nearShadow, material, materialMask, tint, grain,
         washHost, washMask, wash, outerBezel, innerHighlight, iconHost]
    }

    private func build() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.isGeometryFlipped = false

        contentRoot.masksToBounds = false
        layer?.addSublayer(contentRoot)

        for caster in [farShadow, nearShadow] {
            caster.fillColor = Palette.bandMid.cgColor
            caster.strokeColor = nil
            caster.shadowColor = Palette.shadow.cgColor
            contentRoot.addSublayer(caster)
        }
        farShadow.shadowOffset = CGSize(width: 0, height: -14)
        farShadow.shadowRadius = 12
        farShadow.shadowOpacity = 0.10
        nearShadow.shadowOffset = CGSize(width: 0, height: -3)
        nearShadow.shadowRadius = 3
        nearShadow.shadowOpacity = 0.05

        material.mask = materialMask
        contentRoot.addSublayer(material)
        tint.type = .axial
        tint.colors = [Palette.bandTop.cgColor, Palette.bandMid.cgColor, Palette.bandBottom.cgColor]
        tint.locations = [0, 0.48, 1]
        tint.startPoint = CGPoint(x: 0.32, y: 1)
        tint.endPoint = CGPoint(x: 0.68, y: 0)
        material.addSublayer(tint)
        material.addSublayer(grain)

        washHost.mask = washMask
        washHost.opacity = 0
        contentRoot.addSublayer(washHost)
        wash.fillColor = Palette.bezel.withAlphaComponent(0.62).cgColor
        washHost.addSublayer(wash)

        outerBezel.fillColor = nil
        outerBezel.strokeColor = Palette.bezel.cgColor
        outerBezel.lineCap = .round
        outerBezel.lineJoin = .round
        contentRoot.addSublayer(outerBezel)

        innerHighlight.fillColor = nil
        innerHighlight.strokeColor = NSColor.white.withAlphaComponent(0.68).cgColor
        innerHighlight.lineCap = .round
        innerHighlight.lineJoin = .round
        contentRoot.addSublayer(innerHighlight)

        contentRoot.addSublayer(iconHost)
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let geometry else { return }
        prepare(geometry: geometry, panelOrigin: panelOrigin, items: items, focusedIndex: focusedItemIndex)
    }

    func prepare(geometry: RingSubArcGeometry,
                 panelOrigin: CGPoint,
                 items: [Item],
                 focusedIndex: Int?) {
        let scale = window?.backingScaleFactor ?? 2
        let needsRebuild = preparedGeometry != geometry ||
            preparedItems != items ||
            preparedScale != scale

        self.geometry = geometry
        self.panelOrigin = panelOrigin
        self.items = items
        self.focusedItemIndex = focusedIndex

        guard needsRebuild else {
            layoutWash(animate: false)
            applyAllHoverStates()
            return
        }

        let unit = geometry.unit
        let localCenter = CGPoint(x: geometry.ringCenter.x - panelOrigin.x,
                                  y: geometry.ringCenter.y - panelOrigin.y)
        let localPlatePath = RingPresentation.selectionSectorPath(
            centre: localCenter,
            direction: CGPoint(x: cos(geometry.arcCenterAngleRadians),
                               y: sin(geometry.arcCenterAngleRadians)),
            innerRadius: geometry.innerRadius,
            outerRadius: geometry.outerRadius,
            halfAngle: geometry.halfSpanRadians,
            cornerRadius: geometry.cornerRadius)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in allLayers {
            layer.contentsScale = scale
        }

        contentRoot.bounds = bounds
        contentRoot.position = CGPoint(x: bounds.midX, y: bounds.midY)
        contentRoot.anchorPoint = CGPoint(x: 0.5, y: 0.5)

        for (caster, offset, radius) in [(farShadow, CGFloat(-14), CGFloat(12)),
                                        (nearShadow, CGFloat(-3), CGFloat(3))] {
            caster.frame = bounds
            caster.path = localPlatePath
            caster.shadowPath = localPlatePath
            caster.shadowOffset = CGSize(width: 0, height: offset * unit)
            caster.shadowRadius = radius * unit
        }

        material.frame = bounds
        materialMask.frame = material.bounds
        materialMask.path = localPlatePath
        materialMask.fillColor = NSColor.black.cgColor
        materialMask.strokeColor = nil

        tint.frame = material.bounds
        grain.frame = material.bounds
        if grainScale != scale {
            grain.contents = nil
            grain.backgroundColor = RingMaterialView.makeGrainPatternColor(scale: scale)
            grainScale = scale
        }

        washHost.frame = bounds
        washMask.frame = washHost.bounds
        washMask.path = localPlatePath
        washMask.fillColor = NSColor.black.cgColor
        washMask.strokeColor = nil
        wash.frame = washHost.bounds

        outerBezel.frame = bounds
        outerBezel.path = localPlatePath
        outerBezel.lineWidth = RingPresentation.bezelWidth * unit

        let highlightWidth = RingPresentation.highlightWidth * unit
        let endInsetAngle = geometry.iconRadius > 0 ? (highlightWidth / geometry.iconRadius) : 0
        let insetPath = RingPresentation.selectionSectorPath(
            centre: localCenter,
            direction: CGPoint(x: cos(geometry.arcCenterAngleRadians),
                               y: sin(geometry.arcCenterAngleRadians)),
            innerRadius: geometry.innerRadius + highlightWidth,
            outerRadius: geometry.outerRadius - highlightWidth,
            halfAngle: max(geometry.halfSpanRadians - endInsetAngle, 0.01),
            cornerRadius: max(geometry.cornerRadius - unit, 1))
        innerHighlight.frame = bounds
        innerHighlight.path = insetPath
        innerHighlight.lineWidth = highlightWidth

        iconHost.frame = bounds
        rebuildIcons(geometry: geometry, panelOrigin: panelOrigin, scale: scale)
        CATransaction.commit()

        preparedGeometry = geometry
        preparedItems = items
        preparedScale = scale

        layoutWash(animate: false)
        applyAllHoverStates()
    }

    func playExpandAnimation(reduceMotion: Bool) {
        contentRoot.removeAnimation(forKey: Self.transitionKey)
        guard !reduceMotion else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            contentRoot.opacity = 1
            contentRoot.transform = CATransform3DIdentity
            CATransaction.commit()
            return
        }

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0

        let scale = CABasicAnimation(keyPath: "transform")
        scale.fromValue = NSValue(caTransform3D: CATransform3DMakeScale(0.95, 0.95, 1))
        scale.toValue = NSValue(caTransform3D: CATransform3DIdentity)

        let group = CAAnimationGroup()
        group.animations = [fade, scale]
        group.duration = Self.expandDuration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentRoot.opacity = 1
        contentRoot.transform = CATransform3DIdentity
        CATransaction.commit()
        contentRoot.add(group, forKey: Self.transitionKey)
    }

    func resetAnimations() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentRoot.removeAnimation(forKey: Self.transitionKey)
        washHost.removeAnimation(forKey: Self.washFadeKey)
        contentRoot.opacity = 1
        contentRoot.transform = CATransform3DIdentity
        CATransaction.commit()
    }

    private func rebuildIcons(geometry: RingSubArcGeometry, panelOrigin: CGPoint, scale: CGFloat) {
        for layer in iconLayers {
            layer.removeFromSuperlayer()
        }
        iconLayers.removeAll(keepingCapacity: true)
        resolvedContents.removeAll(keepingCapacity: true)

        let iconSide = geometry.childIconSize
        let unit = geometry.unit

        for (index, itemGeometry) in geometry.items.enumerated() {
            let localItemCenter = CGPoint(x: itemGeometry.center.x - panelOrigin.x,
                                          y: itemGeometry.center.y - panelOrigin.y)
            let container = CALayer()
            container.bounds = CGRect(x: 0, y: 0, width: iconSide, height: iconSide)
            container.position = localItemCenter
            container.contentsScale = scale
            container.masksToBounds = false
            iconHost.addSublayer(container)
            iconLayers.append(container)

            let item = items.indices.contains(index) ? items[index] : nil
            let idleCG = item?.icon.flatMap { cgImage(from: $0) }
            let hoverCG = item?.hoverIcon.flatMap { cgImage(from: $0) }
            resolvedContents.append((idleCG, hoverCG))

            let imageLayer = CALayer()
            imageLayer.frame = container.bounds
            imageLayer.contentsGravity = .resizeAspect
            imageLayer.contentsScale = scale
            imageLayer.shadowRadius = 1.2 * unit
            imageLayer.shadowOffset = CGSize(width: 0, height: -1 * unit)
            imageLayer.shadowColor = NSColor.black.cgColor
            imageLayer.shadowOpacity = 0.14
            let isHovered = (index == focusedItemIndex)
            imageLayer.contents = isHovered ? (hoverCG ?? idleCG) : idleCG
            container.addSublayer(imageLayer)
        }
    }

    private func applyAllHoverStates() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for index in iconLayers.indices {
            applyHoverState(at: index, focused: focusedItemIndex)
        }
        CATransaction.commit()
    }

    private func updateHoverState(from oldIndex: Int?, to newIndex: Int?) {
        guard oldIndex != newIndex else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let oldIndex {
            applyHoverState(at: oldIndex, focused: newIndex)
        }
        if let newIndex {
            applyHoverState(at: newIndex, focused: newIndex)
        }
        CATransaction.commit()
    }

    private func applyHoverState(at index: Int, focused: Int?) {
        guard iconLayers.indices.contains(index) else { return }
        let isFocused = (index == focused)
        let scale: CGFloat = isFocused ? RingPresentation.hoverScale : 1
        let container = iconLayers[index]
        container.transform = CATransform3DMakeScale(scale, scale, 1)
        if resolvedContents.indices.contains(index),
           let imageLayer = container.sublayers?.first {
            let entry = resolvedContents[index]
            imageLayer.contents = isFocused ? (entry.hover ?? entry.idle) : entry.idle
        }
    }

    private func layoutWash(animate: Bool) {
        guard let geometry else { return }
        washHost.removeAnimation(forKey: Self.washFadeKey)

        guard let focusedItemIndex,
              geometry.items.indices.contains(focusedItemIndex) else {
            let fromOpacity = washHost.presentation()?.opacity ?? washHost.opacity
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            washHost.opacity = 0
            CATransaction.commit()
            if animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = fromOpacity
                fade.toValue = 0
                fade.duration = 0.08
                fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                washHost.add(fade, forKey: Self.washFadeKey)
            }
            return
        }

        let localCenter = CGPoint(x: geometry.ringCenter.x - panelOrigin.x,
                                  y: geometry.ringCenter.y - panelOrigin.y)
        let unit = geometry.unit
        let item = geometry.items[focusedItemIndex]
        let bleedAngle: CGFloat = 2 * .pi / 180
        let isFirst = (focusedItemIndex == 0)
        let isLast = (focusedItemIndex == geometry.items.count - 1)
        let washStart = item.sectorStartAngleRadians - (isLast ? bleedAngle : 0)
        let washEnd = item.sectorEndAngleRadians + (isFirst ? bleedAngle : 0)
        let washCenter = (washStart + washEnd) / 2
        let washHalfAngle = (washEnd - washStart) / 2

        let path = RingPresentation.selectionSectorPath(
            centre: localCenter,
            direction: CGPoint(x: cos(washCenter), y: sin(washCenter)),
            innerRadius: max(geometry.innerRadius - unit, 1),
            outerRadius: geometry.outerRadius + unit,
            halfAngle: washHalfAngle,
            cornerRadius: 0)

        let fromOpacity = washHost.presentation()?.opacity ?? washHost.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wash.path = path
        washHost.opacity = 1
        CATransaction.commit()
        if animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && fromOpacity < 0.99 {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = fromOpacity
            fade.toValue = 1
            fade.duration = 0.08
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            washHost.add(fade, forKey: Self.washFadeKey)
        }
    }

    private func cgImage(from image: NSImage) -> CGImage? {
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
}
