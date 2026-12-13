import CoreGraphics
import Foundation
import XCTest
@testable import RingCore

final class SlotBadgeTests: XCTestCase {
    func testParseHandlesEmptyZeroNegativePositiveOverflowAndDotLabels() {
        // Nil / blank / empty / zero / negative -> nil (never misread as dot)
        XCTAssertNil(SlotBadge.parse(rawLabel: nil))
        XCTAssertNil(SlotBadge.parse(rawLabel: ""))
        XCTAssertNil(SlotBadge.parse(rawLabel: "   \n\t "))
        XCTAssertNil(SlotBadge.parse(rawLabel: "0"))
        XCTAssertNil(SlotBadge.parse(rawLabel: "00"))
        XCTAssertNil(SlotBadge.parse(rawLabel: "-1"))
        XCTAssertNil(SlotBadge.parse(rawLabel: "-42"))
        XCTAssertNil(SlotBadge.parse(rawLabel: "0+"))

        // Positive integers
        XCTAssertEqual(SlotBadge.parse(rawLabel: "1"), .count(1))
        XCTAssertEqual(SlotBadge.parse(rawLabel: " 87 "), .count(87))
        XCTAssertEqual(SlotBadge.parse(rawLabel: "99"), .count(99))
        XCTAssertEqual(SlotBadge.parse(rawLabel: "120"), .count(120))
        XCTAssertEqual(SlotBadge.parse(rawLabel: "1")?.displayText, "1")
        XCTAssertEqual(SlotBadge.parse(rawLabel: "99")?.displayText, "99")
        XCTAssertEqual(SlotBadge.parse(rawLabel: "120")?.displayText, "99+")

        // Explicit overflow strings
        XCTAssertEqual(SlotBadge.parse(rawLabel: "99+"), .overflow)
        XCTAssertEqual(SlotBadge.parse(rawLabel: "100+"), .overflow)
        XCTAssertEqual(SlotBadge.parse(rawLabel: "999+"), .overflow)
        XCTAssertEqual(SlotBadge.overflow.displayText, "99+")
        XCTAssertEqual(SlotBadge.parse(rawLabel: "99999999999999999999999999"), .overflow)

        // Dot / non-numeric symbols -> dot
        for symbol in ["•", "●", "·", "∙", "New", "!"] {
            let parsed = SlotBadge.parse(rawLabel: symbol)
            XCTAssertEqual(parsed, .dot, "Expected .dot for \(symbol)")
            XCTAssertNil(parsed?.displayText)
            XCTAssertEqual(parsed?.isDot, true)
        }
    }

    func testAggregateCountsDotsOverflowAndEmptySequences() {
        XCTAssertNil(SlotBadge.aggregate([]))
        XCTAssertEqual(SlotBadge.aggregate([.dot, .dot]), .dot)
        XCTAssertEqual(SlotBadge.aggregate([.dot, .count(4)]), .count(4))
        XCTAssertEqual(SlotBadge.aggregate([.count(40), .count(59)]), .count(99))
        XCTAssertEqual(SlotBadge.aggregate([.count(40), .count(60)]), .overflow)
        XCTAssertEqual(SlotBadge.aggregate([.count(120), .count(1)]), .overflow)
        XCTAssertEqual(SlotBadge.aggregate([.count(3), .overflow]), .overflow)
        XCTAssertEqual(SlotBadge.aggregate([.dot, .overflow]), .overflow)
    }

    func testSnapshotMatchesCaseInsensitiveBundleIDWithPathFallbackAndIgnoresNonAppActions() {
        let outlook = AppReference(bundleIdentifier: "COM.MICROSOFT.OUTLOOK",
                                   displayName: "Outlook",
                                   path: "/Applications/Microsoft Outlook.app")
        let pathOnlyApp = AppReference(bundleIdentifier: nil,
                                       displayName: "Custom",
                                       path: "/Applications/Custom.app/")
        let missingApp = AppReference(bundleIdentifier: "com.example.NotRunning",
                                      displayName: "Missing",
                                      path: "/Applications/Missing.app")

        let snapshot = SlotBadgeSnapshot(entries: [
            RunningAppBadgeEntry(bundleIdentifier: "com.microsoft.Outlook",
                                 bundlePath: "/Volumes/Other/Microsoft Outlook.app",
                                 badge: .count(87)),
            RunningAppBadgeEntry(bundleIdentifier: nil,
                                 bundlePath: "/Applications/Custom.app",
                                 badge: .dot)
        ])

        XCTAssertEqual(snapshot.badge(for: outlook), .count(87))
        XCTAssertEqual(snapshot.badge(for: pathOnlyApp), .dot)
        XCTAssertNil(snapshot.badge(for: missingApp))

        XCTAssertNil(snapshot.badge(for: SlotAction.webURL(WebURLReference(urlString: "https://example.com", displayName: "Web"))))
        XCTAssertNil(snapshot.badge(for: SlotAction.file(FileReference(path: "/tmp/a.txt", displayName: "A", isDirectory: false))))
        XCTAssertNil(snapshot.badge(for: SlotAction.systemAction(.lockScreen)))
        XCTAssertNil(snapshot.badge(for: SlotAction.shortcut(ShortcutReference(shortcutName: "Run"))))
    }

