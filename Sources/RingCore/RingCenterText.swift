import Foundation

/// Which entry opened the ring. Both share geometry and highlight, but a click and a
/// release mean different things, and the centre has to say which one is in effect.
public enum RingInputMode: Sendable, Equatable {
    /// Menu / manual entry: move the pointer, click to launch.
    case angularClick
    /// Option gesture: hold the second press, release to launch what is highlighted.
    case holdToLaunch
}

/// What the pointer is on, reduced to the three cases the ring centre can say
/// something true about.
public enum RingHover: Sendable, Equatable {
    case none
    case emptySlot
    case slot(String)
}

/// What the middle of the ring says, if anything.
public struct RingCenterText: Sendable, Equatable {
    public var title: String?
    public var action: String?

    public init(title: String?, action: String?) {
        self.title = title
        self.action = action
    }
}

public enum RingCenter {
    /// Maps the hovered slot onto the centre text. An empty slot must not borrow a
    /// neighbour's name, and a slot without a name is not something to launch.
    public static func hover(index: Int?,
                             names: [String],
                             hoverNames: [String?]? = nil,
                             filled: [Bool]) -> RingHover {
        guard let index, names.indices.contains(index), filled.indices.contains(index) else {
            return .none
        }
        guard filled[index] else { return .emptySlot }
        let preferred = hoverNames.flatMap { $0.indices.contains(index) ? $0[index] : nil }
        let name = (preferred?.isEmpty == false) ? preferred! : names[index]
        return name.isEmpty ? .none : .slot(name)
    }

    /// The copy for a whole decision: one mapping from the slot to what the middle says, so
    /// the panel cannot invent a second interpretation of the same decision.
    public static func text(for decision: RingPointerDecision,
                            names: [String],
                            filled: [Bool],
                            showCenterLabel: Bool = true,
                            hoverNames: [String?]? = nil) -> RingCenterText {
        return text(for: hover(index: decision.slot, names: names, hoverNames: hoverNames, filled: filled),
                    showCenterLabel: showCenterLabel)
    }

    /// Mode-aware copy: the gesture entry has no click, so it must not promise one.
    /// When `showCenterLabel` is false, all center text is hidden regardless of mode or slot state.
    public static func text(for decision: RingPointerDecision,
                            names: [String],
                            filled: [Bool],
                            mode: RingInputMode,
                            showCenterLabel: Bool = true,
                            hoverNames: [String?]? = nil) -> RingCenterText {
        guard showCenterLabel else {
            return RingCenterText(title: nil, action: nil)
        }
        switch mode {
        case .angularClick:
            return text(for: decision,
                        names: names,
                        filled: filled,
                        showCenterLabel: showCenterLabel,
                        hoverNames: hoverNames)
        case .holdToLaunch:
            switch hover(index: decision.slot, names: names, hoverNames: hoverNames, filled: filled) {
            case .none:
                return RingCenterText(title: nil, action: nil)
            case .emptySlot:
                return RingCenterText(title: RingLocalization.text(.centerEmptyTitle), action: nil)
            case .slot(let name):
                return RingCenterText(title: name, action: nil)
            }
        }
    }

    /// When `showCenterLabel` is true, hovering a configured slot shows its display name and
    /// hovering an empty slot shows "空位" / "点击取消"; when false, all center text is hidden.
    public static func text(for hover: RingHover, showCenterLabel: Bool = true) -> RingCenterText {
        guard showCenterLabel else {
            return RingCenterText(title: nil, action: nil)
        }
        switch hover {
        case .none:
            return RingCenterText(title: nil, action: nil)
        case .emptySlot:
            return RingCenterText(
                title: RingLocalization.text(.centerEmptyTitle),
                action: RingLocalization.text(.centerEmptyAction)
            )
        case .slot(let name):
            return RingCenterText(title: name, action: nil)
        }
    }

    /// Copy shown in the ring center when hovering a folder slot in the main ring band.
    public static func folderText(name: String,
                                  itemCount: Int,
                                  showCenterLabel: Bool = true) -> RingCenterText {
        guard showCenterLabel else {
            return RingCenterText(title: nil, action: nil)
        }
        let resolvedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = resolvedName.isEmpty ? RingLocalization.text(.folderFallbackName) : resolvedName
        let subtitle = itemCount > 0
            ? RingLocalization.format(.centerFolderSubtitle, itemCount)
            : RingLocalization.text(.centerEmptyFolder)
        return RingCenterText(title: title, action: subtitle)
    }

    /// Copy shown in the ring center when hovering a browser slot whose second ring lists tabs.
    public static func browserTabText(name: String,
                                      tabCount: Int,
                                      showCenterLabel: Bool = true) -> RingCenterText {
        guard showCenterLabel else {
            return RingCenterText(title: nil, action: nil)
        }
        let resolvedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle = RingLocalization.format(.centerBrowserTabSubtitle, max(0, tabCount))
        return RingCenterText(title: resolvedName.isEmpty ? nil : resolvedName, action: subtitle)
    }

    /// Copy shown in the ring center when hovering a numbered tab slot on the second ring.
    /// Uses the real browser tab title when known, falling back to "Tab N".
    public static func browserTabItemText(tabNumber: Int,
                                          tabTitle: String? = nil,
                                          mode: RingInputMode,
                                          showCenterLabel: Bool = true) -> RingCenterText {
        guard showCenterLabel else {
            return RingCenterText(title: nil, action: nil)
        }
        let resolvedTitle = tabTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = resolvedTitle.isEmpty
            ? RingLocalization.format(.browserTabItemName, max(1, tabNumber))
            : resolvedTitle
        let actionCopy = mode == .holdToLaunch
            ? RingLocalization.text(.centerTabSwitchHold)
            : RingLocalization.text(.centerTabSwitchClick)
        return RingCenterText(title: title, action: actionCopy)
    }

    /// Copy shown in the ring center when hovering the final "New Tab" button of the tab ring.
    public static func browserNewTabItemText(mode: RingInputMode,
                                             showCenterLabel: Bool = true) -> RingCenterText {
        guard showCenterLabel else {
            return RingCenterText(title: nil, action: nil)
        }
        let actionCopy = mode == .holdToLaunch
            ? RingLocalization.text(.centerTabNewHold)
            : RingLocalization.text(.centerTabNewClick)
        return RingCenterText(title: RingLocalization.text(.browserNewTabItemName), action: actionCopy)
    }

    /// Copy shown in the ring center when hovering a focused child item in the outer sub-arc.
    public static func subArcItemText(name: String,
                                      mode: RingInputMode,
                                      showCenterLabel: Bool = true,
                                      hoverTitle: String? = nil) -> RingCenterText {
        guard showCenterLabel else {
            return RingCenterText(title: nil, action: nil)
        }
        let preferred = hoverTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = (preferred?.isEmpty == false) ? preferred! : name
        guard !resolved.isEmpty else {
            return RingCenterText(title: nil, action: nil)
        }
        let actionCopy = mode == .holdToLaunch
            ? RingLocalization.text(.centerHoldToLaunch)
            : RingLocalization.text(.centerClickToLaunch)
        return RingCenterText(title: resolved, action: actionCopy)
    }
}
