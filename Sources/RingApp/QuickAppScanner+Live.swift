import AppKit
import RingCore

extension QuickAppScanner {
    /// Creates a scanner backed by `NSWorkspace.shared.runningApplications` for live app discovery in RingApp.
    static func live(
        standardDirectories: [URL] = QuickAppScanner.defaultDirectories,
        diskCache: QuickAppDiskScanCache? = .shared,
        ownProcessIdentifier: Int32 = ProcessInfo.processInfo.processIdentifier
    ) -> QuickAppScanner {
        QuickAppScanner(
            standardDirectories: standardDirectories,
            diskCache: diskCache,
            runningApplicationsProvider: { ownBundleIdentifier in
                liveRunningApplications(
                    ownProcessIdentifier: ownProcessIdentifier,
                    ownBundleIdentifier: ownBundleIdentifier
                )
            }
        )
    }

    static func liveRunningApplications(
        ownProcessIdentifier: Int32 = ProcessInfo.processInfo.processIdentifier,
        ownBundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> [DiscoveredItem] {
        var items: [DiscoveredItem] = []
        let normalizedOwnBundleID = normalizedNonEmpty(ownBundleIdentifier)
        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                  app.processIdentifier != ownProcessIdentifier,
                  let bundleURL = app.bundleURL,
                  bundleURL.pathExtension == "app" else { continue }
            if let normalizedOwnBundleID,
               let appBundleID = normalizedNonEmpty(app.bundleIdentifier),
               appBundleID == normalizedOwnBundleID {
                continue
            }
            let name = app.localizedName ?? FileManager.default.displayName(atPath: bundleURL.path)
            items.append(DiscoveredItem(name: name,
                                        path: bundleURL.path,
                                        bundleIdentifier: app.bundleIdentifier,
                                        isRunning: true))
        }
        return items
    }

    private static func normalizedNonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
