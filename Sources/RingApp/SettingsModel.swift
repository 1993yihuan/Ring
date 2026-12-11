import AppKit
import RingCore
import SwiftUI

// MARK: - SettingsModel (完整的配置与插槽持久化)

@MainActor
final class SettingsModel: ObservableObject {
    @Published var slots: [Slot]
    @Published var visibleSlotCount: Int
    @Published var entranceDurationMilliseconds: Int
    @Published var entranceDurationText: String
    @Published var entranceDurationError: String?
    @Published var hapticFeedbackEnabled: Bool
    @Published var showCenterLabelOnHover: Bool
    @Published var returnToPreviousAppEnabled: Bool
    @Published var showAppBadges: Bool
    @Published var showDockIcon: Bool
    @Published var showMenuBarIcon: Bool
    @Published var ringSize: RingSizePreset
    @Published var appearanceMode: AppearanceMode
    @Published var appLanguage: AppLanguage
    @Published var lastError: String?
    @Published var activePickerTarget: PickerTarget?
    @Published var brokenSlotIDs: Set<UUID>

    let iconProvider: SlotIconProvider
    let metadataFetcher: WebMetadataFetcher
    private let store: SlotStore
    private let localization: AppLocalization
    private var config: LauncherConfiguration
    private var pathHealthTask: Task<Void, Never>?
    private var dropMetadataTasks: [UUID: Task<Void, Never>] = [:]
    var onConfigChange: ((LauncherConfiguration) -> Void)?
    var onBrokenSlotIDsChange: ((Set<UUID>) -> Void)?

    init(config: LauncherConfiguration,
         store: SlotStore,
         iconProvider: SlotIconProvider? = nil,
         localization: AppLocalization? = nil,
         brokenSlotIDs: Set<UUID> = []) {
        self.config = config.normalized()
        self.slots = self.config.slots
        self.visibleSlotCount = self.config.visibleSlotCount
        self.entranceDurationMilliseconds = self.config.entranceDurationMilliseconds
        self.entranceDurationText = String(self.config.entranceDurationMilliseconds)
        self.hapticFeedbackEnabled = self.config.hapticFeedbackEnabled
        self.showCenterLabelOnHover = self.config.showCenterLabelOnHover
        self.returnToPreviousAppEnabled = self.config.returnToPreviousAppEnabled
        self.showAppBadges = self.config.showAppBadges
        self.showDockIcon = self.config.showDockIcon
        self.showMenuBarIcon = self.config.showMenuBarIcon
        self.ringSize = self.config.ringSize
        self.appearanceMode = self.config.appearanceMode
        self.appLanguage = self.config.appLanguage
        self.brokenSlotIDs = brokenSlotIDs
        self.store = store
        self.localization = localization ?? AppLocalization.shared
        self.iconProvider = iconProvider ?? SlotIconProvider(dataDirectory: store.directory)
        self.metadataFetcher = WebMetadataFetcher(dataDirectory: store.directory)
    }

    deinit {
        pathHealthTask?.cancel()
        for task in dropMetadataTasks.values {
            task.cancel()
        }
    }

    var visibleSlots: [Slot] {
        Array(slots.prefix(visibleSlotCount))
    }

    func setVisibleSlotCount(_ value: Int) {
        let clamped = min(max(value, LauncherConfiguration.visibleSlotRange.lowerBound),
                          LauncherConfiguration.visibleSlotRange.upperBound)
        guard clamped != visibleSlotCount else { return }
        visibleSlotCount = clamped
        commit()
    }

    func openPicker(at index: Int) {
        guard visibleSlots.indices.contains(index) else { return }
        let slot = visibleSlots[index]
        activePickerTarget = PickerTarget(slotID: slot.id, slotIndex: index, initialAction: slot.action)
    }

    func assignAction(_ action: SlotAction, toSlotID targetSlotID: UUID) {
        dropMetadataTasks.removeValue(forKey: targetSlotID)?.cancel()
        let enriched = SlotPathResolver.enrichBookmarks(in: action)
        let updated = SlotActionWriter.apply(action: enriched, toSlotID: targetSlotID, in: config)
        guard updated != config else { return }
        slots = updated.slots
        commit()
    }

    func enrichDroppedWebMetadataIfNeeded(slotID: UUID, expectedReference: WebURLReference) {
        dropMetadataTasks.removeValue(forKey: slotID)?.cancel()
        guard WebURLValidator.isWebPageURL(expectedReference.urlString) else { return }
        let task = metadataFetcher.fetch(for: expectedReference.urlString) { [weak self] _, metadata in
            guard let self else { return }
            self.dropMetadataTasks.removeValue(forKey: slotID)
            guard let metadata else { return }
            self.applyFetchedDropMetadata(
                title: metadata.title,
                cachedIconFileName: metadata.cachedIconFileName,
                toSlotID: slotID,
                expectedReference: expectedReference
            )
        }
        if let task {
            dropMetadataTasks[slotID] = task
        }
    }

