import AppKit
import XCTest
@testable import RingApp
@testable import RingCore

@MainActor
final class SlotBadgeUIAndReaderTests: XCTestCase {
    func testRunningAppBadgeReaderFiltersConfiguredAppsAndParsesLabels() {
        let outlook = AppReference(bundleIdentifier: "COM.MICROSOFT.OUTLOOK",
                                   displayName: "Outlook",
                                   path: "/Applications/Microsoft Outlook.app")
        let wechat = AppReference(bundleIdentifier: "com.tencent.xinWeChat",
                                  displayName: "WeChat",
                                  path: "/Applications/WeChat.app")
        let slack = AppReference(bundleIdentifier: nil,
                                 displayName: "Slack",
                                 path: "/Applications/Slack.app")
        let folder = SlotFolder(name: "Comm", items: [
            FolderItem(action: .app(wechat)),
            FolderItem(action: .app(slack))
        ])

        let slots = [
            Slot(action: .app(outlook)),
            Slot(action: .folder(folder)),
            Slot(action: .systemAction(.lockScreen))
        ]

        let running = [
            RunningAppInfo(processIdentifier: 101, bundleIdentifier: "com.microsoft.Outlook", bundlePath: "/Applications/Microsoft Outlook.app"),
            RunningAppInfo(processIdentifier: 102, bundleIdentifier: "com.tencent.xinWeChat", bundlePath: "/Applications/WeChat.app"),
            RunningAppInfo(processIdentifier: 103, bundleIdentifier: nil, bundlePath: "/Applications/Slack.app/"),
            RunningAppInfo(processIdentifier: 104, bundleIdentifier: "com.unconfigured.App", bundlePath: "/Applications/Other.app")
        ]

        var queriedPIDs: [pid_t] = []
        let snapshot = RunningAppBadgeReader.readSnapshot(for: slots, runningApps: running) { pid in
            queriedPIDs.append(pid)
            switch pid {
            case 101: return "87"
            case 102: return ""       // Empty read status must not create a dot badge
            case 103: return "•"
            case 104: return "99"     // Should never even be queried
            default: return nil
            }
        }

        XCTAssertEqual(queriedPIDs, [101, 102, 103])
        XCTAssertEqual(snapshot.badge(for: outlook), .count(87))
        XCTAssertNil(snapshot.badge(for: wechat))
        XCTAssertEqual(snapshot.badge(for: slack), .dot)
        XCTAssertEqual(snapshot.badge(for: .folder(folder)), .dot)
    }

    func testLaunchServicesProbeIsAvailableAndReturnsCleanlyOnLiveSystem() {
        XCTAssertTrue(RunningAppBadgeReader.isLaunchServicesProbeAvailable)
        let selfApp = AppReference(
            bundleIdentifier: Bundle.main.bundleIdentifier ?? "com.apple.dt.xctest",
            displayName: "Current",
            path: Bundle.main.bundlePath
        )
        let snapshot = RunningAppBadgeReader.readSnapshot(for: [Slot(action: .app(selfApp))])
        XCTAssertNil(snapshot.badge(for: selfApp))
    }

    func testBadgeOverlayLayoutPlacesBadgesInTopRightCornerAndScalesAcrossSizes() {
        let iconSize: CGFloat = 31.6
        let dotSpec = RingBadgeOverlay.layoutSpec(for: .dot, iconSize: iconSize)
        XCTAssertTrue(dotSpec.isDot)
        XCTAssertEqual(dotSpec.size.width, dotSpec.size.height, accuracy: 0.001)
        XCTAssertGreaterThan(dotSpec.position.x, iconSize * 0.5)
        XCTAssertGreaterThan(dotSpec.position.y, iconSize * 0.5)

        let singleSpec = RingBadgeOverlay.layoutSpec(for: .count(4), iconSize: iconSize)
        XCTAssertEqual(singleSpec.text, "4")
        XCTAssertEqual(singleSpec.size.width, singleSpec.size.height, accuracy: 0.001)
        XCTAssertGreaterThan(singleSpec.position.x, iconSize * 0.5)
        XCTAssertGreaterThan(singleSpec.position.y, iconSize * 0.5)

        let overflowSpec = RingBadgeOverlay.layoutSpec(for: .overflow, iconSize: iconSize)
        XCTAssertEqual(overflowSpec.text, "99+")
        XCTAssertGreaterThan(overflowSpec.size.width, overflowSpec.size.height)
        XCTAssertGreaterThan(overflowSpec.position.x, iconSize * 0.5)
        XCTAssertGreaterThan(overflowSpec.position.y, iconSize * 0.5)

        let compactSpec = RingBadgeOverlay.layoutSpec(for: .count(12), iconSize: 23.8)
        let spaciousSpec = RingBadgeOverlay.layoutSpec(for: .count(12), iconSize: 37.92)
        XCTAssertGreaterThan(spaciousSpec.size.height, compactSpec.size.height)
    }

