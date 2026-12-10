import AppKit
import XCTest
@testable import RingApp
@testable import RingCore

@MainActor
final class AppLocalizationTests: XCTestCase {
    func testAppLocalizationFollowsSystemAndManualSelection() {
        let previousProcessLanguage = RingLocalization.current
        defer { RingLocalization.setProcessLanguage(previousProcessLanguage) }
        var fakeSystemLanguages = ["en-US", "zh-Hans-CN"]
        let center = NotificationCenter()
        let localization = AppLocalization(
            initialLanguage: .system,
            preferredLanguagesProvider: { fakeSystemLanguages },
            notificationCenter: center
        )

        var observed: [ResolvedLanguage] = []
        localization.onResolvedLanguageChange = { observed.append($0) }

        localization.apply(appLanguage: .system)
        XCTAssertEqual(localization.resolvedLanguage, .en)
        XCTAssertEqual(RingLocalization.current, .en)

        // System language switches to Chinese while in .system mode
        fakeSystemLanguages = ["zh-Hans-CN", "en-US"]
        center.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        XCTAssertEqual(localization.resolvedLanguage, .zhHans)
        XCTAssertEqual(RingLocalization.current, .zhHans)
        XCTAssertEqual(observed.last, .zhHans)

        // Manual lock to English ignores subsequent system locale notifications
        localization.apply(appLanguage: .en)
        XCTAssertEqual(localization.resolvedLanguage, .en)
        XCTAssertEqual(RingLocalization.current, .en)
        center.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        XCTAssertEqual(localization.resolvedLanguage, .en)
    }

    func testSettingsModelPersistsAppLanguageAndUpdatesAppLocalization() throws {
        let previousProcessLanguage = RingLocalization.current
        defer { RingLocalization.setProcessLanguage(previousProcessLanguage) }
        let tempDir = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SlotStore(directory: tempDir)
        let localization = AppLocalization(
            initialLanguage: .system,
            preferredLanguagesProvider: { ["zh-Hans-CN"] }
        )
        let model = SettingsModel(config: .empty(), store: store, localization: localization)
        XCTAssertEqual(model.appLanguage, .system)

        model.setAppLanguage(.en)
        XCTAssertEqual(model.appLanguage, .en)
        XCTAssertEqual(try store.load().appLanguage, .en)
        XCTAssertEqual(localization.resolvedLanguage, .en)
        XCTAssertEqual(RingLocalization.current, .en)

        model.setAppLanguage(.zhHans)
        XCTAssertEqual(model.appLanguage, .zhHans)
        XCTAssertEqual(try store.load().appLanguage, .zhHans)
        XCTAssertEqual(localization.resolvedLanguage, .zhHans)
        XCTAssertEqual(RingLocalization.current, .zhHans)
    }

    func testMainMenuAndStatusMenuSwitchBetweenChineseAndEnglish() throws {
        let target = NSObject()
        let action = #selector(NSObject.description)

        try RingLocalization.withLanguage(.zhHans) {
            let zhMenu = AppMainMenu.makeMainMenu(
                settingsTarget: target,
                settingsAction: action,
                quitTarget: target,
                quitAction: action
            )
            let zhAppMenu = try XCTUnwrap(zhMenu.item(at: 0)?.submenu)
            XCTAssertNotNil(zhAppMenu.item(withTitle: "设置…"))
            XCTAssertNotNil(zhAppMenu.item(withTitle: "退出 Ring"))
            XCTAssertEqual(zhMenu.item(at: 1)?.submenu?.title, "编辑")
            XCTAssertEqual(zhMenu.item(at: 2)?.submenu?.title, "窗口")
        }

        try RingLocalization.withLanguage(.en) {
            let enMenu = AppMainMenu.makeMainMenu(
                settingsTarget: target,
                settingsAction: action,
                quitTarget: target,
                quitAction: action
            )
            let enAppMenu = try XCTUnwrap(enMenu.item(at: 0)?.submenu)
            XCTAssertNotNil(enAppMenu.item(withTitle: "Settings…"))
            XCTAssertNotNil(enAppMenu.item(withTitle: "Quit Ring"))
            XCTAssertEqual(enMenu.item(at: 1)?.submenu?.title, "Edit")
            XCTAssertEqual(enMenu.item(at: 2)?.submenu?.title, "Window")
        }
    }

    func testUpdateCoordinatorStatusPresentationLocalizesMenuAndTooltip() throws {
        let tempDir = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let coordinator = UpdateCoordinator(
            dataDirectory: tempDir,
            updateModel: UpdateModel(),
            isRingVisible: { false }
        )
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        defer { NSStatusBar.system.removeStatusItem(statusItem) }
        let menu = NSMenu()
        let target = NSObject()
        let action = #selector(NSObject.description)

        RingLocalization.withLanguage(.en) {
            coordinator.applyStatusPresentation(
                to: statusItem,
                menu: menu,
                monitorRunning: true,
                triggerName: "Double Option",
                settingsTarget: target,
                openSettingsAction: action,
                openAboutAction: action,
                quitAction: action
            )
            XCTAssertEqual(statusItem.button?.toolTip, "Ring: Double Option listener active")
            XCTAssertNotNil(menu.item(withTitle: "Settings…"))
            XCTAssertNotNil(menu.item(withTitle: "Quit Ring"))
        }

        RingLocalization.withLanguage(.zhHans) {
            coordinator.applyStatusPresentation(
                to: statusItem,
                menu: menu,
                monitorRunning: true,
                triggerName: "双击 Option",
                settingsTarget: target,
                openSettingsAction: action,
                openAboutAction: action,
                quitAction: action
            )
            XCTAssertEqual(statusItem.button?.toolTip, "Ring：双击 Option 监听运行中")
            XCTAssertNotNil(menu.item(withTitle: "设置…"))
            XCTAssertNotNil(menu.item(withTitle: "退出 Ring"))
        }
    }

    func testCustomIconImportErrorsLocalizeCleanly() {
        RingLocalization.withLanguage(.zhHans) {
            XCTAssertEqual(CustomIconImportError.fileNotFound.message, "未找到所选图片文件")
            XCTAssertEqual(CustomIconImportError.fileTooLarge(maxBytes: 10 * 1024 * 1024).message, "图片文件过大，请选择不超过 10 MB 的图片")
        }

        RingLocalization.withLanguage(.en) {
            XCTAssertEqual(CustomIconImportError.fileNotFound.message, "Selected image file was not found")
            XCTAssertEqual(CustomIconImportError.fileTooLarge(maxBytes: 10 * 1024 * 1024).message, "Image file is too large; choose one up to 10 MB")
        }
    }
}
