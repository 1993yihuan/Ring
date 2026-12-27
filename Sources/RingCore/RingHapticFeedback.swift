import Foundation

/// Performs level-change tactile selection feedback when the pointer enters a newly highlighted
/// configured main-ring slot or outer-arc folder child item.
public protocol RingHapticFeedbackPerforming {
    func performSelectionFeedback()
}

public enum RingHapticTarget: Equatable, Sendable {
    case mainSlot(Int)
    case subArcItem(folderSlot: Int, itemIndex: Int)
}

/// Pure state machine tracking the active main-ring slot or outer-arc child item highlighted by pointer movement.
///
/// Feedback fires only when the ring is visible, the feature is enabled, and pointer movement
/// enters a configured slot or outer-arc child item different from the previously highlighted target.
public struct RingHapticFeedbackState: Equatable, Sendable {
    public private(set) var highlightedConfiguredSlot: Int?
    public private(set) var highlightedTarget: RingHapticTarget?

    public init(highlightedConfiguredSlot: Int? = nil) {
        self.highlightedConfiguredSlot = highlightedConfiguredSlot
        self.highlightedTarget = highlightedConfiguredSlot.map { .mainSlot($0) }
    }

    public mutating func reset() {
        highlightedConfiguredSlot = nil
        highlightedTarget = nil
    }

    /// Updates tracked haptic target when pointer movement navigates between main-ring slots and
    /// expanded concentric outer-arc items.
    @discardableResult
    public mutating func handleSubArcPointerUpdate(target: RingHapticTarget?,
                                                   slots: [Slot],
                                                   isRingVisible: Bool,
                                                   isEnabled: Bool,
                                                   browserTabs: [Int: BrowserTabSnapshot] = [:]) -> Bool {
        let validatedTarget: RingHapticTarget?
        switch target {
        case .mainSlot(let slot):
            if slots.indices.contains(slot), slots[slot].isFilled {
                validatedTarget = .mainSlot(slot)
            } else {
                validatedTarget = nil
            }
        case .subArcItem(let folderSlot, let itemIndex):
            if RingSubArcPointer.expandableItemCount(slotIndex: folderSlot,
                                                     slots: slots,
                                                     browserTabs: browserTabs).map({ itemIndex >= 0 && itemIndex < $0 }) == true {
                validatedTarget = .subArcItem(folderSlot: folderSlot, itemIndex: itemIndex)
            } else {
                validatedTarget = nil
            }
        case .none:
            validatedTarget = nil
        }
        return updateTarget(validatedTarget,
                            isRingVisible: isRingVisible,
                            isEnabled: isEnabled)
    }

    private mutating func updateTarget(_ target: RingHapticTarget?,
                                       isRingVisible: Bool,
                                       isEnabled: Bool) -> Bool {
        guard isRingVisible else {
            reset()
            return false
        }

        let previousTarget = highlightedTarget
        highlightedTarget = target
        if case .mainSlot(let slot) = target {
            highlightedConfiguredSlot = slot
        } else {
            highlightedConfiguredSlot = nil
        }

        guard isEnabled, let target else {
            return false
        }
        return target != previousTarget
    }
}