    @discardableResult
    func applyFetchedDropMetadata(
        title: String?,
        cachedIconFileName: String?,
        toSlotID slotID: UUID,
        expectedReference: WebURLReference
    ) -> Bool {
        guard let index = config.slots.firstIndex(where: { $0.id == slotID }),
              case .webURL(var currentWeb) = config.slots[index].action,
              currentWeb == expectedReference else {
            return false
        }
        if let iconFileName = cachedIconFileName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !iconFileName.isEmpty {
            currentWeb.cachedIconFileName = iconFileName
        }
        if ExternalDropParser.shouldBackfillPageTitle(
            currentDisplayName: currentWeb.displayName,
            urlString: currentWeb.urlString
        ),
           let fetchedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines),
           !fetchedTitle.isEmpty {
            currentWeb.displayName = fetchedTitle
        }
        guard currentWeb != expectedReference else {
            return false
        }
        assignAction(.webURL(currentWeb), toSlotID: slotID)
        return true
    }

    func chooseAppCustom(forSlotID targetSlotID: UUID) {
        switch SlotFilePicker.pickAppResult() {
        case .selected(let reference):
            assignAction(.app(reference), toSlotID: targetSlotID)
        case .invalidExtension:
            lastError = RingLocalization.text(.settingsOnlyAppBundle)
        case .cancelled:
            break
        }
    }

    func removeAction(at index: Int) {
        guard visibleSlots.indices.contains(index) else { return }
        dropMetadataTasks.removeValue(forKey: slots[index].id)?.cancel()
        slots[index].action = nil
        commit()
    }

    func swapSlots(at sourceIndex: Int, and targetIndex: Int) {
        let updated = RingPreviewSlotSwap.swap(in: config, source: sourceIndex, destination: targetIndex)
        guard updated != config else { return }
        slots = updated.slots
        commit()
    }

    func updateEntranceDurationText(_ text: String) {
        entranceDurationText = text
        entranceDurationError = nil
    }

    func commitEntranceDuration() {
        guard let typed = LauncherConfiguration.entranceMilliseconds(fromInput: entranceDurationText) else {
            entranceDurationError = RingLocalization.format(.settingsInvalidDuration, entranceDurationMilliseconds)
            entranceDurationText = String(entranceDurationMilliseconds)
            return
        }
        entranceDurationError = nil
        guard typed != entranceDurationMilliseconds else {
            entranceDurationText = String(typed)
            return
        }
        entranceDurationMilliseconds = typed
        commit()
    }

    func setHapticFeedbackEnabled(_ enabled: Bool) {
        guard enabled != hapticFeedbackEnabled else { return }
        hapticFeedbackEnabled = enabled
        commit()
    }

    func setShowCenterLabelOnHover(_ enabled: Bool) {
        guard enabled != showCenterLabelOnHover else { return }
        showCenterLabelOnHover = enabled
        commit()
    }

    func setReturnToPreviousAppEnabled(_ enabled: Bool) {
        guard enabled != returnToPreviousAppEnabled else { return }
        returnToPreviousAppEnabled = enabled
        commit()
    }

    func setShowAppBadges(_ enabled: Bool) {
        guard enabled != showAppBadges else { return }
        showAppBadges = enabled
        commit()
    }

    var isDockIconToggleDisabled: Bool {
        EntryVisibilityPolicy.isDockToggleDisabled(showDockIcon: showDockIcon, showMenuBarIcon: showMenuBarIcon)
    }

    var isMenuBarIconToggleDisabled: Bool {
        EntryVisibilityPolicy.isMenuBarToggleDisabled(showDockIcon: showDockIcon, showMenuBarIcon: showMenuBarIcon)
    }

    func setShowDockIcon(_ enabled: Bool) {
        let next = EntryVisibilityPolicy.togglingDockIcon(
            to: enabled,
            current: EntryVisibilityPolicy.State(showDockIcon: showDockIcon, showMenuBarIcon: showMenuBarIcon)
        )
        guard next.showDockIcon != showDockIcon || next.showMenuBarIcon != showMenuBarIcon else { return }
        showDockIcon = next.showDockIcon
        showMenuBarIcon = next.showMenuBarIcon
        commit()
    }

    func setShowMenuBarIcon(_ enabled: Bool) {
        let next = EntryVisibilityPolicy.togglingMenuBarIcon(
            to: enabled,
            current: EntryVisibilityPolicy.State(showDockIcon: showDockIcon, showMenuBarIcon: showMenuBarIcon)
        )
        guard next.showDockIcon != showDockIcon || next.showMenuBarIcon != showMenuBarIcon else { return }
        showDockIcon = next.showDockIcon
        showMenuBarIcon = next.showMenuBarIcon
        commit()
    }

    func setRingSize(_ preset: RingSizePreset) {
        guard preset != ringSize else { return }
        ringSize = preset
        commit()
    }

    func setAppearanceMode(_ mode: AppearanceMode) {
        guard mode != appearanceMode else { return }
        appearanceMode = mode
        commit()
    }

    func setAppLanguage(_ language: AppLanguage) {
        guard language != appLanguage else { return }
        appLanguage = language
        commit()
        if lastError == nil {
            localization.apply(appLanguage: config.appLanguage)
        }
    }

    func save() {
        commit()
    }

    func revealConfiguration() {
        try? FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
    }

    func applyExternalConfiguration(_ newConfig: LauncherConfiguration, brokenSlotIDs: Set<UUID>) {
        let normalized = newConfig.normalized()
        if normalized != config {
            config = normalized
            syncPublishedFields(from: normalized)
        }
        if self.brokenSlotIDs != brokenSlotIDs {
            self.brokenSlotIDs = brokenSlotIDs
        }
    }

    func refreshPathHealthAsync() {
        pathHealthTask?.cancel()
        let snapshot = config
        let store = self.store
        pathHealthTask = Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .utility) {
                SlotPathResolver.healConfiguration(snapshot)
            }.value
            guard !Task.isCancelled, let self else { return }
            guard self.config == snapshot else { return }
            if result.healed {
                do {
                    try store.save(result.configuration)
                    self.config = result.configuration
                    self.syncPublishedFields(from: result.configuration)
                    self.onConfigChange?(result.configuration)
                } catch {
                    NSLog("Ring: 路径自愈回写配置失败：%@", "\(error)")
                }
            }
            if self.brokenSlotIDs != result.brokenSlotIDs {
                self.brokenSlotIDs = result.brokenSlotIDs
            }
            self.onBrokenSlotIDsChange?(result.brokenSlotIDs)
        }
    }

    private func commit() {
        let previousSlots = config.slots
        if let typed = LauncherConfiguration.entranceMilliseconds(fromInput: entranceDurationText) {
            entranceDurationMilliseconds = typed
            entranceDurationError = nil
        } else {
            entranceDurationError = RingLocalization.format(.settingsInvalidDuration, entranceDurationMilliseconds)
            entranceDurationText = String(entranceDurationMilliseconds)
        }
        var updated = config
        updated.slots = slots
        updated.visibleSlotCount = visibleSlotCount
        updated.entranceDurationMilliseconds = entranceDurationMilliseconds
        updated.hapticFeedbackEnabled = hapticFeedbackEnabled
        updated.showCenterLabelOnHover = showCenterLabelOnHover
        updated.returnToPreviousAppEnabled = returnToPreviousAppEnabled
        updated.showAppBadges = showAppBadges
        updated.showDockIcon = showDockIcon
        updated.showMenuBarIcon = showMenuBarIcon
        updated.ringSize = ringSize
        updated.appearanceMode = appearanceMode
        updated.appLanguage = appLanguage
        do {
            let normalized = updated.normalized()
            try store.save(normalized)
            config = normalized
            syncPublishedFields(from: normalized)
            if previousSlots != normalized.slots {
                let filledIDs = Set(normalized.slots.filter(\.isFilled).map(\.id))
                let prunedBroken = brokenSlotIDs.intersection(filledIDs)
                if prunedBroken != brokenSlotIDs {
                    brokenSlotIDs = prunedBroken
                    onBrokenSlotIDsChange?(prunedBroken)
                }
            }
            lastError = nil
            onConfigChange?(normalized)
            if previousSlots != normalized.slots {
                refreshPathHealthAsync()
            }
        } catch {
            syncPublishedFields(from: config)
            lastError = RingLocalization.format(.settingsNotSaved, error.localizedDescription)
        }
    }

    private func syncPublishedFields(from source: LauncherConfiguration) {
        slots = source.slots
        visibleSlotCount = source.visibleSlotCount
        entranceDurationMilliseconds = source.entranceDurationMilliseconds
        entranceDurationText = String(source.entranceDurationMilliseconds)
        hapticFeedbackEnabled = source.hapticFeedbackEnabled
        showCenterLabelOnHover = source.showCenterLabelOnHover
        returnToPreviousAppEnabled = source.returnToPreviousAppEnabled
        showAppBadges = source.showAppBadges
        showDockIcon = source.showDockIcon
        showMenuBarIcon = source.showMenuBarIcon
        ringSize = source.ringSize
        appearanceMode = source.appearanceMode
        appLanguage = source.appLanguage
    }
}
