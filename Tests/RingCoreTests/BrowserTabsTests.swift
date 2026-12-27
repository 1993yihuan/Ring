import CoreGraphics
import Foundation
import Testing
@testable import RingCore

struct BrowserTabsTests {
    private let chrome = AppReference(bundleIdentifier: "com.google.Chrome",
                                      displayName: "Google Chrome",
                                      path: "/Applications/Google Chrome.app")
    private let safari = AppReference(bundleIdentifier: "com.apple.Safari",
                                      displayName: "Safari",
                                      path: "/Applications/Safari.app")
    private let textEdit = AppReference(bundleIdentifier: "com.apple.TextEdit",
                                        displayName: "TextEdit",
                                        path: "/System/Applications/TextEdit.app")

    // MARK: - Browser detection & tab scripts

    @Test
    func detectsSupportedBrowsersFromBundleIdentifierAndFallsBackToAppFileName() {
        #expect(BrowserTabs.browser(for: chrome) == .chrome)
        #expect(BrowserTabs.browser(for: safari) == .safari)
        #expect(BrowserTabs.browser(for: textEdit) == nil)

        let edgeByPath = AppReference(bundleIdentifier: nil,
                                      displayName: "Microsoft Edge",
                                      path: "/Applications/Microsoft Edge.app")
        #expect(BrowserTabs.browser(for: edgeByPath) == .edge)
        #expect(BrowserKind(bundleIdentifier: "com.brave.Browser") == .brave)
        #expect(BrowserKind(bundleIdentifier: "com.unknown.Browser") == nil)
    }

    @Test
    func queryAndSwitchScriptsUseTheCorrectBrowserDialectAndBundleID() {
        let safariQuery = BrowserTabs.queryScript(for: .safari)
        #expect(safariQuery.contains("application id \"com.apple.Safari\""))
        #expect(safariQuery.contains("index of current tab of targetWindow"))
        #expect(safariQuery.contains("count of tabs of targetWindow"))
        #expect(safariQuery.contains("name of tab tabNumber of targetWindow"))
        #expect(safariQuery.contains("character id 31"))
        #expect(!safariQuery.contains("active tab index"))
        #expect(!safariQuery.lowercased().contains("activate"))

        let chromeQuery = BrowserTabs.queryScript(for: .chrome)
        #expect(chromeQuery.contains("application id \"com.google.Chrome\""))
        #expect(chromeQuery.contains("active tab index of targetWindow"))
        #expect(chromeQuery.contains("title of tab tabNumber of targetWindow"))
        #expect(!chromeQuery.contains("current tab"))

        let chromeSwitch = BrowserTabs.switchScript(for: .chrome, tabIndex: 7)
        #expect(chromeSwitch.contains("set active tab index of targetWindow to 7"))
        #expect(chromeSwitch.contains("activate"))
        #expect(chromeSwitch.contains("count of tabs of targetWindow"))

        let safariSwitch = BrowserTabs.switchScript(for: .safari, tabIndex: 3)
        #expect(safariSwitch.contains("set current tab of targetWindow to tab 3 of targetWindow"))
        #expect(safariSwitch.contains("activate"))

        #expect(BrowserTabs.switchScript(for: .edge, tabIndex: 1)
            .contains("application id \"com.microsoft.edgemac\""))

        let safariNewTab = BrowserTabs.newTabScript(for: .safari)
        #expect(safariNewTab.contains("application id \"com.apple.Safari\""))
        #expect(safariNewTab.contains("make new tab at end of tabs of targetWindow"))
        #expect(safariNewTab.contains("set current tab of targetWindow"))
        #expect(safariNewTab.lowercased().contains("activate"))

