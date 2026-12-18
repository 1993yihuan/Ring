import AppKit
import CoreGraphics
import Darwin
import Foundation
import RingCore

@MainActor
final class Launcher: @preconcurrency AppLaunching, @preconcurrency WebURLLaunching, @preconcurrency FileLaunching, @preconcurrency ScreenLocking, @preconcurrency SystemActionExecuting, @preconcurrency ShortcutLaunching {
    private struct CachedHandlerIdentity {
        let identity: LaunchTargetIdentity?
        let validatedAt: TimeInterval
    }

    private struct CachedWindowPIDsSnapshot {
        let pids: Set<pid_t>
        let fetchedAt: TimeInterval
    }

    private static let loginFrameworkPath = "/System/Library/PrivateFrameworks/login.framework/Versions/A/login"
    private static let defaultHandlerTTL: TimeInterval = 30
    private static let onScreenWindowCacheTTL: TimeInterval = 2.0
    private let windowProbeQueue = DispatchQueue(label: "com.jusda.ring.window-probe", qos: .userInitiated)
    private let windowPIDsProvider: @Sendable () -> Set<pid_t>
    private let nowProvider: @Sendable () -> TimeInterval
    private var cachedWindowPIDsSnapshot: CachedWindowPIDsSnapshot?
    private var isWindowProbeInFlight = false
    private var pendingWindowProbe = false

    init(
        windowPIDsProvider: (@Sendable () -> Set<pid_t>)? = nil,
        nowProvider: (@Sendable () -> TimeInterval)? = nil
    ) {
        self.windowPIDsProvider = windowPIDsProvider ?? { Launcher.onScreenRegularWindowPIDs() }
        self.nowProvider = nowProvider ?? { ProcessInfo.processInfo.systemUptime }
    }
    private lazy var dispatcher = SlotActionDispatcher(appLauncher: self,
                                                       webURLLauncher: self,
                                                       fileLauncher: self,
                                                       screenLocker: self,
                                                       systemActionExecutor: self,
                                                       shortcutLauncher: self)
    /// Carries the resolved running-app identity produced by the synchronous or async launcher
    /// callback running on the main thread right before `completion` is invoked.
    private var pendingResolvedTarget: LaunchTargetIdentity?
    private var pendingErrorCallbacks: [UUID: (String?) -> Void] = [:]
    private var pendingTargetCallbacks: [UUID: (LaunchTargetIdentity?, String?) -> Void] = [:]
    private var defaultHandlerCache: [String: CachedHandlerIdentity] = [:]
    var onReferenceHealed: ((HealedSlotReference) -> Void)?

    private func registerErrorCallback(_ completion: @escaping (String?) -> Void) -> UUID {
        let id = UUID()
        pendingErrorCallbacks[id] = completion
        return id
    }

    private func completeErrorCallback(id: UUID, error: String?) {
        pendingErrorCallbacks.removeValue(forKey: id)?(error)
    }

    private func registerTargetCallback(_ completion: @escaping (LaunchTargetIdentity?, String?) -> Void) -> UUID {
        let id = UUID()
        pendingTargetCallbacks[id] = completion
        return id
    }

    private func completeTargetCallback(id: UUID, target: LaunchTargetIdentity?, error: String?) {
        pendingTargetCallbacks.removeValue(forKey: id)?(target, error)
    }

    struct PreparedLaunch {
        enum ResolvedAction {
            case app(original: AppReference, resolution: SlotPathResolver.Resolution<AppReference>)
            case webURL(WebURLReference, preferredBrowserResolution: SlotPathResolver.Resolution<AppReference>?)
            case file(original: FileReference, resolution: SlotPathResolver.Resolution<FileReference>)
            case passthrough(SlotAction)
        }

        let targetIdentity: LaunchTargetIdentity?
        let resolvedAction: ResolvedAction
    }

    func open(_ action: SlotAction, completion: @escaping (String?) -> Void) {
        dispatcher.open(action, completion: completion)
    }

    func launch(_ action: SlotAction, completion: @escaping (LaunchTargetIdentity?, String?) -> Void) {
        pendingResolvedTarget = nil
        dispatcher.open(action) { [weak self] error in
            let resolved = self?.pendingResolvedTarget
            self?.pendingResolvedTarget = nil
            completion(resolved, error)
        }
    }

