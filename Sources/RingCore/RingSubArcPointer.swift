import CoreGraphics
import Foundation

public enum RingSubArcZone: Equatable, Sendable {
    case centerDeadZone
    case mainRing
    case outerArc
}

public struct RingSubArcState: Equatable, Sendable {
    public var expandedFolderSlot: Int?
    public var pendingFolderSlot: Int?
    public var geometry: RingSubArcGeometry?
    public var focusedItemIndex: Int?
    public var isCursorInOuterBand: Bool
    public var anchorDistance: CGFloat?
    public var suppressedFolderSlot: Int?
    public var suppressedCollapseDistance: CGFloat?

    public init(expandedFolderSlot: Int? = nil,
                pendingFolderSlot: Int? = nil,
                geometry: RingSubArcGeometry? = nil,
                focusedItemIndex: Int? = nil,
                isCursorInOuterBand: Bool = false,
                anchorDistance: CGFloat? = nil,
                suppressedFolderSlot: Int? = nil,
                suppressedCollapseDistance: CGFloat? = nil) {
        self.expandedFolderSlot = expandedFolderSlot
        self.pendingFolderSlot = pendingFolderSlot
        self.geometry = geometry
        self.focusedItemIndex = focusedItemIndex
        self.isCursorInOuterBand = isCursorInOuterBand
        self.anchorDistance = anchorDistance
        self.suppressedFolderSlot = suppressedFolderSlot
        self.suppressedCollapseDistance = suppressedCollapseDistance
    }

    public static let collapsed = RingSubArcState()

    public mutating func collapse() {
        expandedFolderSlot = nil
        pendingFolderSlot = nil
        geometry = nil
        focusedItemIndex = nil
        isCursorInOuterBand = false
        anchorDistance = nil
        suppressedFolderSlot = nil
        suppressedCollapseDistance = nil
    }

    public mutating func collapseInward(folderSlot: Int, collapseDistance: CGFloat) {
        expandedFolderSlot = nil
        pendingFolderSlot = nil
        geometry = nil
        focusedItemIndex = nil
        isCursorInOuterBand = false
        anchorDistance = nil
        suppressedFolderSlot = folderSlot
        suppressedCollapseDistance = collapseDistance
    }
}

public enum RingSubArcReleaseAction: Equatable, Sendable {
    case cancel
    case launchMainSlot(Int)
    case launchSubArcItem(folderSlot: Int, itemIndex: Int)
}

public struct RingSubArcStepResult: Equatable, Sendable {
    public let state: RingSubArcState
    public let mainSlotIndex: Int?
    public let zone: RingSubArcZone
    public let shouldScheduleDebounceForSlot: Int?
    public let shouldCancelPendingDebounce: Bool

    public init(state: RingSubArcState,
                mainSlotIndex: Int?,
                zone: RingSubArcZone,
                shouldScheduleDebounceForSlot: Int?,
                shouldCancelPendingDebounce: Bool) {
        self.state = state
        self.mainSlotIndex = mainSlotIndex
        self.zone = zone
        self.shouldScheduleDebounceForSlot = shouldScheduleDebounceForSlot
        self.shouldCancelPendingDebounce = shouldCancelPendingDebounce
    }
}

public enum RingSubArcPointer {
    public static let antiSweepDebounceDuration: TimeInterval = 0.040
    public static let outerBandEnterPadding: CGFloat = 4
    public static let outerBandExitPadding: CGFloat = 4
    public static let forgivingMarginDegrees: CGFloat = 18
    public static let relativeOutwardPushThreshold: CGFloat = 18
    public static let relativeInwardCollapseThreshold: CGFloat = 18