    func testFolderAggregationDeduplicatesSameAppByBundleIDAndPath() {
        let appA1 = AppReference(bundleIdentifier: "com.chat.WeChat", displayName: "WeChat", path: "/Applications/WeChat.app")
        let appA2 = AppReference(bundleIdentifier: "COM.CHAT.WECHAT", displayName: "WeChat Copy", path: "/Users/me/Applications/WeChat.app")
        let appB1 = AppReference(bundleIdentifier: "com.mail.App", displayName: "Mail", path: "/Applications/Mail.app")
        let appB2 = AppReference(bundleIdentifier: nil, displayName: "Mail Path", path: "/Applications/Mail.app")
        let appDot = AppReference(bundleIdentifier: "com.slack.Slack", displayName: "Slack", path: "/Applications/Slack.app")

        let snapshot = SlotBadgeSnapshot(entries: [
            RunningAppBadgeEntry(bundleIdentifier: "com.chat.wechat", bundlePath: "/Applications/WeChat.app", badge: .count(12)),
            RunningAppBadgeEntry(bundleIdentifier: "com.mail.app", bundlePath: "/Applications/Mail.app", badge: .count(8)),
            RunningAppBadgeEntry(bundleIdentifier: "com.slack.slack", bundlePath: "/Applications/Slack.app", badge: .dot)
        ])

        let folder = SlotFolder(name: "Comm", items: [
            FolderItem(action: .app(appA1)),
            FolderItem(action: .app(appA2)), // duplicate bundleID (case-insensitive)
            FolderItem(action: .app(appB1)),
            FolderItem(action: .app(appB2)), // duplicate path
            FolderItem(action: .app(appDot)),
            FolderItem(action: .systemAction(.toggleMute))
        ])

        // 12 + 8 + dot -> 20 (deduplicated)
        XCTAssertEqual(snapshot.badge(for: .folder(folder)), .count(20))

        let dotOnlyFolder = SlotFolder(name: "Dots", items: [
            FolderItem(action: .app(appDot)),
            FolderItem(action: .app(appDot))
        ])
        XCTAssertEqual(snapshot.badge(for: .folder(dotOnlyFolder)), .dot)

        let overflowFolder = SlotFolder(name: "Overflow", items: [
            FolderItem(action: .app(AppReference(bundleIdentifier: "a", displayName: "A", path: "/Applications/A.app"))),
            FolderItem(action: .app(AppReference(bundleIdentifier: "b", displayName: "B", path: "/Applications/B.app")))
        ])
        let overflowSnapshot = SlotBadgeSnapshot(entries: [
            RunningAppBadgeEntry(bundleIdentifier: "a", bundlePath: "/Applications/A.app", badge: .count(60)),
            RunningAppBadgeEntry(bundleIdentifier: "b", bundlePath: "/Applications/B.app", badge: .count(50))
        ])
        XCTAssertEqual(overflowSnapshot.badge(for: .folder(overflowFolder)), .overflow)
        XCTAssertEqual(overflowSnapshot.badge(for: .folder(overflowFolder))?.displayText, "99+")
    }

    func testLegacyConfigurationWithoutShowAppBadgesDefaultsToTrue() throws {
        let legacyJSON = """
        {
          "version": 1,
          "slots": []
        }
        """
        let decoded = try LauncherConfiguration.decoded(from: Data(legacyJSON.utf8))
        XCTAssertTrue(decoded.showAppBadges)
    }

    func testSubArcSyncInvalidatesFastPathAndRebuildsWhenBadgeChanges() throws {
        let geometry = try XCTUnwrap(
            RingSubArcLayout.computeLayout(ringCenter: CGPoint(x: 500, y: 500),
                                           unit: 1.0,
                                           parentSlotIndex: 0,
                                           visibleSlotCount: 8,
                                           itemCount: 1,
                                           visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900))
        )
        let app = AppReference(bundleIdentifier: "com.example.Chat", displayName: "Chat", path: "/Applications/Chat.app")
        let folder = SlotFolder(name: "Chat", items: [FolderItem(action: .app(app))])
        let frame = geometry.boundingRect(margin: 36)

