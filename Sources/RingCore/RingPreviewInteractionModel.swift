import CoreGraphics

/// Geometric calculations for the settings ring preview.
public enum RingPreviewLayoutHelper {
    /// Returns a downward drop-shadow offset in the target view's coordinate system.
    /// AppKit unflipped (`isFlipped == false`, y-up) uses negative y to cast downward;
    /// flipped (`isFlipped == true`, y-down) uses positive y to cast downward.
    public static func downwardShadowOffset(verticalDistance: CGFloat = 14.0, isFlipped: Bool) -> CGSize {
        CGSize(width: 0, height: isFlipped ? verticalDistance : -verticalDistance)
    }

    /// Returns true only when slot layers actually need to be rebuilt due to slot content,
    /// layout bounds, or backing scale changes (avoiding redundant teardown during animation).
    public static func shouldRebuildSlotLayers(previousSlots: [Slot]?,
                                               currentSlots: [Slot],
                                               previousSize: CGSize?,
                                               currentSize: CGSize,
                                               previousScale: CGFloat?,
                                               currentScale: CGFloat) -> Bool {
        guard let previousSlots, let previousSize, let previousScale else {
            return true
        }
        return previousSlots != currentSlots || previousSize != currentSize || previousScale != currentScale
    }
}

/// Swaps or moves applications between preview slots in a configuration directly.
public enum RingPreviewSlotSwap {
    /// Swaps or moves slots[sourceIndex].app and slots[destinationIndex].app.
    /// - If destination is occupied, swaps both applications.
    /// - If destination is empty, moves the source application to destination, leaving source empty (app = nil).
    /// Preserves slot UUIDs and all other slots (visible and hidden).
    /// If source is empty, out of visible bounds, or same index, returns configuration unchanged.
    public static func swap(in config: LauncherConfiguration,
                            source sourceIndex: Int,
                            destination destIndex: Int) -> LauncherConfiguration {
        let normalized = config.normalized()
        var slots = normalized.slots
        let visibleCount = normalized.visibleSlotCount

        guard sourceIndex != destIndex,
              sourceIndex >= 0, sourceIndex < visibleCount,
              destIndex >= 0, destIndex < visibleCount,
              slots.indices.contains(sourceIndex),
              slots.indices.contains(destIndex) else {
            return normalized
        }

        // Source must be occupied
        guard let sourceAction = slots[sourceIndex].action else {
            return normalized
        }

        let destAction = slots[destIndex].action
        slots[sourceIndex].action = destAction
        slots[destIndex].action = sourceAction

        var copy = normalized
        copy.slots = slots
        return copy
    }
}
