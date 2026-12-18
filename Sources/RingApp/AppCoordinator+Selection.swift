import AppKit
import CoreGraphics
import RingCore

extension AppCoordinator {
    // MARK: - Screen-wide selection

    /// The ring's screen becomes the input surface. It draws nothing: the visible ring
    /// keeps the geometry RingLayout gave it, and the panel never activates Ring.
    func presentOverlay(on screenFrame: CGRect) {
        overlayShrinkTask?.cancel()
        overlayShrinkTask = nil
        let view = overlayView ?? RingOverlayView()
        view.reset()
        view.onMove = { [weak self] point in self?.pointerMoved(to: point, from: .overlay) }
        view.onLeftPress = { [weak self] point in self?.overlayLeftPressed(at: point) }
        view.onCancelPress = { [weak self] in self?.overlayCancelPressed() }
        view.onRelease = { [weak self] point in self?.overlayReleased(at: point) }
        view.onCancelRelease = { [weak self] in self?.overlayCancelReleased() }
        view.onAbortedPress = { [weak self] in self?.overlayAbortedPress() }
        view.onPointerExit = { [weak self] in self?.pointerExitedOverlay() }
        if overlay.contentView !== view {
            overlay.contentView = view
        }
        if overlay.frame != screenFrame {
            overlay.setFrame(screenFrame, display: false)
        }
        overlayView = view
        let targetBoundsSize = screenFrame.size
        if view.frame.size != targetBoundsSize {
            view.frame = NSRect(origin: .zero, size: targetBoundsSize)
        }
        overlay.orderFrontRegardless()
    }

    /// One move, from one named source. `RingPointerRouting` decides whether that source may
    /// drive the highlight in the current mode, so a queued global move cannot overwrite the
    /// overlay's newer position (or the other way round).
    func pointerMoved(to point: CGPoint, from source: RingPointerSource) {
        guard RingPointerRouting.acceptsMove(from: source, mode: inputMode, ringVisible: session.isVisible),
              let geometry = ringView?.geometry else { return }
        handlePointerMoveWithSubArc(at: point, geometry: geometry)
    }

    /// The highlight lives in two views: the icon that grows and the wash on the band. One
    /// call moves both, so they can never point at different slots.
    func show(decision: RingPointerDecision?) {
        if decision == nil {
            hapticTracker.reset()
        }
        ringView?.decision = decision
        materialView.selectedSlot = decision?.slot
    }

    /// The release decides from where the release happened. An unknown position can only
    /// cancel: a launch is never inferred from a stale highlight.
    func releaseSelection(at point: CGPoint) {
        resolveAndExecuteRelease(at: point, keepOverlayForRelease: false)
    }

    /// A left press while the gesture is holding consumes the hold immediately using the click's
    /// exact screen point and the same `holdSelection` rule as hover/release: whenever a configured
    /// slot is selected (including outer sectors), launch or switch at once; otherwise cancel.
    /// The overlay stays until the matching release has been consumed so the release cannot click
    /// through to windows behind it.
    func overlayLeftPressed(at point: CGPoint) {
        guard inputMode == .holdToLaunch, session.isVisible else { return }
        recognizer.reset()
        trigger?.hotKeyCancelled(awaitingRelease: true)
        syncCombinationProbe()
        resolveAndExecuteRelease(at: point, keepOverlayForRelease: true)
    }

    /// Right or other mouse press while holding always cancels without launching, keeping the
    /// overlay until that button's release is consumed.
    func overlayCancelPressed() {
        guard inputMode == .holdToLaunch, session.isVisible else { return }
        recognizer.reset()
        trigger?.hotKeyCancelled(awaitingRelease: true)
        syncCombinationProbe()
        session.cancel()
        hidePanel(keepOverlayForRelease: true)
    }

    private func overlayReleased(at point: CGPoint) {
        if keepingOverlayForRelease {
            finishKeptOverlay()
            return
        }
        pointerClicked(at: point)
    }

    private func overlayCancelReleased() {
        if keepingOverlayForRelease {
            finishKeptOverlay()
            return
        }
        cancelRing()
    }