    func testRingViewUpdatesBadgesOnReuseAndHidesDuringReturnToPreviousHover() throws {
        let icon = NSImage(size: NSSize(width: 64, height: 64))
        let hoverIcon = NSImage(size: NSSize(width: 64, height: 64))
        let frames = [CGRect(x: 0, y: 0, width: 1440, height: 900)]
        let geometry = try XCTUnwrap(RingLayout.geometry(
            slotCount: 3,
            mouse: CGPoint(x: 720, y: 450),
            screens: frames,
            visibleFrames: frames
        ))

        let view = RingView(frame: NSRect(origin: .zero, size: geometry.panelFrame.size))
        let initialItems = [
            RingView.Item(name: "Mail", icon: icon, isFilled: true, hoverIcon: hoverIcon, hoverTitle: "Return", badge: .count(5)),
            RingView.Item(name: "Notes", icon: icon, isFilled: true, badge: nil),
            RingView.Item(name: "Empty", icon: nil, isFilled: false)
        ]

        view.present(geometry: geometry, items: initialItems, mode: .angularClick, decision: nil)
        let badge0 = try XCTUnwrap(view.badgeLayerForTesting(at: 0))
        let badge1 = try XCTUnwrap(view.badgeLayerForTesting(at: 1))
        let badge2 = try XCTUnwrap(view.badgeLayerForTesting(at: 2))

        XCTAssertFalse(badge0.isHidden)
        XCTAssertNotNil(badge0.contents)
        XCTAssertGreaterThan(badge0.position.x, badge0.superlayer!.bounds.width * 0.5)
        XCTAssertGreaterThan(badge0.position.y, badge0.superlayer!.bounds.height * 0.5)
        XCTAssertTrue(badge1.isHidden)
        XCTAssertTrue(badge2.isHidden)

        // Hovering slot 0 with return-to-previous hoverIcon hides its badge; moving away restores it.
        view.decision = RingPointerDecision(slot: 0, action: .launch(0))
        XCTAssertTrue(badge0.isHidden)
        view.decision = nil
        XCTAssertFalse(badge0.isHidden)

        // Re-present with the exact same NSImage references (canReuseIcons path): badge changes must still apply.
        let updatedItems = [
            RingView.Item(name: "Mail", icon: icon, isFilled: true, hoverIcon: hoverIcon, hoverTitle: "Return", badge: nil),
            RingView.Item(name: "Notes", icon: icon, isFilled: true, badge: .overflow),
            RingView.Item(name: "Empty", icon: nil, isFilled: false)
        ]
        view.present(geometry: geometry, items: updatedItems, mode: .angularClick, decision: nil)
        XCTAssertTrue(badge0.isHidden)
        XCTAssertNil(badge0.contents)
        XCTAssertFalse(badge1.isHidden)
        XCTAssertNotNil(badge1.contents)
    }

    func testRingSubArcViewUpdatesBadgesOnReuseAndHidesDuringReturnToPreviousHover() throws {
        let icon = NSImage(size: NSSize(width: 64, height: 64))
        let hoverIcon = NSImage(size: NSSize(width: 64, height: 64))
        let geometry = try XCTUnwrap(RingSubArcLayout.computeLayout(
            ringCenter: CGPoint(x: 500, y: 500),
            unit: 0.5,
            parentSlotIndex: 0,
            visibleSlotCount: 8,
            itemCount: 2,
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)
        ))
        let panelFrame = geometry.boundingRect(margin: 36 * geometry.unit)
        let view = RingSubArcView(frame: NSRect(origin: .zero, size: panelFrame.size))

        let initialItems = [
            RingSubArcView.Item(name: "Slack", icon: icon, hoverIcon: hoverIcon, badge: .count(9)),
            RingSubArcView.Item(name: "Zoom", icon: icon, hoverIcon: nil, badge: nil)
        ]
        view.prepare(geometry: geometry, panelOrigin: panelFrame.origin, items: initialItems, focusedIndex: nil)

        let badge0 = try XCTUnwrap(view.badgeLayerForTesting(at: 0))
        let badge1 = try XCTUnwrap(view.badgeLayerForTesting(at: 1))
        XCTAssertFalse(badge0.isHidden)
        XCTAssertNotNil(badge0.contents)
        XCTAssertTrue(badge1.isHidden)

        // Focus item 0 (with hoverIcon) -> badge hides; focus item 1 -> item 0 badge restores.
        view.focusedItemIndex = 0
        XCTAssertTrue(badge0.isHidden)
        view.focusedItemIndex = 1
        XCTAssertFalse(badge0.isHidden)

