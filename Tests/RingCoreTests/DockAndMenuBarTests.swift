import AppKit
import XCTest
@testable import RingCore

final class DockAndMenuBarTests: XCTestCase {
    private final class DummyTarget: NSObject {
        var settingsCallCount = 0
        var quitCallCount = 0

        @objc func openSettingsAction() {
            settingsCallCount += 1
        }

        @objc func quitAction() {
            quitCallCount += 1
        }
    }

    func testStatusItemSymbolImageProducesValidTemplateIcon() {
        let image = StatusItemIcon.makeImage()
        XCTAssertTrue(image.isValid)
        XCTAssertTrue(image.isTemplate)
        XCTAssertGreaterThan(image.size.width, 0)
        XCTAssertGreaterThan(image.size.height, 0)
        XCTAssertEqual(image.accessibilityDescription, "Ring")
    }

    func testStatusItemIconFallsBackToNonBlankVectorTemplateWhenSymbolUnavailableOrInvalid() throws {
        let nilFallback = StatusItemIcon.makeImage(symbolLoader: { _, _ in nil })
        XCTAssertTrue(nilFallback.isValid)
        XCTAssertTrue(nilFallback.isTemplate)
        XCTAssertEqual(nilFallback.size, StatusItemIcon.fallbackCanvasSize)
        XCTAssertEqual(nilFallback.accessibilityDescription, "Ring")

        let zeroSizedFallback = StatusItemIcon.makeImage(symbolLoader: { _, _ in NSImage(size: .zero) })
        XCTAssertTrue(zeroSizedFallback.isValid)
        XCTAssertTrue(zeroSizedFallback.isTemplate)
        XCTAssertEqual(zeroSizedFallback.size, StatusItemIcon.fallbackCanvasSize)

        var proposed = NSRect(origin: .zero, size: nilFallback.size)
        let cgImage = try XCTUnwrap(nilFallback.cgImage(forProposedRect: &proposed, context: nil, hints: nil))
        let width = cgImage.width
        let height = cgImage.height
        XCTAssertGreaterThan(width, 0)
        XCTAssertGreaterThan(height, 0)

        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        let nonZeroAlphaPixels = stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] > 0 }.count
        XCTAssertGreaterThan(nonZeroAlphaPixels, 20, "矢量兜底圆环图标必须真实绘制可见像素")
    }

    func testLifecyclePolicyMatchesRegularDockPersistentBehavior() {
        XCTAssertEqual(AppLifecyclePolicy.activationPolicy, .regular)
        XCTAssertEqual(AppLifecyclePolicy.activationPolicy(showDockIcon: true), .regular)
        XCTAssertEqual(AppLifecyclePolicy.activationPolicy(showDockIcon: false), .accessory)
        XCTAssertFalse(AppLifecyclePolicy.terminatesAfterLastWindowClosed)
        XCTAssertFalse(AppLifecyclePolicy.opensSettingsOnLaunch)
        XCTAssertTrue(AppLifecyclePolicy.shouldOpenSettingsOnReopen(hasVisibleWindows: false))
        XCTAssertTrue(AppLifecyclePolicy.shouldOpenSettingsOnReopen(hasVisibleWindows: true))
    }

    @MainActor
    func testMainMenuContainsSettingsEditAndWindowShortcuts() throws {
        let target = DummyTarget()
        let menu = AppMainMenu.makeMainMenu(
            settingsTarget: target,
            settingsAction: #selector(DummyTarget.openSettingsAction),
            quitTarget: target,
            quitAction: #selector(DummyTarget.quitAction)
        )

        XCTAssertEqual(menu.items.count, 3)

        let appMenu = try XCTUnwrap(menu.items[0].submenu)
        let settingsItem = try XCTUnwrap(appMenu.item(withTitle: "设置…"))
        XCTAssertEqual(settingsItem.keyEquivalent, ",")
        XCTAssertTrue(settingsItem.target === target)
        XCTAssertEqual(settingsItem.action, #selector(DummyTarget.openSettingsAction))

        let hideItem = try XCTUnwrap(appMenu.item(withTitle: "隐藏 Ring"))
        XCTAssertEqual(hideItem.keyEquivalent, "h")
        XCTAssertEqual(hideItem.action, #selector(NSApplication.hide(_:)))

        let quitItem = try XCTUnwrap(appMenu.item(withTitle: "退出 Ring"))
        XCTAssertEqual(quitItem.keyEquivalent, "q")
        XCTAssertTrue(quitItem.target === target)
        XCTAssertEqual(quitItem.action, #selector(DummyTarget.quitAction))

        let editMenu = try XCTUnwrap(menu.items[1].submenu)
        XCTAssertEqual(editMenu.item(withTitle: "撤销")?.keyEquivalent, "z")
        XCTAssertEqual(editMenu.item(withTitle: "剪切")?.keyEquivalent, "x")
        XCTAssertEqual(editMenu.item(withTitle: "拷贝")?.keyEquivalent, "c")
        XCTAssertEqual(editMenu.item(withTitle: "粘贴")?.keyEquivalent, "v")
        XCTAssertEqual(editMenu.item(withTitle: "全选")?.keyEquivalent, "a")

        let windowMenu = try XCTUnwrap(menu.items[2].submenu)
        XCTAssertEqual(windowMenu.item(withTitle: "关闭窗口")?.keyEquivalent, "w")
        XCTAssertEqual(windowMenu.item(withTitle: "最小化")?.keyEquivalent, "m")
    }

    func testShowMenuBarIconDefaultsCompatibilityPersistenceAndReordering() throws {
        XCTAssertTrue(LauncherConfiguration.defaultShowMenuBarIcon)
        XCTAssertTrue(LauncherConfiguration.empty().showMenuBarIcon)

        let legacyJSON = """
        {
          "version": 1,
          "slots": [
            { "id": "11111111-1111-1111-1111-111111111111" }
          ]
        }
        """.data(using: .utf8)!
        let decodedLegacy = try LauncherConfiguration.decoded(from: legacyJSON)
        XCTAssertTrue(decodedLegacy.showMenuBarIcon)

        let appA = AppReference(bundleIdentifier: "com.apple.Safari", displayName: "Safari", path: "/Applications/Safari.app")
        let appB = AppReference(bundleIdentifier: "com.apple.Terminal", displayName: "Terminal", path: "/System/Applications/Utilities/Terminal.app")
        var hidden = LauncherConfiguration.empty()
        hidden.showMenuBarIcon = false
        hidden.slots[0].action = .app(appA)
        hidden.slots[1].action = .app(appB)

        let roundTripped = try LauncherConfiguration.decoded(from: try hidden.encoded())
        XCTAssertFalse(roundTripped.showMenuBarIcon)
        XCTAssertFalse(SlotReordering.moveSlot(in: hidden, from: 0, to: 1).showMenuBarIcon)
        XCTAssertFalse(RingPreviewSlotSwap.swap(in: hidden, source: 0, destination: 1).showMenuBarIcon)

        let scratchDir = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratchDir) }
        let store = SlotStore(directory: scratchDir)
        try store.save(hidden)
        XCTAssertFalse(try store.load().showMenuBarIcon)
    }

    func testStatusItemVisibilityHotToggleTransitionsAreIdempotentWithoutDuplicates() {
        struct State: Equatable {
            var hasItem: Bool
            var buildCount: Int
            var removeCount: Int
            var monitorCount: Int
        }
        var state = State(hasItem: false, buildCount: 0, removeCount: 0, monitorCount: 0)

        func apply(_ show: Bool) {
            switch StatusItemVisibilityPolicy.action(show: show, hasStatusItem: state.hasItem) {
            case .build:
                XCTAssertFalse(state.hasItem)
                state.hasItem = true
                state.buildCount += 1
                if state.monitorCount == 0 { state.monitorCount = 1 }
            case .ensureVisible:
                XCTAssertTrue(state.hasItem)
                XCTAssertEqual(state.monitorCount, 1)
            case .remove:
                XCTAssertTrue(state.hasItem)
                state.hasItem = false
                state.monitorCount = 0
                state.removeCount += 1
            case .noop:
                XCTAssertFalse(state.hasItem)
                XCTAssertEqual(state.monitorCount, 0)
            }
        }

        // Open -> Open -> Close -> Close -> Open -> Close -> Open
        apply(true)
        XCTAssertEqual(state, State(hasItem: true, buildCount: 1, removeCount: 0, monitorCount: 1))
        apply(true)
        XCTAssertEqual(state, State(hasItem: true, buildCount: 1, removeCount: 0, monitorCount: 1))
        apply(false)
        XCTAssertEqual(state, State(hasItem: false, buildCount: 1, removeCount: 1, monitorCount: 0))
        apply(false)
        XCTAssertEqual(state, State(hasItem: false, buildCount: 1, removeCount: 1, monitorCount: 0))
        apply(true)
        XCTAssertEqual(state, State(hasItem: true, buildCount: 2, removeCount: 1, monitorCount: 1))
        apply(false)
        XCTAssertEqual(state, State(hasItem: false, buildCount: 2, removeCount: 2, monitorCount: 0))
        apply(true)
        XCTAssertEqual(state, State(hasItem: true, buildCount: 3, removeCount: 2, monitorCount: 1))
    }

    func testShowDockIconCompatibilityAntiLockoutNormalizationAndPolicy() throws {
        XCTAssertTrue(LauncherConfiguration.defaultShowDockIcon)
        XCTAssertTrue(LauncherConfiguration.empty().showDockIcon)

        let legacyJSON = """
        {
          "version": 1,
          "slots": [
            { "id": "11111111-1111-1111-1111-111111111111" }
          ]
        }
        """.data(using: .utf8)!
        let decodedLegacy = try LauncherConfiguration.decoded(from: legacyJSON)
        XCTAssertTrue(decodedLegacy.showDockIcon)
        XCTAssertTrue(decodedLegacy.showMenuBarIcon)

        // Both disabled in hand-edited JSON -> preserves showDockIcon = false and restores showMenuBarIcon = true.
        let bothDisabledJSON = """
        {
          "version": 1,
          "showDockIcon": false,
          "showMenuBarIcon": false,
          "slots": []
        }
        """.data(using: .utf8)!
        let normalizedBothDisabled = try LauncherConfiguration.decoded(from: bothDisabledJSON)
        XCTAssertFalse(normalizedBothDisabled.showDockIcon)
        XCTAssertTrue(normalizedBothDisabled.showMenuBarIcon)

        // Direct normalized() check on double-false state.
        var manualBothFalse = LauncherConfiguration.empty()
        manualBothFalse.showDockIcon = false
        manualBothFalse.showMenuBarIcon = false
        let normalizedManual = manualBothFalse.normalized()
        XCTAssertFalse(normalizedManual.showDockIcon)
        XCTAssertTrue(normalizedManual.showMenuBarIcon)

        // Persist menu-bar-only mode (showDockIcon = false, showMenuBarIcon = true) cleanly.
        let scratchDir = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratchDir) }
        let store = SlotStore(directory: scratchDir)
        try store.save(normalizedManual)
        let reloaded = try store.load()
        XCTAssertFalse(reloaded.showDockIcon)
        XCTAssertTrue(reloaded.showMenuBarIcon)

        // EntryVisibilityPolicy toggle-disabled and mutual-exclusion transitions.
        XCTAssertFalse(EntryVisibilityPolicy.isDockToggleDisabled(showDockIcon: true, showMenuBarIcon: true))
        XCTAssertFalse(EntryVisibilityPolicy.isMenuBarToggleDisabled(showDockIcon: true, showMenuBarIcon: true))

        XCTAssertTrue(EntryVisibilityPolicy.isDockToggleDisabled(showDockIcon: true, showMenuBarIcon: false))
        XCTAssertFalse(EntryVisibilityPolicy.isMenuBarToggleDisabled(showDockIcon: true, showMenuBarIcon: false))

        XCTAssertFalse(EntryVisibilityPolicy.isDockToggleDisabled(showDockIcon: false, showMenuBarIcon: true))
        XCTAssertTrue(EntryVisibilityPolicy.isMenuBarToggleDisabled(showDockIcon: false, showMenuBarIcon: true))

        let refuseTurningOffLastDock = EntryVisibilityPolicy.togglingDockIcon(
            to: false,
            current: .init(showDockIcon: true, showMenuBarIcon: false)
        )
        XCTAssertEqual(refuseTurningOffLastDock, .init(showDockIcon: true, showMenuBarIcon: false))

        let refuseTurningOffLastMenuBar = EntryVisibilityPolicy.togglingMenuBarIcon(
            to: false,
            current: .init(showDockIcon: false, showMenuBarIcon: true)
        )
        XCTAssertEqual(refuseTurningOffLastMenuBar, .init(showDockIcon: false, showMenuBarIcon: true))
    }
}