    private func overlayAbortedPress() {
        if keepingOverlayForRelease {
            finishKeptOverlay()
            return
        }
        cancelRing()
    }

    private func finishKeptOverlay() {
        keepingOverlayForRelease = false
        dismissOverlay()
        inputMode = .angularClick
        monitor.forwardsPointerMoves = false
    }

    func dismissOverlay() {
        overlay.orderOut(nil)
        overlayShrinkTask?.cancel()
        overlayShrinkTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.overlayShrinkTask = nil
            guard !self.session.isVisible,
                  !self.keepingOverlayForRelease,
                  !self.overlay.isVisible else {
                return
            }
            self.overlay.setFrame(NSRect(x: 0, y: 0, width: 1, height: 1), display: false)
        }
    }

    private func pointerClicked(at point: CGPoint) {
        if inputMode == .holdToLaunch {
            // The gesture commits on release; a click means the user is not doing that.
            cancelRing()
            return
        }
        resolveAndExecuteRelease(at: point, keepOverlayForRelease: false)
    }

    func currentDecision(at point: CGPoint) -> RingPointerDecision? {
        guard let geometry = ringView?.geometry else { return nil }
        return RingPointer.decision(at: point,
                                    mode: inputMode,
                                    activeScreenFrame: activeScreenFrame,
                                    geometry: geometry,
                                    filled: session.filledSlots)
    }

    private func clearHighlight() {
        show(decision: nil)
    }

    /// Leaving the overlay matters only for the menu entry, which is limited to this screen.
    /// The gesture keeps following the pointer through the global move events, so clearing
    /// here would drop a highlight that the release would still act on.
    func pointerExitedOverlay() {
        guard inputMode == .angularClick else { return }
        resetSubArcSession()
        clearHighlight()
    }

    func resolvedReturnTargets(for slots: [Slot]) -> [RunningAppIdentity?] {
        let frontmost = NSWorkspace.shared.frontmostApplication.map(RunningAppIdentity.init(runningApplication:))
        activeFrontmostIdentity = frontmost
        if let frontmost {
            previousAppTracker.recordActivation(frontmost)
        }
        if let previous = previousAppTracker.previous {
            let running = NSRunningApplication(processIdentifier: previous.processIdentifier)
            if running == nil || running?.isTerminated == true {
                previousAppTracker.recordTermination(processIdentifier: previous.processIdentifier)
            }
        }
        let isEnabled = session.config.returnToPreviousAppEnabled
        return slots.map { slot in
            guard let action = slot.action else { return nil }
            return previousAppTracker.returnTarget(for: action,
                                                   frontmost: frontmost,
                                                   isEnabled: isEnabled)
        }
    }

    func selectSlot(_ index: Int, keepOverlayForRelease: Bool = false) {
        let returnTarget = activeReturnTargets.indices.contains(index) ? activeReturnTargets[index] : nil
        switch session.click(slot: index) {
        case .launch(let request):
            executeLaunch(request, returnTarget: returnTarget, keepOverlayForRelease: keepOverlayForRelease)
        case .emptySlot, .busy, .ignored:
            hidePanel(keepOverlayForRelease: keepOverlayForRelease)
        }
    }

    func executeLaunch(_ request: LaunchRequest,
                       returnTarget: RunningAppIdentity?,
                       keepOverlayForRelease: Bool) {
        let launchGeneration = session.launchGeneration
        hidePanel(keepOverlayForRelease: keepOverlayForRelease)
        let preparedLaunch = launcher.prepareLaunch(for: request.action, returnTarget: returnTarget)
        let launchTarget = preparedLaunch.targetIdentity
        foregroundGuard.beginLaunch(generation: launchGeneration,
                                    target: launchTarget,
                                    at: now(),
                                    isStillInitializing: launcher.makeInitializationChecker(preferCachedWindowPIDs: true))
        syncForegroundGuardRefreshTimer()
        let completeLaunch: (LaunchTargetIdentity?, String?) -> Void = { [weak self] resolvedTarget, error in
            guard let self else { return }
            let timestamp = self.now()
            let isCurrent = self.session.launchFinished(generation: launchGeneration, error: error)
            let guardDecision = self.foregroundGuard.launchDidComplete(
                generation: launchGeneration,
                resolvedTarget: resolvedTarget,
                error: error,
                at: timestamp,
                isStillInitializing: self.launcher.makeInitializationChecker())
            self.applyForegroundGuardDecision(guardDecision, at: timestamp)
            self.syncForegroundGuardRefreshTimer()
            if let error {
                NSLog("Ring: %@", error)
                if isCurrent && !self.session.isVisible {
                    self.presentErrorAlert(error)
                }
            }
        }
        if let returnTarget {
            launcher.activateRunningApplication(returnTarget, fallbackAction: request.action, completion: completeLaunch)
            return
        }
        if case .systemAction(let kind) = request.action, kind.requiresPreLaunchTriggerReset {
            recognizer.reset()
            foregroundGuard.clearAll()
            syncForegroundGuardRefreshTimer()
            trigger?.hotKeyCancelled()
            syncCombinationProbe()
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.launcher.launch(preparedLaunch, completion: completeLaunch)
                }
            }
            return
        }
        launcher.launch(preparedLaunch, completion: completeLaunch)
    }

    private func applyForegroundGuardDecision(_ decision: LaunchForegroundGuard.CompletionDecision,
                                              at timestamp: TimeInterval) {
        switch decision {
        case .ensureCurrentTargetFrontmost(let target):
            let frontmostIdentity = NSWorkspace.shared.frontmostApplication.map {
                LaunchTargetIdentity(runningApp: RunningAppIdentity(runningApplication: $0))
            }
            if frontmostIdentity.map({ !target.matches($0) }) ?? true {
                _ = launcher.activateTarget(target)
            }
        case .restoreIfFrontmost(let thief, let target):
            guard let frontmost = NSWorkspace.shared.frontmostApplication else { return }
            let frontIdentity = LaunchTargetIdentity(runningApp: RunningAppIdentity(runningApplication: frontmost))
            guard thief.matches(frontIdentity) else { return }
            let activated = launcher.activateTarget(target)
            foregroundGuard.recordCorrectionAttempt(succeeded: activated, at: timestamp)
        case .ignore:
            break
        }
    }

    func syncForegroundGuardRefreshTimer() {
        if foregroundGuard.isGuarding {
            guard foregroundGuardRefreshTimer == nil else { return }
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.foregroundGuard.refresh(at: self.now(), isStillInitializing: self.launcher.makeInitializationChecker())
                    if !self.foregroundGuard.isGuarding {
                        self.foregroundGuardRefreshTimer?.invalidate()
                        self.foregroundGuardRefreshTimer = nil
                    }
                }
            }
            timer.tolerance = 0.1
            RunLoop.main.add(timer, forMode: .common)
            foregroundGuardRefreshTimer = timer
        } else {
            foregroundGuardRefreshTimer?.invalidate()
            foregroundGuardRefreshTimer = nil
        }
    }

    /// Idempotent: closing an already hidden ring only re-hides the windows, so callers
    /// (Esc, overlay, outside click, a slot-count change) never leave the panel behind.
    func cancelRing() {
        recognizer.reset()
        // A combination session ends here too, without a launch.
        trigger?.hotKeyCancelled()
        session.cancel()
        hidePanel()
        syncCombinationProbe()
    }

    func hidePanel(keepOverlayForRelease: Bool = false) {
        resetSubArcSession()
        if !keepOverlayForRelease {
            // The overlay goes at once so no click is caught; the plate fades out on its own.
            dismissOverlay()
        }
        beginExit()
        show(decision: nil)
        activeScreenFrame = nil
        activeScreenVisibleFrame = nil
        activeReturnTargets = []
        activeFrontmostIdentity = nil
        activeBadgeSnapshot = .empty
        keepingOverlayForRelease = keepOverlayForRelease
        // Global pointer tracking exists only to follow the gesture across displays.
        monitor.forwardsPointerMoves = false
        if !keepOverlayForRelease {
            // No ring is on screen any more: the next open states its own mode.
            inputMode = .angularClick
        }
        if launch.phase == .hidden {
            updateCoordinator?.handleRingVisibilityDidChange()
        }
    }
}
