import CoreGraphics
import Foundation

/// What a left click or release would do at a point while the ring is up.
public enum RingPointerAction: Sendable, Equatable {
    /// Start the app in that slot.
    case launch(Int)
    /// Dismiss the ring; never starts anything (centre dead zone or empty slot).
    case cancel
    /// Not on the ring's screen: the click belongs to the global listener, not to us.
    case otherScreen
}

/// One decision carries both facts the UI needs: the highlighted direction and what a
/// click or release there really does. Outside the circular centre dead zone, every
/// angle maps continuously to a slot: configured slots launch, empty slots highlight as
/// "空位" and cancel.
public struct RingPointerDecision: Sendable, Equatable {
    /// Highlighted slot, or nil in the centre dead zone and off the ring's screen.
    public var slot: Int?
    public var action: RingPointerAction

    public init(slot: Int?, action: RingPointerAction) {
        self.slot = slot
        self.action = action
    }

    public var launches: Bool {
        if case .launch = action { return true }
        return false
    }
}

/// Which input surface may drive the ring's highlight.
public enum RingPointerSource: Sendable, Equatable {
    /// The overlay window that covers the ring's screen.
    case overlay
    /// The passive global move stream (crosses displays).
    case global
}

public enum RingPointerRouting {
    /// Exactly one source per mode: the overlay carries the menu entry's clicks, the global
    /// stream follows the held gesture across displays. Two streams carry coordinates from
    /// different moments, so accepting both would let an older one overwrite a newer
    /// highlight — the function being the same does not preserve event order.
    public static func source(for mode: RingInputMode) -> RingPointerSource {
        switch mode {
        case .angularClick: return .overlay
        case .holdToLaunch: return .global
        }
    }

    /// A move is applied only from the mode's own source while a ring is actually up.
    public static func acceptsMove(from source: RingPointerSource,
                                   mode: RingInputMode,
                                   ringVisible: Bool) -> Bool {
        guard ringVisible else { return false }
        return source == self.source(for: mode)
    }
}

public enum RingPointer {
    /// Screen-space centre of the drawn ring (AppKit screen coordinates, y up).
    public static func ringCenter(of geometry: RingGeometry) -> CGPoint {
        CGPoint(x: geometry.panelFrame.midX, y: geometry.panelFrame.midY)
    }

    /// Angle in degrees mapped onto a slot. Separate from the point helper so the
    /// boundary rule is decided and tested on exact angles instead of on trig rounding.
    ///
    /// Slot 1 (index 0) is the top and the order runs clockwise, matching the settings
    /// preview and the drawn ring. Sectors are half-open: the boundary at ±22.5° belongs
    /// to the clockwise-later slot, so [centre-22.5°, centre+22.5°) is one slot.
    public static func slotIndex(degrees: Double, slotCount: Int) -> Int {
        let count = max(slotCount, 1)
        let step = 360.0 / Double(count)
        var normalized = degrees.truncatingRemainder(dividingBy: 360)
        if normalized < 0 { normalized += 360 }
        let shifted = (normalized + step / 2).truncatingRemainder(dividingBy: 360)
        return Int(shifted / step) % count
    }

    /// Clockwise degrees from the top, in AppKit screen coordinates (y up).
    public static func degrees(from center: CGPoint, to point: CGPoint) -> Double {
        var degrees = atan2(Double(point.x - center.x), Double(point.y - center.y)) * 180 / .pi
        if degrees < 0 { degrees += 360 }
        return degrees
    }

    public static func slot(at point: CGPoint, center: CGPoint, slotCount: Int) -> Int {
        slotIndex(degrees: degrees(from: center, to: point), slotCount: slotCount)
    }

