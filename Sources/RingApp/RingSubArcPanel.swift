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
        let badge: SlotBadge?

        init(name: String,
             icon: NSImage?,
             hoverIcon: NSImage? = nil,
             badge: SlotBadge? = nil) {
            self.name = name
            self.icon = icon
            self.hoverIcon = hoverIcon
            self.badge = badge
        }

        static func == (lhs: Item, rhs: Item) -> Bool {
            lhs.name == rhs.name &&
                lhs.icon === rhs.icon &&
                lhs.hoverIcon === rhs.hoverIcon &&
                lhs.badge == rhs.badge
        }
    }

    private struct ResolvedSlotContents {
        var idle: CGImage?
        var hover: CGImage?
        var hoverImageRef: NSImage?

        var hasHoverIcon: Bool { hoverImageRef != nil }
    }

    private let contentRoot = CALayer()
    private let staticPlateLayer = CALayer()
    private let farShadow = CAShapeLayer()
    private let nearShadow = CAShapeLayer()
    private let material = CALayer()
    private let materialMask = CAShapeLayer()
    private let tint = CAGradientLayer()
    private let grain = CALayer()
    private let washHost = CALayer()
    private let washMask = CAShapeLayer()
    private let wash = CAShapeLayer()
    private let washMiddle = CAShapeLayer()
    private let washLast = CAShapeLayer()
    private let outerBezel = CAShapeLayer()
    private let innerHighlight = CAShapeLayer()
    private let iconHost = CALayer()

    private var geometry: RingSubArcGeometry?
    private var panelOrigin: CGPoint = .zero
    private var items: [Item] = []
    private var iconLayers: [CALayer] = []
    private var badgeLayers: [CALayer] = []
    private var resolvedContents: [ResolvedSlotContents] = []
    private var grainScale: CGFloat = 0
    private var preparedPlateSignature: SubArcLocalGeometrySignature?
    private var preparedIconSignatures: [ObjectIdentifier?] = []
    private var washMiddleBaseCenterAngle: CGFloat = 0
    private weak var iconProvider: SlotIconProvider?
    private var _focusedItemIndex: Int?
    var reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var hasRegisteredAccessibilityObserver = false

    private static let transitionKey = "ring.subarc.transition"
    private static let washFadeKey = "ring.subarc.wash.opacity"
    private static let expandDuration: CFTimeInterval = 0.11

    var focusedItemIndex: Int? {
        get { _focusedItemIndex }
        set {
            guard _focusedItemIndex != newValue else { return }
            let oldValue = _focusedItemIndex
            _focusedItemIndex = newValue
            updateHoverState(from: oldValue, to: newValue)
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

    deinit {
        if hasRegisteredAccessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(
                self,
                name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                object: nil
            )
        }
    }

    private var allLayers: [CALayer] {
        [contentRoot, staticPlateLayer, farShadow, nearShadow, material, materialMask, tint, grain,
         washHost, washMask, wash, washMiddle, washLast, outerBezel, innerHighlight, iconHost]
    }

    private var isDark: Bool {
        effectiveAppearance.ringIsDark
    }

    private func build() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.isGeometryFlipped = false

        contentRoot.masksToBounds = false
        layer?.addSublayer(contentRoot)

        staticPlateLayer.masksToBounds = false
        staticPlateLayer.shouldRasterize = true
        contentRoot.addSublayer(staticPlateLayer)

        for caster in [farShadow, nearShadow] {
            staticPlateLayer.addSublayer(caster)
        }

        material.mask = materialMask
        staticPlateLayer.addSublayer(material)
        material.addSublayer(tint)
        material.addSublayer(grain)

        for edge in [outerBezel, innerHighlight] {
            edge.fillColor = nil
            edge.lineCap = .round
            edge.lineJoin = .round
            staticPlateLayer.addSublayer(edge)
        }

        washHost.mask = washMask
        washHost.opacity = 0
        contentRoot.addSublayer(washHost)
        washHost.addSublayer(wash)
        washHost.addSublayer(washMiddle)
        washHost.addSublayer(washLast)
        wash.isHidden = true
        washMiddle.isHidden = true
        washLast.isHidden = true

        contentRoot.addSublayer(iconHost)
        applyTheme(RingMaterialTheme.resolved(isDark: isDark))
        CATransaction.commit()

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(accessibilityDisplayOptionsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil
        )
        hasRegisteredAccessibilityObserver = true
    }

    private func applyTheme(_ theme: RingMaterialTheme.Resolved) {
        RingMaterialTheme.configureShadowCaster(farShadow, spec: theme.farShadow, theme: theme)
        RingMaterialTheme.configureShadowCaster(nearShadow, spec: theme.nearShadow, theme: theme)
        RingMaterialTheme.configureTintLayer(tint, theme: theme)
        grain.opacity = theme.grainOpacity
        wash.fillColor = theme.washFill.cgColor
        washMiddle.fillColor = theme.washFill.cgColor
        washLast.fillColor = theme.washFill.cgColor
        outerBezel.strokeColor = theme.bezel.cgColor
        innerHighlight.strokeColor = theme.subArcInnerHighlight.cgColor
    }

    @objc private func accessibilityDisplayOptionsChanged() {
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        staticPlateLayer.frame = bounds
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let geometry else { return }
        prepare(geometry: geometry,
                panelOrigin: panelOrigin,
                items: items,
                focusedIndex: focusedItemIndex,
                iconProvider: iconProvider,
                reduceMotion: reduceMotion)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard window?.isVisible == true else {
            preparedPlateSignature = nil
            preparedIconSignatures.removeAll()
            return
        }
        guard let geometry else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            applyTheme(RingMaterialTheme.resolved(isDark: isDark))
            CATransaction.commit()
            return
        }
        prepare(geometry: geometry,
                panelOrigin: panelOrigin,
                items: items,
                focusedIndex: focusedItemIndex,
                iconProvider: iconProvider,
                reduceMotion: reduceMotion)
    }

    func prepare(geometry: RingSubArcGeometry,
                 panelOrigin: CGPoint,
                 items: [Item],
                 focusedIndex: Int?,
                 iconProvider: SlotIconProvider? = nil,
                 reduceMotion: Bool? = nil) {
        if let iconProvider {
            self.iconProvider = iconProvider
        }
        if let reduceMotion {
            self.reduceMotion = reduceMotion
        }
        let scale = window?.backingScaleFactor ?? 2
        let currentIsDark = isDark
        let plateSignature = SubArcLocalGeometrySignature(
            geometry: geometry,
            panelOrigin: panelOrigin,
            boundsSize: bounds.size,
            scale: scale,
            isDark: currentIsDark
        )
        let iconSignatures = items.map { $0.icon.map(ObjectIdentifier.init) }

        let plateNeedsRebuild = (preparedPlateSignature != plateSignature)
        let iconsNeedRebuild = plateNeedsRebuild ||
            preparedIconSignatures != iconSignatures ||
            iconLayers.count != geometry.items.count

        let focusChanged = (_focusedItemIndex != focusedIndex)
        let originChanged = (self.panelOrigin != panelOrigin)

        self.geometry = geometry
        self.panelOrigin = panelOrigin
        self.items = items
        self._focusedItemIndex = focusedIndex

        if !plateNeedsRebuild && !iconsNeedRebuild {
            syncReusedHoverIcons()
            syncAllBadges(iconSide: geometry.childIconSize, scale: scale, isDark: currentIsDark)
            if focusChanged || originChanged {
                layoutWash(animate: false)
                applyAllHoverStates()
            } else {
                applyAllHoverStates()
            }
            return
        }

        let unit = geometry.unit
        let localCenter = CGPoint(x: geometry.ringCenter.x - panelOrigin.x,
                                  y: geometry.ringCenter.y - panelOrigin.y)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if plateNeedsRebuild {
            let theme = RingMaterialTheme.resolved(isDark: currentIsDark)
            applyTheme(theme)

            let localPlatePath = RingPresentation.selectionSectorPath(
                centre: localCenter,
                direction: CGPoint(x: cos(geometry.arcCenterAngleRadians),
                                   y: sin(geometry.arcCenterAngleRadians)),
                innerRadius: geometry.innerRadius,
                outerRadius: geometry.outerRadius,
                halfAngle: geometry.halfSpanRadians,
                cornerRadius: geometry.cornerRadius)

            for layer in allLayers {
                layer.contentsScale = scale
            }

            contentRoot.bounds = bounds
            contentRoot.position = CGPoint(x: bounds.midX, y: bounds.midY)
            contentRoot.anchorPoint = CGPoint(x: 0.5, y: 0.5)

            staticPlateLayer.frame = bounds
            staticPlateLayer.masksToBounds = false
            staticPlateLayer.shouldRasterize = true
            staticPlateLayer.rasterizationScale = scale

            for (caster, spec) in [(farShadow, theme.farShadow),
                                   (nearShadow, theme.nearShadow)] {
                RingMaterialTheme.layoutShadowCaster(caster,
                                                     spec: spec,
                                                     frame: bounds,
                                                     path: localPlatePath,
                                                     unit: unit)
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
                grain.backgroundColor = RingMaterialTheme.makeGrainPatternColor(scale: scale)
                grainScale = scale
            }

            washHost.frame = bounds
            washMask.frame = washHost.bounds
            washMask.path = localPlatePath
            washMask.fillColor = NSColor.black.cgColor
            washMask.strokeColor = nil
            prepareStaticWashLayers(geometry: geometry, localCenter: localCenter, unit: unit)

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
            preparedPlateSignature = plateSignature
        }

        if iconsNeedRebuild {
            rebuildIcons(geometry: geometry, panelOrigin: panelOrigin, scale: scale)
            preparedIconSignatures = iconSignatures
        } else {
            syncReusedHoverIcons()
            syncAllBadges(iconSide: geometry.childIconSize, scale: scale, isDark: currentIsDark)
        }
        CATransaction.commit()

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
        while iconLayers.count > geometry.items.count {
            iconLayers.removeLast().removeFromSuperlayer()
            if !badgeLayers.isEmpty {
                badgeLayers.removeLast()
            }
        }
        while iconLayers.count < geometry.items.count {
            let container = CALayer()
            container.masksToBounds = false
            let imageLayer = CALayer()
            imageLayer.contentsGravity = .resizeAspect
            imageLayer.shadowColor = NSColor.black.cgColor
            imageLayer.shadowOpacity = 0.14
            container.addSublayer(imageLayer)
            let badgeLayer = RingBadgeOverlay.makeBadgeLayer()
            container.addSublayer(badgeLayer)
            iconHost.addSublayer(container)
            iconLayers.append(container)
            badgeLayers.append(badgeLayer)
        }

        resolvedContents.removeAll(keepingCapacity: true)
        resolvedContents.reserveCapacity(geometry.items.count)

        let iconSide = geometry.childIconSize
        let unit = geometry.unit
        let currentIsDark = isDark

        for (index, itemGeometry) in geometry.items.enumerated() {
            let localItemCenter = CGPoint(x: itemGeometry.center.x - panelOrigin.x,
                                          y: itemGeometry.center.y - panelOrigin.y)
            let container = iconLayers[index]
            container.transform = CATransform3DIdentity
            container.bounds = CGRect(x: 0, y: 0, width: iconSide, height: iconSide)
            container.position = localItemCenter
            container.contentsScale = scale

            let item = items.indices.contains(index) ? items[index] : nil
            let idleCG = item?.icon.flatMap { cgImage(from: $0) }
            resolvedContents.append(ResolvedSlotContents(idle: idleCG, hover: nil, hoverImageRef: item?.hoverIcon))

            if let imageLayer = container.sublayers?.first {
                imageLayer.frame = container.bounds
                imageLayer.contentsScale = scale
                imageLayer.shadowRadius = 1.2 * unit
                imageLayer.shadowOffset = CGSize(width: 0, height: -1 * unit)
                let isHovered = (index == _focusedItemIndex)
                imageLayer.contents = (isHovered && item?.hoverIcon != nil)
                    ? (resolvedHoverCG(at: index) ?? idleCG)
                    : idleCG
                if badgeLayers.indices.contains(index) {
                    let hiddenByHoverReturn = isHovered && (item?.hoverIcon != nil)
                    RingBadgeOverlay.apply(badge: item?.badge,
                                           to: badgeLayers[index],
                                           iconSize: iconSide,
                                           isDark: currentIsDark,
                                           scale: scale,
                                           hiddenByHoverReturn: hiddenByHoverReturn)
                }
            } else if badgeLayers.indices.contains(index) {
                badgeLayers[index].isHidden = true
            }
        }
    }

    private func syncAllBadges(iconSide: CGFloat, scale: CGFloat, isDark: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for index in badgeLayers.indices {
            let item = items.indices.contains(index) ? items[index] : nil
            let isFocused = (index == _focusedItemIndex)
            let hasHoverReturn = resolvedContents.indices.contains(index) ? resolvedContents[index].hasHoverIcon : false
            RingBadgeOverlay.apply(badge: item?.badge,
                                   to: badgeLayers[index],
                                   iconSize: iconSide,
                                   isDark: isDark,
                                   scale: scale,
                                   hiddenByHoverReturn: isFocused && hasHoverReturn)
        }
        CATransaction.commit()
    }

    func badgeLayerForTesting(at index: Int) -> CALayer? {
        badgeLayers.indices.contains(index) ? badgeLayers[index] : nil
    }

    var staticPlateLayerForTesting: CALayer { staticPlateLayer }
    var washHostLayerForTesting: CALayer { washHost }
    var washLayersForTesting: [CAShapeLayer] { [wash, washMiddle, washLast] }
    var iconHostLayerForTesting: CALayer { iconHost }
    var hasPreparedPlateSignatureForTesting: Bool { preparedPlateSignature != nil }

    func updateBadges(_ badges: [SlotBadge?]) {
        guard items.count == badges.count, let geometry else { return }
        items = zip(items, badges).map { item, badge in
            Item(name: item.name,
                 icon: item.icon,
                 hoverIcon: item.hoverIcon,
                 badge: badge)
        }
        let scale = window?.backingScaleFactor ?? 2
        syncAllBadges(iconSide: geometry.childIconSize, scale: scale, isDark: isDark)
    }

    private func syncReusedHoverIcons() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for index in resolvedContents.indices {
            let newHover = items.indices.contains(index) ? items[index].hoverIcon : nil
            if resolvedContents[index].hoverImageRef !== newHover {
                resolvedContents[index].hoverImageRef = newHover
                resolvedContents[index].hover = nil
                if iconLayers.indices.contains(index),
                   let imageLayer = iconLayers[index].sublayers?.first {
                    imageLayer.contents = resolvedContents[index].idle
                }
            }
        }
        CATransaction.commit()
    }

    private func applyAllHoverStates() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for index in iconLayers.indices {
            applyHoverState(at: index, focused: _focusedItemIndex)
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
            let showsHoverReturn = isFocused && resolvedContents[index].hasHoverIcon
            if showsHoverReturn {
                imageLayer.contents = resolvedHoverCG(at: index) ?? resolvedContents[index].idle
            } else {
                imageLayer.contents = resolvedContents[index].idle
            }
            if badgeLayers.indices.contains(index) {
                let hasBadge = items.indices.contains(index) && (items[index].badge != nil)
                badgeLayers[index].isHidden = !hasBadge || showsHoverReturn
            }
        }
    }

    private func resolvedHoverCG(at index: Int) -> CGImage? {
        guard resolvedContents.indices.contains(index) else { return nil }
        if let cached = resolvedContents[index].hover {
            return cached
        }
        guard items.indices.contains(index), let hoverImage = items[index].hoverIcon else {
            return nil
        }
        let cg = cgImage(from: hoverImage)
        resolvedContents[index].hover = cg
        return cg
    }

    private func prepareStaticWashLayers(geometry: RingSubArcGeometry, localCenter: CGPoint, unit: CGFloat) {
        let hostBounds = washHost.bounds
        let innerRadius = max(geometry.innerRadius - unit, 1)
        let outerRadius = geometry.outerRadius + unit
        let bleedAngle: CGFloat = 2 * .pi / 180
        let count = geometry.items.count

        wash.frame = hostBounds
        washLast.frame = hostBounds
        washMiddle.transform = CATransform3DIdentity
        washMiddle.bounds = hostBounds
        let anchor = CGPoint(x: hostBounds.width > 0 ? localCenter.x / hostBounds.width : 0.5,
                             y: hostBounds.height > 0 ? localCenter.y / hostBounds.height : 0.5)
        washMiddle.anchorPoint = anchor
        washMiddle.position = localCenter

        if let firstItem = geometry.items.first {
            let isSingle = (count == 1)
            let start = firstItem.sectorStartAngleRadians - (isSingle ? bleedAngle : 0)
            let end = firstItem.sectorEndAngleRadians + bleedAngle
            let center = (start + end) / 2
            wash.path = RingPresentation.selectionSectorPath(
                centre: localCenter,
                direction: CGPoint(x: cos(center), y: sin(center)),
                innerRadius: innerRadius,
                outerRadius: outerRadius,
                halfAngle: (end - start) / 2,
                cornerRadius: 0
            )
        } else {
            wash.path = nil
        }

        if count >= 2, let lastItem = geometry.items.last {
            let start = lastItem.sectorStartAngleRadians - bleedAngle
            let end = lastItem.sectorEndAngleRadians
            let center = (start + end) / 2
            washLast.path = RingPresentation.selectionSectorPath(
                centre: localCenter,
                direction: CGPoint(x: cos(center), y: sin(center)),
                innerRadius: innerRadius,
                outerRadius: outerRadius,
                halfAngle: (end - start) / 2,
                cornerRadius: 0
            )
        } else {
            washLast.path = nil
        }

        if count >= 3 {
            let baseItem = geometry.items[1]
            let center = (baseItem.sectorStartAngleRadians + baseItem.sectorEndAngleRadians) / 2
            washMiddleBaseCenterAngle = center
            washMiddle.path = RingPresentation.selectionSectorPath(
                centre: localCenter,
                direction: CGPoint(x: cos(center), y: sin(center)),
                innerRadius: innerRadius,
                outerRadius: outerRadius,
                halfAngle: (baseItem.sectorEndAngleRadians - baseItem.sectorStartAngleRadians) / 2,
                cornerRadius: 0
            )
        } else {
            washMiddleBaseCenterAngle = 0
            washMiddle.path = nil
        }
    }

    private func layoutWash(animate: Bool) {
        guard let geometry else { return }
        let hasFade = washHost.animation(forKey: Self.washFadeKey) != nil
        let currentOpacity = hasFade ? (washHost.presentation()?.opacity ?? washHost.opacity) : washHost.opacity
        if hasFade {
            washHost.removeAnimation(forKey: Self.washFadeKey)
        }

        guard let focusedItemIndex = _focusedItemIndex,
              geometry.items.indices.contains(focusedItemIndex) else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            washHost.opacity = 0
            CATransaction.commit()
            if animate && !reduceMotion && currentOpacity > 0.001 {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = currentOpacity
                fade.toValue = 0
                fade.duration = 0.08
                fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                washHost.add(fade, forKey: Self.washFadeKey)
            }
            return
        }

        let count = geometry.items.count
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if focusedItemIndex == 0 {
            wash.isHidden = false
            washMiddle.isHidden = true
            washLast.isHidden = true
        } else if count >= 2 && focusedItemIndex == count - 1 {
            wash.isHidden = true
            washMiddle.isHidden = true
            washLast.isHidden = false
        } else {
            let item = geometry.items[focusedItemIndex]
            let itemCenter = (item.sectorStartAngleRadians + item.sectorEndAngleRadians) / 2
            wash.isHidden = true
            washLast.isHidden = true
            washMiddle.isHidden = false
            washMiddle.setValue(itemCenter - washMiddleBaseCenterAngle, forKeyPath: "transform.rotation.z")
        }
        washHost.opacity = 1
        CATransaction.commit()
        if animate && !reduceMotion && currentOpacity < 0.99 {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = currentOpacity
            fade.toValue = 1
            fade.duration = 0.08
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            washHost.add(fade, forKey: Self.washFadeKey)
        }
    }

    private func cgImage(from image: NSImage) -> CGImage? {
        if let iconProvider {
            return iconProvider.cgImage(for: image)
        }
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
}