    /// Evaluates one pointer update using relative radial push/pull thresholds anchored at `d_open`:
    /// 1) Center dead zone (`d <= holeRadius * unit`) -> collapses sub-arc and clears suppression.
    /// 2) When expanded: handles outer-arc focus, `d <= max(exitThreshold, d_open - 18)` inward collapse,
    ///    and lateral main-slot switching.
    /// 3) When collapsed: any `d > deadZoneRadius` on a non-suppressed non-empty folder requests 40ms debounce.
    public static func step(state: RingSubArcState,
                            cursor: CGPoint,
                            ringCenter: CGPoint,
                            unit: CGFloat,
                            slots: [Slot],
                            visibleSlotCount: Int) -> RingSubArcStepResult {
        let dx = cursor.x - ringCenter.x
        let dy = cursor.y - ringCenter.y
        let distance = hypot(dx, dy)

        let deadZoneRadius = RingPresentation.holeRadius * unit
        if distance <= deadZoneRadius {
            var nextState = state
            let cancelled = state.pendingFolderSlot != nil
            nextState.collapse()
            return RingSubArcStepResult(state: nextState,
                                        mainSlotIndex: nil,
                                        zone: .centerDeadZone,
                                        shouldScheduleDebounceForSlot: nil,
                                        shouldCancelPendingDebounce: cancelled)
        }

        let slotIndex = mainSlotIndex(dx: dx, dy: dy, slotCount: visibleSlotCount)
        let enterThreshold = (RingPresentation.outerRadius + outerBandEnterPadding) * unit
        let exitThreshold = (RingPresentation.outerRadius - outerBandExitPadding) * unit

        if let folderSlot = state.expandedFolderSlot,
           let geometry = state.geometry {
            let dOpen = state.anchorDistance ?? 0

            if state.isCursorInOuterBand {
                let outerCollapseThreshold = max(exitThreshold, dOpen - relativeInwardCollapseThreshold)
                if distance <= outerCollapseThreshold {
                    let cancelled = state.pendingFolderSlot != nil
                    if slotIndex == folderSlot {
                        var nextState = state
                        nextState.collapseInward(folderSlot: folderSlot, collapseDistance: distance)
                        return RingSubArcStepResult(state: nextState,
                                                    mainSlotIndex: folderSlot,
                                                    zone: .mainRing,
                                                    shouldScheduleDebounceForSlot: nil,
                                                    shouldCancelPendingDebounce: cancelled)
                    }
                    return handleCollapsedMainRing(state: .collapsed,
                                                  slotIndex: slotIndex,
                                                  distance: distance,
                                                  slots: slots,
                                                  priorPending: state.pendingFolderSlot)
                }

                let cursorAngle = atan2(dy, dx)
                let toleranceRadians = geometry.halfSpanRadians + (forgivingMarginDegrees * .pi / 180)
                let angularOffset = abs(RingSubArcLayout.shortestSignedAngle(from: geometry.arcCenterAngleRadians,
                                                                             to: cursorAngle))
                if angularOffset <= toleranceRadians, !geometry.items.isEmpty {
                    let itemIndex = nearestItemIndex(angleRadians: cursorAngle, geometry: geometry)
                    var nextState = state
                    nextState.isCursorInOuterBand = true
                    nextState.focusedItemIndex = itemIndex
                    let cancelled = nextState.pendingFolderSlot != nil
                    nextState.pendingFolderSlot = nil
                    return RingSubArcStepResult(state: nextState,
                                                mainSlotIndex: folderSlot,
                                                zone: .outerArc,
                                                shouldScheduleDebounceForSlot: nil,
                                                shouldCancelPendingDebounce: cancelled)
                }

                let cancelled = state.pendingFolderSlot != nil
                return RingSubArcStepResult(state: .collapsed,
                                            mainSlotIndex: slotIndex,
                                            zone: .mainRing,
                                            shouldScheduleDebounceForSlot: nil,
                                            shouldCancelPendingDebounce: cancelled)
            }

            // Expanded, awaiting outward push (isCursorInOuterBand == false).
            let waitingCollapseThreshold = max(deadZoneRadius, dOpen - relativeInwardCollapseThreshold)
            if distance < waitingCollapseThreshold {
                if slotIndex == folderSlot {
                    var nextState = state
                    nextState.collapseInward(folderSlot: folderSlot, collapseDistance: distance)
                    return RingSubArcStepResult(state: nextState,
                                                mainSlotIndex: folderSlot,
                                                zone: .mainRing,
                                                shouldScheduleDebounceForSlot: nil,
                                                shouldCancelPendingDebounce: state.pendingFolderSlot != nil)
                }
                return handleCollapsedMainRing(state: .collapsed,
                                              slotIndex: slotIndex,
                                              distance: distance,
                                              slots: slots,
                                              priorPending: state.pendingFolderSlot)
            }

            let effectiveEnterOuter = max(enterThreshold, dOpen + relativeOutwardPushThreshold)
            if distance > effectiveEnterOuter {
                let cursorAngle = atan2(dy, dx)
                let toleranceRadians = geometry.halfSpanRadians + (forgivingMarginDegrees * .pi / 180)
                let angularOffset = abs(RingSubArcLayout.shortestSignedAngle(from: geometry.arcCenterAngleRadians,
                                                                             to: cursorAngle))
                if angularOffset <= toleranceRadians, !geometry.items.isEmpty {
                    let itemIndex = nearestItemIndex(angleRadians: cursorAngle, geometry: geometry)
                    var nextState = state
                    nextState.isCursorInOuterBand = true
                    nextState.focusedItemIndex = itemIndex
                    let cancelled = nextState.pendingFolderSlot != nil
                    nextState.pendingFolderSlot = nil
                    return RingSubArcStepResult(state: nextState,
                                                mainSlotIndex: folderSlot,
                                                zone: .outerArc,
                                                shouldScheduleDebounceForSlot: nil,
                                                shouldCancelPendingDebounce: cancelled)
                }

                let cancelled = state.pendingFolderSlot != nil
                return RingSubArcStepResult(state: .collapsed,
                                            mainSlotIndex: slotIndex,
                                            zone: .mainRing,
                                            shouldScheduleDebounceForSlot: nil,
                                            shouldCancelPendingDebounce: cancelled)
            }

            if slotIndex == folderSlot {
                var nextState = state
                nextState.isCursorInOuterBand = false
                nextState.focusedItemIndex = nil
                let cancelled = nextState.pendingFolderSlot != nil
                nextState.pendingFolderSlot = nil
                return RingSubArcStepResult(state: nextState,
                                            mainSlotIndex: folderSlot,
                                            zone: .mainRing,
                                            shouldScheduleDebounceForSlot: nil,
                                            shouldCancelPendingDebounce: cancelled)
            }

            // Lateral slide to another slot collapses the waiting sub-arc immediately.
            return handleCollapsedMainRing(state: .collapsed,
                                          slotIndex: slotIndex,
                                          distance: distance,
                                          slots: slots,
                                          priorPending: state.pendingFolderSlot)
        }

        return handleCollapsedMainRing(state: state,
                                      slotIndex: slotIndex,
                                      distance: distance,
                                      slots: slots,
                                      priorPending: state.pendingFolderSlot)
    }

