import AppKit
import CoreText
import RingCore

/// Non-activating panel: showing it never takes focus from the app the user is in. The
/// window keeps no shadow of its own: the ring draws the website's two drop shadows, so a
/// system shadow would show up twice.
final class RingPanel: NSPanel {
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
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The centre copy sits in the see-through hole, so it carries the website's colours over
/// whatever the desktop shows through. Nothing behind it is drawn.
private enum RingPalette {
    static let label = NSColor(srgbRed: 0x4A / 255, green: 0x47 / 255, blue: 0x44 / 255, alpha: 1)
    static let action = NSColor(srgbRed: 0x6E / 255, green: 0x68 / 255, blue: 0x62 / 255, alpha: 1)
    static let labelDark = NSColor.white.withAlphaComponent(0.94)
    static let actionDark = NSColor.white.withAlphaComponent(0.66)
    static let emptyWell = NSColor(srgbRed: 0xE7 / 255, green: 0xE2 / 255, blue: 0xDA / 255, alpha: 1)
    static let emptyWellEdge = NSColor(srgbRed: 0xBD / 255, green: 0xB7 / 255, blue: 0xAE / 255, alpha: 1)
    static let emptyWellInnerHighlight = NSColor.white.withAlphaComponent(0.55)
    static let emptyWellPlus = NSColor(srgbRed: 0x8A / 255, green: 0x85 / 255, blue: 0x80 / 255, alpha: 1)

    static let emptyWellDark = NSColor(srgbRed: 0x31 / 255, green: 0x2F / 255, blue: 0x2D / 255, alpha: 1)
    static let emptyWellEdgeDark = NSColor(srgbRed: 0x15 / 255, green: 0x14 / 255, blue: 0x13 / 255, alpha: 0.88)
    static let emptyWellInnerHighlightDark = NSColor.white.withAlphaComponent(0.10)
    static let emptyWellPlusDark = NSColor.white.withAlphaComponent(0.48)
}

/// Small view covering only the centre hole + shadow margin so hover text updates never
/// clear or re-upload the entire ring panel backing store.
private final class RingCenterView: NSView {
    private var unit: CGFloat = 0
    private var textWidth: CGFloat = 0
    private var isDarkAppearance: Bool = false

    private var titleLargeFont: NSFont?
    private var titleSmallFont: NSFont?
    private var actionFont: NSFont?
    private var cachedShadow: NSShadow?
    private let paragraphStyle: NSMutableParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    var text: RingCenterText? {
        didSet {
            guard oldValue != text else { return }
            needsDisplay = true
        }
    }

    override var isFlipped: Bool { false }

    func configure(unit: CGFloat, textWidth: CGFloat, isDark: Bool) {
        let styleChanged = self.unit != unit || self.isDarkAppearance != isDark
        self.unit = unit
        self.textWidth = textWidth
        self.isDarkAppearance = isDark
        guard styleChanged else { return }

        titleLargeFont = nil
        titleSmallFont = nil
        actionFont = nil
        cachedShadow = nil

        if text != nil {
            needsDisplay = true
        }
    }

    private func ensureStyles() {
        guard titleLargeFont == nil, unit > 0 else { return }
        titleLargeFont = NSFont.systemFont(ofSize: RingPresentation.labelSize * unit, weight: .medium)
        titleSmallFont = NSFont.systemFont(ofSize: (RingPresentation.labelSize - 2.5) * unit, weight: .medium)
        actionFont = NSFont.systemFont(ofSize: 11.5 * unit, weight: .regular)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(isDarkAppearance ? 0.55 : 0.28)
        shadow.shadowBlurRadius = 2.5 * unit
        shadow.shadowOffset = NSSize(width: 0, height: -0.5 * unit)
        cachedShadow = shadow
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill()
        guard let text, unit > 0 else { return }
        guard text.title != nil || text.action != nil else { return }
        ensureStyles()

        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let width = textWidth
        var inkBottom = centre.y
        if let title = text.title,
           let large = titleLargeFont,
           let small = titleSmallFont {
            let font = title.size(withAttributes: [.font: large]).width <= width ? large : small
            let ink = inkBounds(title, font: font)
            drawCentred(title,
                        font: font,
                        color: isDarkAppearance ? RingPalette.labelDark : RingPalette.label,
                        in: lineRect(ink: ink, font: font,
                                     inkCentreY: centre.y,
                                     centreX: centre.x, width: width))
            inkBottom = centre.y - ink.height / 2
        }
        if let action = text.action, let font = actionFont {
            let ink = inkBounds(action, font: font)
            drawCentred(action,
                        font: font,
                        color: isDarkAppearance ? RingPalette.actionDark : RingPalette.action,
                        in: lineRect(ink: ink, font: font,
                                     inkCentreY: inkBottom - 2 * unit - ink.height / 2,
                                     centreX: centre.x, width: width))
        }
    }

