import AppKit
import Darwin
import Foundation
import RingCore

/// Coordinator-owned, zero-polling badge monitor maintaining an incremental PID index for
/// configured slot/folder targets and executing LaunchServices `StatusLabel` IPC off the
/// main thread with coalesced double-buffered snapshots.
@MainActor
final class RunningAppBadgeMonitor {
    private let customRunningAppsProvider: (() -> [RunningAppInfo])?
    private let statusLabelProvider: @Sendable (pid_t) -> String?
    private let workerQueue = DispatchQueue(label: "com.jusda.ring.badge-monitor", qos: .utility)

    private var showBadges: Bool = LauncherConfiguration.defaultShowAppBadges
    private var targetBundleIDs: Set<String> = []
    private var targetBundlePaths: Set<String> = []
    private var hasPathOnlyTarget = false
    private var targetAppsByPID: [pid_t: RunningAppInfo] = [:]

    private(set) var currentSnapshot: SlotBadgeSnapshot = .empty
    private var generation: UInt64 = 0
    private var inFlight = false
    private var pendingRefresh = false
    private var debouncedRefreshTask: Task<Void, Never>?

    var onSnapshotChange: ((SlotBadgeSnapshot) -> Void)?

    init(
        runningAppsProvider: (() -> [RunningAppInfo])? = nil,
        statusLabelProvider: @escaping @Sendable (pid_t) -> String? = { pid in
            LaunchServicesStatusLabelProbe.shared?.rawStatusLabel(forPID: pid)
        }
    ) {
        self.customRunningAppsProvider = runningAppsProvider
        self.statusLabelProvider = statusLabelProvider
    }

    var indexedTargetCountForTesting: Int {
        targetAppsByPID.count
    }

    func updateTargets(for slots: [Slot], showBadges: Bool, triggerRefresh: Bool = true) {
        let targets = showBadges
            ? RunningAppBadgeReader.configuredAppTargets(in: slots)
            : (bundleIDs: Set<String>(), bundlePaths: Set<String>())

        let targetsUnchanged = (self.showBadges == showBadges)
            && (targetBundleIDs == targets.bundleIDs)
            && (targetBundlePaths == targets.bundlePaths)
        if targetsUnchanged {
            if triggerRefresh && showBadges && (!targetBundleIDs.isEmpty || !targetBundlePaths.isEmpty) {
                requestRefresh()
            }
            return
        }

        generation &+= 1
        debouncedRefreshTask?.cancel()
        debouncedRefreshTask = nil
        pendingRefresh = false

        self.showBadges = showBadges
        targetBundleIDs = targets.bundleIDs
        targetBundlePaths = targets.bundlePaths
        hasPathOnlyTarget = Self.slotsContainPathOnlyApp(slots)
        targetAppsByPID.removeAll(keepingCapacity: true)

        guard showBadges, !targetBundleIDs.isEmpty || !targetBundlePaths.isEmpty else {
            publishSnapshotIfChanged(.empty)
            return
        }

        let candidates = customRunningAppsProvider?() ?? Self.liveRunningApps(
            targetBundleIDs: targetBundleIDs,
            includeAllRunningForPathMatch: hasPathOnlyTarget
        )
        for app in candidates {
            indexIfMatching(app)
        }
        if triggerRefresh {
            requestRefresh()
        }
    }

    func handleApplicationLaunched(_ app: RunningAppInfo) {
        guard showBadges, indexIfMatching(app) else { return }
        scheduleDebouncedRefresh(delayNanoseconds: 60_000_000)
    }

    func handleApplicationTerminated(processIdentifier pid: pid_t) {
        guard targetAppsByPID.removeValue(forKey: pid) != nil else { return }
        if targetAppsByPID.isEmpty {
            generation &+= 1
            debouncedRefreshTask?.cancel()
            debouncedRefreshTask = nil
            pendingRefresh = false
            publishSnapshotIfChanged(.empty)
            return
        }
        requestRefresh()
    }

    func handleApplicationActivated(_ app: RunningAppInfo) {
        guard showBadges, app.processIdentifier > 0 else { return }
        if targetAppsByPID[app.processIdentifier] == nil && !indexIfMatching(app) {
            return
        }
        scheduleDebouncedRefresh(delayNanoseconds: 120_000_000)
    }

