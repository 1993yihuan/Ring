import AppKit
import CoreGraphics
import RingCore

extension AppCoordinator {
    // MARK: - Ring panel

    func showRing(mode: RingInputMode) {
        guard session.trigger() else { return }
        foregroundGuard.ringDidOpen()
        syncForegroundGuardRefreshTimer()
        hapticTracker.reset()
        // The mode belongs to this visible ring, so it is set only once the ring is really
        // up. A refused trigger (ring already visible) returns above and changes nothing.
        inputMode = mode
        keepingOverlayForRelease = false
        guard let current = currentGeometry() else {
            // Nothing was shown, so no global pointer work may keep running for a ring that
            // does not exist.
            monitor.forwardsPointerMoves = false
            session.cancel()
            inputMode = .angularClick
            NSLog("Ring: 当前屏幕区域无法容纳环形")
            return
        }
        // Only now that the ring is really up: the gesture follows the pointer on every
        // display, the menu entry stays on its own screen.
        monitor.forwardsPointerMoves = (mode == .holdToLaunch)
        activeScreenFrame = current.frame
        activeScreenVisibleFrame = current.visibleFrame
        presentPanel(geometry: current.geometry, initialMouse: current.mouse)
        presentOverlay(on: current.frame)
    }

    /// The screen under the pointer at open time decides both where the ring is drawn and
    /// which screen may launch: another screen never starts anything.
    private func currentGeometry() -> (frame: CGRect, visibleFrame: CGRect, geometry: RingGeometry, mouse: CGPoint)? {
        let screens = NSScreen.screens
        let mouse = NSEvent.mouseLocation
        let frames = screens.map(\.frame)
        let visibleFrames = screens.map(\.visibleFrame)
        let metrics = RingMetrics(scale: session.config.ringSize.scale)
        guard let index = RingLayout.screenIndex(for: mouse, screens: frames),
              let geometry = RingLayout.geometry(slotCount: session.slots.count,
                                                 mouse: mouse,
                                                 screens: frames,
                                                 visibleFrames: visibleFrames,
                                                 metrics: metrics) else { return nil }
        return (frames[index], visibleFrames[index], geometry, mouse)
    }

    func presentPanel(geometry: RingGeometry, initialMouse: CGPoint? = nil) {
        resetSubArcSession()
        let view = ringView ?? RingView(frame: .zero)
        let resolver = iconProvider ?? SlotIconProvider(
            dataDirectory: dataDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        )
        let returnTargets = resolvedReturnTargets(for: session.slots)
        activeReturnTargets = returnTargets
        let badgeSnapshot = session.config.showAppBadges
            ? RunningAppBadgeReader.readSnapshot(for: session.slots)
            : .empty
        activeBadgeSnapshot = badgeSnapshot
        let returnIcon: NSImage? = returnTargets.contains(where: { $0 != nil })
            ? resolver.returnToPreviousAppIcon(size: CGSize(width: 64, height: 64))
            : nil
        let isDark = effectiveRingIsDark
        let items = zip(session.slots, returnTargets).map { slot, returnTarget in
            RingView.Item(name: slot.displayName,
                          icon: slot.action.map {
                              resolver.icon(for: $0,
                                            size: CGSize(width: 64, height: 64),
                                            allowStale: true,
                                            isDark: isDark)
                          },
                          isFilled: slot.isFilled,
                          hoverIcon: returnTarget != nil ? returnIcon : nil,
                          hoverTitle: returnTarget.map { PreviousAppTracker.centerReturnLabel(for: $0) },
                          badge: slot.action.flatMap { badgeSnapshot.badge(for: $0) })
        }
        ringView = view

        panel.setFrame(geometry.panelFrame, display: false)
        if panel.contentView !== panelContainer {
            // One layer-backed container holds both views, so entrance/exit can animate the
            // whole picture at once. The material is its own view: the website's band and its
            // hairlines, all clipped to a ring so the middle and the outside are clear.
            panelContainer.wantsLayer = true
            panelContainer.layer?.masksToBounds = false
            panelContainer.addSubview(materialView)
            view.autoresizingMask = [.width, .height]
            panelContainer.addSubview(view)
            panel.contentView = panelContainer
        }
        panelContainer.frame = NSRect(origin: .zero, size: geometry.panelFrame.size)
        panelContainer.layer?.masksToBounds = false
        materialView.frame = panelContainer.bounds
        view.frame = panelContainer.bounds
        // This one entry point serves the Option gesture, the menu item and a quick reopen
        // alike. The icons are complete before the window is ordered front; the plate starts
        // at the entrance's first frame, and only the plate itself then moves.
        let initialDecision = initialMouse.flatMap {
            RingPointer.decision(at: $0,
                                 mode: inputMode,
                                 activeScreenFrame: activeScreenFrame,
                                 geometry: geometry,
                                 filled: session.filledSlots)
        }
        hapticTracker.reset()
        materialView.reduceMotion = reduceMotion
        materialView.selectedSlot = initialDecision?.slot
        materialView.prepare(geometry: geometry)
        view.present(geometry: geometry,
                     items: items,
                     mode: inputMode,
                     showCenterLabel: session.config.showCenterLabelOnHover,
                     decision: initialDecision,
                     iconProvider: resolver)
        syncSubArcInitialPointer(initialDecision: initialDecision, initialMouse: initialMouse)
        let opening = launch.opening()
        if case .playEntrance(let generation) = opening {
            if let container = panelContainer.layer { RingLaunchLayerDriver.resetLayer(container) }
            beginEntrance(generation: generation)
        }
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
    }

