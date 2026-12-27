import AppKit
import CoreGraphics
import RingCore
import SwiftUI

struct SystemHapticFeedbackPerformer: RingHapticFeedbackPerforming {
    func performSelectionFeedback() {
        // Immediate level-change feedback uses the clearest public Force Touch detent while
        // avoiding backlog during fast pointer sweeps, and degrades silently to a no-op when
        // Force Touch hardware is unavailable.
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}

@MainActor
final class AppCoordinator: NSObject, NSApplicationDelegate {
    let monitor = OptionPollingMonitor()
    let launcher = Launcher()
    let badgeMonitor = RunningAppBadgeMonitor()
    /// The trigger: the saved choice, the sampler's target and the registered chord.
    var trigger: TriggerController?
    private let hotKey = HotKeyMonitor()
    var recognizer = OptionDoubleTapRecognizer()
    let session = RingSession()
    var hapticTracker = RingHapticFeedbackState()
    let hapticPerformer: any RingHapticFeedbackPerforming
    let panel = RingPanel()
    let overlay = RingOverlayPanel()
    var overlayView: RingOverlayView?
    var overlayShrinkTask: Task<Void, Never>?
    let subArcPanel = RingSubArcPanel()
    var subArcView: RingSubArcView?
    var subArcState = RingSubArcState.collapsed
    var subArcPresentationSnapshot: SubArcPresentationSnapshot?
    var subArcCachedFolder: SlotFolder?
    var subArcCachedReturnEnabled: Bool = false
    var subArcCachedFrontmostIdentity: RunningAppIdentity?
    var subArcCachedShowAppBadges: Bool = LauncherConfiguration.defaultShowAppBadges
    var subArcCachedBadgeSnapshot: SlotBadgeSnapshot = .empty
    var subArcDebounceTask: Task<Void, Never>?
    /// Browser-tab second ring: snapshots are keyed by main-ring slot and live for one ring round.
    var browserTabSnapshots: [Int: BrowserTabSnapshot] = [:]
    var browserTabUnavailable: Set<Int> = []
    var browserTabProbeInFlight: Set<Int> = []
    var browserTabProbeTasks: [Int: Task<Void, Never>] = [:]
    var browserTabProbeGeneration: UInt64 = 0
    var browserTabArcPresentationSnapshot: BrowserTabArcPresentationSnapshot?
    var latestPointerScreenLocation: CGPoint?
    var activeFrontmostIdentity: RunningAppIdentity?
    var activeBadgeSnapshot: SlotBadgeSnapshot = .empty
    /// The screen the ring was opened on: the only place a click may launch or cancel.
    var activeScreenFrame: CGRect?
    /// The usable visible area (`visibleFrame`) of the screen the ring was opened on,
    /// excluding menu bar and Dock for main-ring and outer-arc edge avoidance.
    var activeScreenVisibleFrame: CGRect?
    /// Which entry opened the ring. The Option gesture releases to launch; the menu entry
    /// clicks, and keeps the whole-screen angular rule.
    var inputMode: RingInputMode = .angularClick
    /// A click collapsed the gesture but its release has not been consumed yet: the overlay
    /// stays until then so that release cannot reach the app behind it.
    var keepingOverlayForRelease = false
    let panelContainer = NSView()
    let materialView = RingMaterialView(frame: .zero)
    var ringView: RingView?
    lazy var settingsController = SettingsWindowController(
        storeProvider: { [weak self] in self?.store },
        configProvider: { [weak self] in self?.session.config ?? .empty() },
        brokenSlotIDsProvider: { [weak self] in self?.brokenSlotIDs ?? [] },
        triggerProvider: { [weak self] in self?.trigger },
        iconProvider: { [weak self] in self?.iconProvider },
        updateCoordinatorProvider: { [weak self] in self?.updateCoordinator },
        onConfigChange: { [weak self] config in self?.applyConfiguration(config) },
        onBrokenSlotIDsChange: { [weak self] ids in self?.brokenSlotIDs = ids },
        onMissingDependency: { [weak self] message in self?.presentErrorAlert(message) },
        onWillOpen: { [weak self] in if self?.session.isVisible == true { self?.cancelRing() } }
    )
    var updateCoordinator: UpdateCoordinator?
    var brokenSlotIDs: Set<UUID> = []
    private var startupHealTask: Task<Void, Never>?
    var statusItem: NSStatusItem?
    /// Held so the right-click menu outlives the button's property, and so the listener
    /// title can still be updated while the menu is not owned by the status item.
    var statusMenu: NSMenu?
    /// Matches a right click on the status button before it is dispatched. A status item's
    /// button hands a right click to no menu of its own, so Ring has to open it here.
    var statusRightClickMonitor: Any?
    private var store: SlotStore?
    var iconProvider: SlotIconProvider?
    var dataDirectory: URL?
    /// The panel's own entrance and exit, with the generation that tells an old completion
    /// from the round now on screen.
    var launch = RingLaunchState()
    /// Entrance timing captured when the active ring opens so entrance/exit stay paired.
    var activeLaunchMilliseconds: Int = LauncherConfiguration.defaultEntranceDurationMilliseconds
    lazy var previousAppTracker = PreviousAppTracker(
        ownProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
        ownBundleIdentifier: Bundle.main.bundleIdentifier
    )
    /// Per-slot return target resolved once when the ring opens so hover visuals and release action match.
    var activeReturnTargets: [RunningAppIdentity?] = []
    lazy var foregroundGuard = LaunchForegroundGuard(
        ownProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
        ownBundleIdentifier: Bundle.main.bundleIdentifier
    )
    var foregroundGuardRefreshTimer: Timer?