    func requestRefresh() {
        guard showBadges, !targetBundleIDs.isEmpty || !targetBundlePaths.isEmpty else {
            return
        }
        guard !targetAppsByPID.isEmpty else {
            publishSnapshotIfChanged(.empty)
            return
        }
        guard !inFlight else {
            pendingRefresh = true
            return
        }

        inFlight = true
        let capturedGeneration = generation
        let matchedApps = Array(targetAppsByPID.values)
        let provider = statusLabelProvider

        workerQueue.async { [weak self] in
            let snapshot = RunningAppBadgeReader.collectSnapshotFromMatchedApps(
                matchedApps,
                statusLabelProvider: provider
            )
            Task { @MainActor [weak self] in
                self?.completeRefresh(snapshot: snapshot, generation: capturedGeneration)
            }
        }
    }

    func stop() {
        generation &+= 1
        debouncedRefreshTask?.cancel()
        debouncedRefreshTask = nil
        pendingRefresh = false
    }

    private func completeRefresh(snapshot: SlotBadgeSnapshot, generation capturedGeneration: UInt64) {
        inFlight = false
        if capturedGeneration == generation {
            publishSnapshotIfChanged(snapshot)
        }
        if pendingRefresh {
            pendingRefresh = false
            requestRefresh()
        }
    }

    private func publishSnapshotIfChanged(_ nextSnapshot: SlotBadgeSnapshot) {
        guard nextSnapshot != currentSnapshot else { return }
        currentSnapshot = nextSnapshot
        onSnapshotChange?(nextSnapshot)
    }

    @discardableResult
    private func indexIfMatching(_ app: RunningAppInfo) -> Bool {
        guard app.processIdentifier > 0 else { return false }
        let normalizedID = SlotBadgeSnapshot.normalizedBundleIdentifier(app.bundleIdentifier)
        if let normalizedID, targetBundleIDs.contains(normalizedID) {
            let normalizedPath = SlotBadgeSnapshot.normalizedBundlePath(app.bundlePath)
            targetAppsByPID[app.processIdentifier] = RunningAppInfo(
                processIdentifier: app.processIdentifier,
                bundleIdentifier: normalizedID,
                bundlePath: normalizedPath
            )
            return true
        }
        if !targetBundlePaths.isEmpty,
           let normalizedPath = SlotBadgeSnapshot.normalizedBundlePath(app.bundlePath),
           targetBundlePaths.contains(normalizedPath) {
            targetAppsByPID[app.processIdentifier] = RunningAppInfo(
                processIdentifier: app.processIdentifier,
                bundleIdentifier: normalizedID,
                bundlePath: normalizedPath
            )
            return true
        }
        return false
    }

    private func scheduleDebouncedRefresh(delayNanoseconds: UInt64) {
        debouncedRefreshTask?.cancel()
        debouncedRefreshTask = Task { @MainActor [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard !Task.isCancelled, let self else { return }
            self.debouncedRefreshTask = nil
            self.requestRefresh()
        }
    }

    private static func slotsContainPathOnlyApp(_ slots: [Slot]) -> Bool {
        for slot in slots {
            guard let action = slot.action else { continue }
            switch action {
            case .app(let app):
                if SlotBadgeSnapshot.normalizedBundleIdentifier(app.bundleIdentifier) == nil {
                    return true
                }
            case .folder(let folder):
                for item in folder.items {
                    if case .app(let app) = item.action,
                       SlotBadgeSnapshot.normalizedBundleIdentifier(app.bundleIdentifier) == nil {
                        return true
                    }
                }
            case .webURL, .file, .systemAction, .shortcut:
                continue
            }
        }
        return false
    }

    private static func liveRunningApps(
        targetBundleIDs: Set<String>,
        includeAllRunningForPathMatch: Bool
    ) -> [RunningAppInfo] {
        var result: [RunningAppInfo] = []
        if !includeAllRunningForPathMatch {
            for bundleID in targetBundleIDs {
                for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
                    guard !app.isTerminated, app.processIdentifier > 0 else { continue }
                    result.append(RunningAppInfo(
                        processIdentifier: app.processIdentifier,
                        bundleIdentifier: app.bundleIdentifier,
                        bundlePath: app.bundleURL?.path
                    ))
                }
            }
            return result
        }

        let running = NSWorkspace.shared.runningApplications
        result.reserveCapacity(running.count)
        for app in running {
            guard !app.isTerminated, app.processIdentifier > 0 else { continue }
            result.append(RunningAppInfo(
                processIdentifier: app.processIdentifier,
                bundleIdentifier: app.bundleIdentifier,
                bundlePath: app.bundleURL?.path
            ))
        }
        return result
    }
}
