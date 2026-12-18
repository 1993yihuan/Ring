import AppKit
import RingCore

/// The ring's plate: the website's warm off-white band with its grain, its two hairlines on
/// each edge, its two drop shadows and the warm pad under the selected slot, all clipped by
/// one ring-shaped mask whose stroke is as wide as the band.
///
/// The launcher may scale and fade this whole view as one material: the icons are a sibling
/// view, so they keep their final rects. Nothing here animates on its own; only the explicit
/// calls below, which the settings preview never makes, add an animation.
///
/// Hit testing stays in RingCore. Nothing here is asked which slot is under the pointer.
final class RingMaterialView: NSView {
    /// Rasterized static plate container holding dual shadows, ceramic band fill/grain,
    /// and the four edge hairlines below `washHost` so hover rotations & open/close animations
    /// composite one cached offscreen bitmap instead of 10+ live masked/shadowed layers.
    private let staticPlateLayer = CALayer()
    /// Two drop shadows, as in the website's `filter: drop-shadow(…) drop-shadow(…) `.
    private let farShadow = CAShapeLayer()
    private let nearShadow = CAShapeLayer()
    /// The band fill and its grain live here, clipped to the ring by one mask.
    private let material = CALayer()
    private let materialMask = CAShapeLayer()
    private let tint = CAGradientLayer()
    private let grain = CALayer()
    /// The selected slot's pad: also clipped to the band, so it never covers an icon.
    private let washHost = CALayer()
    private let washMask = CAShapeLayer()
    private let wash = CAShapeLayer()
    private let outerBezel = CAShapeLayer()
    private let outerHighlight = CAShapeLayer()
    private let innerBezel = CAShapeLayer()
    private let innerHighlight = CAShapeLayer()

    private var geometry: RingGeometry?
    private var grainScale: CGFloat = 0
    private var preparedSize = CGSize.zero
    private var preparedSlotCount: Int = 0
    private var preparedScale: CGFloat = 0
    private var preparedIsDark: Bool?
    private struct RotateAnimationTrack {
        let from: Double
        let to: Double
        let startTime: CFTimeInterval
        let duration: CFTimeInterval

        func value(at now: CFTimeInterval) -> Double {
            guard duration > 0 else { return to }
            let t = min(max((now - startTime) / duration, 0), 1)
            let eased = 1 - pow(1 - t, 2.2)
            return from + (to - from) * eased
        }
    }

    private struct OpacityAnimationTrack {
        let from: Float
        let to: Float
        let startTime: CFTimeInterval
        let duration: CFTimeInterval

        func value(at now: CFTimeInterval) -> Float {
            guard duration > 0 else { return to }
            let t = min(max((now - startTime) / duration, 0), 1)
            let eased = Float(1 - pow(1 - t, 2.2))
            return from + (to - from) * eased
        }
    }

    private var lastSelectedSlot: Int?
    private var currentHighlightAngle: Double = 0
    private var currentWashOpacity: Float = 0
    private var rotateAnimationTrack: RotateAnimationTrack?
    private var fadeAnimationTrack: OpacityAnimationTrack?
    var reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var hasRegisteredAccessibilityObserver = false
    private static let highlightFadeKey = "ring.highlight.opacity"
    private static let highlightRotateKey = "ring.highlight.rotate"