    /// Circular centre dead zone matching the visual hole (`RingPresentation.innerRadius`).
    /// Checked before any angle calculation to avoid `atan2(0, 0)` and keep icons untouched.
    public static func isInsideCenterDeadZone(_ point: CGPoint, geometry: RingGeometry) -> Bool {
        let local = geometry.pointInPanel(point)
        let plate = geometry.plateRect
        let dx = local.x - plate.midX
        let dy = local.y - plate.midY
        let innerRadius = RingPresentation.innerRadius(plateRect: plate)
        return dx * dx + dy * dy <= innerRadius * innerRadius
    }

    /// Two-stage stateless selection across 360° outside the circular centre dead zone:
    ///
    /// 1. Inside the circular centre dead zone (`isInsideCenterDeadZone`): nothing is selected
    ///    and release/click cancels.
    /// 2. Everywhere outside the centre dead zone (on the band, on icons, in gaps between
    ///    icons, outside the ring, or on another display): the angle around the ring centre
    ///    assigns one of the `N` sectors continuously; configured slots launch, empty slots
    ///    keep their sector highlight and cancel.
    public static func holdSelection(_ point: CGPoint,
                                     geometry: RingGeometry,
                                     filled: [Bool]) -> RingPointerDecision {
        guard !filled.isEmpty,
              !isInsideCenterDeadZone(point, geometry: geometry) else {
            return RingPointerDecision(slot: nil, action: .cancel)
        }
        let slot = RingPointer.slot(at: point, center: ringCenter(of: geometry), slotCount: filled.count)
        guard filled.indices.contains(slot) else { return RingPointerDecision(slot: nil, action: .cancel) }
        return RingPointerDecision(slot: slot, action: filled[slot] ? .launch(slot) : .cancel)
    }

    /// Click selection while the hold gesture is open: delegates strictly to `holdSelection`
    /// so left-clicking matches hover highlighting and key-release selection ("what you see
    /// is what you get") across the entire 360° ring, outer sectors, center dead zone, and empty slots.
    public static func holdClickSelection(_ point: CGPoint,
                                          geometry: RingGeometry,
                                          filled: [Bool]) -> RingPointerDecision {
        holdSelection(point, geometry: geometry, filled: filled)
    }

    /// The single boundary definition for "is this point part of the ring we drew".
    /// The plate is drawn as a circle (an oval inside `plateRect`), so the test is radial:
    /// `plateRect` is only its bounding square, and that square's corners are outside the
    /// ring.
    public static func isInsideDrawnRing(_ point: CGPoint, geometry: RingGeometry) -> Bool {
        let local = geometry.pointInPanel(point)
        let plate = geometry.plateRect
        let dx = local.x - plate.midX
        let dy = local.y - plate.midY
        return (dx * dx + dy * dy).squareRoot() <= plate.width / 2
    }

    /// Screen-scoped selection for `.angularClick`: off-screen points belong to `.otherScreen`,
    /// while on-screen points use the same circular centre dead zone and seamless 360° angular
    /// rule as `holdSelection`.
    public static func decide(_ point: CGPoint,
                              activeScreenFrame: CGRect,
                              geometry: RingGeometry,
                              filled: [Bool]) -> RingPointerDecision {
        // Half-open, the same test the screens use, so a point on the shared edge of two
        // screens belongs to exactly one of them.
        guard !filled.isEmpty, RingLayout.frameContains(activeScreenFrame, point) else {
            return RingPointerDecision(slot: nil, action: .otherScreen)
        }
        return holdSelection(point, geometry: geometry, filled: filled)
    }

    /// Computes the pointer decision for the active input mode, including initial open-time
    /// sampling so edge-clamped openings highlight consistently with an immediate release.
    public static func decision(at point: CGPoint,
                                mode: RingInputMode,
                                activeScreenFrame: CGRect?,
                                geometry: RingGeometry,
                                filled: [Bool]) -> RingPointerDecision? {
        switch mode {
        case .holdToLaunch:
            return holdSelection(point, geometry: geometry, filled: filled)
        case .angularClick:
            guard let activeScreenFrame else { return nil }
            return decide(point, activeScreenFrame: activeScreenFrame, geometry: geometry, filled: filled)
        }
    }
}
