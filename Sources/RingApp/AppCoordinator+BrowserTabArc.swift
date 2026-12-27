import AppKit
import CoreGraphics
import RingCore

/// Dedup key for the numbered tab second ring, mirroring `SubArcPresentationSnapshot` for folders.
struct BrowserTabArcPresentationSnapshot: Equatable {
    let slot: Int
    let geometry: RingSubArcGeometry
    let panelFrame: CGRect
    let tabCount: Int
    let activeTabIndex: Int?
}

extension AppCoordinator {
    /// The supported browser behind a main-ring slot, if any.
    func browserKind(forSlot slotIndex: Int) -> BrowserKind? {
        guard session.slots.indices.contains(slotIndex),
              case .app(let reference)? = session.slots[slotIndex].action else {
            return nil
        }
        return BrowserTabs.browser(for: reference)
    }

    func isBrowserRunning(_ browser: BrowserKind) -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == browser.bundleIdentifier
        }
    }

    /// Starts a background tab query the first time the pointer reaches a browser slot in this
    /// ring round. Only a running browser is queried: asking an unlaunched app for its windows
    /// would launch it merely because the ring opened.
    func requestBrowserTabProbeIfNeeded(slotIndex: Int) {
        guard session.isVisible,
              let browser = browserKind(forSlot: slotIndex),
              browserTabSnapshots[slotIndex] == nil,
              !browserTabProbeInFlight.contains(slotIndex),
              !browserTabUnavailable.contains(slotIndex) else {
            return
        }
        guard isBrowserRunning(browser) else {
            browserTabUnavailable.insert(slotIndex)
            return
        }

        browserTabProbeInFlight.insert(slotIndex)
        let generation = browserTabProbeGeneration
        let task = Task { @MainActor [weak self] in
            let snapshot = await BrowserTabBridge.fetchSnapshot(browser: browser)
            guard let self,
                  !Task.isCancelled,
                  generation == self.browserTabProbeGeneration else {
                return
            }
            self.browserTabProbeTasks.removeValue(forKey: slotIndex)
            self.browserTabProbeInFlight.remove(slotIndex)
            guard self.session.isVisible else { return }
            if let snapshot, snapshot.visibleTabCount > 0 {
                self.browserTabSnapshots[slotIndex] = snapshot
            } else {
                self.browserTabUnavailable.insert(slotIndex)
            }
            // The pointer may still be resting on the browser slot: re-evaluating lets the
            // normal 40ms debounce expand the freshly available second ring.
            if let point = self.latestPointerScreenLocation,
               let geometry = self.ringView?.geometry {
                self.handlePointerMoveWithSubArc(at: point, geometry: geometry, allowHaptics: false)
            }
        }
        browserTabProbeTasks[slotIndex] = task
    }

    /// Renders the numbered second ring for a browser anchor slot and reuses the shared
    /// outer-arc panel/state machine. Only focus updates take the fast path once presented.
    func syncBrowserTabArcPresentation(slot: Int,
                                       snapshot: BrowserTabSnapshot,
                                       geometry: RingSubArcGeometry,
                                       wasExpanded: Bool) {
        subArcPresentationSnapshot = nil
        subArcCachedFolder = nil
        let panelFrame = geometry.boundingRect(margin: 36 * geometry.unit)
        let next = BrowserTabArcPresentationSnapshot(slot: slot,
                                                     geometry: geometry,
                                                     panelFrame: panelFrame,
                                                     tabCount: snapshot.tabCount,
                                                     activeTabIndex: snapshot.activeTabIndex)

        if wasExpanded, subArcPanel.isVisible, browserTabArcPresentationSnapshot == next {
            subArcView?.focusedItemIndex = subArcState.focusedItemIndex
            return
        }

        let previous = browserTabArcPresentationSnapshot
        let isSamePanel = wasExpanded && subArcPanel.isVisible
            && previous?.slot == slot && previous?.geometry == geometry
        let resolver = iconProvider ?? SlotIconProvider(
            dataDirectory: dataDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        )
        let isDark = effectiveRingIsDark
        var items = (0..<snapshot.visibleTabCount).map { index -> RingSubArcView.Item in
            let number = index + 1
            let name = snapshot.title(forTabNumber: number)
                ?? RingLocalization.format(.browserTabItemName, number)
            return RingSubArcView.Item(
                name: name,
                icon: BrowserTabNumberIcon.image(number: number,
                                                 isActive: snapshot.activeTabIndex == number,
                                                 isDark: isDark),
                hoverIcon: nil,
                badge: nil
            )
        }
        items.append(RingSubArcView.Item(
            name: RingLocalization.text(.browserNewTabItemName),
            icon: BrowserTabNumberIcon.newTabImage(isDark: isDark),
            hoverIcon: nil,
            badge: nil
        ))

        let view = subArcView ?? RingSubArcView(frame: .zero)
        subArcView = view
        if subArcPanel.contentView !== view {
            subArcPanel.contentView = view
        }
        if subArcPanel.frame != panelFrame {
            subArcPanel.setFrame(panelFrame, display: false)
        }
        view.frame = NSRect(origin: .zero, size: panelFrame.size)
        view.prepare(geometry: geometry,
                     panelOrigin: panelFrame.origin,
                     items: items,
                     focusedIndex: subArcState.focusedItemIndex,
                     iconProvider: resolver,
                     reduceMotion: reduceMotion)
        browserTabArcPresentationSnapshot = next

        if !isSamePanel {
            subArcPanel.order(.above, relativeTo: panel.windowNumber)
            if overlay.isVisible {
                overlay.order(.above, relativeTo: subArcPanel.windowNumber)
            }
            view.playExpandAnimation(reduceMotion: reduceMotion)
        }
    }

    /// Switches the browser to the numbered tab, or creates a new tab for the final button,
    /// closing the ring first so the browser can come forward immediately. A failed action
    /// (closed window, denied Automation) reports back once the gesture overlay is gone.
    func selectBrowserTabArcItem(slot: Int, itemIndex: Int, keepOverlayForRelease: Bool) {
        guard session.slots.indices.contains(slot),
              case .app(let reference)? = session.slots[slot].action,
              let browser = BrowserTabs.browser(for: reference),
              let snapshot = browserTabSnapshots[slot],
              itemIndex >= 0,
              itemIndex <= snapshot.visibleTabCount else {
            hidePanel(keepOverlayForRelease: keepOverlayForRelease)
            return
        }
        let isNewTab = itemIndex == snapshot.visibleTabCount
        let tabIndex = itemIndex + 1
        let browserName = reference.displayName
        session.cancel()
        hidePanel(keepOverlayForRelease: keepOverlayForRelease)

        Task { @MainActor [weak self] in
            let succeeded: Bool
            if isNewTab {
                succeeded = await BrowserTabBridge.newTab(browser: browser)
            } else {
                succeeded = await BrowserTabBridge.switchTab(browser: browser, tabIndex: tabIndex)
            }
            guard !succeeded else { return }
            if isNewTab {
                NSLog("Ring: 在 %@ 中新建标签失败", browserName)
            } else {
                NSLog("Ring: 切换 %@ 标签 %d 失败", browserName, tabIndex)
            }
            guard let self, !self.session.isVisible else { return }
            let messageKey: RingMessageStringKey = isNewTab ? .browserNewTabFailed : .browserTabSwitchFailed
            self.presentErrorAlert(RingLocalization.text(messageKey))
        }
    }
}