        // Reuse path with same geometry & same icon objects must still update badges.
        let updatedItems = [
            RingSubArcView.Item(name: "Slack", icon: icon, hoverIcon: hoverIcon, badge: nil),
            RingSubArcView.Item(name: "Zoom", icon: icon, hoverIcon: nil, badge: .dot)
        ]
        view.prepare(geometry: geometry, panelOrigin: panelFrame.origin, items: updatedItems, focusedIndex: nil)
        XCTAssertTrue(badge0.isHidden)
        XCTAssertFalse(badge1.isHidden)
        XCTAssertNotNil(badge1.contents)
    }

    func testSettingsModelPersistsShowAppBadgesAndSyncsExternalConfiguration() throws {
        let scratchDir = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratchDir) }

        let store = SlotStore(directory: scratchDir)
        let model = SettingsModel(config: .empty(), store: store)
        var emitted: [LauncherConfiguration] = []
        model.onConfigChange = { emitted.append($0) }

        XCTAssertTrue(model.showAppBadges)
        model.setShowAppBadges(false)
        XCTAssertFalse(model.showAppBadges)
        XCTAssertEqual(try store.load().showAppBadges, false)
        XCTAssertEqual(emitted.last?.showAppBadges, false)

        // No-op when unchanged
        let countBefore = emitted.count
        model.setShowAppBadges(false)
        XCTAssertEqual(emitted.count, countBefore)

        var external = LauncherConfiguration.empty()
        external.showAppBadges = true
        model.applyExternalConfiguration(external, brokenSlotIDs: [])
        XCTAssertTrue(model.showAppBadges)
    }

    func testBadgeOverlaySetsRoundedShadowPathAndClearsWhenRemoved() {
        let layer = RingBadgeOverlay.makeBadgeLayer()
        XCTAssertNil(layer.shadowPath)

        RingBadgeOverlay.apply(badge: .count(12),
                               to: layer,
                               iconSize: 32,
                               isDark: false,
                               scale: 2,
                               hiddenByHoverReturn: false)
        XCTAssertNotNil(layer.shadowPath)
        XCTAssertEqual(layer.shadowPath?.boundingBoxOfPath.size.width ?? 0, layer.bounds.width, accuracy: 0.01)
        XCTAssertEqual(layer.shadowPath?.boundingBoxOfPath.size.height ?? 0, layer.bounds.height, accuracy: 0.01)

        RingBadgeOverlay.apply(badge: .dot,
                               to: layer,
                               iconSize: 32,
                               isDark: true,
                               scale: 2,
                               hiddenByHoverReturn: false)
        XCTAssertNotNil(layer.shadowPath)

        RingBadgeOverlay.apply(badge: nil,
                               to: layer,
                               iconSize: 32,
                               isDark: false,
                               scale: 2,
                               hiddenByHoverReturn: false)
        XCTAssertNil(layer.shadowPath)
        XCTAssertTrue(layer.isHidden)
    }

    func testRunningAppBadgeReaderSkipsWorkspaceWhenNoAppsConfiguredAndMatchesPathFallback() {
        let nonAppSlots = [
            Slot(action: .systemAction(.lockScreen)),
            Slot(action: .webURL(WebURLReference(urlString: "https://example.com", displayName: "Web"))),
            Slot()
        ]
        XCTAssertEqual(RunningAppBadgeReader.readSnapshot(for: nonAppSlots), .empty)

        let pathOnlyApp = AppReference(bundleIdentifier: nil,
                                       displayName: "Custom",
                                       path: "/Applications/Custom.app")
        let idOnlyMatch = AppReference(bundleIdentifier: "com.example.Mail",
                                       displayName: "Mail",
                                       path: "/Applications/OldMail.app")
        let slots = [
            Slot(action: .app(pathOnlyApp)),
            Slot(action: .app(idOnlyMatch))
        ]
        let running = [
            RunningAppInfo(processIdentifier: 201, bundleIdentifier: "com.unrelated.Agent", bundlePath: "/Applications/Custom.app/"),
            RunningAppInfo(processIdentifier: 202, bundleIdentifier: "COM.EXAMPLE.MAIL", bundlePath: nil),
            RunningAppInfo(processIdentifier: 203, bundleIdentifier: "com.unrelated.Zero", bundlePath: "/Applications/Other.app")
        ]
        var queried: [pid_t] = []
        let snapshot = RunningAppBadgeReader.readSnapshot(for: slots, runningApps: running) { pid in
            queried.append(pid)
            switch pid {
            case 201: return "5"
            case 202: return "•"
            default: return "99"
            }
        }
        XCTAssertEqual(queried, [201, 202])
        XCTAssertEqual(snapshot.badge(for: pathOnlyApp), .count(5))
        XCTAssertEqual(snapshot.badge(for: idOnlyMatch), .dot)
    }
}