    /// Commits a pending 40ms folder debounce expansion if `state.pendingFolderSlot == expectedFolderSlot`.
    public static func expandPendingFolder(state: RingSubArcState,
                                           expectedFolderSlot: Int,
                                           ringCenter: CGPoint,
                                           unit: CGFloat,
                                           slots: [Slot],
                                           visibleSlotCount: Int,
                                           visibleFrame: CGRect?,
                                           cursor: CGPoint? = nil) -> RingSubArcState {
        guard state.pendingFolderSlot == expectedFolderSlot,
              expectedFolderSlot >= 0,
              expectedFolderSlot < visibleSlotCount,
              slots.indices.contains(expectedFolderSlot),
              case .folder(let folder)? = slots[expectedFolderSlot].action,
              !folder.items.isEmpty,
              let geometry = RingSubArcLayout.computeLayout(ringCenter: ringCenter,
                                                            unit: unit,
                                                            parentSlotIndex: expectedFolderSlot,
                                                            visibleSlotCount: visibleSlotCount,
                                                            itemCount: folder.items.count,
                                                            visibleFrame: visibleFrame) else {
            return state
        }

        var nextState = state
        nextState.pendingFolderSlot = nil
        nextState.expandedFolderSlot = expectedFolderSlot
        nextState.geometry = geometry
        nextState.focusedItemIndex = nil
        nextState.isCursorInOuterBand = false
        nextState.suppressedFolderSlot = nil
        nextState.suppressedCollapseDistance = nil

        guard let cursor else {
            return nextState
        }

        let dx = cursor.x - ringCenter.x
        let dy = cursor.y - ringCenter.y
        let distance = hypot(dx, dy)
        nextState.anchorDistance = distance

        if distance > RingPresentation.holeRadius * unit,
           let visibleFrame,
           remainingOutwardRoom(from: cursor, ringCenter: ringCenter, in: visibleFrame) < relativeOutwardPushThreshold {
            let cursorAngle = atan2(dy, dx)
            let toleranceRadians = geometry.halfSpanRadians + (forgivingMarginDegrees * .pi / 180)
            let angularOffset = abs(RingSubArcLayout.shortestSignedAngle(from: geometry.arcCenterAngleRadians,
                                                                         to: cursorAngle))
            if angularOffset <= toleranceRadians, !geometry.items.isEmpty {
                nextState.isCursorInOuterBand = true
                nextState.focusedItemIndex = nearestItemIndex(angleRadians: cursorAngle, geometry: geometry)
                return nextState
            }
        }

        return step(state: nextState,
                    cursor: cursor,
                    ringCenter: ringCenter,
                    unit: unit,
                    slots: slots,
                    visibleSlotCount: visibleSlotCount).state
    }

