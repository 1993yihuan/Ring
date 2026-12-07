import AppKit
import Foundation
import RingCore

/// Coordinates background update checks, persistent reminder/skip state, status/Dock/sidebar
/// badges, and the lightweight update prompt window without bloating `AppCoordinator`.
final class UpdateCoordinator: ObservableObject {
    let updateModel: UpdateModel
    @Published private(set) var state: UpdateReminderState
    @Published private(set) var presentation: UpdateReminderPresentation = .none

    var onPresentationChange: ((UpdateReminderPresentation) -> Void)?

    private let store: UpdateReminderStore
    private let isRingVisible: () -> Bool
    private let nowProvider: () -> Date
    private var launchTimer: Timer?
    private var periodicTimer: Timer?
    private var wakeWorkItem: DispatchWorkItem?
    private var deferredPromptWorkItem: DispatchWorkItem?
    private var isBackgroundCheckInFlight = false
    private var hasDeferredPrompt = false
    private lazy var promptController = UpdatePromptWindowController(
        updateModel: updateModel,
        onRemindLater: { [weak self] version in
            self?.remindLater(version: version)
        },
        onSkipVersion: { [weak self] version in
            self?.skipVersion(version)
        }
    )

    init(dataDirectory: URL,
         updateModel: UpdateModel? = nil,
         isRingVisible: @escaping () -> Bool,
         nowProvider: @escaping () -> Date = { Date() }) {
        let store = UpdateReminderStore(directory: dataDirectory)
        self.store = store
        let resolvedModel = MainActor.assumeIsolated { updateModel ?? UpdateModel() }
        self.updateModel = resolvedModel
        self.isRingVisible = isRingVisible
        self.nowProvider = nowProvider
        let loaded: UpdateReminderState
        do {
            loaded = try store.load()
        } catch {
            NSLog("Ring: 更新提醒状态读取失败，使用默认配置：%@", "\(error)")
            loaded = .empty
        }
        let currentVersion = MainActor.assumeIsolated { resolvedModel.currentVersion }
        let reconciled = UpdateReminderPolicy.reconciledState(
            forCurrentVersion: currentVersion,
            state: loaded
        )
        self.state = reconciled
        if reconciled != loaded {
            persistState()
        }
        bindUpdateModel()
    }

    var autoCheckEnabled: Bool {
        state.settings.autoCheckEnabled
    }

    var skippedVersion: SemanticVersion? {
        state.skippedVersion
    }

    static func makeStarted(dataDirectory: URL,
                            isRingVisible: @escaping () -> Bool,
                            onPresentationChange: @escaping (UpdateReminderPresentation) -> Void) -> UpdateCoordinator {
        let coordinator = UpdateCoordinator(dataDirectory: dataDirectory, isRingVisible: isRingVisible)
        coordinator.onPresentationChange = onPresentationChange
        coordinator.start()
        return coordinator
    }

    func start() {
        if let cached = state.cachedCandidate {
            MainActor.assumeIsolated {
                updateModel.restoreCachedCandidateIfNeeded(cached)
            }
        }
        refreshPresentation(allowPrompt: false)

        launchTimer?.invalidate()
        launchTimer = Timer.scheduledTimer(
            withTimeInterval: UpdateReminderSettings.defaultLaunchDelaySeconds,
            repeats: false
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.evaluateBackgroundCheck(allowPrompt: true)
            }
        }

