import AppKit
import RingCore
import SwiftUI

/// Manages the Settings window lifecycle, remembers its last user-adjusted frame across
/// delayed teardown, and releases the SwiftUI view hierarchy + `SettingsModel` after the window
/// stays closed for 30 seconds so idle background RAM stays lean.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let defaultReleaseDelaySeconds: TimeInterval = 30.0

    let navigation = SettingsNavigationModel()

    private var window: NSWindow?
    private var model: SettingsModel?
    private var savedFrame: NSRect?
    private var releaseWorkItem: DispatchWorkItem?
    private let releaseDelaySeconds: TimeInterval

    private let storeProvider: () -> SlotStore?
    private let configProvider: () -> LauncherConfiguration
    private let brokenSlotIDsProvider: () -> Set<UUID>
    private let triggerProvider: () -> TriggerController?
    private let iconProvider: () -> SlotIconProvider?
    private let updateCoordinatorProvider: () -> UpdateCoordinator?
    private let onConfigChange: (LauncherConfiguration) -> Void
    private let onBrokenSlotIDsChange: (Set<UUID>) -> Void
    private let onMissingDependency: (String) -> Void
    private let onWillOpen: () -> Void

    init(releaseDelaySeconds: TimeInterval = defaultReleaseDelaySeconds,
         storeProvider: @escaping () -> SlotStore?,
         configProvider: @escaping () -> LauncherConfiguration,
         brokenSlotIDsProvider: @escaping () -> Set<UUID> = { [] },
         triggerProvider: @escaping () -> TriggerController?,
         iconProvider: @escaping () -> SlotIconProvider?,
         updateCoordinatorProvider: @escaping () -> UpdateCoordinator?,
         onConfigChange: @escaping (LauncherConfiguration) -> Void,
         onBrokenSlotIDsChange: @escaping (Set<UUID>) -> Void = { _ in },
         onMissingDependency: @escaping (String) -> Void,
         onWillOpen: @escaping () -> Void) {
        self.releaseDelaySeconds = max(1, releaseDelaySeconds)
        self.storeProvider = storeProvider
        self.configProvider = configProvider
        self.brokenSlotIDsProvider = brokenSlotIDsProvider
        self.triggerProvider = triggerProvider
        self.iconProvider = iconProvider
        self.updateCoordinatorProvider = updateCoordinatorProvider
        self.onConfigChange = onConfigChange
        self.onBrokenSlotIDsChange = onBrokenSlotIDsChange
        self.onMissingDependency = onMissingDependency
        self.onWillOpen = onWillOpen
        super.init()
    }

    func open(section: SettingsSection? = nil) {
        cancelDeferredRelease()
        if let section {
            navigation.selection = section
        }
        onWillOpen()

        if window == nil {
            guard let store = storeProvider() else {
                onMissingDependency(RingLocalization.text(.settingsMissingConfigDir))
                return
            }
            guard let trigger = triggerProvider() else {
                onMissingDependency(RingLocalization.text(.settingsMissingTrigger))
                return
            }
            let createdModel = SettingsModel(
                config: configProvider(),
                store: store,
                iconProvider: iconProvider(),
                brokenSlotIDs: brokenSlotIDsProvider()
            )
            createdModel.onConfigChange = onConfigChange
            createdModel.onBrokenSlotIDsChange = onBrokenSlotIDsChange
            let rootView = SettingsRootView(
                model: createdModel,
                trigger: trigger,
                navigation: navigation,
                updateCoordinator: updateCoordinatorProvider()
            )
            let createdWindow = rootView.makeWindow()
            let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
                ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
            createdWindow.contentMinSize = SettingsWindowGeometry.minimumSize(fitting: visible)
            if let savedFrame, Self.isFrameUsable(savedFrame) {
                createdWindow.setFrame(savedFrame, display: false)
            } else {
                createdWindow.setContentSize(SettingsWindowGeometry.contentSize(fitting: visible))
                createdWindow.setFrameOrigin(
                    SettingsWindowGeometry.centeredOrigin(windowFrame: createdWindow.frame, fitting: visible)
                )
            }
            createdWindow.delegate = self
            self.model = createdModel
            self.window = createdWindow
        }

        if NSApp.isHidden {
            NSApp.unhide(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isMiniaturized == true {
            window?.deminiaturize(nil)
        }
        window?.makeKeyAndOrderFront(nil)
        model?.refreshPathHealthAsync()
    }

    func syncExternalConfiguration(_ configuration: LauncherConfiguration, brokenSlotIDs: Set<UUID>) {
        model?.applyExternalConfiguration(configuration, brokenSlotIDs: brokenSlotIDs)
    }

    func updateLocalizedTitle() {
        window?.title = RingLocalization.text(.settingsWindowTitle)
    }

    /// Re-activates the app and brings the open Settings window back to key/front after a
    /// runtime `activationPolicy` change (`.regular` <-> `.accessory`) so it never loses focus.
    func restoreFrontmostIfVisible() {
        guard let window, window.isVisible else { return }
        if NSApp.isHidden {
            NSApp.unhide(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }

    func invalidate() {
        cancelDeferredRelease()
        releaseResources()
    }

    // MARK: - NSWindowDelegate

    func windowDidResize(_ notification: Notification) {
        if let window, window.isVisible {
            savedFrame = window.frame
        }
    }

    func windowDidMove(_ notification: Notification) {
        if let window, window.isVisible {
            savedFrame = window.frame
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let window {
            savedFrame = window.frame
        }
        scheduleDeferredRelease()
    }

    // MARK: - Deferred Release

    private func scheduleDeferredRelease() {
        cancelDeferredRelease()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.attemptDeferredRelease()
            }
        }
        releaseWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + releaseDelaySeconds, execute: item)
    }

    private func cancelDeferredRelease() {
        releaseWorkItem?.cancel()
        releaseWorkItem = nil
    }

    private func attemptDeferredRelease() {
        releaseWorkItem = nil
        guard let window, !window.isVisible else { return }
        if shouldDeferRelease(for: window) {
            scheduleDeferredRelease()
            return
        }
        releaseResources()
    }

    private func shouldDeferRelease(for window: NSWindow) -> Bool {
        if window.attachedSheet != nil { return true }
        if model?.activePickerTarget != nil { return true }
        if triggerProvider()?.isSuspended == true { return true }
        if NSApp.modalWindow != nil { return true }
        return false
    }

    private func releaseResources() {
        window?.delegate = nil
        window?.contentViewController = nil
        window = nil
        model?.onConfigChange = nil
        model?.onBrokenSlotIDsChange = nil
        model = nil
    }

    private static func isFrameUsable(_ frame: NSRect) -> Bool {
        guard frame.width > 100, frame.height > 100 else { return false }
        return NSScreen.screens.contains { $0.visibleFrame.intersects(frame) }
    }
}
