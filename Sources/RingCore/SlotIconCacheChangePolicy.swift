import Foundation

/// Result of comparing two configurations to decide what icon cache work is needed.
public struct SlotIconCacheUpdatePlan: Sendable, Equatable {
    public let shouldInvalidateAll: Bool
    public let slotsToPrewarm: [Slot]

    public init(shouldInvalidateAll: Bool, slotsToPrewarm: [Slot]) {
        self.shouldInvalidateAll = shouldInvalidateAll
        self.slotsToPrewarm = slotsToPrewarm
    }

    public var needsPrewarm: Bool {
        !slotsToPrewarm.isEmpty
    }
}

/// Determines the minimal icon cache action on configuration updates.
/// Non-slot toggles (haptics, center label, menu bar icon, entrance duration, etc.)
/// neither invalidate caches nor re-prewarm; slot updates prewarm only changed slots.
public enum SlotIconCacheChangePolicy {
    public static func plan(previous: LauncherConfiguration, next: LauncherConfiguration) -> SlotIconCacheUpdatePlan {
        let prevVisible = previous.normalized().visibleSlots
        let nextVisible = next.normalized().visibleSlots
        let prevActionsByID = Dictionary(
            prevVisible.compactMap { slot in slot.action.map { (slot.id, $0) } },
            uniquingKeysWith: { _, latest in latest }
        )

        var changedSlots: [Slot] = []
        for slot in nextVisible {
            guard let nextAction = slot.action else { continue }
            if prevActionsByID[slot.id] != nextAction {
                changedSlots.append(slot)
            }
        }
        return SlotIconCacheUpdatePlan(shouldInvalidateAll: false, slotsToPrewarm: changedSlots)
    }
}
