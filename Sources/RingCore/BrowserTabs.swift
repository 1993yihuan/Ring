import Foundation

/// Browser families whose AppleScript dictionary can report the current window's tab count,
/// active tab index, and switch to a tab by index. The browser stays optional: slots pointing
/// at anything else keep their normal launch behavior and never show a tab ring.
public enum BrowserKind: String, Sendable, Equatable, CaseIterable {
    case safari
    case safariTechnologyPreview
    case chrome
    case chromeBeta
    case chromeCanary
    case chromium
    case edge
    case edgeBeta
    case edgeDev
    case edgeCanary
    case brave
    case braveBeta
    case braveNightly

    public var bundleIdentifier: String {
        switch self {
        case .safari: return "com.apple.Safari"
        case .safariTechnologyPreview: return "com.apple.SafariTechnologyPreview"
        case .chrome: return "com.google.Chrome"
        case .chromeBeta: return "com.google.Chrome.beta"
        case .chromeCanary: return "com.google.Chrome.canary"
        case .chromium: return "org.chromium.Chromium"
        case .edge: return "com.microsoft.edgemac"
        case .edgeBeta: return "com.microsoft.edgemac.Beta"
        case .edgeDev: return "com.microsoft.edgemac.Dev"
        case .edgeCanary: return "com.microsoft.edgemac.Canary"
        case .brave: return "com.brave.Browser"
        case .braveBeta: return "com.brave.Browser.beta"
        case .braveNightly: return "com.brave.Browser.nightly"
        }
    }

    /// Safari and Chromium expose the tab controls under different AppleScript terms.
    public var usesSafariScripting: Bool {
        switch self {
        case .safari, .safariTechnologyPreview:
            return true
        default:
            return false
        }
    }

    public init?(bundleIdentifier: String) {
        guard let match = Self.allCases.first(where: { $0.bundleIdentifier == bundleIdentifier }) else {
            return nil
        }
        self = match
    }

    /// File names used only as a fallback when an older app reference has neither a bundle ID
    /// nor a resolvable bundle on disk.
    var fallbackAppNames: [String] {
        switch self {
        case .safari: return ["Safari.app"]
        case .safariTechnologyPreview: return ["Safari Technology Preview.app"]
        case .chrome: return ["Google Chrome.app"]
        case .chromeBeta: return ["Google Chrome Beta.app"]
        case .chromeCanary: return ["Google Chrome Canary.app"]
        case .chromium: return ["Chromium.app"]
        case .edge: return ["Microsoft Edge.app"]
        case .edgeBeta: return ["Microsoft Edge Beta.app"]
        case .edgeDev: return ["Microsoft Edge Dev.app"]
        case .edgeCanary: return ["Microsoft Edge Canary.app"]
        case .brave: return ["Brave Browser.app"]
        case .braveBeta: return ["Brave Browser Beta.app"]
        case .braveNightly: return ["Brave Browser Nightly.app"]
        }
    }
}

/// One snapshot of a browser window's tabs, numbered 1...tabCount in the browser's own order.
public struct BrowserTabSnapshot: Equatable, Sendable {
    public let tabCount: Int
    /// 1-based active tab index, when known and within `tabCount`.
    public let activeTabIndex: Int?
    /// Titles for the visible tabs (at most the first ten), indexed from tab 1.
    public let tabTitles: [String]

    public init(tabCount: Int, activeTabIndex: Int?, tabTitles: [String] = []) {
        let normalizedCount = max(0, tabCount)
        self.tabCount = normalizedCount
        if let activeTabIndex, activeTabIndex >= 1, activeTabIndex <= normalizedCount {
            self.activeTabIndex = activeTabIndex
        } else {
            self.activeTabIndex = nil
        }
        let visibleCount = min(normalizedCount, BrowserTabs.maxTabCount)
        self.tabTitles = Array(tabTitles.prefix(visibleCount)).map(BrowserTabs.normalizedTabTitle)
    }

    /// The second ring only shows the first ten tabs.
    public var visibleTabCount: Int {
        min(tabCount, BrowserTabs.maxTabCount)
    }

    /// 1-based lookup for a numbered tab; empty or missing titles return nil.
    public func title(forTabNumber number: Int) -> String? {
        guard number >= 1, number <= visibleTabCount, tabTitles.indices.contains(number - 1) else {
            return nil
        }
        let title = tabTitles[number - 1]
        return title.isEmpty ? nil : title
    }
}

public enum BrowserTabs {
    /// Maximum number of numbered tab slots drawn on the second ring.
    public static let maxTabCount = 10
    /// Numbered tabs plus the final "New Tab" button.
    public static let maxTabArcItemCount = maxTabCount + 1
    static let outputSeparator = "|"
    static let titleSeparator = "\u{1F}"
    static let okOutput = "ok"