    /// Entrance driven from the shared `RingLaunchAnimation.spec`: centered scale + fade on
    /// `panelContainer`. Configuration is sampled per opening so an active ring never jumps.
    private func beginEntrance(generation: Int) {
        guard let geometry = ringView?.geometry,
              let container = panelContainer.layer else {
            settleEntrance(generation: generation)
            return
        }
        let milliseconds = session.config.entranceDurationMilliseconds
        activeLaunchMilliseconds = milliseconds

        let spec = RingLaunchAnimation.spec(
            entranceMilliseconds: milliseconds,
            reduceMotion: reduceMotion)
        let centre = CGPoint(x: geometry.plateRect.midX, y: geometry.plateRect.midY)
        RingLaunchLayerDriver.playGentleEntrance(on: container, centre: centre, spec: spec) { [weak self] in
            self?.finishEntrance(generation: generation)
        }
    }

    private func finishEntrance(generation: Int) {
        settleEntrance(generation: generation)
    }

    // MARK: - Entrance and exit

    /// Only the round that asked for this entrance may settle it.
    @discardableResult
    func settleEntrance(generation: Int) -> Bool {
        launch.entranceFinished(generation: generation) == .settled
    }

    /// Input ends before this returns. What is left is the exit animation, owned here, so no
    /// caller has to add its own delay to hide the panel.
    func beginExit() {
        switch launch.closing() {
        case .ignored:
            // Nothing is fading: an already hidden panel has nothing to take off screen
            // again, and a running fade owns the panel until its own completion.
            if launch.phase == .hidden { panel.orderOut(nil) }
        case .playExit(let generation):
            // A closing plate must not swallow a click meant for what is underneath.
            panel.ignoresMouseEvents = true
            guard let container = panelContainer.layer else {
                exitSettled(generation: generation)
                return
            }
            let spec = RingLaunchAnimation.spec(
                entranceMilliseconds: activeLaunchMilliseconds,
                reduceMotion: reduceMotion)
            let plate = ringView?.geometry?.plateRect
            let centre = plate.map { CGPoint(x: $0.midX, y: $0.midY) }
                ?? CGPoint(x: container.bounds.midX, y: container.bounds.midY)
            RingLaunchLayerDriver.playGentleExit(on: container, centre: centre, spec: spec) { [weak self] in
                self?.exitSettled(generation: generation)
            }
        }
    }

    /// An exit completion from an earlier round is ignored here, so it can never hide the ring
    /// that took its place.
    func exitSettled(generation: Int) {
        guard launch.exitFinished(generation: generation) == .settled else { return }
        panel.orderOut(nil)
        if let container = panelContainer.layer {
            RingLaunchLayerDriver.resetLayer(container)
        }
        updateCoordinator?.handleRingVisibilityDidChange()
    }

    func presentErrorAlert(_ message: String) {
        let alert = NSAlert()
        alert.messageText = RingLocalization.text(.launcherAlertTitle)
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: RingLocalization.text(.launcherAlertOK))
        alert.runModal()
    }
}
