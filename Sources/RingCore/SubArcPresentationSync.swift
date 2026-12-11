import CoreGraphics
import Foundation

/// Value-type signature of a single item rendered in the concentric outer-arc panel.
public struct SubArcPresentationItemSignature: Equatable, Sendable {
    public let displayName: String
    public let action: LeafSlotAction
    public let showsReturnIcon: Bool
    public let badge: SlotBadge?

    public init(displayName: String,
                action: LeafSlotAction,
                showsReturnIcon: Bool,
                badge: SlotBadge? = nil) {
        self.displayName = displayName
        self.action = action
        self.showsReturnIcon = showsReturnIcon
        self.badge = badge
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

/// Panel-local geometric signature for `RingSubArcView`, independent of absolute screen
/// coordinates (`ringCenter`, `panelOrigin`) so reopening the same folder at a different
/// screen position reuses cached sector paths, shadow casters, and pooled icon layers.
public struct SubArcLocalItemGeometrySignature: Equatable, Sendable {
    public let localCenterXSteps: Int64
    public let localCenterYSteps: Int64
    public let sectorStartAngleRadians: CGFloat
    public let sectorEndAngleRadians: CGFloat

    public init(item: RingSubArcItemGeometry, panelOrigin: CGPoint) {
        self.localCenterXSteps = Int64(((item.center.x - panelOrigin.x) * 10_000).rounded())
        self.localCenterYSteps = Int64(((item.center.y - panelOrigin.y) * 10_000).rounded())
        self.sectorStartAngleRadians = item.sectorStartAngleRadians
        self.sectorEndAngleRadians = item.sectorEndAngleRadians
    }
}

public struct SubArcLocalGeometrySignature: Equatable, Sendable {
    public let boundsSize: CGSize
    public let scale: CGFloat
    public let isDark: Bool
    public let localCenterXSteps: Int64
    public let localCenterYSteps: Int64
    public let unit: CGFloat
    public let arcCenterAngleRadians: CGFloat
    public let halfSpanRadians: CGFloat
    public let innerRadius: CGFloat
    public let iconRadius: CGFloat
    public let outerRadius: CGFloat
    public let childIconSize: CGFloat
    public let cornerRadius: CGFloat
    public let items: [SubArcLocalItemGeometrySignature]

    public init(geometry: RingSubArcGeometry,
                panelOrigin: CGPoint,
                boundsSize: CGSize,
                scale: CGFloat,
                isDark: Bool = false) {
        self.boundsSize = boundsSize
        self.scale = scale
        self.isDark = isDark
        self.localCenterXSteps = Int64(((geometry.ringCenter.x - panelOrigin.x) * 10_000).rounded())
        self.localCenterYSteps = Int64(((geometry.ringCenter.y - panelOrigin.y) * 10_000).rounded())
        self.unit = geometry.unit
        self.arcCenterAngleRadians = geometry.arcCenterAngleRadians
        self.halfSpanRadians = geometry.halfSpanRadians
        self.innerRadius = geometry.innerRadius
        self.iconRadius = geometry.iconRadius
        self.outerRadius = geometry.outerRadius
        self.childIconSize = geometry.childIconSize
        self.cornerRadius = geometry.cornerRadius
        self.items = geometry.items.map { SubArcLocalItemGeometrySignature(item: $0, panelOrigin: panelOrigin) }
    }
}

/// Pure deduplication planner for `AppCoordinator.syncSubArcPanelPresentation`.
public enum SubArcPresentationSync {
    /// O(1) gate for the 120Hz pointer-move hot path: when the expanded folder, its computed
    /// geometry, and return-target inputs have not changed, callers can update `focusedItemIndex`
    /// directly without allocating `returnTargets`, item signature arrays, or snapshots.
    public static func canFastUpdateFocus(
        isRingVisible: Bool,
        wasExpanded: Bool,
        isPanelVisible: Bool,
        previousSnapshot: SubArcPresentationSnapshot?,
        expandedFolderSlot: Int?,
        geometry: RingSubArcGeometry?,
        cachedFolder: SlotFolder?,
        currentFolder: SlotFolder?,
        cachedReturnToPreviousEnabled: Bool,
        currentReturnToPreviousEnabled: Bool,
        cachedFrontmostIdentity: RunningAppIdentity?,
        currentFrontmostIdentity: RunningAppIdentity?,
        cachedShowAppBadges: Bool = true,
        currentShowAppBadges: Bool = true,
        cachedBadgeSnapshot: SlotBadgeSnapshot = .empty,
        currentBadgeSnapshot: SlotBadgeSnapshot = .empty
    ) -> Bool {
        guard isRingVisible,
              wasExpanded,
              isPanelVisible,
              let previousSnapshot,
              let expandedFolderSlot,
              let geometry,
              let cachedFolder,
              let currentFolder,
              !currentFolder.items.isEmpty,
              previousSnapshot.folderSlot == expandedFolderSlot,
              previousSnapshot.geometry == geometry,
              cachedFolder == currentFolder,
              cachedReturnToPreviousEnabled == currentReturnToPreviousEnabled,
              cachedFrontmostIdentity == currentFrontmostIdentity,
              cachedShowAppBadges == currentShowAppBadges,
              cachedBadgeSnapshot == currentBadgeSnapshot else {
            return false
        }
        return true
    }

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