    private func inkBounds(_ text: String, font: NSFont) -> CGRect {
        let attributed = NSAttributedString(string: text, attributes: [.font: font])
        return CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(attributed), .useGlyphPathBounds)
    }

    private func lineRect(ink: CGRect,
                          font: NSFont,
                          inkCentreY: CGFloat,
                          centreX: CGFloat,
                          width: CGFloat) -> NSRect {
        let baseline = inkCentreY - ink.midY
        return NSRect(x: centreX - width / 2,
                      y: baseline + font.descender,
                      width: width,
                      height: font.ascender - font.descender)
    }

    private func drawCentred(_ text: String, font: NSFont, color: NSColor, in rect: NSRect) {
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle
        ]
        if let cachedShadow {
            attrs[.shadow] = cachedShadow
        }
        (text as NSString).draw(in: rect, withAttributes: attrs)
    }
}

/// The ring's contents above the material: the app icons and the centre copy. Icons are
/// layer contents so a hover can grow one without redrawing the others. Nothing animates,
/// so what the user sees is what the pointer decided in the same frame.
///
/// Nothing here decides what a point means. The geometry and the decision come in ready-made.
final class RingView: NSView {
    struct Item {
        let name: String
        let icon: NSImage?
        let isFilled: Bool
        let hoverIcon: NSImage?
        let hoverTitle: String?
        let badge: SlotBadge?

        init(name: String,
             icon: NSImage?,
             isFilled: Bool,
             hoverIcon: NSImage? = nil,
             hoverTitle: String? = nil,
             badge: SlotBadge? = nil) {
            self.name = name
            self.icon = icon
            self.isFilled = isFilled
            self.hoverIcon = hoverIcon
            self.hoverTitle = hoverTitle
            self.badge = badge
        }
    }

    /// Read by the coordinator when a release must be judged against the drawn ring.
    private(set) var geometry: RingGeometry?

    /// Which entry opened the ring: it decides whether the centre promises a click or a
    /// release. Pushed with the decision so the copy cannot drift from the gesture.
    var mode: RingInputMode = .angularClick {
        didSet {
            guard oldValue != mode else { return }
            syncCenterText()
        }
    }

    var showCenterLabel: Bool = true {
        didSet {
            guard oldValue != showCenterLabel else { return }
            syncCenterText()
        }
    }

    /// The whole pointer decision, pushed by the coordinator: the highlight and the
    /// centre copy are two facts of one value, so the view cannot pair a name with the
    /// wrong verb.
    var overrideCenterText: RingCenterText? {
        didSet {
            guard oldValue != overrideCenterText else { return }
            syncCenterText()
        }
    }

    var decision: RingPointerDecision? {
        didSet {
            guard oldValue != decision else { return }
            // Hover feedback depends on the slot alone; a changed action must not restart
            // it. The centre copy follows the whole decision, because in the click mode the
            // same slot reads "click cancels" inside the ring's gap and "click launches" on
            // the icon.
            if oldValue?.slot != decision?.slot {
                updateHover(from: oldValue?.slot, to: decision?.slot)
            }
            syncCenterText()
        }
    }

    private struct IconItemSignature: Equatable {
        let name: String
        let isFilled: Bool
        let iconID: ObjectIdentifier?
    }

    private struct IconRebuildSignature: Equatable {
        let plateSize: CGSize
        let iconFrames: [CGRect]
        let scale: CGFloat
        let isDark: Bool
        let items: [IconItemSignature]
    }

    private struct ResolvedSlotContents {
        var idle: CGImage?
        var hover: CGImage?
        var hoverImageRef: NSImage?

        var hasHoverIcon: Bool { hoverImageRef != nil }
    }