    /// Collapses line breaks and repeated whitespace so a browser tab title fits the ring center.
    static func normalizedTabTitle(_ raw: String) -> String {
        raw.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Resolves a slot app reference to a supported browser, preferring the stored bundle ID
    /// and falling back to the bundle at its path or the app file name for legacy entries.
    public static func browser(for reference: AppReference) -> BrowserKind? {
        if let bundleIdentifier = reference.bundleIdentifier,
           let kind = BrowserKind(bundleIdentifier: bundleIdentifier) {
            return kind
        }
        if !reference.path.isEmpty,
           let onDiskIdentifier = Bundle(path: reference.path)?.bundleIdentifier,
           let kind = BrowserKind(bundleIdentifier: onDiskIdentifier) {
            return kind
        }
        let fileName = URL(fileURLWithPath: reference.path).lastPathComponent
        if !fileName.isEmpty,
           let kind = BrowserKind.allCases.first(where: { $0.fallbackAppNames.contains(fileName) }) {
            return kind
        }
        return nil
    }

    /// AppleScript that reports `<tab count>|<active tab index>|<titles>` for the front window,
    /// or `0|0` when the browser has no open window. Titles cover up to the first ten tabs and
    /// are joined by the ASCII unit separator (31). It only reads state; switching uses a
    /// separate script so opening the ring can never change tabs by accident.
    public static func queryScript(for browser: BrowserKind) -> String {
        let target = applicationTarget(for: browser)
        let titleExpression = browser.usesSafariScripting
            ? "name of tab tabNumber of targetWindow"
            : "title of tab tabNumber of targetWindow"
        let activeExpression = browser.usesSafariScripting
            ? "index of current tab of targetWindow"
            : "active tab index of targetWindow"
        return """
        with timeout of 10 seconds
            tell \(target)
                if (count of windows) = 0 then return "0\(outputSeparator)0"
                set targetWindow to front window
                set tabCount to count of tabs of targetWindow
                set activeIndex to \(activeExpression)
                set visibleCount to tabCount
                if visibleCount > \(maxTabCount) then set visibleCount to \(maxTabCount)
                set tabTitles to {}
                repeat with tabNumber from 1 to visibleCount
                    set end of tabTitles to (\(titleExpression))
                end repeat
                set oldDelimiters to AppleScript's text item delimiters
                set AppleScript's text item delimiters to (character id 31)
                set joinedTitles to tabTitles as text
                set AppleScript's text item delimiters to oldDelimiters
                return ((tabCount as text) & "\(outputSeparator)" & (activeIndex as text) & "\(outputSeparator)" & joinedTitles)
            end tell
        end timeout
        """
    }

    /// AppleScript that brings the browser forward and switches the front window to the
    /// requested 1-based tab. Returns `ok`, `empty`, or `out-of-range` so the caller can tell
    /// a successful switch from a window that changed since the ring opened.
    public static func switchScript(for browser: BrowserKind, tabIndex: Int) -> String {
        let target = applicationTarget(for: browser)
        let index = max(1, tabIndex)
        if browser.usesSafariScripting {
            return """
            with timeout of 10 seconds
                tell \(target)
                    activate
                    if (count of windows) = 0 then return "empty"
                    set targetWindow to front window
                    if \(index) > (count of tabs of targetWindow) then return "out-of-range"
                    set current tab of targetWindow to tab \(index) of targetWindow
                    return "\(okOutput)"
                end tell
            end timeout
            """
        }
        return """
        with timeout of 10 seconds
            tell \(target)
                activate
                if (count of windows) = 0 then return "empty"
                set targetWindow to front window
                if \(index) > (count of tabs of targetWindow) then return "out-of-range"
                set active tab index of targetWindow to \(index)
                return "\(okOutput)"
            end tell
        end timeout
        """
    }

    /// AppleScript that activates the browser, creates a new tab at the end of the front
    /// window and selects it. Returns `ok` or `empty` when no window exists.
    public static func newTabScript(for browser: BrowserKind) -> String {
        let target = applicationTarget(for: browser)
        if browser.usesSafariScripting {
            return """
            with timeout of 10 seconds
                tell \(target)
                    activate
                    if (count of windows) = 0 then return "empty"
                    set targetWindow to front window
                    make new tab at end of tabs of targetWindow
                    set current tab of targetWindow to tab (count of tabs of targetWindow) of targetWindow
                    return "\(okOutput)"
                end tell
            end timeout
            """
        }
        return """
        with timeout of 10 seconds
            tell \(target)
                activate
                if (count of windows) = 0 then return "empty"
                set targetWindow to front window
                make new tab at end of tabs of targetWindow
                set active tab index of targetWindow to (count of tabs of targetWindow)
                return "\(okOutput)"
            end tell
        end timeout
        """
    }

    /// Parses the query script's `<count>|<active>|<titles>` output. Malformed output returns
    /// nil; a zero-window answer returns a snapshot with `tabCount == 0`.
    public static func parseQueryOutput(_ output: String) -> BrowserTabSnapshot? {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: Character(outputSeparator),
                                  maxSplits: 2,
                                  omittingEmptySubsequences: false)
        guard parts.count >= 2,
              let tabCount = Int(parts[0].trimmingCharacters(in: .whitespacesAndNewlines)),
              tabCount >= 0 else {
            return nil
        }
        let activeText = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let activeIndex = Int(activeText)
        var titles: [String] = []
        if parts.count == 3 {
            let joinedTitles = String(parts[2])
            if !joinedTitles.isEmpty {
                titles = joinedTitles.components(separatedBy: titleSeparator)
            }
        }
        return BrowserTabSnapshot(tabCount: tabCount, activeTabIndex: activeIndex, tabTitles: titles)
    }

    public static func parseSwitchOutput(_ output: String) -> Bool {
        output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == okOutput
    }

    private static func applicationTarget(for browser: BrowserKind) -> String {
        "application id \"\(browser.bundleIdentifier)\""
    }
}
