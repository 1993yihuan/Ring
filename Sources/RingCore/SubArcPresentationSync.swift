import CoreGraphics
import Foundation

/// Value-type signature of a single item rendered in the concentric outer-arc panel.
public struct SubArcPresentationItemSignature: Equatable, Sendable {
    public let displayName: String
    public let action: LeafSlotAction
    public let showsReturnIcon: Bool

    public init(displayName: String, action: LeafSlotAction, showsReturnIcon: Bool) {
        self.displayName = displayName
        self.action = action
        self.showsReturnIcon = showsReturnIcon
    }
}

/// Snapshot of everything drawn inside the concentric outer-arc panel (excluding `focusedItemIndex`,
/// which is updated incrementally via `RingSubArcView.focusedItemIndex`).
public struct SubArcPresentationSnapshot: Equatable, Sendable {
    public let folderSlot: Int
    public let geometry: RingSubArcGeometry
    public let panelFrame: CGRect
    public let items: [SubArcPresentationItemSignature]

    public init(folderSlot: Int,
                geometry: RingSubArcGeometry,
                panelFrame: CGRect,
                items: [SubArcPresentationItemSignature]) {
        self.folderSlot = folderSlot
        self.geometry = geometry
        self.panelFrame = panelFrame
        self.items = items
    }
}

/// Decision produced for the 120Hz pointer-tracking path when syncing the outer-arc panel.
public enum SubArcPresentationSyncAction: Equatable, Sendable {
    case hide
    case updateFocusOnly(focusedItemIndex: Int?)
    case rebuild(snapshot: SubArcPresentationSnapshot, focusedItemIndex: Int?, playExpandAnimation: Bool)
}

/// Pure deduplication planner for `AppCoordinator.syncSubArcPanelPresentation`.
public enum SubArcPresentationSync {
    public static func plan(previousSnapshot: SubArcPresentationSnapshot?,
                            wasExpanded: Bool,
                            isPanelVisible: Bool,
                            nextSnapshot: SubArcPresentationSnapshot?,
                            focusedItemIndex: Int?) -> SubArcPresentationSyncAction {
        guard let nextSnapshot else {
            return .hide
        }
        if wasExpanded, isPanelVisible, previousSnapshot == nextSnapshot {
            return .updateFocusOnly(focusedItemIndex: focusedItemIndex)
        }
        return .rebuild(snapshot: nextSnapshot,
                        focusedItemIndex: focusedItemIndex,
                        playExpandAnimation: !wasExpanded || !isPanelVisible)
    }
}
