import AppKit
import CoreFoundation
import Darwin
import Foundation
import RingCore

struct RunningAppInfo: Sendable, Equatable {
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    let bundlePath: String?
}

/// Zero-permission in-process LaunchServices reader for `StatusLabel` dock/app badges.
struct LaunchServicesStatusLabelProbe: Sendable {
    typealias CreateASNWithPid = @convention(c) (CFAllocator?, pid_t) -> Unmanaged<AnyObject>?
    typealias CopyApplicationInformation = @convention(c) (Int32, AnyObject, CFArray?) -> Unmanaged<CFDictionary>?

    private let createASNWithPid: CreateASNWithPid
    private let copyApplicationInformation: CopyApplicationInformation

    static let shared: LaunchServicesStatusLabelProbe? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY) else {
            return nil
        }
        guard let createSym = dlsym(handle, "_LSASNCreateWithPid") ?? dlsym(handle, "LSASNCreateWithPid"),
              let copySym = dlsym(handle, "_LSCopyApplicationInformation") else {
            return nil
        }
        return LaunchServicesStatusLabelProbe(
            createASNWithPid: unsafeBitCast(createSym, to: CreateASNWithPid.self),
            copyApplicationInformation: unsafeBitCast(copySym, to: CopyApplicationInformation.self)
        )
    }()

    func rawStatusLabel(forPID pid: pid_t) -> String? {
        guard pid > 0,
              let asn = createASNWithPid(kCFAllocatorDefault, pid)?.takeRetainedValue() else {
            return nil
        }
        // kLSDefaultSessionID (-2) queries the active user login session without IPC helper tools.
        let defaultSessionID: Int32 = -2
        let requestedKeys = ["StatusLabel"] as CFArray
        guard let info = copyApplicationInformation(defaultSessionID, asn, requestedKeys)?.takeRetainedValue() as? [String: Any],
              let statusLabel = info["StatusLabel"] as? [String: Any],
              let rawValue = statusLabel["label"] else {
            return nil
        }
        if let stringValue = rawValue as? String {
            return stringValue
        }
        if let numberValue = rawValue as? NSNumber {
            return numberValue.stringValue
        }
        return nil
    }
}

enum RunningAppBadgeReader {
    static var isLaunchServicesProbeAvailable: Bool {
        LaunchServicesStatusLabelProbe.shared != nil
    }

    @MainActor
    static func readSnapshot(for slots: [Slot]) -> SlotBadgeSnapshot {
        let targets = configuredAppTargets(in: slots)
        guard !targets.bundleIDs.isEmpty || !targets.bundlePaths.isEmpty else {
            return .empty
        }
        return collectBadgeSnapshot(
            targets: targets,
            processes: NSWorkspace.shared.runningApplications,
            isActive: { !$0.isTerminated },
            pidOf: { $0.processIdentifier },
            bundleIDOf: { $0.bundleIdentifier },
            bundlePathOf: { $0.bundleURL?.path },
            statusLabelProvider: { pid in
                LaunchServicesStatusLabelProbe.shared?.rawStatusLabel(forPID: pid)
            }
        )
    }

    static func readSnapshot(
        for slots: [Slot],
        runningApps: [RunningAppInfo],
        statusLabelProvider: (pid_t) -> String?
    ) -> SlotBadgeSnapshot {
        let targets = configuredAppTargets(in: slots)
        guard !targets.bundleIDs.isEmpty || !targets.bundlePaths.isEmpty else {
            return .empty
        }
        return collectBadgeSnapshot(
            targets: targets,
            processes: runningApps,
            isActive: { _ in true },
            pidOf: { $0.processIdentifier },
            bundleIDOf: { $0.bundleIdentifier },
            bundlePathOf: { $0.bundlePath },
            statusLabelProvider: statusLabelProvider
        )
    }

    private static func collectBadgeSnapshot<S: Sequence>(
        targets: (bundleIDs: Set<String>, bundlePaths: Set<String>),
        processes: S,
        isActive: (S.Element) -> Bool,
        pidOf: (S.Element) -> pid_t,
        bundleIDOf: (S.Element) -> String?,
        bundlePathOf: (S.Element) -> String?,
        statusLabelProvider: (pid_t) -> String?
    ) -> SlotBadgeSnapshot {
        var entries: [RunningAppBadgeEntry] = []
        for process in processes {
            guard isActive(process) else { continue }
            let pid = pidOf(process)
            guard pid > 0 else { continue }

            let normalizedID = SlotBadgeSnapshot.normalizedBundleIdentifier(bundleIDOf(process))
            let matchesID = normalizedID.map { targets.bundleIDs.contains($0) } ?? false

            if matchesID {
                guard let rawLabel = statusLabelProvider(pid),
                      let badge = SlotBadge.parse(rawLabel: rawLabel) else {
                    continue
                }
                let normalizedPath = SlotBadgeSnapshot.normalizedBundlePath(bundlePathOf(process))
                entries.append(RunningAppBadgeEntry(
                    bundleIdentifier: normalizedID,
                    bundlePath: normalizedPath,
                    badge: badge
                ))
            } else if !targets.bundlePaths.isEmpty,
                      let normalizedPath = SlotBadgeSnapshot.normalizedBundlePath(bundlePathOf(process)),
                      targets.bundlePaths.contains(normalizedPath) {
                guard let rawLabel = statusLabelProvider(pid),
                      let badge = SlotBadge.parse(rawLabel: rawLabel) else {
                    continue
                }
                entries.append(RunningAppBadgeEntry(
                    bundleIdentifier: normalizedID,
                    bundlePath: normalizedPath,
                    badge: badge
                ))
            }
        }
        return SlotBadgeSnapshot(entries: entries)
    }

    static func collectSnapshotFromMatchedApps(
        _ apps: [RunningAppInfo],
        statusLabelProvider: (pid_t) -> String?
    ) -> SlotBadgeSnapshot {
        var entries: [RunningAppBadgeEntry] = []
        entries.reserveCapacity(apps.count)
        for app in apps where app.processIdentifier > 0 {
            guard let rawLabel = statusLabelProvider(app.processIdentifier),
                  let badge = SlotBadge.parse(rawLabel: rawLabel) else {
                continue
            }
            entries.append(RunningAppBadgeEntry(
                bundleIdentifier: app.bundleIdentifier,
                bundlePath: app.bundlePath,
                badge: badge
            ))
        }
        return SlotBadgeSnapshot(entries: entries)
    }

    static func configuredAppTargets(in slots: [Slot]) -> (bundleIDs: Set<String>, bundlePaths: Set<String>) {
        var bundleIDs = Set<String>()
        var bundlePaths = Set<String>()

        func record(_ app: AppReference) {
            if let bid = SlotBadgeSnapshot.normalizedBundleIdentifier(app.bundleIdentifier) {
                bundleIDs.insert(bid)
            }
            if let path = SlotBadgeSnapshot.normalizedBundlePath(app.path) {
                bundlePaths.insert(path)
            }
        }

        for slot in slots {
            guard let action = slot.action else { continue }
            switch action {
            case .app(let app):
                record(app)
            case .folder(let folder):
                for item in folder.items {
                    if case .app(let app) = item.action {
                        record(app)
                    }
                }
            case .webURL, .file, .systemAction, .shortcut:
                continue
            }
        }
        return (bundleIDs, bundlePaths)
    }
}
