import AppKit
import CoreGraphics
import Foundation
import RingCore

extension AppCoordinator {
    func resetSubArcSession() {
        subArcDebounceTask?.cancel()
        subArcDebounceTask = nil
        subArcState.collapse()
        subArcPresentationSnapshot = nil
        subArcCachedFolder = nil
        subArcCachedReturnEnabled = false
        subArcCachedFrontmostIdentity = nil
        subArcCachedShowAppBadges = LauncherConfiguration.defaultShowAppBadges
        subArcCachedBadgeSnapshot = .empty
        browserTabProbeGeneration &+= 1
        for task in browserTabProbeTasks.values {
            task.cancel()
        }
        browserTabProbeTasks.removeAll()
        browserTabProbeInFlight.removeAll()
        browserTabSnapshots.removeAll()
        browserTabUnavailable.removeAll()
        browserTabArcPresentationSnapshot = nil
        ringView?.overrideCenterText = nil
        subArcView?.resetAnimations()
        subArcPanel.orderOut(nil)
    }

    func syncSubArcInitialPointer(initialDecision: RingPointerDecision?, initialMouse: CGPoint?) {
        if let initialMouse, let geometry = ringView?.geometry {
            latestPointerScreenLocation = initialMouse
            handlePointerMoveWithSubArc(at: initialMouse, geometry: geometry, allowHaptics: false)
        } else {
            let target = resolvedHapticTarget(mainDecision: initialDecision)
            _ = hapticTracker.handleSubArcPointerUpdate(target: target,
                                                        slots: session.slots,
                                                        isRingVisible: true,
                                                        isEnabled: false,
                                                        browserTabs: browserTabSnapshots)
            ringView?.overrideCenterText = resolveOverrideCenterText(mainDecision: initialDecision)
        }
    }

    func handlePointerMoveWithSubArc(at point: CGPoint,
                                     geometry: RingGeometry,
                                     allowHaptics: Bool = true) {
        latestPointerScreenLocation = point
        let unit = RingPresentation.unit(plateRect: geometry.plateRect)
        let ringCenter = RingPointer.ringCenter(of: geometry)

        let stepResult = RingSubArcPointer.step(state: subArcState,
                                                cursor: point,
                                                ringCenter: ringCenter,
                                                unit: unit,
                                                slots: session.slots,
                                                visibleSlotCount: session.config.visibleSlotCount,
                                                browserTabs: browserTabSnapshots)

        if stepResult.shouldCancelPendingDebounce {
            subArcDebounceTask?.cancel()
            subArcDebounceTask = nil
        }

        let previousExpandedSlot = subArcState.expandedFolderSlot
        subArcState = stepResult.state

        if let debounceSlot = stepResult.shouldScheduleDebounceForSlot {
            scheduleFolderDebounce(forSlot: debounceSlot)
        }
        if stepResult.zone == .mainRing, let hoveredSlot = stepResult.mainSlotIndex {
            requestBrowserTabProbeIfNeeded(slotIndex: hoveredSlot)
        }

        let effectiveDecision: RingPointerDecision?
        if stepResult.zone == .outerArc, let folderSlot = subArcState.expandedFolderSlot {
            effectiveDecision = RingPointerDecision(slot: folderSlot, action: .cancel)
        } else {
            effectiveDecision = currentDecision(at: point)
        }

        show(decision: effectiveDecision)
        ringView?.overrideCenterText = resolveOverrideCenterText(mainDecision: effectiveDecision)
        syncSubArcPanelPresentation(wasExpanded: previousExpandedSlot != nil)

        let target = resolvedHapticTarget(mainDecision: effectiveDecision)
        if hapticTracker.handleSubArcPointerUpdate(target: target,
                                                   slots: session.slots,
                                                   isRingVisible: session.isVisible,
                                                   isEnabled: allowHaptics && session.config.hapticFeedbackEnabled,
                                                   browserTabs: browserTabSnapshots) {
            hapticPerformer.performSelectionFeedback()
        }
    }

