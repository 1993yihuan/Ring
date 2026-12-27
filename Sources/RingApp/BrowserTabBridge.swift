import AppKit
import Foundation
import RingCore

/// Runs a browser's own AppleScript dictionary off the main thread. Queries are read-only and
/// switching is separate, so showing the ring can never change a tab by accident. A denied
/// Automation permission or a closed browser simply returns nil / false.
enum BrowserTabBridge {
    static func fetchSnapshot(browser: BrowserKind) async -> BrowserTabSnapshot? {
        let scriptSource = BrowserTabs.queryScript(for: browser)
        return await Task.detached(priority: .userInitiated) {
            guard let output = execute(scriptSource) else { return nil }
            return BrowserTabs.parseQueryOutput(output)
        }.value
    }

    static func switchTab(browser: BrowserKind, tabIndex: Int) async -> Bool {
        let scriptSource = BrowserTabs.switchScript(for: browser, tabIndex: tabIndex)
        return await Task.detached(priority: .userInitiated) {
            guard let output = execute(scriptSource) else { return false }
            return BrowserTabs.parseSwitchOutput(output)
        }.value
    }

    static func newTab(browser: BrowserKind) async -> Bool {
        let scriptSource = BrowserTabs.newTabScript(for: browser)
        return await Task.detached(priority: .userInitiated) {
            guard let output = execute(scriptSource) else { return false }
            return BrowserTabs.parseSwitchOutput(output)
        }.value
    }

    private static func execute(_ source: String) -> String? {
        guard let script = NSAppleScript(source: source) else { return nil }
        var errorInfo: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            NSLog("Ring: browser AppleScript failed: %@", "\(errorInfo)")
            return nil
        }
        return descriptor.stringValue
    }
}