    func launch(_ prepared: PreparedLaunch, completion: @escaping (LaunchTargetIdentity?, String?) -> Void) {
        pendingResolvedTarget = nil
        let finish: (String?) -> Void = { [weak self] error in
            let resolved = self?.pendingResolvedTarget
            self?.pendingResolvedTarget = nil
            completion(resolved, error)
        }
        switch prepared.resolvedAction {
        case .app(let original, let resolution):
            openApp(original, resolution: resolution, completion: finish)
        case .webURL(let reference, let preferredBrowserResolution):
            openWebURL(reference, preferredBrowserResolution: preferredBrowserResolution, completion: finish)
        case .file(let original, let resolution):
            openFile(original, resolution: resolution, completion: finish)
        case .passthrough(let action):
            dispatcher.open(action, completion: finish)
        }
    }

    func prepareLaunch(
        for action: SlotAction,
        returnTarget: RunningAppIdentity? = nil,
        resolveApp: (AppReference) -> SlotPathResolver.Resolution<AppReference> = { SlotPathResolver.resolveApp($0) },
        resolveFile: (FileReference) -> SlotPathResolver.Resolution<FileReference> = { SlotPathResolver.resolveFile($0) }
    ) -> PreparedLaunch {
        if let returnTarget {
            return PreparedLaunch(
                targetIdentity: LaunchTargetIdentity(runningApp: returnTarget),
                resolvedAction: .passthrough(action)
            )
        }
        switch action {
        case .app(let reference):
            let resolution = resolveApp(reference)
            let identity: LaunchTargetIdentity
            if case .resolved(let resolvedRef, _, _) = resolution {
                identity = LaunchTargetIdentity(appReference: resolvedRef)
            } else {
                identity = LaunchTargetIdentity(appReference: reference)
            }
            return PreparedLaunch(
                targetIdentity: identity,
                resolvedAction: .app(original: reference, resolution: resolution)
            )
        case .webURL(let reference):
            if let browser = reference.preferredBrowser {
                let resolution = resolveApp(browser)
                let identity: LaunchTargetIdentity
                if case .resolved(let resolvedBrowser, _, _) = resolution {
                    identity = LaunchTargetIdentity(appReference: resolvedBrowser)
                } else {
                    identity = LaunchTargetIdentity(appReference: browser)
                }
                return PreparedLaunch(
                    targetIdentity: identity,
                    resolvedAction: .webURL(reference, preferredBrowserResolution: resolution)
                )
            }
            guard let url = WebURLValidator.normalizedURL(from: reference.urlString) else {
                return PreparedLaunch(
                    targetIdentity: nil,
                    resolvedAction: .webURL(reference, preferredBrowserResolution: nil)
                )
            }
            let cacheKey: String
            if WebURLValidator.isWebPageURL(reference.urlString) {
                cacheKey = "web:\(url.scheme?.lowercased() ?? "https")"
            } else {
                cacheKey = "url:\(url.absoluteString)"
            }
            return PreparedLaunch(
                targetIdentity: cachedDefaultHandlerIdentity(forKey: cacheKey, targetURL: url),
                resolvedAction: .webURL(reference, preferredBrowserResolution: nil)
            )
        case .file(let reference):
            let resolution = resolveFile(reference)
            let resolvedPath: String
            if case .resolved(_, let resolvedURL, _) = resolution {
                resolvedPath = resolvedURL.path
            } else {
                resolvedPath = reference.path
            }
            let fileURL = URL(fileURLWithPath: resolvedPath)
            return PreparedLaunch(
                targetIdentity: cachedDefaultHandlerIdentity(forKey: "file:\(resolvedPath)", targetURL: fileURL),
                resolvedAction: .file(original: reference, resolution: resolution)
            )
        case .systemAction, .shortcut, .folder:
            return PreparedLaunch(targetIdentity: nil, resolvedAction: .passthrough(action))
        }
    }

    func targetIdentity(for action: SlotAction, returnTarget: RunningAppIdentity? = nil) -> LaunchTargetIdentity? {
        prepareLaunch(for: action, returnTarget: returnTarget).targetIdentity
    }

    private func cachedDefaultHandlerIdentity(forKey key: String, targetURL: URL) -> LaunchTargetIdentity? {
        let now = ProcessInfo.processInfo.systemUptime
        if let cached = defaultHandlerCache[key],
           TimedStampPolicy.isValid(validatedAt: cached.validatedAt, now: now, ttl: Self.defaultHandlerTTL) {
            return cached.identity
        }
        let identity: LaunchTargetIdentity?
        if let appURL = NSWorkspace.shared.urlForApplication(toOpen: targetURL) {
            let bundle = Bundle(url: appURL)
            identity = LaunchTargetIdentity(bundleIdentifier: bundle?.bundleIdentifier, bundlePath: appURL.path)
        } else {
            identity = nil
        }
        defaultHandlerCache[key] = CachedHandlerIdentity(identity: identity, validatedAt: now)
        return identity
    }