    /// Which slot the pointer is on. The wash moves; the icons never do.
    var selectedSlot: Int? {
        didSet {
            guard oldValue != selectedSlot else { return }
            // A real target change is what animates, not a differing opacity: a stable
            // highlight that moves from one slot to the next also keeps opacity 1.
            layoutWash(animate: true)
        }
    }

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
        [staticPlateLayer, farShadow, nearShadow, material, materialMask, tint, grain,
         washHost, washMask, wash, outerBezel, outerHighlight, innerBezel, innerHighlight]
    }

    private var isDark: Bool {
        effectiveAppearance.ringIsDark
    }

    private func build() {
        // One disabled-action transaction around the whole assembly: adding a sublayer has a
        // default fade, and no part of this ring may ever animate.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.isGeometryFlipped = false

        staticPlateLayer.masksToBounds = false
        staticPlateLayer.shouldRasterize = true
        layer?.addSublayer(staticPlateLayer)

        for caster in [farShadow, nearShadow] {
            staticPlateLayer.addSublayer(caster)
        }

        material.mask = materialMask
        staticPlateLayer.addSublayer(material)
        material.addSublayer(tint)
        material.addSublayer(grain)

        for edge in [outerBezel, outerHighlight, innerBezel, innerHighlight] {
            edge.fillColor = nil
            edge.lineCap = .butt
            edge.lineJoin = .miter
            staticPlateLayer.addSublayer(edge)
        }

        washHost.mask = washMask
        washHost.opacity = 0
        layer?.addSublayer(washHost)
        washHost.addSublayer(wash)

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
        outerBezel.strokeColor = theme.bezel.cgColor
        innerBezel.strokeColor = theme.bezel.cgColor
        outerHighlight.strokeColor = theme.outerHighlight.cgColor
        innerHighlight.strokeColor = theme.innerHighlight.cgColor
        wash.fillColor = theme.washFill.cgColor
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
        // `prepare` writes every path and frame inside its own disabled-action transaction.
        prepare(geometry: geometry)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard window?.isVisible == true else {
            preparedIsDark = nil
            return
        }
        if let geometry {
            prepare(geometry: geometry)
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            applyTheme(RingMaterialTheme.resolved(isDark: isDark))
            CATransaction.commit()
        }
    }

    /// Lays the whole plate out for one geometry. Every path is written complete, so the
    /// ring is fully visible before the window is ordered front.
    func prepare(geometry: RingGeometry) {
        self.geometry = geometry
        let count = geometry.iconFrames.count
        let scale = window?.backingScaleFactor ?? 2
        let currentIsDark = isDark
        if preparedSize == bounds.size,
           preparedSlotCount == count,
           preparedScale == scale,
           preparedIsDark == currentIsDark,
           bounds.size != .zero {
            layoutWash(animate: false)
            return
        }
        let theme = RingMaterialTheme.resolved(isDark: currentIsDark)
        let plate = geometry.plateRect
        let unit = RingPresentation.unit(plateRect: plate)
        let centre = CGPoint(x: plate.midX, y: plate.midY)
        let bandRadius = RingPresentation.maskRadius(plateRect: plate)
        let bandWidth = RingPresentation.maskLineWidth(plateRect: plate)
        let band = RingPresentation.maskPath(centre: centre, radius: bandRadius)
        let bandFill = band.copy(strokingWithWidth: bandWidth,
                                 lineCap: .butt,
                                 lineJoin: .miter,
                                 miterLimit: 10)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in allLayers {
            layer.contentsScale = scale
        }
        staticPlateLayer.frame = bounds
        staticPlateLayer.masksToBounds = false
        staticPlateLayer.shouldRasterize = true
        staticPlateLayer.rasterizationScale = scale
        applyTheme(theme)

        for host in [material, washHost] {
            host.frame = bounds
            let mask = host === material ? materialMask : washMask
            mask.frame = host.bounds
            mask.path = band
            mask.lineWidth = bandWidth
            mask.fillColor = nil
            mask.strokeColor = NSColor.black.cgColor
        }
        let anchor = CGPoint(x: bounds.width > 0 ? centre.x / bounds.width : 0.5,
                             y: bounds.height > 0 ? centre.y / bounds.height : 0.5)
        wash.bounds = washHost.bounds
        wash.anchorPoint = anchor
        wash.position = centre

        let inset = RingPresentation.selectionInset * unit
        wash.path = RingPresentation.selectionSectorPath(
            centre: centre,
            direction: RingLayout.slotOffset(0, count: count),
            innerRadius: RingPresentation.innerRadius(plateRect: plate) + inset,
            outerRadius: plate.width / 2 - inset,
            halfAngle: RingPresentation.selectionHalfAngle(slotCount: count),
            cornerRadius: RingPresentation.selectionCornerRadius * unit)
        tint.frame = material.bounds
        grain.frame = material.bounds
        if grainScale != scale {
            grain.contents = nil
            grain.backgroundColor = RingMaterialTheme.makeGrainPatternColor(scale: scale)
            grainScale = scale
        }

        for (caster, spec) in [(farShadow, theme.farShadow),
                               (nearShadow, theme.nearShadow)] {
            RingMaterialTheme.layoutShadowCaster(caster,
                                                 spec: spec,
                                                 frame: bounds,
                                                 path: bandFill,
                                                 unit: unit)
        }

        for (edge, radius, width) in [(outerBezel, RingPresentation.outerRadius, RingPresentation.bezelWidth),
                                      (outerHighlight, RingPresentation.outerHighlightRadius, RingPresentation.highlightWidth),
                                      (innerBezel, RingPresentation.holeRadius, RingPresentation.bezelWidth),
                                      (innerHighlight, RingPresentation.innerHighlightRadius, RingPresentation.highlightWidth)] {
            // A shape layer rasterises into its own bounds: without the frame it would
            // draw nothing at all.
            edge.frame = bounds
            edge.path = circle(centre: centre, radius: radius * unit)
            edge.lineWidth = width * unit
        }
        CATransaction.commit()
        preparedSize = bounds.size
        preparedSlotCount = count
        preparedScale = scale
        preparedIsDark = currentIsDark

        layoutWash(animate: false)
    }

    // MARK: - Highlight

    /// Reduce Motion takes effect at once: a highlight fade still running is dropped, and the
    /// wash stays at the value the model already holds.
    func finishHighlight() {
        washHost.removeAnimation(forKey: Self.highlightFadeKey)
        wash.removeAnimation(forKey: Self.highlightRotateKey)
        rotateAnimationTrack = nil
        fadeAnimationTrack = nil
    }

    var washLayer: CAShapeLayer { wash }
    var hasPreparedStateForTesting: Bool { preparedIsDark != nil }

    /// The pad is the selected slot's own sector of the band, narrow at the hole and wide at
    /// the outer edge, with rounded corners. Moving between slots rotates the static sector
    /// along the shortest arc around the ring centre.
    private func layoutWash(animate: Bool) {
        guard let geometry else { return }
        let slot = selectedSlot.flatMap { geometry.iconFrames.indices.contains($0) ? $0 : nil }
        let oldSlot = lastSelectedSlot
        lastSelectedSlot = slot

        let count = geometry.iconFrames.count
        guard count > 0 else { return }

        let duration = animate ? RingLaunchAnimation.highlightDuration(reduceMotion: reduceMotion) : 0

        if !animate || duration <= 0 {
            washHost.removeAnimation(forKey: Self.highlightFadeKey)
            wash.removeAnimation(forKey: Self.highlightRotateKey)
            rotateAnimationTrack = nil
            fadeAnimationTrack = nil
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let nextOpacity: Float = slot == nil ? 0 : 1
            currentWashOpacity = nextOpacity
            washHost.opacity = nextOpacity
            if let slot {
                let targetAngle = RingLaunchAnimation.slotAngle(slot: slot, count: count)
                currentHighlightAngle = targetAngle
                wash.transform = CATransform3DMakeRotation(targetAngle, 0, 0, 1)
            } else {
                currentHighlightAngle = 0
                wash.transform = CATransform3DIdentity
            }
            CATransaction.commit()
            return
        }

        let now = CACurrentMediaTime()
        let activeOpacity = fadeAnimationTrack?.value(at: now) ?? currentWashOpacity

        // Animated transitions (duration > 0):
        if let slot {
            if let _ = oldSlot {
                // Moving between selected slots: rotate continuously along the shortest arc.
                let currentAngle = rotateAnimationTrack?.value(at: now) ?? currentHighlightAngle
                let targetAngle = RingLaunchAnimation.shortestArcTarget(from: currentAngle, targetSlot: slot, count: count)
                currentHighlightAngle = targetAngle
                currentWashOpacity = 1
                rotateAnimationTrack = RotateAnimationTrack(from: currentAngle, to: targetAngle, startTime: now, duration: duration)

                CATransaction.begin()
                CATransaction.setDisableActions(true)
                washHost.opacity = 1
                wash.transform = CATransform3DMakeRotation(targetAngle, 0, 0, 1)
                CATransaction.commit()

                let rotateAnim = CABasicAnimation(keyPath: "transform.rotation.z")
                rotateAnim.fromValue = currentAngle
                rotateAnim.toValue = targetAngle
                rotateAnim.duration = duration
                rotateAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                wash.add(rotateAnim, forKey: Self.highlightRotateKey)

                if activeOpacity < 0.99 {
                    fadeAnimationTrack = OpacityAnimationTrack(from: activeOpacity, to: 1, startTime: now, duration: duration)
                    let fade = CABasicAnimation(keyPath: "opacity")
                    fade.fromValue = activeOpacity
                    fade.toValue = 1
                    fade.duration = duration
                    fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    washHost.add(fade, forKey: Self.highlightFadeKey)
                } else if fadeAnimationTrack != nil {
                    fadeAnimationTrack = nil
                    washHost.removeAnimation(forKey: Self.highlightFadeKey)
                }
            } else {
                // Appearing from nil: place at target slot and fade in opacity
                wash.removeAnimation(forKey: Self.highlightRotateKey)
                washHost.removeAnimation(forKey: Self.highlightFadeKey)
                rotateAnimationTrack = nil

                let targetAngle = RingLaunchAnimation.slotAngle(slot: slot, count: count)
                currentHighlightAngle = targetAngle
                currentWashOpacity = 1
                fadeAnimationTrack = OpacityAnimationTrack(from: activeOpacity, to: 1, startTime: now, duration: duration)

                CATransaction.begin()
                CATransaction.setDisableActions(true)
                wash.transform = CATransform3DMakeRotation(targetAngle, 0, 0, 1)
                washHost.opacity = 1
                CATransaction.commit()

                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = activeOpacity
                fade.toValue = 1
                fade.duration = duration
                fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                washHost.add(fade, forKey: Self.highlightFadeKey)
            }
        } else {
            // Clearing to nil (pointer moved to centre or outside): fade out opacity
            washHost.removeAnimation(forKey: Self.highlightFadeKey)
            currentWashOpacity = 0
            fadeAnimationTrack = OpacityAnimationTrack(from: activeOpacity, to: 0, startTime: now, duration: duration)

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            washHost.opacity = 0
            CATransaction.commit()

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = activeOpacity
            fade.toValue = 0
            fade.duration = duration
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            washHost.add(fade, forKey: Self.highlightFadeKey)
        }
    }

    private func circle(centre: CGPoint, radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: centre.x - radius,
                                 y: centre.y - radius,
                                 width: radius * 2,
                                 height: radius * 2),
               transform: nil)
    }
}