    func resolveAndExecuteRelease(at point: CGPoint, keepOverlayForRelease: Bool) {
        guard let geometry = ringView?.geometry else {
            if keepOverlayForRelease {
                session.cancel()
                hidePanel(keepOverlayForRelease: true)
            } else {
                cancelRing()
            }
            return
        }

        if inputMode == .angularClick,
           let decision = currentDecision(at: point),
           case .otherScreen = decision.action {
            return
        }

        let unit = RingPresentation.unit(plateRect: geometry.plateRect)
        let ringCenter = RingPointer.ringCenter(of: geometry)
        let release = RingSubArcPointer.releaseAction(state: subArcState,
                                                      cursor: point,
                                                      ringCenter: ringCenter,
                                                      unit: unit,
                                                      slots: session.slots,
                                                      visibleSlotCount: session.config.visibleSlotCount,
                                                      browserTabs: browserTabSnapshots)

        switch release {
        case .launchSubArcItem(let folderSlot, let itemIndex):
            selectSubArcItem(folderSlot: folderSlot,
                             itemIndex: itemIndex,
                             keepOverlayForRelease: keepOverlayForRelease)
        case .launchMainSlot(let index):
            selectSlot(index, keepOverlayForRelease: keepOverlayForRelease)
        case .cancel:
            if keepOverlayForRelease {
                session.cancel()
                hidePanel(keepOverlayForRelease: true)
            } else {
                cancelRing()
            }
        }
    }