    @discardableResult
    func activateTarget(_ target: LaunchTargetIdentity) -> Bool {
        guard let app = runningApplication(matching: target),
              !app.isTerminated else {
            return false
        }
        if app.isHidden {
            _ = app.unhide()
        }
        return Self.activateDirectly(app)
    }

    func prewarmOnScreenWindowPIDs() {
        guard !isWindowProbeInFlight else {
            pendingWindowProbe = true
            return
        }
        isWindowProbeInFlight = true
        let provider = windowPIDsProvider
        let nowFn = nowProvider
        windowProbeQueue.async { [weak self] in
            let pids = provider()
            let fetchedAt = nowFn()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.cachedWindowPIDsSnapshot = CachedWindowPIDsSnapshot(pids: pids, fetchedAt: fetchedAt)
                self.isWindowProbeInFlight = false
                if self.pendingWindowProbe {
                    self.pendingWindowProbe = false
                    self.prewarmOnScreenWindowPIDs()
                }
            }
        }
    }

    func waitForWindowProbeForTesting() {
        windowProbeQueue.sync {}
    }

    var hasFreshOnScreenWindowCacheForTesting: Bool {
        guard let snapshot = cachedWindowPIDsSnapshot else { return false }
        return TimedStampPolicy.isValid(
            validatedAt: snapshot.fetchedAt,
            now: nowProvider(),
            ttl: Self.onScreenWindowCacheTTL
        )
    }

    func resolveOnScreenWindowPIDs(preferCached: Bool) -> Set<pid_t> {
        let now = nowProvider()
        if preferCached,
           let snapshot = cachedWindowPIDsSnapshot,
           TimedStampPolicy.isValid(validatedAt: snapshot.fetchedAt, now: now, ttl: Self.onScreenWindowCacheTTL) {
            return snapshot.pids
        }
        let pids = windowPIDsProvider()
        cachedWindowPIDsSnapshot = CachedWindowPIDsSnapshot(pids: pids, fetchedAt: nowProvider())
        return pids
    }

    /// Returns a per-pass checker that lazily snapshots running apps and on-screen window PIDs at
    /// most once per refresh cycle, eliminating repeated WindowServer IPC during multi-target checks.
    func makeInitializationChecker(preferCachedWindowPIDs: Bool = false) -> (LaunchTargetIdentity) -> Bool {
        var cachedWindowPIDs: Set<pid_t>?
        var cachedRunningApps: [NSRunningApplication]?
        return { [weak self] target in
            guard let self,
                  let app = self.runningApplication(matching: target, snapshot: &cachedRunningApps),
                  !app.isTerminated else {
                return false
            }
            guard app.isFinishedLaunching else {
                return true
            }
            guard app.activationPolicy == .regular, !app.isHidden else {
                return false
            }
            let pids: Set<pid_t>
            if let existing = cachedWindowPIDs {
                pids = existing
            } else {
                let fetched = self.resolveOnScreenWindowPIDs(preferCached: preferCachedWindowPIDs)
                cachedWindowPIDs = fetched
                pids = fetched
            }
            return !pids.contains(app.processIdentifier)
        }
    }

    func activateRunningApplication(_ target: RunningAppIdentity,
                                    fallbackAction: SlotAction,
                                    completion: @escaping (LaunchTargetIdentity?, String?) -> Void) {
        guard let app = NSRunningApplication(processIdentifier: target.processIdentifier),
              !app.isTerminated else {
            launch(fallbackAction, completion: completion)
            return
        }

        if app.isFinishedLaunching,
           app.isHidden || resolveOnScreenWindowPIDs(preferCached: true).contains(app.processIdentifier) {
            if app.isHidden { _ = app.unhide() }
            if Self.activateDirectly(app) {
                completion(Self.validIdentity(for: app), nil)
                return
            }
        }

        if let url = app.bundleURL ?? target.bundlePath.map({ URL(fileURLWithPath: $0) }),
           FileManager.default.fileExists(atPath: url.path) {
            if app.isFinishedLaunching {
                if app.isHidden { _ = app.unhide() }
                _ = Self.activateDirectly(app)
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            let callbackID = registerTargetCallback(completion)
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] openedApp, error in
                let openedPID = openedApp?.processIdentifier
                let errorDescription = error?.localizedDescription
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let errorDescription {
                        if let runningApp = NSRunningApplication(processIdentifier: target.processIdentifier),
                           !runningApp.isTerminated {
                            if runningApp.isHidden { _ = runningApp.unhide() }
                            if Self.activateDirectly(runningApp) {
                                self.completeTargetCallback(id: callbackID, target: Self.validIdentity(for: runningApp), error: nil)
                            } else {
                                self.completeTargetCallback(id: callbackID, target: nil, error: SlotActionDispatchError.openFailed(errorDescription).description)
                            }
                        } else {
                            let fallback = self.pendingTargetCallbacks.removeValue(forKey: callbackID)
                            if let fallback {
                                self.launch(fallbackAction, completion: fallback)
                            }
                        }
                        return
                    }
                    let appForIdentity = openedPID.flatMap { NSRunningApplication(processIdentifier: $0) }
                        ?? NSRunningApplication(processIdentifier: target.processIdentifier)
                    let resolved = appForIdentity.flatMap { Self.validIdentity(for: $0) }
                    self.completeTargetCallback(id: callbackID, target: resolved, error: nil)
                }
            }
            return
        }

        if app.isHidden { _ = app.unhide() }
        if Self.activateDirectly(app) {
            completion(Self.validIdentity(for: app), nil)
        } else if app.isTerminated {
            launch(fallbackAction, completion: completion)
        } else {
            completion(nil, SlotActionDispatchError.openFailed(RingLocalization.format(.launcherSwitchBackFailed, target.displayName)).description)
        }
    }

    private static func validIdentity(for runningApp: NSRunningApplication) -> LaunchTargetIdentity? {
        guard !runningApp.isTerminated, runningApp.processIdentifier > 0 else { return nil }
        let identity = LaunchTargetIdentity(runningApp: RunningAppIdentity(runningApplication: runningApp))
        return identity.isEmpty ? nil : identity
    }

    private func runningApplication(matching target: LaunchTargetIdentity) -> NSRunningApplication? {
        var snapshot: [NSRunningApplication]?
        return runningApplication(matching: target, snapshot: &snapshot)
    }

    private func runningApplication(matching target: LaunchTargetIdentity,
                                    snapshot: inout [NSRunningApplication]?) -> NSRunningApplication? {
        if let pid = target.processIdentifier,
           let app = NSRunningApplication(processIdentifier: pid),
           !app.isTerminated {
            return app
        }
        if let bundleID = target.bundleIdentifier {
            let matches = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { !$0.isTerminated }
            if let targetPath = target.bundlePath,
               let exact = matches.first(where: { $0.bundleURL?.standardizedFileURL.path == targetPath }) {
                return exact
            }
            if let first = matches.first {
                return first
            }
        }
        if let targetPath = target.bundlePath {
            let apps: [NSRunningApplication]
            if let existing = snapshot {
                apps = existing
            } else {
                let loaded = NSWorkspace.shared.runningApplications
                snapshot = loaded
                apps = loaded
            }
            return apps.first { app in
                !app.isTerminated && app.bundleURL?.standardizedFileURL.path == targetPath
            }
        }
        return nil
    }

    nonisolated private static func onScreenRegularWindowPIDs() -> Set<pid_t> {
        var pids = Set<pid_t>()
        forEachOnScreenRegularWindowPID { ownerPID in
            pids.insert(ownerPID)
            return true
        }
        return pids
    }

    nonisolated private static func hasOnScreenWindow(pid: pid_t) -> Bool {
        var found = false
        forEachOnScreenRegularWindowPID { ownerPID in
            if ownerPID == pid {
                found = true
                return false
            }
            return true
        }
        return found
    }

    nonisolated private static func forEachOnScreenRegularWindowPID(_ visitor: (pid_t) -> Bool) {
        guard let windowList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) else {
            return
        }
        let ownerKey = Unmanaged.passUnretained(kCGWindowOwnerPID).toOpaque()
        let layerKey = Unmanaged.passUnretained(kCGWindowLayer).toOpaque()
        let count = CFArrayGetCount(windowList)
        for index in 0..<count {
            guard let rawDict = CFArrayGetValueAtIndex(windowList, index) else { continue }
            let dict = unsafeBitCast(rawDict, to: CFDictionary.self)
            guard let rawLayer = CFDictionaryGetValue(dict, layerKey) else { continue }
            let layer = (unsafeBitCast(rawLayer, to: CFNumber.self) as NSNumber).intValue
            guard layer == 0,
                  let rawOwner = CFDictionaryGetValue(dict, ownerKey) else { continue }
            let ownerPID = (unsafeBitCast(rawOwner, to: CFNumber.self) as NSNumber).int32Value
            if !visitor(ownerPID) {
                break
            }
        }
    }

    private static func activateDirectly(_ app: NSRunningApplication) -> Bool {
        if #available(macOS 14.0, *) {
            return app.activate()
        } else {
            return app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    func openApp(_ reference: AppReference, completion: @escaping (String?) -> Void) {
        openApp(reference, resolution: SlotPathResolver.resolveApp(reference), completion: completion)
    }

    private func openApp(
        _ reference: AppReference,
        resolution: SlotPathResolver.Resolution<AppReference>,
        completion: @escaping (String?) -> Void
    ) {
        guard case .resolved(let effectiveReference, let url, let didHeal) = resolution else {
            completion(SlotActionDispatchError.missingApp(reference.path).description)
            return
        }
        if didHeal {
            onReferenceHealed?(.app(original: reference, updated: effectiveReference))
        }
        let target = LaunchTargetIdentity(appReference: effectiveReference)
        let runningApp = runningApplication(matching: target)
        if let runningApp,
           runningApp.isFinishedLaunching,
           runningApp.isHidden || (runningApp.activationPolicy == .regular && resolveOnScreenWindowPIDs(preferCached: true).contains(runningApp.processIdentifier)) {
            if runningApp.isHidden { _ = runningApp.unhide() }
            if Self.activateDirectly(runningApp) {
                pendingResolvedTarget = Self.validIdentity(for: runningApp)
                completion(nil)
                return
            }
        }
        let isRunningWindowlessReopen = runningApp?.isFinishedLaunching == true
        if let runningApp, isRunningWindowlessReopen {
            if runningApp.isHidden { _ = runningApp.unhide() }
            _ = Self.activateDirectly(runningApp)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        // For cold starts, avoid LaunchServices auto-activating a launch that may be superseded
        // before completion; AppCoordinator activates only if this launch is still current.
        // Windowless already-running apps keep `activates = true` for reliable reopen behavior.
        configuration.activates = isRunningWindowlessReopen
        let callbackID = registerErrorCallback(completion)
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] app, error in
            let appPID = app?.processIdentifier
            let errorDescription = error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let appPID,
                   let running = NSRunningApplication(processIdentifier: appPID),
                   let identity = Self.validIdentity(for: running) {
                    self.pendingResolvedTarget = identity
                }
                self.completeErrorCallback(
                    id: callbackID,
                    error: errorDescription.map { SlotActionDispatchError.openFailed($0).description }
                )
            }
        }
    }

    func openWebURL(_ reference: WebURLReference, completion: @escaping (String?) -> Void) {
        openWebURL(
            reference,
            preferredBrowserResolution: reference.preferredBrowser.map { SlotPathResolver.resolveApp($0) },
            completion: completion
        )
    }

    private func openWebURL(
        _ reference: WebURLReference,
        preferredBrowserResolution: SlotPathResolver.Resolution<AppReference>?,
        completion: @escaping (String?) -> Void
    ) {
        guard let url = WebURLValidator.normalizedURL(from: reference.urlString) else {
            completion(SlotActionDispatchError.invalidURL(reference.urlString).description)
            return
        }

        if let browser = reference.preferredBrowser {
            let resolution = preferredBrowserResolution ?? SlotPathResolver.resolveApp(browser)
            guard case .resolved(let effectiveBrowser, let browserURL, let didHeal) = resolution else {
                completion(SlotActionDispatchError.missingBrowser(browser.displayName).description)
                return
            }
            if didHeal {
                onReferenceHealed?(.app(original: browser, updated: effectiveBrowser))
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            let callbackID = registerErrorCallback(completion)
            NSWorkspace.shared.open([url], withApplicationAt: browserURL, configuration: configuration) { [weak self] app, error in
                let appPID = app?.processIdentifier
                let errorDescription = error?.localizedDescription
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let appPID,
                       let running = NSRunningApplication(processIdentifier: appPID),
                       let identity = Self.validIdentity(for: running) {
                        self.pendingResolvedTarget = identity
                    }
                    self.completeErrorCallback(
                        id: callbackID,
                        error: errorDescription.map { SlotActionDispatchError.openFailed($0).description }
                    )
                }
            }
            return
        }

        if NSWorkspace.shared.open(url) {
            completion(nil)
        } else {
            completion(SlotActionDispatchError.openFailed(RingLocalization.format(.launcherOpenURLFailed, reference.urlString)).description)
        }
    }

    func openFile(_ reference: FileReference, completion: @escaping (String?) -> Void) {
        openFile(reference, resolution: SlotPathResolver.resolveFile(reference), completion: completion)
    }

    private func openFile(
        _ reference: FileReference,
        resolution: SlotPathResolver.Resolution<FileReference>,
        completion: @escaping (String?) -> Void
    ) {
        guard case .resolved(let effectiveReference, let url, let didHeal) = resolution else {
            completion(SlotActionDispatchError.missingFile(reference.path).description)
            return
        }
        if didHeal {
            onReferenceHealed?(.file(original: reference, updated: effectiveReference))
        }
        if NSWorkspace.shared.open(url) {
            completion(nil)
        } else {
            completion(SlotActionDispatchError.openFailed(RingLocalization.format(.launcherOpenFileFailed, effectiveReference.path)).description)
        }
    }

    func lockWithPrivateFramework() -> Bool {
        guard let handle = dlopen(Self.loginFrameworkPath, RTLD_LAZY) else {
            return false
        }
        guard let symbol = dlsym(handle, "SACLockScreenImmediate") else {
            dlclose(handle)
            return false
        }
        typealias LockScreenFn = @convention(c) () -> Void
        let lockImmediate = unsafeBitCast(symbol, to: LockScreenFn.self)
        lockImmediate()
        return true
    }

    func lockWithDisplaySleepFallback() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["displaysleepnow"]
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus == 0 {
                return nil
            }
            return RingLocalization.format(.launcherPmsetExitCode, process.terminationStatus)
        } catch {
            return error.localizedDescription
        }
    }

    func executeSystemAction(_ kind: SystemActionKind, completion: @escaping (String?) -> Void) {
        let callbackID = registerErrorCallback(completion)
        SystemActionRunner.executeSystemAction(kind) { [weak self] error in
            self?.completeErrorCallback(id: callbackID, error: error)
        }
    }

    func runShortcut(_ reference: ShortcutReference, completion: @escaping (String?) -> Void) {
        let callbackID = registerErrorCallback(completion)
        SystemActionRunner.runShortcut(reference) { [weak self] error in
            self?.completeErrorCallback(id: callbackID, error: error)
        }
    }

    func reference(for url: URL) -> AppReference? {
        guard url.pathExtension == "app",
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        let bundle = Bundle(url: url)
        return AppReference(bundleIdentifier: bundle?.bundleIdentifier,
                            displayName: FileManager.default.displayName(atPath: url.path),
                            path: url.path,
                            bookmarkData: SlotPathResolver.makeBookmarkData(for: url))
    }

    /// Discovers installed web browsers capable of opening HTTPS URLs, deduplicated by path.
    nonisolated static func installedBrowsers() -> [AppReference] {
        guard let probeURL = URL(string: "https://example.com") else { return [] }
        let urls = NSWorkspace.shared.urlsForApplications(toOpen: probeURL)
        var byPath: [String: AppReference] = [:]
        for url in urls where url.pathExtension == "app" {
            let stdPath = url.standardized.path
            guard byPath[stdPath] == nil,
                  FileManager.default.fileExists(atPath: stdPath) else { continue }
            let bundle = Bundle(url: url)
            let name = FileManager.default.displayName(atPath: stdPath)
            byPath[stdPath] = AppReference(bundleIdentifier: bundle?.bundleIdentifier,
                                           displayName: name,
                                           path: stdPath)
        }
        return byPath.values.sorted { lhs, rhs in
            let cmp = lhs.displayName.localizedStandardCompare(rhs.displayName)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return lhs.path < rhs.path
        }
    }
}

extension RunningAppIdentity {
    init(runningApplication app: NSRunningApplication) {
        let name = app.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = app.bundleURL?.deletingPathExtension().lastPathComponent
            ?? RingLocalization.text(.previousAppFallback)
        self.init(processIdentifier: app.processIdentifier,
                  bundleIdentifier: app.bundleIdentifier,
                  bundlePath: app.bundleURL?.path,
                  displayName: (name?.isEmpty == false) ? name! : fallbackName)
    }
}