        periodicTimer?.invalidate()
        let periodic = Timer.scheduledTimer(
            withTimeInterval: 60 * 60,
            repeats: true
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.evaluateBackgroundCheck(allowPrompt: true)
            }
        }
        periodic.tolerance = 5 * 60
        periodicTimer = periodic
    }

    func stop() {
        launchTimer?.invalidate()
        launchTimer = nil
        periodicTimer?.invalidate()
        periodicTimer = nil
        wakeWorkItem?.cancel()
        wakeWorkItem = nil
        deferredPromptWorkItem?.cancel()
        deferredPromptWorkItem = nil
        promptController.dismiss()
    }

    func handleSystemDidWake() {
        wakeWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.evaluateBackgroundCheck(allowPrompt: true)
            }
        }
        wakeWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: item)
    }

    func handleRingVisibilityDidChange() {
        guard !isRingVisible(), hasDeferredPrompt else { return }
        hasDeferredPrompt = false
        deferredPromptWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, !self.isRingVisible() else {
                    self?.hasDeferredPrompt = true
                    return
                }
                self.presentPromptWindowIfEligible()
            }
        }
        deferredPromptWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: item)
    }

    func setAutoCheckEnabled(_ enabled: Bool) {
        guard state.settings.autoCheckEnabled != enabled else { return }
        state.settings.autoCheckEnabled = enabled
        persistState()
        if enabled {
            evaluateBackgroundCheck(allowPrompt: true)
        }
    }

    func restoreSkippedVersion() {
        guard state.skippedVersion != nil else { return }
        state = UpdateReminderPolicy.clearingSkippedVersion(state: state)
        persistState()
        if let cached = state.cachedCandidate {
            MainActor.assumeIsolated {
                updateModel.restoreCachedCandidateIfNeeded(cached)
            }
        }
        refreshPresentation(allowPrompt: false)
    }

    func remindLater(version: SemanticVersion) {
        state = UpdateReminderPolicy.recordingRemindLater(
            state: state,
            version: version,
            now: nowProvider()
        )
        persistState()
        refreshPresentation(allowPrompt: false)
    }

    func skipVersion(_ version: SemanticVersion) {
        state = UpdateReminderPolicy.recordingSkipVersion(state: state, version: version)
        persistState()
        refreshPresentation(allowPrompt: false)
    }

    func applyStatusPresentation(to statusItem: NSStatusItem?,
                                 menu: NSMenu?,
                                 monitorRunning: Bool,
                                 triggerName: String,
                                 settingsTarget: AnyObject,
                                 openSettingsAction: Selector,
                                 openAboutAction: Selector,
                                 quitAction: Selector) {
        if let button = statusItem?.button {
            button.image = StatusItemIcon.makeImage(hasBadge: presentation.showStatusBadge)
            var tip = monitorRunning
                ? "Ring：\(triggerName) 监听运行中"
                : "Ring：\(triggerName) 监听不可用"
            if let candidate = presentation.availableCandidate {
                tip += "\n发现新版本 v\(candidate.version.description)"
            }
            button.toolTip = tip
        }

        if let menu {
            menu.removeAllItems()
            if let candidate = presentation.availableCandidate {
                let updateItem = NSMenuItem(
                    title: "发现新版本 v\(candidate.version.description)…",
                    action: openAboutAction,
                    keyEquivalent: ""
                )
                updateItem.target = settingsTarget
                menu.addItem(updateItem)
                menu.addItem(.separator())
            }
            let settingsItem = NSMenuItem(title: "设置…", action: openSettingsAction, keyEquivalent: ",")
            settingsItem.target = settingsTarget
            menu.addItem(settingsItem)
            menu.addItem(.separator())
            let quitItem = NSMenuItem(title: "退出 Ring", action: quitAction, keyEquivalent: "q")
            quitItem.target = settingsTarget
            menu.addItem(quitItem)
        }

        NSApp.dockTile.badgeLabel = presentation.showDockBadge ? "1" : nil
    }

    // MARK: - Private

    private func bindUpdateModel() {
        MainActor.assumeIsolated {
            updateModel.onManualCheckCompleted = { [weak self] result in
                guard let self else { return }
                let now = self.nowProvider()
                let currentVersion = MainActor.assumeIsolated { self.updateModel.currentVersion }
                switch result {
                case .success(let (outcome, etag)):
                    self.state = UpdateReminderPolicy.recordingManualSuccess(
                        state: self.state,
                        outcome: outcome,
                        etag: etag,
                        currentVersion: currentVersion,
                        now: now
                    )
                    self.persistState()
                    self.refreshPresentation(allowPrompt: false)
                case .failure:
                    break
                }
            }
        }
    }

    private func evaluateBackgroundCheck(allowPrompt: Bool) {
        let now = nowProvider()
        let currentVersion = MainActor.assumeIsolated { updateModel.currentVersion }
        let reconciled = UpdateReminderPolicy.reconciledState(
            forCurrentVersion: currentVersion,
            state: state
        )
        if reconciled != state {
            state = reconciled
            persistState()
        }

        let isBusy = MainActor.assumeIsolated { updateModel.isBusy }
        guard !isBusy, !isBackgroundCheckInFlight else { return }
        guard UpdateReminderPolicy.shouldRunBackgroundCheck(now: now, state: state) else {
            refreshPresentation(allowPrompt: allowPrompt)
            return
        }

        isBackgroundCheckInFlight = true
        MainActor.assumeIsolated {
            updateModel.performBackgroundCheck(ifNoneMatch: state.etag) { [weak self] result in
                guard let self else { return }
                defer { self.isBackgroundCheckInFlight = false }
                let checkedAt = self.nowProvider()
                let current = MainActor.assumeIsolated { self.updateModel.currentVersion }
                switch result {
                case .success(.superseded):
                    return
                case .failure:
                    self.state = UpdateReminderPolicy.recordingBackgroundFailure(state: self.state, now: checkedAt)
                    self.persistState()
                case .success(.notModified(let etag)):
                    self.state = UpdateReminderPolicy.recordingBackgroundNotModified(
                        state: self.state,
                        etag: etag,
                        currentVersion: current,
                        now: checkedAt
                    )
                    self.persistState()
                    if let cached = self.state.cachedCandidate {
                        MainActor.assumeIsolated {
                            self.updateModel.restoreCachedCandidateIfNeeded(cached)
                        }
                    }
                    self.refreshPresentation(allowPrompt: allowPrompt)
                case .success(.modified(let outcome, let etag)):
                    self.state = UpdateReminderPolicy.recordingBackgroundSuccess(
                        state: self.state,
                        outcome: outcome,
                        etag: etag,
                        currentVersion: current,
                        now: checkedAt
                    )
                    self.persistState()
                    self.refreshPresentation(allowPrompt: allowPrompt)
                }
            }
        }
    }

    private func refreshPresentation(allowPrompt: Bool) {
        let candidate = activeCandidateFromModelOrCache()
        let currentVersion = MainActor.assumeIsolated { updateModel.currentVersion }
        let next = UpdateReminderPolicy.presentation(
            for: candidate,
            currentVersion: currentVersion,
            now: nowProvider(),
            state: state
        )
        let changed = next != presentation
        presentation = next
        if changed {
            onPresentationChange?(next)
        }
        NSApp.dockTile.badgeLabel = next.showDockBadge ? "1" : nil
        if allowPrompt {
            presentPromptWindowIfEligible()
        }
    }

    private func activeCandidateFromModelOrCache() -> UpdateCandidate? {
        let modelCandidate: UpdateCandidate? = MainActor.assumeIsolated {
            if case .available(let candidate) = updateModel.phase {
                return candidate
            }
            return nil
        }
        return modelCandidate ?? state.cachedCandidate
    }

    private func presentPromptWindowIfEligible() {
        guard presentation.shouldShowPromptWindow,
              let candidate = presentation.availableCandidate else {
            return
        }
        guard !isRingVisible() else {
            hasDeferredPrompt = true
            return
        }
        promptController.show(candidate: candidate)
    }

    private func persistState() {
        do {
            try store.save(state)
        } catch {
            NSLog("Ring: 更新提醒状态保存失败：%@", "\(error)")
        }
    }
}