        let chromeNewTab = BrowserTabs.newTabScript(for: .chrome)
        #expect(chromeNewTab.contains("application id \"com.google.Chrome\""))
        #expect(chromeNewTab.contains("make new tab at end of tabs of targetWindow"))
        #expect(chromeNewTab.contains("set active tab index of targetWindow"))
        #expect(chromeNewTab.lowercased().contains("activate"))
        #expect(BrowserTabs.maxTabArcItemCount == BrowserTabs.maxTabCount + 1)
    }

    @Test
    func parsesQueryOutputAndCapsSnapshotAtTenTabs() {
        let five = BrowserTabs.parseQueryOutput(" 5|2\n")
        #expect(five == BrowserTabSnapshot(tabCount: 5, activeTabIndex: 2))
        #expect(five?.visibleTabCount == 5)

        let fifteen = BrowserTabs.parseQueryOutput("15|12")
        #expect(fifteen?.tabCount == 15)
        #expect(fifteen?.activeTabIndex == 12)
        #expect(fifteen?.visibleTabCount == BrowserTabs.maxTabCount)

        let noWindow = BrowserTabs.parseQueryOutput("0|0")
        #expect(noWindow == BrowserTabSnapshot(tabCount: 0, activeTabIndex: nil))
        #expect(noWindow?.visibleTabCount == 0)

        #expect(BrowserTabs.parseQueryOutput("4|0") == BrowserTabSnapshot(tabCount: 4, activeTabIndex: nil))
        #expect(BrowserTabs.parseQueryOutput("4|9") == BrowserTabSnapshot(tabCount: 4, activeTabIndex: nil))
        #expect(BrowserTabs.parseQueryOutput("garbage") == nil)
        #expect(BrowserTabs.parseQueryOutput("") == nil)
        #expect(BrowserTabs.parseQueryOutput("-1|0") == nil)

        let withTitles = BrowserTabs.parseQueryOutput("3|2|First\u{1F}Second  page\n\u{1F}Third | Tail")
        #expect(withTitles?.tabTitles == ["First", "Second page", "Third | Tail"])
        #expect(withTitles?.title(forTabNumber: 1) == "First")
        #expect(withTitles?.title(forTabNumber: 2) == "Second page")
        #expect(withTitles?.title(forTabNumber: 3) == "Third | Tail")
        #expect(withTitles?.title(forTabNumber: 0) == nil)
        #expect(withTitles?.title(forTabNumber: 4) == nil)

        // Only the first ten titles are kept, aligned with the numbered ring.
        let longTitles = (1...12).map { "Tab \($0)" }.joined(separator: "\u{1F}")
        let many = BrowserTabs.parseQueryOutput("12|12|\(longTitles)")
        #expect(many?.tabTitles.count == BrowserTabs.maxTabCount)
        #expect(many?.title(forTabNumber: 10) == "Tab 10")
        #expect(many?.title(forTabNumber: 11) == nil)

        // Empty titles are preserved positionally and lookup falls back to nil.
        let sparse = BrowserTabs.parseQueryOutput("3|1|\u{1F}Middle\u{1F}")
        #expect(sparse?.title(forTabNumber: 1) == nil)
        #expect(sparse?.title(forTabNumber: 2) == "Middle")
        #expect(sparse?.title(forTabNumber: 3) == nil)
    }

    @Test
    func parsesSwitchOutputOnlyForOK() {
        #expect(BrowserTabs.parseSwitchOutput("ok"))
        #expect(BrowserTabs.parseSwitchOutput(" OK \n"))
        #expect(!BrowserTabs.parseSwitchOutput("out-of-range"))
        #expect(!BrowserTabs.parseSwitchOutput("empty"))
        #expect(!BrowserTabs.parseSwitchOutput(""))
    }

    // MARK: - Geometry with more than six outer-arc items

    @Test
    func browserTabArcLayoutSupportsTenNumberedItemsAndKeepsFolderDefaultAtSix() throws {
        let center = CGPoint(x: 700, y: 450)
        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let unit: CGFloat = 0.5

        let tabGeometry = try #require(RingSubArcLayout.computeLayout(
            ringCenter: center,
            unit: unit,
            parentSlotIndex: 0,
            visibleSlotCount: 8,
            itemCount: 15,
            visibleFrame: visibleFrame,
            maxItemCount: BrowserTabs.maxTabArcItemCount
        ))
        #expect(tabGeometry.items.count == BrowserTabs.maxTabArcItemCount)
        #expect(tabGeometry.items.map(\.index) == Array(0..<BrowserTabs.maxTabArcItemCount))
        for item in tabGeometry.items {
            let dx = item.center.x - center.x
            let dy = item.center.y - center.y
            #expect(abs(hypot(dx, dy) - tabGeometry.iconRadius) < 0.01)
        }

        let folderGeometry = try #require(RingSubArcLayout.computeLayout(
            ringCenter: center,
            unit: unit,
            parentSlotIndex: 0,
            visibleSlotCount: 8,
            itemCount: 15,
            visibleFrame: visibleFrame
        ))
        #expect(folderGeometry.items.count == SlotFolder.maxItemCount)
    }

    // MARK: - Shared pointer state machine

    @Test
    func hoveringBrowserSlotSchedulesDebounceOnlyWhenSnapshotHasTabs() {
        let center = CGPoint(x: 500, y: 500)
        let unit: CGFloat = 0.5
        var slots = (0..<8).map { _ in Slot() }
        slots[0] = Slot(action: .app(chrome))
        slots[1] = Slot(action: .app(textEdit))
        let point = CGPoint(x: center.x, y: center.y + 64)

        let withoutSnapshot = RingSubArcPointer.step(state: .collapsed,
                                                     cursor: point,
                                                     ringCenter: center,
                                                     unit: unit,
                                                     slots: slots,
                                                     visibleSlotCount: 8)
        #expect(withoutSnapshot.state.pendingFolderSlot == nil)
        #expect(withoutSnapshot.shouldScheduleDebounceForSlot == nil)
        #expect(withoutSnapshot.mainSlotIndex == 0)

        let emptyTabs = RingSubArcPointer.step(state: .collapsed,
                                               cursor: point,
                                               ringCenter: center,
                                               unit: unit,
                                               slots: slots,
                                               visibleSlotCount: 8,
                                               browserTabs: [0: BrowserTabSnapshot(tabCount: 0, activeTabIndex: nil)])
        #expect(emptyTabs.shouldScheduleDebounceForSlot == nil)

        let withTabs = RingSubArcPointer.step(state: .collapsed,
                                              cursor: point,
                                              ringCenter: center,
                                              unit: unit,
                                              slots: slots,
                                              visibleSlotCount: 8,
                                              browserTabs: [0: BrowserTabSnapshot(tabCount: 4, activeTabIndex: 2)])
        #expect(withTabs.zone == .mainRing)
        #expect(withTabs.shouldScheduleDebounceForSlot == 0)
        #expect(withTabs.state.pendingFolderSlot == 0)

        // Only browser app slots are expandable, never an arbitrary app.
        let nonBrowser = RingSubArcPointer.step(state: .collapsed,
                                                cursor: CGPoint(x: center.x + 64, y: center.y),
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8,
                                                browserTabs: [1: BrowserTabSnapshot(tabCount: 4, activeTabIndex: 1)])
        #expect(nonBrowser.shouldScheduleDebounceForSlot == nil)
    }

    @Test
    func browserTabArcExpandsToTenNumbersAndReleaseSwitchesTheChosenTab() throws {
        let center = CGPoint(x: 500, y: 500)
        let unit: CGFloat = 0.5
        let visibleFrame = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        var slots = (0..<8).map { _ in Slot() }
        slots[0] = Slot(action: .app(chrome))
        let tabs = [0: BrowserTabSnapshot(tabCount: 15, activeTabIndex: 3)]
        let anchorPoint = CGPoint(x: center.x, y: center.y + 64)

        let pending = RingSubArcPointer.step(state: .collapsed,
                                             cursor: anchorPoint,
                                             ringCenter: center,
                                             unit: unit,
                                             slots: slots,
                                             visibleSlotCount: 8,
                                             browserTabs: tabs).state
        let expanded = RingSubArcPointer.expandPendingFolder(state: pending,
                                                             expectedFolderSlot: 0,
                                                             ringCenter: center,
                                                             unit: unit,
                                                             slots: slots,
                                                             visibleSlotCount: 8,
                                                             visibleFrame: visibleFrame,
                                                             cursor: anchorPoint,
                                                             browserTabs: tabs)
        #expect(expanded.expandedFolderSlot == 0)
        let geometry = try #require(expanded.geometry)
        #expect(geometry.items.count == BrowserTabs.maxTabArcItemCount)
        #expect(RingSubArcPointer.expandableItemCount(slotIndex: 0, slots: slots, browserTabs: tabs)
            == BrowserTabs.maxTabArcItemCount)

        // Releasing while still on the main browser slot opens/activates the browser normally.
        #expect(RingSubArcPointer.releaseAction(state: expanded,
                                                cursor: anchorPoint,
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8,
                                                browserTabs: tabs) == .launchMainSlot(0))

        // Push into tab number 5 (zero-based index 4) on the second ring.
        let item = geometry.items[4]
        let targetPoint = CGPoint(x: center.x + cos(item.angleRadians) * geometry.iconRadius,
                                  y: center.y + sin(item.angleRadians) * geometry.iconRadius)
        let focused = RingSubArcPointer.step(state: expanded,
                                             cursor: targetPoint,
                                             ringCenter: center,
                                             unit: unit,
                                             slots: slots,
                                             visibleSlotCount: 8,
                                             browserTabs: tabs)
        #expect(focused.zone == .outerArc)
        #expect(focused.state.isCursorInOuterBand)
        #expect(focused.state.focusedItemIndex == 4)
        #expect(RingSubArcPointer.releaseAction(state: focused.state,
                                                cursor: targetPoint,
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8,
                                                browserTabs: tabs) == .launchSubArcItem(folderSlot: 0, itemIndex: 4))

        // The final slot opens a new tab instead of switching to tab 11.
        let newTabItem = geometry.items[BrowserTabs.maxTabCount]
        let newTabPoint = CGPoint(x: center.x + cos(newTabItem.angleRadians) * geometry.iconRadius,
                                  y: center.y + sin(newTabItem.angleRadians) * geometry.iconRadius)
        let focusedNewTab = RingSubArcPointer.step(state: expanded,
                                                   cursor: newTabPoint,
                                                   ringCenter: center,
                                                   unit: unit,
                                                   slots: slots,
                                                   visibleSlotCount: 8,
                                                   browserTabs: tabs)
        #expect(focusedNewTab.zone == .outerArc)
        #expect(focusedNewTab.state.focusedItemIndex == BrowserTabs.maxTabCount)
        #expect(RingSubArcPointer.releaseAction(state: focusedNewTab.state,
                                                cursor: newTabPoint,
                                                ringCenter: center,
                                                unit: unit,
                                                slots: slots,
                                                visibleSlotCount: 8,
                                                browserTabs: tabs)
            == .launchSubArcItem(folderSlot: 0, itemIndex: BrowserTabs.maxTabCount))

        // Haptic tracking validates a tab slot against the same snapshot, including New Tab.
        var haptic = RingHapticFeedbackState()
        let firstHaptic = haptic.handleSubArcPointerUpdate(target: .subArcItem(folderSlot: 0, itemIndex: 4),
                                                           slots: slots,
                                                           isRingVisible: true,
                                                           isEnabled: true,
                                                           browserTabs: tabs)
        #expect(firstHaptic)
        let newTabHaptic = haptic.handleSubArcPointerUpdate(
            target: .subArcItem(folderSlot: 0, itemIndex: BrowserTabs.maxTabCount),
            slots: slots,
            isRingVisible: true,
            isEnabled: true,
            browserTabs: tabs
        )
        #expect(newTabHaptic)
        let outOfRangeHaptic = haptic.handleSubArcPointerUpdate(
            target: .subArcItem(folderSlot: 0, itemIndex: BrowserTabs.maxTabArcItemCount),
            slots: slots,
            isRingVisible: true,
            isEnabled: true,
            browserTabs: tabs
        )
        #expect(!outOfRangeHaptic)
    }

    @Test
    func browserTabCenterCopyIsLocalizedAndRespectsCenterLabelToggle() {
        RingLocalization.withLanguage(.en) {
            #expect(RingCenter.browserTabText(name: "Chrome", tabCount: 12)
                == RingCenterText(title: "Chrome", action: "12 tabs · Slide out"))
            #expect(RingCenter.browserTabItemText(tabNumber: 3, mode: .holdToLaunch)
                == RingCenterText(title: "Tab 3", action: "Release to switch"))
            #expect(RingCenter.browserTabItemText(tabNumber: 3, mode: .angularClick)
                == RingCenterText(title: "Tab 3", action: "Click to switch"))
            #expect(RingCenter.browserTabItemText(tabNumber: 3,
                                                  tabTitle: "  Documentation — Ring  ",
                                                  mode: .holdToLaunch)
                == RingCenterText(title: "Documentation — Ring", action: "Release to switch"))
            #expect(RingCenter.browserTabItemText(tabNumber: 3,
                                                  tabTitle: "   ",
                                                  mode: .holdToLaunch)
                == RingCenterText(title: "Tab 3", action: "Release to switch"))
            #expect(RingCenter.browserTabItemText(tabNumber: 3, mode: .holdToLaunch, showCenterLabel: false)
                == RingCenterText(title: nil, action: nil))
            #expect(RingCenter.browserNewTabItemText(mode: .holdToLaunch)
                == RingCenterText(title: "New Tab", action: "Release to open new tab"))
            #expect(RingCenter.browserNewTabItemText(mode: .angularClick)
                == RingCenterText(title: "New Tab", action: "Click to open new tab"))
            #expect(RingCenter.browserNewTabItemText(mode: .holdToLaunch, showCenterLabel: false)
                == RingCenterText(title: nil, action: nil))
        }
        RingLocalization.withLanguage(.zhHans) {
            #expect(RingCenter.browserTabText(name: "Chrome", tabCount: 2)
                == RingCenterText(title: "Chrome", action: "2 个标签 · 向外滑选"))
            #expect(RingCenter.browserTabItemText(tabNumber: 1, mode: .holdToLaunch)
                == RingCenterText(title: "标签 1", action: "松手切换"))
            #expect(RingCenter.browserTabItemText(tabNumber: 1,
                                                  tabTitle: "项目文档",
                                                  mode: .holdToLaunch)
                == RingCenterText(title: "项目文档", action: "松手切换"))
            #expect(RingCenter.browserNewTabItemText(mode: .holdToLaunch)
                == RingCenterText(title: "新建标签", action: "松手新建标签"))
            #expect(RingCenter.browserNewTabItemText(mode: .angularClick)
                == RingCenterText(title: "新建标签", action: "点击新建标签"))
        }
    }
}