    /// Computes remaining radial distance along the outward unit vector from `cursor` to the edge
    /// of `visibleFrame`. Returns `0` when `cursor` is outside `visibleFrame` or has zero radius.
    public static func remainingOutwardRoom(from cursor: CGPoint,
                                            ringCenter: CGPoint,
                                            in visibleFrame: CGRect) -> CGFloat {
        guard cursor.x >= visibleFrame.minX,
              cursor.x <= visibleFrame.maxX,
              cursor.y >= visibleFrame.minY,
              cursor.y <= visibleFrame.maxY else {
            return 0
        }
        let dx = cursor.x - ringCenter.x
        let dy = cursor.y - ringCenter.y
        let distance = hypot(dx, dy)
        guard distance > 0 else { return 0 }

        let ux = dx / distance
        let uy = dy / distance
        var maxT = CGFloat.greatestFiniteMagnitude

        if ux > 1e-9 {
            maxT = min(maxT, (visibleFrame.maxX - cursor.x) / ux)
        } else if ux < -1e-9 {
            maxT = min(maxT, (visibleFrame.minX - cursor.x) / ux)
        }

        if uy > 1e-9 {
            maxT = min(maxT, (visibleFrame.maxY - cursor.y) / uy)
        } else if uy < -1e-9 {
            maxT = min(maxT, (visibleFrame.minY - cursor.y) / uy)
        }

        return max(0, maxT)
    }

    /// Resolves the final click or release action given the latest pointer location.
    public static func releaseAction(state: RingSubArcState,
                                     cursor: CGPoint,
                                     ringCenter: CGPoint,
                                     unit: CGFloat,
                                     slots: [Slot],
                                     visibleSlotCount: Int) -> RingSubArcReleaseAction {
        let evaluated = step(state: state,
                             cursor: cursor,
                             ringCenter: ringCenter,
                             unit: unit,
                             slots: slots,
                             visibleSlotCount: visibleSlotCount)

        if evaluated.zone == .outerArc,
           let folderSlot = evaluated.state.expandedFolderSlot,
           let itemIndex = evaluated.state.focusedItemIndex,
           slots.indices.contains(folderSlot),
           case .folder(let folder)? = slots[folderSlot].action,
           folder.items.indices.contains(itemIndex) {
            return .launchSubArcItem(folderSlot: folderSlot, itemIndex: itemIndex)
        }

        guard evaluated.zone == .mainRing,
              let slotIndex = evaluated.mainSlotIndex,
              slots.indices.contains(slotIndex),
              let action = slots[slotIndex].action else {
            return .cancel
        }

        if case .folder = action {
            return .cancel
        }
        return .launchMainSlot(slotIndex)
    }

