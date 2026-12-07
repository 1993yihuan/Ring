import AppKit
import CoreGraphics
import RingCore
import SwiftUI

struct SystemHapticFeedbackPerformer: RingHapticFeedbackPerforming {
    func performAlignmentFeedback() {
        // Immediate alignment feedback avoids backlog during fast pointer sweeps and degrades
        // silently to a no-op when Force Touch hardware is unavailable.
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

final class AppCoordinator: NSObject, NSApplicationDelegate {
    private let monitor = OptionPollingMonitor()
    private let launcher = Launcher()
    /// The trigger: the saved choice, the sampler's target and the registered chord.
    private var trigger: TriggerController?
    private let hotKey = HotKeyMonitor()
    private var recognizer = OptionDoubleTapRecognizer()
    let session = RingSession()
    private var hapticTracker = RingHapticFeedbackState()
    private let hapticPerformer: any RingHapticFeedbackPerforming
    private let panel = RingPanel()
    private let overlay = RingOverlayPanel()
    private var overlayView: RingOverlayView?
    /// The screen the ring was opened on: the only place a click may launch or cancel.
    var activeScreenFrame: CGRect?
    /// Which entry opened the ring. The Option gesture releases to launch; the menu entry
    /// clicks, and keeps the whole-screen angular rule.
    var inputMode: RingInputMode = .angularClick
    /// A click collapsed the gesture but its release has not been consumed yet: the overlay
    /// stays until then so that release cannot reach the app behind it.
    private var keepingOverlayForRelease = false
    private let panelContainer = NSView()
    private let materialView = RingMaterialView(frame: .zero)
    private var ringView: RingView?
    private var settingsWindow: NSWindow?
    private var settingsModel: SettingsModel?
    private let settingsNavigation = SettingsNavigationModel()
    private var updateCoordinator: UpdateCoordinator?
    private var statusItem: NSStatusItem?
    /// Held so the right-click menu outlives the button's property, and so the listener
    /// title can still be updated while the menu is not owned by the status item.
    private var statusMenu: NSMenu?
    /// Matches a right click on the status button before it is dispatched. A status item's
    /// button hands a right click to no menu of its own, so Ring has to open it here.
    private var statusRightClickMonitor: Any?
    private var store: SlotStore?
    private var iconProvider: SlotIconProvider?
    private var dataDirectory: URL?
    /// The panel's own entrance and exit, with the generation that tells an old completion
    /// from the round now on screen.
    private var launch = RingLaunchState()
    /// Entrance timing captured when the active ring opens so entrance/exit stay paired.
    private var activeLaunchMilliseconds: Int = LauncherConfiguration.defaultEntranceDurationMilliseconds
    private lazy var previousAppTracker = PreviousAppTracker(
        ownProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
        ownBundleIdentifier: Bundle.main.bundleIdentifier
    )
    /// Per-slot return target resolved once when the ring opens so hover visuals and release action match.
    private var activeReturnTargets: [RunningAppIdentity?] = []
    private lazy var foregroundGuard = LaunchForegroundGuard(
        ownProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
        ownBundleIdentifier: Bundle.main.bundleIdentifier
    )
    private var foregroundGuardRefreshTimer: Timer?

    private static let screenLockedNotification = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlockedNotification = Notification.Name("com.apple.screenIsUnlocked")

    init(hapticPerformer: any RingHapticFeedbackPerforming = SystemHapticFeedbackPerformer()) {
        self.hapticPerformer = hapticPerformer
        super.init()
    }

    private func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Read on every use, so a preference changed while Ring runs applies to the next round
    /// (and to the animation already on screen, via the workspace notification).
    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(AppLifecyclePolicy.activationPolicy)
        NSApp.mainMenu = AppMainMenu.makeMainMenu(
            settingsTarget: self,
            settingsAction: #selector(openSettings),
            quitTarget: self,
            quitAction: #selector(quit)
        )

        let executable = URL(fileURLWithPath: Bundle.main.executablePath ?? CommandLine.arguments[0])
        // Support folder lookup is the only system query here: the choice between project
        // data/ and the user's folder lives in ProjectPaths, not at each call site.
        let supportDirectory = FileManager.default.urls(for: .applicationSupportDirectory,
                                                        in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        let dataDirectory = ProjectPaths.dataDirectory(forExecutable: executable,
                                                       supportDirectory: supportDirectory)
        self.dataDirectory = dataDirectory
        self.iconProvider = SlotIconProvider(dataDirectory: dataDirectory)
        let store = SlotStore(directory: dataDirectory)
        self.store = store
        // Built here, before the sampler starts: the trigger decides what it watches.
        let trigger = TriggerController(store: TriggerStore(directory: dataDirectory),
                                        registrar: hotKey,
                                        sink: monitor)
        self.trigger = trigger
        trigger.onChange = { [weak self] in self?.triggerChanged() }
        trigger.onSessionChange = { [weak self] in self?.syncCombinationProbe() }
        trigger.onFinish = { [weak self] in self?.combinationFinished() }
        hotKey.onPress = { [weak self] in
            // Both keys of the live combination came down. Auto-repeat and a press while the
            // settings window records change nothing: the session lives in the controller.
            guard let self, self.trigger?.hotKeyPressed() == true else { return }
            self.beginCombinationHold()
        }
        hotKey.onRelease = { [weak self] in self?.trigger?.hotKeyReleased() }
        // Only listener state is logged; no keyboard content is recorded.
        monitor.diagnosticFile = dataDirectory.appendingPathComponent("listen-diagnostics.log")

        do {
            session.update(config: try store.load())
        } catch {
            NSLog("Ring: 配置读取失败，使用空配置：%@", "\(error)")
        }

        let updater = UpdateCoordinator.makeStarted(
            dataDirectory: dataDirectory,
            isRingVisible: { [weak self] in self?.session.isVisible ?? false },
            onPresentationChange: { [weak self] _ in self?.refreshMonitorStatus() }
        )
        self.updateCoordinator = updater

        syncStatusItemVisibility(show: session.config.showMenuBarIcon)
        installMonitor()
        if let frontmost = NSWorkspace.shared.frontmostApplication.map(RunningAppIdentity.init(runningApplication:)) {
            previousAppTracker.recordActivation(frontmost)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(workspaceDidActivateApplication(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(workspaceDidTerminateApplication(_:)),
            name: NSWorkspace.didTerminateApplicationNotification,
            object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(accessibilityDisplayOptionsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil)
        // A sleep ends every gesture: nothing may fire from a press that happened before it.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemWillSleep),
            name: NSWorkspace.willSleepNotification,
            object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil)
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(systemWillSleep),
            name: Self.screenLockedNotification,
            object: nil)
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(systemDidWake),
            name: Self.screenUnlockedNotification,
            object: nil)
    }

    /// Restart a stopped sampler on activation without asking for permission.
    func applicationDidBecomeActive(_ notification: Notification) {
        refreshMonitorStatus()
        if !monitor.isRunning { installMonitor() }
        // A registration the system dropped with the old session is made again. An unchanged
        // binding keeps a hold that is really open; only a fallback takes it away, and then the
        // ring on screen is closed with it instead of waiting for a release that can no longer
        // finish anything.
        let before = trigger?.activeBinding
        trigger?.reapply()
        if let trigger, before != trigger.activeBinding, session.isVisible {
            cancelRing()
        }
        syncCombinationProbe()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if AppLifecyclePolicy.shouldOpenSettingsOnReopen(hasVisibleWindows: flag) {
            openSettings()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        AppLifecyclePolicy.terminatesAfterLastWindowClosed
    }

    func applicationWillTerminate(_ notification: Notification) {
        updateCoordinator?.stop()
        foregroundGuardRefreshTimer?.invalidate()
        foregroundGuardRefreshTimer = nil
        monitor.stop()
        trigger?.stopListening()
        removeStatusItem()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
    }

    /// Reduce Motion switched on while the ring is moving: finish the current round now, so
    /// no part of it keeps animating behind the new preference.
    @objc private func accessibilityDisplayOptionsChanged() {
        guard reduceMotion else { return }
        // A highlight fade is the shortest one, but it must not survive the switch either.
        materialView.finishHighlight()
        let generation = launch.generation
        switch launch.phase {
        case .entering:
            if let container = panelContainer.layer {
                RingLaunchLayerDriver.resetLayer(container)
            }
            // Reduce Motion takes effect now: the ring is complete at once, with no partial
            // scale or opacity left behind. Same guard as a natural completion.
            settleEntrance(generation: generation)
        case .exiting:
            if let container = panelContainer.layer {
                RingLaunchLayerDriver.removeLaunchAnimations(on: container)
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                container.opacity = 0
                container.transform = CATransform3DIdentity
                CATransaction.commit()
            }
            exitSettled(generation: generation)
        case .hidden, .shown:
            break
        }
    }

    /// A sleep ends every gesture: the ring goes, the sampler takes a new baseline and a held
    /// chord latch is dropped, so the first press after the wake is a press again.
    @objc private func systemWillSleep() {
        resetInteraction(reapplying: false)
    }

    /// The chord is registered under a new id on wake, so a press queued before the sleep cannot
    /// fire after it.
    @objc private func systemDidWake() {
        resetInteraction(reapplying: true)
        updateCoordinator?.handleSystemDidWake()
    }

    @objc private func workspaceDidActivateApplication(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        let identity = RunningAppIdentity(runningApplication: app)
        let decision = foregroundGuard.handleApplicationActivated(identity,
                                                                at: now(),
                                                                isStillInitializing: { [launcher] target in
                                                                    launcher.isTargetStillInitializing(target)
                                                                })
        switch decision {
        case .recordNormally, .externalAppActivated:
            previousAppTracker.recordActivation(identity)
        case .restoreTarget(let target, let suppressTracking):
            if !suppressTracking {
                previousAppTracker.recordActivation(identity)
            }
            let activated = launcher.activateTarget(target)
            foregroundGuard.recordCorrectionAttempt(succeeded: activated, at: now())
        }
        syncForegroundGuardRefreshTimer()
    }

    @objc private func workspaceDidTerminateApplication(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        previousAppTracker.recordTermination(processIdentifier: app.processIdentifier)
    }

    private func resetInteraction(reapplying: Bool) {
        recognizer.reset()
        foregroundGuard.clearAll()
        syncForegroundGuardRefreshTimer()
        if session.isVisible { cancelRing() }
        monitor.forwardsPointerMoves = false
        monitor.resetSamplingBaseline()
        if reapplying {
            trigger?.handleSystemWake()
            if !monitor.isRunning { installMonitor() }
        }
        syncCombinationProbe()
        refreshMonitorStatus()
    }

    // MARK: - Trigger wiring

    private func installMonitor() {
        monitor.onEvent = { [weak self] event, point in self?.handle(event, at: point) }
        monitor.onCombinationSample = { [weak self] held in self?.combinationSample(held) }
        monitor.onMouseDown = { [weak self] point in self?.handleMouseDown(at: point) }
        monitor.onPointerMove = { [weak self] point in self?.pointerMoved(to: point, from: .global) }
        monitor.onTick = { [weak self] time in self?.handleTick(time) }
        monitor.onHealthChange = { [weak self] health in self?.healthChanged(health) }
        if !monitor.start() {
            NSLog("Ring: 全局监听不可用")
        }
        refreshMonitorStatus()
    }

    /// Both keys are down: the ring behaves like the Option hold — move the pointer, let go of
    /// either key, launch what is under it.
    private func beginCombinationHold() {
        guard !session.isVisible else { return }
        showRing(mode: .holdToLaunch)
        if !session.isVisible {
            // Nothing could be shown, so the session must not stay open.
            trigger?.hotKeyCancelled()
        }
        syncCombinationProbe()
    }

    /// One hardware sample of the held combination, forwarded as is. Finishing is not decided
    /// here: the controller's single finish entry point reports it once, whichever of the two
    /// signals arrived first.
    private func combinationSample(_ held: Bool) {
        trigger?.hotKeySample(held: held)
    }

    /// The hold is over (a key came up). The pointer at this moment decides, and a launch happens
    /// at most once because the session can only finish once.
    private func combinationFinished() {
        syncCombinationProbe()
        if session.isVisible {
            releaseSelection(at: NSEvent.mouseLocation)
        } else {
            cancelRing()
        }
    }

    /// The sampler reads the keyboard only while a combination session (or the tail of one)
    /// is open; the controller is the single source of that answer.
    private func syncCombinationProbe() {
        monitor.combinationProbe = trigger?.combinationProbe
    }

    /// The trigger changed under a ring on screen, or while a double tap was half done: the
    /// ring was opened by the old binding, so it closes and no half gesture survives.
    private func triggerChanged() {
        recognizer.reset()
        if session.isVisible { cancelRing() }
        refreshMonitorStatus()
    }

    private func handle(_ event: InputEvent, at point: CGPoint) {
        // Any unrelated key or modifier change breaks a pending double tap; when the
        // ring is open it also means the user moved on, so the ring closes.
        if event == .interference {
            if session.isVisible {
                cancelRing()
            } else {
                _ = recognizer.handle(event, at: now())
            }
            return
        }
        switch recognizer.handle(event, at: now()) {
        case .triggered:
            // A ring already on screen (opened by the menu) must not be retargeted: its
            // clicks would silently become cancels and an Option release would launch.
            guard !session.isVisible else { return }
            // Second press is down: show immediately instead of waiting for the release.
            showRing(mode: .holdToLaunch)
            if !session.isVisible {
                recognizer.reset()
            }
        case .released:
            // Act on where the release happened, not on the last hover move.
            if inputMode == .holdToLaunch, session.isVisible {
                releaseSelection(at: point)
            }
        case .reset:
            // Interference, the other side arriving, or a stray press collapses the gesture.
            if inputMode == .holdToLaunch { cancelRing() }
        case .none:
            break
        }
    }

    /// Classified in RingCore so the hidden case cannot be lost again: a press while
    /// hidden must break a pending double tap; inside the panel it belongs to the
    /// panel; outside it dismisses and passes through (the tap is listen-only).
    private func handleMouseDown(at point: CGPoint?) {
        guard let point else {
            // The event's own location is unknown: never classify a click by a stale
            // pointer position, just dismiss (a no-op when the ring is hidden).
            cancelRing()
            return
        }
        // The overlay owns clicks on the ring's screen; only clicks elsewhere cancel here.
        let action = RingInteraction.mouseDownAction(isRingVisible: session.isVisible,
                                                     activeScreenFrame: activeScreenFrame,
                                                     mouse: point)
        switch action {
        case .resetRecognizer:
            recognizer.reset()
        case .cancelRing:
            cancelRing()
        case .ignore:
            break
        }
    }

    private func handleTick(_ time: TimeInterval) {
        if case .reset = recognizer.timeout(at: time) {
            // A stalled sequence was dropped; nothing to show.
        }
    }

    private func healthChanged(_ health: OptionPollingMonitor.Health) {
        refreshMonitorStatus()
        // Never leave a gesture waiting for an unseen Option release.
        if health != .running, session.isVisible { cancelRing() }
    }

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
        presentPanel(geometry: current.geometry, initialMouse: current.mouse)
        presentOverlay(on: current.frame)
    }

    /// The screen under the pointer at open time decides both where the ring is drawn and
    /// which screen may launch: another screen never starts anything.
    private func currentGeometry() -> (frame: CGRect, geometry: RingGeometry, mouse: CGPoint)? {
        let screens = NSScreen.screens
        let mouse = NSEvent.mouseLocation
        let frames = screens.map(\.frame)
        guard let index = RingLayout.screenIndex(for: mouse, screens: frames),
              let geometry = RingLayout.geometry(slotCount: session.slots.count,
                                                 mouse: mouse,
                                                 screens: frames,
                                                 visibleFrames: screens.map(\.visibleFrame)) else { return nil }
        return (screens[index].frame, geometry, mouse)
    }

    func presentPanel(geometry: RingGeometry, initialMouse: CGPoint? = nil) {
        let view = ringView ?? RingView(frame: .zero)
        let resolver = iconProvider ?? SlotIconProvider(
            dataDirectory: dataDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        )
        let returnTargets = resolvedReturnTargets(for: session.slots)
        activeReturnTargets = returnTargets
        let returnIcon: NSImage? = returnTargets.contains(where: { $0 != nil })
            ? resolver.returnToPreviousAppIcon(size: CGSize(width: 64, height: 64))
            : nil
        let items = zip(session.slots, returnTargets).map { slot, returnTarget in
            RingView.Item(name: slot.displayName,
                          icon: slot.action.map { resolver.icon(for: $0, size: CGSize(width: 64, height: 64)) },
                          isFilled: slot.isFilled,
                          hoverIcon: returnTarget != nil ? returnIcon : nil,
                          hoverTitle: returnTarget.map { PreviousAppTracker.centerReturnLabel(for: $0) })
        }
        ringView = view

        panel.setFrame(geometry.panelFrame, display: true)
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
        if let initialDecision {
            _ = hapticTracker.handlePointerUpdate(decision: initialDecision,
                                                  slots: session.slots,
                                                  isRingVisible: true,
                                                  isEnabled: false)
        }
        materialView.selectedSlot = initialDecision?.slot
        materialView.prepare(geometry: geometry)
        view.present(geometry: geometry,
                     items: items,
                     mode: inputMode,
                     showCenterLabel: session.config.showCenterLabelOnHover,
                     decision: initialDecision)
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
    private func settleEntrance(generation: Int) -> Bool {
        launch.entranceFinished(generation: generation) == .settled
    }

    /// Input ends before this returns. What is left is the exit animation, owned here, so no
    /// caller has to add its own delay to hide the panel.
    private func beginExit() {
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
    private func exitSettled(generation: Int) {
        guard launch.exitFinished(generation: generation) == .settled else { return }
        panel.orderOut(nil)
        if let container = panelContainer.layer {
            RingLaunchLayerDriver.resetLayer(container)
        }
        updateCoordinator?.handleRingVisibilityDidChange()
    }

    // MARK: - Screen-wide selection

    /// The ring's screen becomes the input surface. It draws nothing: the visible ring
    /// keeps the geometry RingLayout gave it, and the panel never activates Ring.
    private func presentOverlay(on screenFrame: CGRect) {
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
        overlay.setFrame(screenFrame, display: false)
        overlayView = view
        overlay.orderFrontRegardless()
        view.frame = NSRect(origin: .zero, size: screenFrame.size)
    }

    /// One move, from one named source. `RingPointerRouting` decides whether that source may
    /// drive the highlight in the current mode, so a queued global move cannot overwrite the
    /// overlay's newer position (or the other way round).
    func pointerMoved(to point: CGPoint, from source: RingPointerSource) {
        guard RingPointerRouting.acceptsMove(from: source, mode: inputMode, ringVisible: session.isVisible),
              let decision = currentDecision(at: point) else { return }
        show(decision: decision)
        if hapticTracker.handlePointerUpdate(decision: decision,
                                             slots: session.slots,
                                             isRingVisible: session.isVisible,
                                             isEnabled: session.config.hapticFeedbackEnabled) {
            hapticPerformer.performAlignmentFeedback()
        }
    }

    /// The highlight lives in two views: the icon that grows and the wash on the band. One
    /// call moves both, so they can never point at different slots.
    private func show(decision: RingPointerDecision?) {
        if decision == nil {
            hapticTracker.reset()
        }
        ringView?.decision = decision
        materialView.selectedSlot = decision?.slot
    }

    /// The release decides from where the release happened. An unknown position can only
    /// cancel: a launch is never inferred from a stale highlight.
    func releaseSelection(at point: CGPoint) {
        // The release point was captured with the release event; without a ring to judge
        // it against there is nothing to launch. The ring's own circle and centre decide —
        // the gesture is not clipped to the screen the ring was opened on.
        guard let geometry = ringView?.geometry else {
            cancelRing()
            return
        }
        let filled = session.filledSlots
        switch RingPointer.holdSelection(point, geometry: geometry, filled: filled).action {
        case .launch(let index):
            selectSlot(index)
        case .cancel, .otherScreen:
            cancelRing()
        }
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
        guard let geometry = ringView?.geometry else {
            session.cancel()
            hidePanel(keepOverlayForRelease: true)
            return
        }
        switch RingPointer.holdClickSelection(point, geometry: geometry, filled: session.filledSlots).action {
        case .launch(let index):
            selectSlot(index, keepOverlayForRelease: true)
        case .cancel, .otherScreen:
            session.cancel()
            hidePanel(keepOverlayForRelease: true)
        }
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
        overlay.orderOut(nil)
        inputMode = .angularClick
        monitor.forwardsPointerMoves = false
    }

    private func pointerClicked(at point: CGPoint) {
        if inputMode == .holdToLaunch {
            // The gesture commits on release; a click means the user is not doing that.
            cancelRing()
            return
        }
        guard let decision = currentDecision(at: point) else { return }
        switch decision.action {
        case .launch(let index):
            selectSlot(index)
        case .cancel:
            cancelRing()
        case .otherScreen:
            break
        }
    }

    private func currentDecision(at point: CGPoint) -> RingPointerDecision? {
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
        clearHighlight()
    }

    private func resolvedReturnTargets(for slots: [Slot]) -> [RunningAppIdentity?] {
        let frontmost = NSWorkspace.shared.frontmostApplication.map(RunningAppIdentity.init(runningApplication:))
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

    private func selectSlot(_ index: Int, keepOverlayForRelease: Bool = false) {
        let returnTarget = activeReturnTargets.indices.contains(index) ? activeReturnTargets[index] : nil
        switch session.click(slot: index) {
        case .launch(let request):
            let launchGeneration = session.launchGeneration
            let launchTarget = launcher.targetIdentity(for: request.action, returnTarget: returnTarget)
            foregroundGuard.beginLaunch(generation: launchGeneration,
                                        target: launchTarget,
                                        at: now(),
                                        isStillInitializing: { [launcher] target in
                                            launcher.isTargetStillInitializing(target)
                                        })
            syncForegroundGuardRefreshTimer()
            hidePanel(keepOverlayForRelease: keepOverlayForRelease)
            let completeLaunch: (LaunchTargetIdentity?, String?) -> Void = { [weak self] resolvedTarget, error in
                guard let self else { return }
                let timestamp = self.now()
                let isCurrent = self.session.launchFinished(generation: launchGeneration, error: error)
                let guardDecision = self.foregroundGuard.launchDidComplete(
                    generation: launchGeneration,
                    resolvedTarget: resolvedTarget,
                    error: error,
                    at: timestamp,
                    isStillInitializing: { [launcher = self.launcher] target in
                        launcher.isTargetStillInitializing(target)
                    })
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
            if case .systemAction(.lockScreen) = request.action {
                recognizer.reset()
                foregroundGuard.clearAll()
                syncForegroundGuardRefreshTimer()
                trigger?.hotKeyCancelled()
                syncCombinationProbe()
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.launcher.launch(request.action, completion: completeLaunch)
                }
                return
            }
            launcher.launch(request.action, completion: completeLaunch)
        case .emptySlot, .busy, .ignored:
            hidePanel(keepOverlayForRelease: keepOverlayForRelease)
        }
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

    private func syncForegroundGuardRefreshTimer() {
        if foregroundGuard.isGuarding {
            guard foregroundGuardRefreshTimer == nil else { return }
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.foregroundGuard.refresh(at: self.now(), isStillInitializing: { [launcher = self.launcher] target in
                    launcher.isTargetStillInitializing(target)
                })
                if !self.foregroundGuard.isGuarding {
                    self.foregroundGuardRefreshTimer?.invalidate()
                    self.foregroundGuardRefreshTimer = nil
                }
            }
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

    private func hidePanel(keepOverlayForRelease: Bool = false) {
        if !keepOverlayForRelease {
            // The overlay goes at once so no click is caught; the plate fades out on its own.
            overlay.orderOut(nil)
        }
        beginExit()
        show(decision: nil)
        activeScreenFrame = nil
        activeReturnTargets = []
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

    private func presentErrorAlert(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "无法执行操作"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    // MARK: - Status item

    func syncStatusItemVisibility(show: Bool) {
        switch StatusItemVisibilityPolicy.action(show: show, hasStatusItem: statusItem != nil) {
        case .build:
            buildStatusItem()
        case .ensureVisible:
            statusItem?.isVisible = true
            installStatusRightClickMonitor()
            refreshMonitorStatus()
        case .remove:
            removeStatusItem()
        case .noop:
            if statusRightClickMonitor != nil {
                removeStatusItem()
            }
        }
    }

    func removeStatusItem() {
        if let statusRightClickMonitor {
            NSEvent.removeMonitor(statusRightClickMonitor)
        }
        statusRightClickMonitor = nil
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil
        statusMenu = nil
    }

    private func buildStatusItem() {
        removeStatusItem()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.isVisible = true
        if let button = item.button {
            button.image = StatusItemIcon.makeImage(hasBadge: updateCoordinator?.presentation.showStatusBadge == true)
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
            button.target = self
            button.action = #selector(statusItemLeftClick)
            button.sendAction(on: [.leftMouseUp])
        }
        // A status item with a menu never sends its button's action: the system shows the
        // menu on either click. The button is therefore left without a menu, its action is
        // the left click, and the right click is opened by the match below. Measured against
        // a real status button: attaching the menu to the button as a view menu, or adding
        // .rightMouseUp to sendAction(on:), opens nothing on a right click.
        statusMenu = NSMenu()
        statusItem = item
        installStatusRightClickMonitor()
        refreshMonitorStatus()
    }

    /// Only this process's right clicks, only in the status bar's own window, only inside the
    /// button: anything else is returned unchanged and keeps its normal path.
    private func installStatusRightClickMonitor() {
        guard statusRightClickMonitor == nil else { return }
        statusRightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown]) { [weak self] event in
            // The window is bound here, not compared later: two nil windows are equal, so a
            // button that is not attached to a status bar window, or an event that has no
            // window, would otherwise be taken for the button's own click.
            guard let self,
                  let button = self.statusItem?.button,
                  let statusWindow = button.window,
                  let menu = self.statusMenu
            else { return event }
            let point = button.convert(event.locationInWindow, from: nil)
            guard StatusItemRightClick.belongs(windowMatches: event.window === statusWindow,
                                               point: point,
                                               buttonBounds: button.bounds)
            else { return event }
            // The real flip decides which edge is the bottom: a flipped button grows down, so
            // its maxY is the edge the menu opens under.
            let menuEdge = button.isFlipped ? button.bounds.maxY : button.bounds.minY
            // Menu tracking runs its own loop: the click must not continue to the button, or
            // the button would see it again while the menu is open.
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: menuEdge), in: button)
            return nil
        }
    }

    /// The menu no longer carries a listener entry, so its tool tip is the only place the
    /// trigger and the listener's health are stated.
    private func refreshMonitorStatus() {
        let name = trigger?.activeTitle ?? "双击 Option"
        updateCoordinator?.applyStatusPresentation(
            to: statusItem, menu: statusMenu, monitorRunning: monitor.isRunning, triggerName: name,
            settingsTarget: self, openSettingsAction: #selector(openSettings),
            openAboutAction: #selector(openAboutSettings), quitAction: #selector(quit)
        )
    }

    @objc private func statusItemLeftClick() { openSettings() }
    @objc private func openSettings() { showSettings(section: nil) }
    @objc private func openAboutSettings() { showSettings(section: .about) }

    private func showSettings(section: SettingsSection?) {
        if let section { settingsNavigation.selection = section }
        if session.isVisible { cancelRing() }
        if settingsWindow == nil {
            // No fallback to a system temporary directory: settings must write the real
            // project configuration or fail loudly, never outside the project.
            guard let store = self.store else {
                presentErrorAlert("配置目录未就绪，无法打开设置。请重启 Ring。")
                return
            }
            let model = SettingsModel(config: session.config, store: store)
            model.onConfigChange = { [weak self] config in
                self?.applyConfiguration(config)
            }
            settingsModel = model
            guard let trigger else {
                presentErrorAlert("触发设置未就绪，无法打开设置。请重启 Ring。")
                return
            }
            let window = SettingsRootView(model: model, trigger: trigger, navigation: settingsNavigation, updateCoordinator: updateCoordinator).makeWindow()
            // A window the screen under it can hold, and a minimum that still fits there.
            // Reopening reuses this window, so the size the user dragged is kept.
            let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
                ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
            window.setContentSize(SettingsWindowGeometry.contentSize(fitting: visible))
            window.contentMinSize = SettingsWindowGeometry.minimumSize(fitting: visible)
            window.setFrameOrigin(SettingsWindowGeometry.centeredOrigin(windowFrame: window.frame,
                                                                       fitting: visible))
            settingsWindow = window
        }
        if NSApp.isHidden {
            NSApp.unhide(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        // A minimised window would stay in the Dock: ordering it front is not enough.
        if settingsWindow?.isMiniaturized == true {
            settingsWindow?.deminiaturize(nil)
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func applyConfiguration(_ config: LauncherConfiguration) {
        let countChanged = config.visibleSlotCount != session.visibleSlotCount
        session.update(config: config)
        ringView?.showCenterLabel = config.showCenterLabelOnHover
        syncStatusItemVisibility(show: config.showMenuBarIcon)
        // A visible ring was drawn for the old count: close it instead of pairing
        // that geometry with the new slot list. The next open uses the new value.
        if countChanged { cancelRing() }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
