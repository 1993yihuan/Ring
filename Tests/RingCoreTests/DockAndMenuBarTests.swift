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
        XCTAssertFalse(AppLifecyclePolicy.terminatesAfterLastWindowClosed)
        XCTAssertFalse(AppLifecyclePolicy.opensSettingsOnLaunch)
        XCTAssertTrue(AppLifecyclePolicy.shouldOpenSettingsOnReopen(hasVisibleWindows: false))
        XCTAssertTrue(AppLifecyclePolicy.shouldOpenSettingsOnReopen(hasVisibleWindows: true))
    }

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
}
