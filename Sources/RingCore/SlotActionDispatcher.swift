import Foundation

public protocol AppLaunching {
    func openApp(_ reference: AppReference, completion: @escaping (String?) -> Void)
}

public protocol WebURLLaunching {
    func openWebURL(_ reference: WebURLReference, completion: @escaping (String?) -> Void)
}

public protocol FileLaunching {
    func openFile(_ reference: FileReference, completion: @escaping (String?) -> Void)
}

public protocol ScreenLocking {
    func lockWithPrivateFramework() -> Bool
    func lockWithDisplaySleepFallback() -> String?
}

public protocol SystemActionExecuting {
    func executeSystemAction(_ kind: SystemActionKind, completion: @escaping (String?) -> Void)
}

public protocol ShortcutLaunching {
    func runShortcut(_ reference: ShortcutReference, completion: @escaping (String?) -> Void)
}

public enum SlotActionDispatchError: Error, CustomStringConvertible, Equatable {
    case missingApp(String)
    case invalidURL(String)
    case missingBrowser(String)
    case missingFile(String)
    case lockScreenFailed(String)
    case systemActionFailed(SystemActionKind, String)
    case shortcutNotFound(String)
    case shortcutFailed(String, String)
    case openFailed(String)

    public var description: String {
        switch self {
        case .missingApp(let path):
            return RingLocalization.format(.dispatchAppNotFound, path)
        case .invalidURL(let urlString):
            return RingLocalization.format(.dispatchInvalidURL, urlString)
        case .missingBrowser(let browserName):
            return RingLocalization.format(.dispatchBrowserMissing, browserName)
        case .missingFile(let path):
            return RingLocalization.format(.dispatchFileNotFound, path)
        case .lockScreenFailed(let detail):
            return RingLocalization.format(.dispatchLockScreenFailed, detail)
        case .systemActionFailed(let kind, let detail):
            return RingLocalization.format(.dispatchSystemActionFailed, kind.defaultDisplayName, detail)
        case .shortcutNotFound(let name):
            return RingLocalization.format(.dispatchShortcutNotFound, name)
        case .shortcutFailed(let name, let detail):
            return RingLocalization.format(.dispatchShortcutFailed, name, detail)
        case .openFailed(let message):
            return RingLocalization.format(.dispatchOpenFailed, message)
        }
    }
}

/// Pure, injectable dispatcher routing a `SlotAction` to its executor and coordinating
/// the screen-lock strategy (private framework symbol first, then display-sleep fallback).
public final class SlotActionDispatcher {
    private let appLauncher: AppLaunching
    private let webURLLauncher: WebURLLaunching
    private let fileLauncher: FileLaunching
    private let screenLocker: ScreenLocking
    private let systemActionExecutor: SystemActionExecuting
    private let shortcutLauncher: ShortcutLaunching

    public init(appLauncher: AppLaunching,
                webURLLauncher: WebURLLaunching,
                fileLauncher: FileLaunching,
                screenLocker: ScreenLocking,
                systemActionExecutor: SystemActionExecuting,
                shortcutLauncher: ShortcutLaunching) {
        self.appLauncher = appLauncher
        self.webURLLauncher = webURLLauncher
        self.fileLauncher = fileLauncher
        self.screenLocker = screenLocker
        self.systemActionExecutor = systemActionExecutor
        self.shortcutLauncher = shortcutLauncher
    }

    public func open(_ action: SlotAction, completion: @escaping (String?) -> Void) {
        switch action {
        case .app(let reference):
            appLauncher.openApp(reference, completion: completion)
        case .webURL(let reference):
            webURLLauncher.openWebURL(reference, completion: completion)
        case .file(let reference):
            fileLauncher.openFile(reference, completion: completion)
        case .systemAction(.lockScreen):
            if screenLocker.lockWithPrivateFramework() {
                completion(nil)
            } else if let fallbackError = screenLocker.lockWithDisplaySleepFallback() {
                completion(SlotActionDispatchError.lockScreenFailed(fallbackError).description)
            } else {
                completion(nil)
            }
        case .systemAction(let kind):
            systemActionExecutor.executeSystemAction(kind, completion: completion)
        case .shortcut(let reference):
            shortcutLauncher.runShortcut(reference, completion: completion)
        case .folder:
            completion(nil)
        }
    }

    public func open(leafAction: LeafSlotAction, completion: @escaping (String?) -> Void) {
        open(leafAction.asSlotAction, completion: completion)
    }
}