    private func scheduleFolderDebounce(forSlot slotIndex: Int) {
        subArcDebounceTask?.cancel()
        let delayNanoseconds = UInt64(max(0, RingSubArcPointer.antiSweepDebounceDuration) * 1_000_000_000)
        subArcDebounceTask = Task { @MainActor [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard !Task.isCancelled, let self else { return }
            self.subArcDebounceTask = nil
            guard self.session.isVisible,
                  self.subArcState.pendingFolderSlot == slotIndex,
                  let geometry = self.ringView?.geometry else {
                return
            }

            let unit = RingPresentation.unit(plateRect: geometry.plateRect)
            let ringCenter = RingPointer.ringCenter(of: geometry)
            let visibleFrame = self.activeSubArcVisibleFrame(for: ringCenter)
            let nextState = RingSubArcPointer.expandPendingFolder(
                state: self.subArcState,
                expectedFolderSlot: slotIndex,
                ringCenter: ringCenter,
                unit: unit,
                slots: self.session.slots,
                visibleSlotCount: self.session.config.visibleSlotCount,
                visibleFrame: visibleFrame,
                cursor: self.latestPointerScreenLocation,
                browserTabs: self.browserTabSnapshots)

            let wasExpanded = self.subArcState.expandedFolderSlot != nil
            self.subArcState = nextState
            let effectiveDecision: RingPointerDecision?
            if nextState.expandedFolderSlot != nil,
               nextState.isCursorInOuterBand,
               let folderSlot = nextState.expandedFolderSlot {
                effectiveDecision = RingPointerDecision(slot: folderSlot, action: .cancel)
            } else {
                effectiveDecision = self.latestPointerScreenLocation.flatMap { self.currentDecision(at: $0) }
            }
            self.show(decision: effectiveDecision)
            self.ringView?.overrideCenterText = self.resolveOverrideCenterText(mainDecision: effectiveDecision)
            self.syncSubArcPanelPresentation(wasExpanded: wasExpanded)

            let target = self.resolvedHapticTarget(mainDecision: effectiveDecision)
            if self.hapticTracker.handleSubArcPointerUpdate(target: target,
                                                            slots: self.session.slots,
                                                            isRingVisible: self.session.isVisible,
                                                            isEnabled: self.session.config.hapticFeedbackEnabled,
                                                            browserTabs: self.browserTabSnapshots) {
                self.hapticPerformer.performSelectionFeedback()
            }
        }
    }

    private func activeSubArcVisibleFrame(for ringCenter: CGPoint) -> CGRect? {
        let screenPairs = NSScreen.screens.map { (frame: $0.frame, visibleFrame: $0.visibleFrame) }
        return RingSubArcLayout.resolveVisibleFrame(ringCenter: ringCenter,
                                                    activeVisibleFrame: activeScreenVisibleFrame,
                                                    screens: screenPairs,
                                                    fallbackVisibleFrame: NSScreen.main?.visibleFrame)
    }

    private func clearSubArcPanelPresentation() {
        subArcPresentationSnapshot = nil
        subArcCachedFolder = nil
        browserTabArcPresentationSnapshot = nil
        if subArcPanel.isVisible {
            subArcView?.resetAnimations()
            subArcPanel.orderOut(nil)
        }
    }

    private func syncSubArcPanelPresentation(wasExpanded: Bool) {
        guard session.isVisible,
              let anchorSlot = subArcState.expandedFolderSlot,
              let subGeometry = subArcState.geometry,
              session.slots.indices.contains(anchorSlot),
              let action = session.slots[anchorSlot].action else {
            clearSubArcPanelPresentation()
            return
        }

        switch action {
        case .folder(let folder) where !folder.items.isEmpty:
            syncFolderArcPresentation(folderSlot: anchorSlot,
                                      folder: folder,
                                      subGeometry: subGeometry,
                                      wasExpanded: wasExpanded)
        case .app(let reference) where BrowserTabs.browser(for: reference) != nil:
            if let snapshot = browserTabSnapshots[anchorSlot], snapshot.visibleTabCount > 0 {
                syncBrowserTabArcPresentation(slot: anchorSlot,
                                              snapshot: snapshot,
                                              geometry: subGeometry,
                                              wasExpanded: wasExpanded)
            } else {
                clearSubArcPanelPresentation()
            }
        default:
            clearSubArcPanelPresentation()
        }
    }

    private func syncFolderArcPresentation(folderSlot: Int,
                                           folder: SlotFolder,
                                           subGeometry: RingSubArcGeometry,
                                           wasExpanded: Bool) {
        browserTabArcPresentationSnapshot = nil
        if SubArcPresentationSync.canFastUpdateFocus(
            isRingVisible: session.isVisible,
            wasExpanded: wasExpanded,
            isPanelVisible: subArcPanel.isVisible,
            previousSnapshot: subArcPresentationSnapshot,
            expandedFolderSlot: folderSlot,
            geometry: subGeometry,
            cachedFolder: subArcCachedFolder,
            currentFolder: folder,
            cachedReturnToPreviousEnabled: subArcCachedReturnEnabled,
            currentReturnToPreviousEnabled: session.config.returnToPreviousAppEnabled,
            cachedFrontmostIdentity: subArcCachedFrontmostIdentity,
            currentFrontmostIdentity: activeFrontmostIdentity,
            cachedShowAppBadges: subArcCachedShowAppBadges,
            currentShowAppBadges: session.config.showAppBadges,
            cachedBadgeSnapshot: subArcCachedBadgeSnapshot,
            currentBadgeSnapshot: activeBadgeSnapshot
        ) {
            subArcView?.focusedItemIndex = subArcState.focusedItemIndex
            return
        }

        let showBadges = session.config.showAppBadges
        let badgeSnapshot = activeBadgeSnapshot
        let returnTargets = folder.items.map { resolvedReturnTarget(for: $0.action) }
        let signatures = zip(folder.items, returnTargets).map { item, returnTarget in
            let badge = showBadges ? badgeSnapshot.badge(for: item.action) : nil
            return SubArcPresentationItemSignature(displayName: item.displayName,
                                                   action: item.action,
                                                   showsReturnIcon: returnTarget != nil,
                                                   badge: badge)
        }
        let shadowMargin = 36 * subGeometry.unit
        let frame = subGeometry.boundingRect(margin: shadowMargin)
        let snapshot = SubArcPresentationSnapshot(folderSlot: folderSlot,
                                                  geometry: subGeometry,
                                                  panelFrame: frame,
                                                  items: signatures)

        let plan = SubArcPresentationSync.plan(previousSnapshot: subArcPresentationSnapshot,
                                               wasExpanded: wasExpanded,
                                               isPanelVisible: subArcPanel.isVisible,
                                               nextSnapshot: snapshot,
                                               focusedItemIndex: subArcState.focusedItemIndex)

        switch plan {
        case .hide:
            subArcPresentationSnapshot = nil
            subArcCachedFolder = nil
            if subArcPanel.isVisible {
                subArcView?.resetAnimations()
                subArcPanel.orderOut(nil)
            }
        case .updateFocusOnly(let focusedItemIndex):
            subArcView?.focusedItemIndex = focusedItemIndex
        case .rebuild(let snapshot, let focusedItemIndex, let playExpandAnimation):
            let resolver = iconProvider ?? SlotIconProvider(
                dataDirectory: dataDirectory ?? FileManager.default.homeDirectoryForCurrentUser
            )
            let hasReturnTarget = returnTargets.contains(where: { $0 != nil })
            let returnIcon: NSImage? = (session.config.returnToPreviousAppEnabled && hasReturnTarget)
                ? resolver.returnToPreviousAppIcon(size: CGSize(width: 64, height: 64))
                : nil

            let isDark = effectiveRingIsDark
            let items = zip(folder.items, returnTargets).map { item, returnTarget in
                RingSubArcView.Item(
                    name: item.displayName,
                    icon: resolver.icon(for: item.action,
                                        size: CGSize(width: 64, height: 64),
                                        allowStale: true,
                                        isDark: isDark),
                    hoverIcon: returnTarget != nil ? returnIcon : nil,
                    badge: showBadges ? badgeSnapshot.badge(for: item.action) : nil)
            }

            let view = subArcView ?? RingSubArcView(frame: .zero)
            subArcView = view
            if subArcPanel.contentView !== view {
                subArcPanel.contentView = view
            }
            subArcPanel.setFrame(snapshot.panelFrame, display: false)
            view.frame = NSRect(origin: .zero, size: snapshot.panelFrame.size)
            view.prepare(geometry: snapshot.geometry,
                         panelOrigin: snapshot.panelFrame.origin,
                         items: items,
                         focusedIndex: focusedItemIndex,
                         iconProvider: resolver,
                         reduceMotion: reduceMotion)
            subArcPresentationSnapshot = snapshot
            subArcCachedFolder = folder
            subArcCachedReturnEnabled = session.config.returnToPreviousAppEnabled
            subArcCachedFrontmostIdentity = activeFrontmostIdentity
            subArcCachedShowAppBadges = showBadges
            subArcCachedBadgeSnapshot = badgeSnapshot

            if playExpandAnimation {
                subArcPanel.order(.above, relativeTo: panel.windowNumber)
                if overlay.isVisible {
                    overlay.order(.above, relativeTo: subArcPanel.windowNumber)
                }
                view.playExpandAnimation(reduceMotion: reduceMotion)
            }
        }
    }

    private func resolveOverrideCenterText(mainDecision: RingPointerDecision?) -> RingCenterText? {
        let showCenterLabel = session.config.showCenterLabelOnHover
        if let anchorSlot = subArcState.expandedFolderSlot,
           let focusedIndex = subArcState.focusedItemIndex,
           subArcState.isCursorInOuterBand,
           session.slots.indices.contains(anchorSlot),
           let action = session.slots[anchorSlot].action {
            switch action {
            case .folder(let folder) where folder.items.indices.contains(focusedIndex):
                let item = folder.items[focusedIndex]
                let returnTarget = resolvedReturnTarget(for: item.action)
                let hoverTitle = returnTarget.map { PreviousAppTracker.centerReturnLabel(for: $0) }
                return RingCenter.subArcItemText(name: item.displayName,
                                                 mode: inputMode,
                                                 showCenterLabel: showCenterLabel,
                                                 hoverTitle: hoverTitle)
            case .app(let reference) where BrowserTabs.browser(for: reference) != nil:
                if let snapshot = browserTabSnapshots[anchorSlot],
                   focusedIndex >= 0, focusedIndex <= snapshot.visibleTabCount {
                    if focusedIndex == snapshot.visibleTabCount {
                        return RingCenter.browserNewTabItemText(mode: inputMode,
                                                                showCenterLabel: showCenterLabel)
                    }
                    let tabNumber = focusedIndex + 1
                    return RingCenter.browserTabItemText(tabNumber: tabNumber,
                                                         tabTitle: snapshot.title(forTabNumber: tabNumber),
                                                         mode: inputMode,
                                                         showCenterLabel: showCenterLabel)
                }
            default:
                break
            }
        }

        if let mainSlot = mainDecision?.slot,
           session.slots.indices.contains(mainSlot),
           let action = session.slots[mainSlot].action {
            switch action {
            case .folder(let folder):
                return RingCenter.folderText(name: folder.displayName,
                                             itemCount: folder.items.count,
                                             showCenterLabel: showCenterLabel)
            case .app(let reference) where BrowserTabs.browser(for: reference) != nil:
                if let snapshot = browserTabSnapshots[mainSlot], snapshot.visibleTabCount > 0 {
                    return RingCenter.browserTabText(name: session.slots[mainSlot].displayName,
                                                     tabCount: snapshot.tabCount,
                                                     showCenterLabel: showCenterLabel)
                }
            default:
                break
            }
        }

        return nil
    }

    private func resolvedHapticTarget(mainDecision: RingPointerDecision?) -> RingHapticTarget? {
        if let folderSlot = subArcState.expandedFolderSlot,
           let focusedIndex = subArcState.focusedItemIndex,
           subArcState.isCursorInOuterBand {
            return .subArcItem(folderSlot: folderSlot, itemIndex: focusedIndex)
        }
        if let slot = mainDecision?.slot,
           session.slots.indices.contains(slot),
           session.slots[slot].isFilled {
            return .mainSlot(slot)
        }
        return nil
    }

    private func resolvedReturnTarget(for leafAction: LeafSlotAction) -> RunningAppIdentity? {
        previousAppTracker.returnTarget(for: leafAction.asSlotAction,
                                        frontmost: activeFrontmostIdentity,
                                        isEnabled: session.config.returnToPreviousAppEnabled)
    }

    private func selectSubArcItem(folderSlot: Int, itemIndex: Int, keepOverlayForRelease: Bool) {
        guard session.slots.indices.contains(folderSlot),
              let action = session.slots[folderSlot].action else {
            hidePanel(keepOverlayForRelease: keepOverlayForRelease)
            return
        }
        switch action {
        case .folder(let folder) where folder.items.indices.contains(itemIndex):
            let item = folder.items[itemIndex]
            let returnTarget = resolvedReturnTarget(for: item.action)
            switch session.click(leafAction: item.action, slotID: item.id) {
            case .launch(let request):
                executeLaunch(request, returnTarget: returnTarget, keepOverlayForRelease: keepOverlayForRelease)
            case .emptySlot, .busy, .ignored:
                hidePanel(keepOverlayForRelease: keepOverlayForRelease)
            }
        case .app(let reference) where BrowserTabs.browser(for: reference) != nil:
            selectBrowserTabArcItem(slot: folderSlot, itemIndex: itemIndex, keepOverlayForRelease: keepOverlayForRelease)
        default:
            hidePanel(keepOverlayForRelease: keepOverlayForRelease)
        }
    }
}