    private static let screenLockedNotification = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlockedNotification = Notification.Name("com.apple.screenIsUnlocked")

    init(hapticPerformer: any RingHapticFeedbackPerforming = SystemHapticFeedbackPerformer()) {
        self.hapticPerformer = hapticPerformer
        super.init()
    }

    func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Cached accessibility preference, updated via workspace notification and activation.
    private(set) var reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    func applicationDidFinishLaunching(_ notification: Notification) {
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

        do {
            session.update(config: try store.load())
        } catch {
            NSLog("Ring: 配置读取失败，使用空配置：%@", "\(error)")
        }

        launcher.onReferenceHealed = { [weak self] healed in
            self?.handleHealedReference(healed)
        }
        scheduleBackgroundPathHealing()

        // Apply normalized activation policy and menu bar visibility after loading config so
        // menu-bar-only launches never flash a Dock icon before switching to `.accessory`.
        applyActivationPolicy(showDockIcon: session.config.showDockIcon)
        AppLocalization.shared.onResolvedLanguageChange = { [weak self] _ in
            self?.refreshLocalizedAppKitSurface()
        }
        AppLocalization.shared.apply(appLanguage: session.config.appLanguage)
        refreshLocalizedAppKitSurface()
        applyAppearanceMode(session.config.appearanceMode)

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

        self.iconProvider?.prewarm(slots: session.slots, isDark: effectiveRingIsDark)
        badgeMonitor.onSnapshotChange = { [weak self] snapshot in
            self?.applyUpdatedBadgeSnapshot(snapshot)
        }
        badgeMonitor.updateTargets(for: session.slots, showBadges: session.config.showAppBadges)
        WebMetadataFetcher.pruneOrphanedFaviconsInBackground(
            dataDirectory: dataDirectory,
            configuration: session.config
        )
        CustomIconImageStore.pruneOrphanedCustomIconsInBackground(
            dataDirectory: dataDirectory,
            configuration: session.config
        )

        let updater = UpdateCoordinator.makeStarted(
            dataDirectory: dataDirectory,
            isRingVisible: { [weak self] in self?.session.isVisible ?? false },
            onPresentationChange: { [weak self] _ in self?.refreshMonitorStatus() }
        )
        self.updateCoordinator = updater

        syncStatusItemVisibility(show: session.config.showMenuBarIcon)
        installMonitor()
        scheduleIdleOffscreenPrewarm()
        if let frontmost = NSWorkspace.shared.frontmostApplication.map(RunningAppIdentity.init(runningApplication:)) {
            previousAppTracker.recordActivation(frontmost)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(workspaceDidLaunchApplication(_:)),
            name: NSWorkspace.didLaunchApplicationNotification,
            object: nil)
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
        SystemAppearanceCache.shared.refresh()
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        materialView.reduceMotion = reduceMotion
        subArcView?.reduceMotion = reduceMotion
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
        startupHealTask?.cancel()
        startupHealTask = nil
        overlayShrinkTask?.cancel()
        overlayShrinkTask = nil
        settingsController.invalidate()
        updateCoordinator?.stop()
        foregroundGuardRefreshTimer?.invalidate()
        foregroundGuardRefreshTimer = nil
        badgeMonitor.stop()
        monitor.stop()
        trigger?.stopListening()
        removeStatusItem()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
    }

