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
private struct LaunchServicesStatusLabelProbe: Sendable {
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
        guard hasConfiguredApps(in: slots) else { return .empty }
        let runningApps = NSWorkspace.shared.runningApplications.compactMap { app -> RunningAppInfo? in
            guard !app.isTerminated, app.processIdentifier > 0 else { return nil }
            return RunningAppInfo(
                processIdentifier: app.processIdentifier,
                bundleIdentifier: app.bundleIdentifier,
                bundlePath: app.bundleURL?.path
            )
        }
        return readSnapshot(for: slots, runningApps: runningApps) { pid in
            LaunchServicesStatusLabelProbe.shared?.rawStatusLabel(forPID: pid)
        }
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

        var entries: [RunningAppBadgeEntry] = []
        for app in runningApps {
            guard app.processIdentifier > 0 else { continue }
            let normalizedID = SlotBadgeSnapshot.normalizedBundleIdentifier(app.bundleIdentifier)
            let normalizedPath = SlotBadgeSnapshot.normalizedBundlePath(app.bundlePath)
            let matchesID = normalizedID.map { targets.bundleIDs.contains($0) } ?? false
            let matchesPath = normalizedPath.map { targets.bundlePaths.contains($0) } ?? false
            guard matchesID || matchesPath else { continue }

            guard let rawLabel = statusLabelProvider(app.processIdentifier),
                  let badge = SlotBadge.parse(rawLabel: rawLabel) else {
                continue
            }
            entries.append(RunningAppBadgeEntry(
                bundleIdentifier: normalizedID,
                bundlePath: normalizedPath,
                badge: badge
            ))
        }
        return SlotBadgeSnapshot(entries: entries)
    }

    private static func hasConfiguredApps(in slots: [Slot]) -> Bool {
        let targets = configuredAppTargets(in: slots)
        return !targets.bundleIDs.isEmpty || !targets.bundlePaths.isEmpty
    }

    private static func configuredAppTargets(in slots: [Slot]) -> (bundleIDs: Set<String>, bundlePaths: Set<String>) {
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