    private var items: [Item] = []
    private var itemNames: [String] = []
    private var itemFilled: [Bool] = []
    private var itemHoverTitles: [String?] = []
    /// Layer holding one sublayer per slot, so a hover can grow a single icon without
    /// redrawing the view.
    private let iconHost = CALayer()
    private let centerView = RingCenterView(frame: .zero)
    private var iconLayers: [CALayer] = []
    private var badgeLayers: [CALayer] = []
    private var resolvedContents: [ResolvedSlotContents] = []
    private var lastIconRebuildSignature: IconRebuildSignature?
    private weak var iconProvider: SlotIconProvider?
    private var emptyWell: NSImage?
    private var emptyWellCGImage: CGImage?
    private var emptyWellSize = CGSize.zero
    private var emptyWellIsDark: Bool?
    private var hasRegisteredSystemThemeObserver = false

    private var hoveredIndex: Int? { decision?.slot }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        build()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        build()
    }

    deinit {
        if hasRegisteredSystemThemeObserver {
            DistributedNotificationCenter.default().removeObserver(
                self,
                name: SystemAppearance.interfaceThemeChangedNotification,
                object: nil
            )
        }
    }

    override var isFlipped: Bool { false }

    private func build() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.isGeometryFlipped = false
        iconHost.masksToBounds = false
        layer?.addSublayer(iconHost)
        CATransaction.commit()
        addSubview(centerView)

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(systemInterfaceThemeDidChange),
            name: SystemAppearance.interfaceThemeChangedNotification,
            object: nil
        )
        hasRegisteredSystemThemeObserver = true
    }

    @objc private func systemInterfaceThemeDidChange() {
        guard window?.isVisible == true else { return }
        layoutCenterView()
    }

    override func layout() {
        super.layout()
        // Every layer write in this view sits inside a disabled-action transaction: no
        // implicit fade or move may ever be created, whether or not the panel is on screen.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        iconHost.frame = bounds
        CATransaction.commit()
        layoutCenterView()
    }

    /// A ring that opens on a non-Retina display must not reuse Retina icon bitmaps (and
    /// the other way round).
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let scale = window?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        iconHost.contentsScale = scale
        for container in iconLayers {
            container.contentsScale = scale
            container.sublayers?.first?.contentsScale = scale
        }
        CATransaction.commit()
        emptyWell = nil
        emptyWellCGImage = nil
        emptyWellSize = .zero
        emptyWellIsDark = nil
        lastIconRebuildSignature = nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        emptyWell = nil
        emptyWellCGImage = nil
        emptyWellSize = .zero
        emptyWellIsDark = nil
        lastIconRebuildSignature = nil
        guard window?.isVisible == true else {
            return
        }
        layoutCenterView()
        rebuildIcons()
        // The rebuild resets every container to its idle rect, so the hover growth of the
        // slot under the pointer has to be put back or a mode switch would shrink it.
        applyAllHoverStates()
    }

    // MARK: - Presentation

    /// One opening: the geometry and the items of this session. Everything is visible in
    /// the same frame — the ring is a launcher, so a launch animation would sit between the
    /// keystroke and the choice. Nothing is remembered from the previous opening.
    func present(geometry: RingGeometry,
                 items: [Item],
                 mode: RingInputMode,
                 showCenterLabel: Bool = true,
                 decision: RingPointerDecision?,
                 iconProvider: SlotIconProvider? = nil) {
        self.iconProvider = iconProvider
        let signature = IconRebuildSignature(
            plateSize: geometry.plateRect.size,
            iconFrames: geometry.iconFrames,
            scale: window?.backingScaleFactor ?? 2,
            isDark: isPlateDark,
            items: items.map {
                IconItemSignature(
                    name: $0.name,
                    isFilled: $0.isFilled,
                    iconID: $0.icon.map(ObjectIdentifier.init)
                )
            }
        )
        let canReuseIcons = (signature == lastIconRebuildSignature && iconLayers.count == items.count)

        self.geometry = geometry
        self.items = items
        self.itemNames = items.map(\.name)
        self.itemFilled = items.map(\.isFilled)
        self.itemHoverTitles = items.map(\.hoverTitle)
        self.mode = mode
        self.showCenterLabel = showCenterLabel
        self.overrideCenterText = nil
        if !canReuseIcons {
            self.decision = decision
            rebuildIcons()
            lastIconRebuildSignature = signature
        } else {
            syncReusedHoverIcons()
            self.decision = decision
            syncAllBadges()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        iconHost.frame = bounds
        if canReuseIcons {
            for container in iconLayers {
                container.transform = CATransform3DIdentity
            }
        }
        CATransaction.commit()
        layoutCenterView()
        applyAllHoverStates()
        syncCenterText()
    }

    // MARK: - Drawn centre

    private var isPlateDark: Bool {
        effectiveAppearance.ringIsDark
    }

    /// The center hole is transparent and exposes the desktop or underlying windows, so
    /// center copy contrast must follow the macOS system appearance rather than Ring's
    /// forced appearance override.
    private var isSystemDarkForCenterText: Bool {
        SystemAppearance.currentIsDark()
    }

    private func layoutCenterView() {
        guard let geometry else { return }
        let unit = RingPresentation.unit(plateRect: geometry.plateRect)
        let width = max(2 * RingPresentation.holeRadius * unit - 8 * unit, 60 * unit)
        let pad = 4 * unit
        let frame = geometry.cancelFrame.insetBy(dx: -pad, dy: -pad)
        if centerView.frame != frame {
            centerView.frame = frame
        }
        centerView.configure(unit: unit, textWidth: width, isDark: isSystemDarkForCenterText)
    }

    private func syncCenterText() {
        if let overrideCenterText {
            guard showCenterLabel else {
                centerView.text = nil
                return
            }
            centerView.text = (overrideCenterText.title == nil && overrideCenterText.action == nil) ? nil : overrideCenterText
            return
        }
        guard let decision else {
            centerView.text = nil
            return
        }
        let text = RingCenter.text(for: decision,
                                   names: itemNames,
                                   filled: itemFilled,
                                   mode: mode,
                                   showCenterLabel: showCenterLabel,
                                   hoverNames: itemHoverTitles)
        centerView.text = (text.title == nil && text.action == nil) ? nil : text
    }

    // MARK: - Icons

    /// Icons sit directly on the ring: no tile, no frame, no connecting line — only the
    /// website's light shadow. Each slot keeps one container layer whose frame is the idle
    /// icon rect inside the hit frame.
    private func rebuildIcons() {
        guard let geometry else { return }
        // One transaction for the whole rebuild: adding a layer to a view already in a
        // window would otherwise fade it in, and this ring never animates.
        let unit = RingPresentation.unit(plateRect: geometry.plateRect)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while iconLayers.count > items.count {
            iconLayers.removeLast().removeFromSuperlayer()
            if !badgeLayers.isEmpty {
                badgeLayers.removeLast()
            }
        }
        while iconLayers.count < items.count {
            let container = CALayer()
            container.masksToBounds = false
            container.contentsScale = window?.backingScaleFactor ?? 2
            let image = CALayer()
            image.contentsGravity = .resizeAspect
            image.magnificationFilter = .linear
            image.shadowColor = NSColor(srgbRed: 23 / 255, green: 23 / 255, blue: 22 / 255, alpha: 1).cgColor
            image.shadowOpacity = 0.12
            container.addSublayer(image)
            let badgeLayer = RingBadgeOverlay.makeBadgeLayer()
            container.addSublayer(badgeLayer)
            iconHost.addSublayer(container)
            iconLayers.append(container)
            badgeLayers.append(badgeLayer)
        }
        resolvedContents.removeAll(keepingCapacity: true)
        resolvedContents.reserveCapacity(iconLayers.count)
        for (index, container) in iconLayers.enumerated() {
            guard geometry.iconFrames.indices.contains(index) else {
                resolvedContents.append(ResolvedSlotContents())
                continue
            }
            let item = index < items.count ? items[index] : Item(name: "", icon: nil, isFilled: false)
            // Always the idle rect, and written as bounds + position rather than frame: a
            // layer's frame is read through its transform, so setting frame while a hover
            // scale is still on would divide that scale back out of the bounds. The hover
            // growth is one transform, set by updateHover().
            let rect = RingPresentation.iconRect(hitFrame: geometry.iconFrames[index], isHovered: false)
            container.transform = CATransform3DIdentity
            container.bounds = CGRect(origin: .zero, size: rect.size)
            container.position = CGPoint(x: rect.midX, y: rect.midY)
            if let image = container.sublayers?.first {
                // The empty slot's plus well is a little wider than an app icon, as on the
                // website, and still fits inside the hit frame.
                let overhang = (RingPresentation.emptyWellDiameter - RingPresentation.iconSize) * unit / 2
                image.frame = item.isFilled ? container.bounds : container.bounds.insetBy(dx: -overhang, dy: -overhang)
                image.contentsScale = container.contentsScale
                // The icon's own shadow is in canvas units too, or it would stay full size
                // while the icon shrinks.
                image.shadowRadius = 1.2 * unit
                image.shadowOffset = CGSize(width: 0, height: -1 * unit)
                let idleCG = cgImage(for: item, isHovered: false, size: image.frame.size)
                resolvedContents.append(ResolvedSlotContents(idle: idleCG, hover: nil, hoverImageRef: item.hoverIcon))
                let isCurrentlyHovered = (index == hoveredIndex && item.isFilled)
                image.contents = isCurrentlyHovered ? (resolvedHoverCG(at: index) ?? idleCG) : idleCG
                if badgeLayers.indices.contains(index) {
                    let hiddenByHoverReturn = isCurrentlyHovered && (item.hoverIcon != nil)
                    RingBadgeOverlay.apply(badge: item.badge,
                                           to: badgeLayers[index],
                                           iconSize: rect.size.width,
                                           isDark: isPlateDark,
                                           scale: container.contentsScale,
                                           hiddenByHoverReturn: hiddenByHoverReturn)
                }
            } else {
                resolvedContents.append(ResolvedSlotContents())
                if badgeLayers.indices.contains(index) {
                    badgeLayers[index].isHidden = true
                }
            }
        }
        CATransaction.commit()
    }

    private func syncAllBadges() {
        let scale = window?.backingScaleFactor ?? 2
        let dark = isPlateDark
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for index in badgeLayers.indices {
            let iconSize = iconLayers.indices.contains(index) ? iconLayers[index].bounds.width : 0
            let item = items.indices.contains(index) ? items[index] : nil
            let isHovered = (index == hoveredIndex && item?.isFilled == true)
            let hasHoverReturn = resolvedContents.indices.contains(index) ? resolvedContents[index].hasHoverIcon : false
            RingBadgeOverlay.apply(badge: item?.badge,
                                   to: badgeLayers[index],
                                   iconSize: iconSize,
                                   isDark: dark,
                                   scale: scale,
                                   hiddenByHoverReturn: isHovered && hasHoverReturn)
        }
        CATransaction.commit()
    }

    func badgeLayerForTesting(at index: Int) -> CALayer? {
        badgeLayers.indices.contains(index) ? badgeLayers[index] : nil
    }

    var hasPreparedIconSignatureForTesting: Bool { lastIconRebuildSignature != nil }

    private func syncReusedHoverIcons() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for index in resolvedContents.indices {
            let newHover = items.indices.contains(index) ? items[index].hoverIcon : nil
            if resolvedContents[index].hoverImageRef !== newHover {
                resolvedContents[index].hoverImageRef = newHover
                resolvedContents[index].hover = nil
                if iconLayers.indices.contains(index),
                   let image = iconLayers[index].sublayers?.first {
                    image.contents = resolvedContents[index].idle
                }
            }
        }
        CATransaction.commit()
    }

    private func applyAllHoverStates() {
        let hovered = hoveredIndex.flatMap { index in
            geometry?.iconFrames.indices.contains(index) == true ? index : nil
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for index in iconLayers.indices {
            applyHoverState(at: index, hovered: hovered)
        }
        CATransaction.commit()
    }

    /// Hover is a single frame's worth of change: the icon grows under the pointer and the
    /// material's wash moves to that slot. There is no transition to wait for.
    private func updateHover(from oldSlot: Int?, to newSlot: Int?) {
        let hovered = newSlot.flatMap { index in
            geometry?.iconFrames.indices.contains(index) == true ? index : nil
        }
        let previous = oldSlot.flatMap { index in
            geometry?.iconFrames.indices.contains(index) == true ? index : nil
        }
        guard hovered != previous else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let previous {
            applyHoverState(at: previous, hovered: hovered)
        }
        if let hovered {
            applyHoverState(at: hovered, hovered: hovered)
        }
        CATransaction.commit()
    }

    private func applyHoverState(at index: Int, hovered: Int?) {
        guard iconLayers.indices.contains(index) else { return }
        let container = iconLayers[index]
        let item = items.indices.contains(index) ? items[index] : nil
        let isFilled = item?.isFilled == true
        let grows = index == hovered && isFilled
        let scale = grows ? RingPresentation.hoverScale : 1
        container.transform = CATransform3DMakeScale(scale, scale, 1)
        if resolvedContents.indices.contains(index),
           let image = container.sublayers?.first {
            let showsHoverReturn = grows && resolvedContents[index].hasHoverIcon
            if showsHoverReturn {
                image.contents = resolvedHoverCG(at: index) ?? resolvedContents[index].idle
            } else {
                image.contents = resolvedContents[index].idle
            }
            if badgeLayers.indices.contains(index) {
                let hasBadge = (item?.badge != nil)
                badgeLayers[index].isHidden = !hasBadge || showsHoverReturn
            }
        }
    }

    private func resolvedHoverCG(at index: Int) -> CGImage? {
        guard resolvedContents.indices.contains(index) else { return nil }
        if let cached = resolvedContents[index].hover {
            return cached
        }
        guard items.indices.contains(index), let hoverImg = items[index].hoverIcon else {
            return nil
        }
        let cg = decodeCGImage(hoverImg)
        resolvedContents[index].hover = cg
        return cg
    }

    /// The icon's pixels. An empty slot shows the website's plus well, drawn once into an
    /// image so a layer can carry it.
    private func cgImage(for item: Item, isHovered: Bool, size: CGSize) -> CGImage? {
        if let icon = (isHovered ? item.hoverIcon : nil) ?? item.icon {
            return decodeCGImage(icon)
        }
        guard size.width > 0, size.height > 0 else { return nil }
        let plateDark = isPlateDark
        if emptyWell == nil || emptyWellSize != size || emptyWellIsDark != plateDark {
            let built = makeEmptyWell(size: size, isDark: plateDark)
            emptyWell = built
            emptyWellSize = size
            emptyWellIsDark = plateDark
            var rect = CGRect(origin: .zero, size: built.size)
            emptyWellCGImage = built.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        }
        return emptyWellCGImage
    }

    private func decodeCGImage(_ image: NSImage) -> CGImage? {
        if let iconProvider {
            return iconProvider.cgImage(for: image)
        }
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    /// `<circle r="35.2" fill="#E7E2DA">` with its two hairlines and a `#8A8580` plus in light mode,
    /// and a recessed charcoal ceramic variant in dark mode.
    private func makeEmptyWell(size: CGSize, isDark: Bool) -> NSImage {
        let side = min(size.width, size.height)
        let unit = side / RingPresentation.emptyWellDiameter
        let fillColor = isDark ? RingPalette.emptyWellDark : RingPalette.emptyWell
        let edgeColor = isDark ? RingPalette.emptyWellEdgeDark : RingPalette.emptyWellEdge
        let innerHighlightColor = isDark ? RingPalette.emptyWellInnerHighlightDark : RingPalette.emptyWellInnerHighlight
        let plusColor = isDark ? RingPalette.emptyWellPlusDark : RingPalette.emptyWellPlus
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let centre = CGPoint(x: rect.midX, y: rect.midY)
            let radius = side / 2 - RingPresentation.bezelWidth * unit / 2
            let well = NSBezierPath(ovalIn: CGRect(x: centre.x - radius,
                                                   y: centre.y - radius,
                                                   width: radius * 2,
                                                   height: radius * 2))
            fillColor.setFill()
            well.fill()
            edgeColor.setStroke()
            well.lineWidth = RingPresentation.bezelWidth * unit
            well.stroke()
            let inner = NSBezierPath(ovalIn: CGRect(x: centre.x - radius + 1.15 * unit,
                                                    y: centre.y - radius + 1.15 * unit,
                                                    width: (radius - 1.15 * unit) * 2,
                                                    height: (radius - 1.15 * unit) * 2))
            innerHighlightColor.setStroke()
            inner.lineWidth = 0.9 * unit
            inner.stroke()
            let arm = 7.6 * unit
            let plus = NSBezierPath()
            plus.move(to: CGPoint(x: centre.x - arm, y: centre.y))
            plus.line(to: CGPoint(x: centre.x + arm, y: centre.y))
            plus.move(to: CGPoint(x: centre.x, y: centre.y - arm))
            plus.line(to: CGPoint(x: centre.x, y: centre.y + arm))
            plus.lineWidth = 1.65 * unit
            plus.lineCapStyle = .round
            plusColor.setStroke()
            plus.stroke()
            return true
        }
    }
}