    /// Reduce Motion switched on while the ring is moving: finish the current round now, so
    /// no part of it keeps animating behind the new preference.
    @objc private func accessibilityDisplayOptionsChanged() {
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        materialView.reduceMotion = reduceMotion
        subArcView?.reduceMotion = reduceMotion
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

    @objc private func workspaceDidLaunchApplication(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        badgeMonitor.handleApplicationLaunched(RunningAppInfo(
            processIdentifier: app.processIdentifier,
            bundleIdentifier: app.bundleIdentifier,
            bundlePath: app.bundleURL?.path
        ))
    }

    @objc private func workspaceDidActivateApplication(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        badgeMonitor.handleApplicationActivated(RunningAppInfo(
            processIdentifier: app.processIdentifier,
            bundleIdentifier: app.bundleIdentifier,
            bundlePath: app.bundleURL?.path
        ))
        let identity = RunningAppIdentity(runningApplication: app)
        let decision = foregroundGuard.handleApplicationActivated(identity,
                                                                at: now(),
                                                                isStillInitializing: launcher.makeInitializationChecker())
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
        badgeMonitor.handleApplicationTerminated(processIdentifier: app.processIdentifier)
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
    func syncCombinationProbe() {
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

    func applyConfiguration(_ config: LauncherConfiguration) {
        let previousConfig = session.config
        let countChanged = config.visibleSlotCount != session.visibleSlotCount
        session.update(config: config)
        if previousConfig.appearanceMode != session.config.appearanceMode {
            applyAppearanceMode(session.config.appearanceMode)
        }
        if previousConfig.appLanguage != session.config.appLanguage {
            AppLocalization.shared.apply(appLanguage: session.config.appLanguage)
        }
        let cachePlan = SlotIconCacheChangePolicy.plan(previous: previousConfig, next: session.config)
        if cachePlan.shouldInvalidateAll { iconProvider?.invalidateCache() }
        if previousConfig.appearanceMode != session.config.appearanceMode {
            iconProvider?.prewarm(slots: session.slots, isDark: effectiveRingIsDark)
        } else if cachePlan.needsPrewarm {
            iconProvider?.prewarm(slots: cachePlan.slotsToPrewarm, isDark: effectiveRingIsDark)
        }
        badgeMonitor.updateTargets(for: session.slots, showBadges: session.config.showAppBadges)
        if previousConfig.slots != session.config.slots, let dataDirectory {
            WebMetadataFetcher.pruneOrphanedFaviconsInBackground(
                dataDirectory: dataDirectory,
                configuration: session.config
            )
            CustomIconImageStore.pruneOrphanedCustomIconsInBackground(
                dataDirectory: dataDirectory,
                configuration: session.config
            )
        }
        ringView?.showCenterLabel = session.config.showCenterLabelOnHover
        if previousConfig.showDockIcon != session.config.showDockIcon {
            applyActivationPolicy(showDockIcon: session.config.showDockIcon, restoreSettingsFocusIfVisible: true)
        }
        syncStatusItemVisibility(show: session.config.showMenuBarIcon)
        // A visible ring was drawn for the old count: close it instead of pairing
        // that geometry with the new slot list. The next open uses the new value.
        if countChanged { cancelRing() }
    }

    func applyActivationPolicy(showDockIcon: Bool, restoreSettingsFocusIfVisible: Bool = false) {
        guard let app = NSApp else { return }
        let targetPolicy = AppLifecyclePolicy.activationPolicy(showDockIcon: showDockIcon)
        if app.activationPolicy() != targetPolicy {
            app.setActivationPolicy(targetPolicy)
        }
        if restoreSettingsFocusIfVisible {
            settingsController.restoreFrontmostIfVisible()
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.settingsController.restoreFrontmostIfVisible()
                }
            }
        }
    }

    var effectiveRingIsDark: Bool {
        switch session.config.appearanceMode {
        case .system:
            return SystemAppearanceCache.shared.isDark
        case .light:
            return false
        case .dark:
            return true
        }
    }

    func applyAppearanceMode(_ mode: AppearanceMode) {
        guard let app = NSApp else { return }
        let target = mode.nsAppearance
        if app.appearance?.name != target?.name {
            app.appearance = target
        }
    }

    func refreshLocalizedAppKitSurface() {
        NSApp?.mainMenu = AppMainMenu.makeMainMenu(
            settingsTarget: self,
            settingsAction: #selector(openSettings),
            quitTarget: self,
            quitAction: #selector(quit)
        )
        settingsController.updateLocalizedTitle()
        updateCoordinator?.updatePromptWindowTitle()
        refreshMonitorStatus()
    }

    func applyUpdatedBadgeSnapshot(_ snapshot: SlotBadgeSnapshot) {
        guard session.isVisible else { return }
        activeBadgeSnapshot = snapshot
        let showBadges = session.config.showAppBadges
        let mainBadges = session.slots.map { slot in
            showBadges ? slot.action.flatMap { snapshot.badge(for: $0) } : nil
        }
        ringView?.updateBadges(mainBadges)

        if subArcPanel.isVisible,
           let folderSlot = subArcState.expandedFolderSlot,
           session.slots.indices.contains(folderSlot),
           case .folder(let folder)? = session.slots[folderSlot].action {
            subArcCachedBadgeSnapshot = snapshot
            let subBadges = folder.items.map { item in
                showBadges ? snapshot.badge(for: item.action) : nil
            }
            subArcView?.updateBadges(subBadges)
        }
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    func scheduleBackgroundPathHealing() {
        startupHealTask?.cancel()
        let snapshot = session.config
        startupHealTask = Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .utility) {
                SlotPathResolver.healConfiguration(snapshot)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.brokenSlotIDs = result.brokenSlotIDs
            if result.healed, self.session.config == snapshot {
                self.persistAndApplyHealedConfiguration(result.configuration, brokenSlotIDs: result.brokenSlotIDs)
            } else {
                self.settingsController.syncExternalConfiguration(self.session.config, brokenSlotIDs: self.brokenSlotIDs)
            }
        }
    }

    func handleHealedReference(_ healed: HealedSlotReference) {
        let updated = SlotPathHealer.applying([healed], in: session.config)
        guard updated != session.config else { return }
        persistAndApplyHealedConfiguration(updated, brokenSlotIDs: brokenSlotIDs)
        scheduleBackgroundPathHealing()
    }

    private func persistAndApplyHealedConfiguration(_ updated: LauncherConfiguration, brokenSlotIDs: Set<UUID>) {
        if let store {
            do {
                try store.save(updated)
            } catch {
                NSLog("Ring: 路径自愈持久化失败：%@", "\(error)")
                return
            }
        }
        self.brokenSlotIDs = brokenSlotIDs
        applyConfiguration(updated)
        settingsController.syncExternalConfiguration(updated, brokenSlotIDs: brokenSlotIDs)
    }
}
