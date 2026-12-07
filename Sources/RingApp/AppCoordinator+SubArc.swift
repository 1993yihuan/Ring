import AppKit
import CoreGraphics
import Foundation
import RingCore

extension AppCoordinator {
    func resetSubArcSession() {
        subArcDebounceWorkItem?.cancel()
        subArcDebounceWorkItem = nil
        subArcState.collapse()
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
                                                        isEnabled: false)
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
                                                visibleSlotCount: session.config.visibleSlotCount)

        if stepResult.shouldCancelPendingDebounce {
            subArcDebounceWorkItem?.cancel()
            subArcDebounceWorkItem = nil
        }

        let previousExpandedSlot = subArcState.expandedFolderSlot
        subArcState = stepResult.state

        if let debounceSlot = stepResult.shouldScheduleDebounceForSlot {
            scheduleFolderDebounce(forSlot: debounceSlot)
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
                                                   isEnabled: allowHaptics && session.config.hapticFeedbackEnabled) {
            hapticPerformer.performAlignmentFeedback()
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
                                                      visibleSlotCount: session.config.visibleSlotCount)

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
        subArcDebounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.subArcDebounceWorkItem = nil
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
                cursor: self.latestPointerScreenLocation)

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
                                                            isEnabled: self.session.config.hapticFeedbackEnabled) {
                self.hapticPerformer.performAlignmentFeedback()
            }
        }
        subArcDebounceWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + RingSubArcPointer.antiSweepDebounceDuration,
                                      execute: workItem)
    }

    private func activeSubArcVisibleFrame(for ringCenter: CGPoint) -> CGRect? {
        if let activeScreenFrame {
            return activeScreenFrame
        }
        let matchingScreen = NSScreen.screens.first(where: { $0.frame.contains(ringCenter) }) ?? NSScreen.main
        return matchingScreen?.visibleFrame
    }

    private func syncSubArcPanelPresentation(wasExpanded: Bool) {
        guard session.isVisible,
              let folderSlot = subArcState.expandedFolderSlot,
              let subGeometry = subArcState.geometry,
              session.slots.indices.contains(folderSlot),
              case .folder(let folder)? = session.slots[folderSlot].action,
              !folder.items.isEmpty else {
            if subArcPanel.isVisible {
                subArcView?.resetAnimations()
                subArcPanel.orderOut(nil)
            }
            return
        }

        let resolver = iconProvider ?? SlotIconProvider(
            dataDirectory: dataDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        )
        let returnIcon: NSImage? = session.config.returnToPreviousAppEnabled
            ? resolver.returnToPreviousAppIcon(size: CGSize(width: 64, height: 64))
            : nil

        let items = folder.items.map { item in
            let returnTarget = resolvedReturnTarget(for: item.action)
            return RingSubArcView.Item(
                name: item.displayName,
                icon: resolver.icon(for: item.action, size: CGSize(width: 64, height: 64)),
                hoverIcon: returnTarget != nil ? returnIcon : nil)
        }

        let shadowMargin = 36 * subGeometry.unit
        let frame = subGeometry.boundingRect(margin: shadowMargin)
        let view = subArcView ?? RingSubArcView(frame: .zero)
        subArcView = view
        if subArcPanel.contentView !== view {
            subArcPanel.contentView = view
        }
        subArcPanel.setFrame(frame, display: true)
        view.frame = NSRect(origin: .zero, size: frame.size)
        view.prepare(geometry: subGeometry,
                     panelOrigin: frame.origin,
                     items: items,
                     focusedIndex: subArcState.focusedItemIndex)

        if !wasExpanded || !subArcPanel.isVisible {
            subArcPanel.order(.above, relativeTo: panel.windowNumber)
            if overlay.isVisible {
                overlay.order(.above, relativeTo: subArcPanel.windowNumber)
            }
            view.playExpandAnimation(reduceMotion: reduceMotion)
        }
    }

    private func resolveOverrideCenterText(mainDecision: RingPointerDecision?) -> RingCenterText? {
        if let folderSlot = subArcState.expandedFolderSlot,
           let focusedIndex = subArcState.focusedItemIndex,
           subArcState.isCursorInOuterBand,
           session.slots.indices.contains(folderSlot),
           case .folder(let folder)? = session.slots[folderSlot].action,
           folder.items.indices.contains(focusedIndex) {
            let item = folder.items[focusedIndex]
            let returnTarget = resolvedReturnTarget(for: item.action)
            let hoverTitle = returnTarget.map { PreviousAppTracker.centerReturnLabel(for: $0) }
            return RingCenter.subArcItemText(name: item.displayName,
                                             mode: inputMode,
                                             showCenterLabel: session.config.showCenterLabelOnHover,
                                             hoverTitle: hoverTitle)
        }

        if let mainSlot = mainDecision?.slot,
           session.slots.indices.contains(mainSlot),
           case .folder(let folder)? = session.slots[mainSlot].action {
            return RingCenter.folderText(name: folder.displayName,
                                         itemCount: folder.items.count,
                                         showCenterLabel: session.config.showCenterLabelOnHover)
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
        previousAppTracker.returnTarget(forLeaf: leafAction,
                                        frontmost: activeFrontmostIdentity,
                                        isEnabled: session.config.returnToPreviousAppEnabled)
    }

    private func selectSubArcItem(folderSlot: Int, itemIndex: Int, keepOverlayForRelease: Bool) {
        guard session.slots.indices.contains(folderSlot),
              case .folder(let folder)? = session.slots[folderSlot].action,
              folder.items.indices.contains(itemIndex) else {
            hidePanel(keepOverlayForRelease: keepOverlayForRelease)
            return
        }
        let item = folder.items[itemIndex]
        let returnTarget = resolvedReturnTarget(for: item.action)
        switch session.click(leafAction: item.action, slotID: item.id) {
        case .launch(let request):
            executeLaunch(request, returnTarget: returnTarget, keepOverlayForRelease: keepOverlayForRelease)
        case .emptySlot, .busy, .ignored:
            hidePanel(keepOverlayForRelease: keepOverlayForRelease)
        }
    }
}
