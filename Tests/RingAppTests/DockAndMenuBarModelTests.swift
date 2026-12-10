import XCTest
@testable import RingApp
@testable import RingCore

@MainActor
final class DockAndMenuBarModelTests: XCTestCase {
    func testSettingsModelEnforcesAntiLockoutMutualExclusionAndPersistence() throws {
        let scratchDir = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratchDir) }

        let store = SlotStore(directory: scratchDir)
        let model = SettingsModel(config: .empty(), store: store)
        var emittedConfigs: [LauncherConfiguration] = []
        model.onConfigChange = { emittedConfigs.append($0) }

        XCTAssertTrue(model.showDockIcon)
        XCTAssertTrue(model.showMenuBarIcon)
        XCTAssertFalse(model.isDockIconToggleDisabled)
        XCTAssertFalse(model.isMenuBarIconToggleDisabled)

        // Hide Dock icon -> menu bar toggle becomes disabled as the sole remaining entry.
        model.setShowDockIcon(false)
        XCTAssertFalse(model.showDockIcon)
        XCTAssertTrue(model.showMenuBarIcon)
        XCTAssertFalse(model.isDockIconToggleDisabled)
        XCTAssertTrue(model.isMenuBarIconToggleDisabled)
        XCTAssertEqual(try store.load().showDockIcon, false)
        XCTAssertEqual(try store.load().showMenuBarIcon, true)

        // Attempting to also turn off menu bar icon is refused by SettingsModel.
        let countBeforeRefusal = emittedConfigs.count
        model.setShowMenuBarIcon(false)
        XCTAssertFalse(model.showDockIcon)
        XCTAssertTrue(model.showMenuBarIcon)
        XCTAssertEqual(emittedConfigs.count, countBeforeRefusal)

        // Re-enable Dock icon -> both toggles enabled -> now menu bar can be turned off.
        model.setShowDockIcon(true)
        XCTAssertFalse(model.isDockIconToggleDisabled)
        XCTAssertFalse(model.isMenuBarIconToggleDisabled)

        model.setShowMenuBarIcon(false)
        XCTAssertTrue(model.showDockIcon)
        XCTAssertFalse(model.showMenuBarIcon)
        XCTAssertTrue(model.isDockIconToggleDisabled)
        XCTAssertFalse(model.isMenuBarIconToggleDisabled)
        XCTAssertEqual(try store.load().showDockIcon, true)
        XCTAssertEqual(try store.load().showMenuBarIcon, false)

        // Attempting to also turn off Dock icon is refused by SettingsModel.
        model.setShowDockIcon(false)
        XCTAssertTrue(model.showDockIcon)
        XCTAssertFalse(model.showMenuBarIcon)
    }
}