    public static func nearestItemIndex(angleRadians: CGFloat,
                                        geometry: RingSubArcGeometry) -> Int {
        var bestIndex = 0
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for item in geometry.items {
            let diff = abs(RingSubArcLayout.shortestSignedAngle(from: angleRadians,
                                                                to: item.angleRadians))
            if diff < bestDistance {
                bestDistance = diff
                bestIndex = item.index
            }
        }
        return bestIndex
    }

    public static func mainSlotIndex(dx: CGFloat, dy: CGFloat, slotCount: Int) -> Int? {
        guard slotCount > 0 else { return nil }
        let step = 2 * .pi / CGFloat(slotCount)
        let raw = (.pi / 2 - atan2(dy, dx)).truncatingRemainder(dividingBy: 2 * .pi)
        let normalized = raw >= 0 ? raw : raw + 2 * .pi
        return Int(((normalized + step / 2) / step).rounded(.down)) % slotCount
    }

    private static func handleCollapsedMainRing(state: RingSubArcState,
                                                slotIndex: Int?,
                                                distance: CGFloat,
                                                slots: [Slot],
                                                priorPending: Int?) -> RingSubArcStepResult {
        var nextState = state
        nextState.expandedFolderSlot = nil
        nextState.geometry = nil
        nextState.isCursorInOuterBand = false
        nextState.focusedItemIndex = nil
        nextState.anchorDistance = nil

        guard let slotIndex,
              slots.indices.contains(slotIndex),
              case .folder(let folder)? = slots[slotIndex].action,
              !folder.items.isEmpty else {
            nextState.collapse()
            return RingSubArcStepResult(state: nextState,
                                        mainSlotIndex: slotIndex,
                                        zone: .mainRing,
                                        shouldScheduleDebounceForSlot: nil,
                                        shouldCancelPendingDebounce: priorPending != nil)
        }

        if nextState.suppressedFolderSlot != slotIndex {
            nextState.suppressedFolderSlot = nil
            nextState.suppressedCollapseDistance = nil
        }

        if nextState.suppressedFolderSlot == slotIndex {
            let collapseDist = nextState.suppressedCollapseDistance ?? distance
            if distance >= collapseDist + relativeOutwardPushThreshold {
                nextState.suppressedFolderSlot = nil
                nextState.suppressedCollapseDistance = nil
            } else {
                nextState.suppressedCollapseDistance = min(collapseDist, distance)
                nextState.pendingFolderSlot = nil
                return RingSubArcStepResult(state: nextState,
                                            mainSlotIndex: slotIndex,
                                            zone: .mainRing,
                                            shouldScheduleDebounceForSlot: nil,
                                            shouldCancelPendingDebounce: priorPending != nil)
            }
        }

        if nextState.pendingFolderSlot == slotIndex {
            return RingSubArcStepResult(state: nextState,
                                        mainSlotIndex: slotIndex,
                                        zone: .mainRing,
                                        shouldScheduleDebounceForSlot: nil,
                                        shouldCancelPendingDebounce: false)
        } else {
            nextState.pendingFolderSlot = slotIndex
            return RingSubArcStepResult(state: nextState,
                                        mainSlotIndex: slotIndex,
                                        zone: .mainRing,
                                        shouldScheduleDebounceForSlot: slotIndex,
                                        shouldCancelPendingDebounce: priorPending != nil)
        }
    }
}