        let snapA = SubArcPresentationSnapshot(
            folderSlot: 0,
            geometry: geometry,
            panelFrame: frame,
            items: [SubArcPresentationItemSignature(displayName: "Chat", action: .app(app), showsReturnIcon: false, badge: .count(3))]
        )
        let snapB = SubArcPresentationSnapshot(
            folderSlot: 0,
            geometry: geometry,
            panelFrame: frame,
            items: [SubArcPresentationItemSignature(displayName: "Chat", action: .app(app), showsReturnIcon: false, badge: .count(5))]
        )

        let badgeSnap3 = SlotBadgeSnapshot(entries: [
            RunningAppBadgeEntry(bundleIdentifier: "com.example.Chat", bundlePath: "/Applications/Chat.app", badge: .count(3))
        ])
        let badgeSnap5 = SlotBadgeSnapshot(entries: [
            RunningAppBadgeEntry(bundleIdentifier: "com.example.Chat", bundlePath: "/Applications/Chat.app", badge: .count(5))
        ])

        XCTAssertTrue(SubArcPresentationSync.canFastUpdateFocus(
            isRingVisible: true,
            wasExpanded: true,
            isPanelVisible: true,
            previousSnapshot: snapA,
            expandedFolderSlot: 0,
            geometry: geometry,
            cachedFolder: folder,
            currentFolder: folder,
            cachedReturnToPreviousEnabled: true,
            currentReturnToPreviousEnabled: true,
            cachedFrontmostIdentity: nil,
            currentFrontmostIdentity: nil,
            cachedShowAppBadges: true,
            currentShowAppBadges: true,
            cachedBadgeSnapshot: badgeSnap3,
            currentBadgeSnapshot: badgeSnap3
        ))

        XCTAssertFalse(SubArcPresentationSync.canFastUpdateFocus(
            isRingVisible: true,
            wasExpanded: true,
            isPanelVisible: true,
            previousSnapshot: snapA,
            expandedFolderSlot: 0,
            geometry: geometry,
            cachedFolder: folder,
            currentFolder: folder,
            cachedReturnToPreviousEnabled: true,
            currentReturnToPreviousEnabled: true,
            cachedFrontmostIdentity: nil,
            currentFrontmostIdentity: nil,
            cachedShowAppBadges: true,
            currentShowAppBadges: false,
            cachedBadgeSnapshot: badgeSnap3,
            currentBadgeSnapshot: badgeSnap3
        ))

        XCTAssertFalse(SubArcPresentationSync.canFastUpdateFocus(
            isRingVisible: true,
            wasExpanded: true,
            isPanelVisible: true,
            previousSnapshot: snapA,
            expandedFolderSlot: 0,
            geometry: geometry,
            cachedFolder: folder,
            currentFolder: folder,
            cachedReturnToPreviousEnabled: true,
            currentReturnToPreviousEnabled: true,
            cachedFrontmostIdentity: nil,
            currentFrontmostIdentity: nil,
            cachedShowAppBadges: true,
            currentShowAppBadges: true,
            cachedBadgeSnapshot: badgeSnap3,
            currentBadgeSnapshot: badgeSnap5
        ))

        let plan = SubArcPresentationSync.plan(previousSnapshot: snapA,
                                               wasExpanded: true,
                                               isPanelVisible: true,
                                               nextSnapshot: snapB,
                                               focusedItemIndex: 0)
        XCTAssertEqual(plan, .rebuild(snapshot: snapB, focusedItemIndex: 0, playExpandAnimation: false))
    }

    func testNormalizedBundlePathFastPathMatchesURLStandardization() {
        let samples: [String?] = [
            nil,
            "",
            "   \n\t ",
            "/",
            "/Applications/WeChat.app",
            "/Applications/WeChat.app/",
            "  /Applications/WeChat.app\n",
            "/Applications/Foo Bar%20#1.app",
            "/Applications/.hidden",
            "/Applications/./WeChat.app",
            "/Applications/../Applications/WeChat.app",
            "/Applications//WeChat.app",
            "Applications/WeChat.app"
        ]

        for sample in samples {
            let expected: String? = sample?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty == false
                ? URL(fileURLWithPath: sample!.trimmingCharacters(in: .whitespacesAndNewlines)).standardizedFileURL.path
                : nil
            XCTAssertEqual(SlotBadgeSnapshot.normalizedBundlePath(sample), expected, "Mismatch for \(String(describing: sample))")
        }
    }
}
