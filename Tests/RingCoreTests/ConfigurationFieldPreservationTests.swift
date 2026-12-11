import Foundation
import XCTest
@testable import RingCore

/// Guards against silently dropping preference fields when `LauncherConfiguration` is
/// normalized, reordered, swapped, written, or serialized. Whenever a new stored property
/// is added to `LauncherConfiguration`, the Mirror audit below fails until the fixture
/// and assertions are updated to cover it.
final class ConfigurationFieldPreservationTests: XCTestCase {
    private static let auditedStoredProperties: Set<String> = [
        "version",
        "slots",
        "visibleSlotCount",
        "entranceDurationMilliseconds",
        "hapticFeedbackEnabled",
        "showCenterLabelOnHover",
        "returnToPreviousAppEnabled",
        "showAppBadges",
        "showDockIcon",
        "showMenuBarIcon",
        "ringSize",
        "appearanceMode",
        "appLanguage"
    ]

    private func makeNonDefaultConfiguration(showDockIcon: Bool = false,
                                             showMenuBarIcon: Bool = true) -> LauncherConfiguration {
        var slots = (0..<LauncherConfiguration.slotCapacity).map { _ in Slot() }
        slots[0].action = .app(AppReference(bundleIdentifier: "com.apple.Safari",
                                            displayName: "Safari",
                                            path: "/Applications/Safari.app"))
        slots[1].action = .app(AppReference(bundleIdentifier: "com.apple.Notes",
                                            displayName: "备忘录",
                                            path: "/System/Applications/Notes.app"))
        // Keep a hidden slot populated beyond visibleSlotCount to verify tail preservation too.
        slots[6].action = .systemAction(.lockScreen)

        return LauncherConfiguration(
            version: LauncherConfiguration.schemaVersion,
            slots: slots,
            visibleSlotCount: 5,
            entranceDurationMilliseconds: 320,
            hapticFeedbackEnabled: !LauncherConfiguration.defaultHapticFeedbackEnabled,
            showCenterLabelOnHover: !LauncherConfiguration.defaultShowCenterLabelOnHover,
            returnToPreviousAppEnabled: !LauncherConfiguration.defaultReturnToPreviousAppEnabled,
            showAppBadges: !LauncherConfiguration.defaultShowAppBadges,
            showDockIcon: showDockIcon,
            showMenuBarIcon: showMenuBarIcon,
            ringSize: .spacious,
            appearanceMode: .dark,
            appLanguage: .en
        )
    }

    private func assertPreferencesMatch(_ actual: LauncherConfiguration,
                                        _ expected: LauncherConfiguration,
                                        file: StaticString = #filePath,
                                        line: UInt = #line) {
        XCTAssertEqual(actual.version, expected.version, file: file, line: line)
        XCTAssertEqual(actual.visibleSlotCount, expected.visibleSlotCount, file: file, line: line)
        XCTAssertEqual(actual.entranceDurationMilliseconds, expected.entranceDurationMilliseconds, file: file, line: line)
        XCTAssertEqual(actual.hapticFeedbackEnabled, expected.hapticFeedbackEnabled, file: file, line: line)
        XCTAssertEqual(actual.showCenterLabelOnHover, expected.showCenterLabelOnHover, file: file, line: line)
        XCTAssertEqual(actual.returnToPreviousAppEnabled, expected.returnToPreviousAppEnabled, file: file, line: line)
        XCTAssertEqual(actual.showAppBadges, expected.showAppBadges, file: file, line: line)
        XCTAssertEqual(actual.showDockIcon, expected.showDockIcon, file: file, line: line)
        XCTAssertEqual(actual.showMenuBarIcon, expected.showMenuBarIcon, file: file, line: line)
        XCTAssertEqual(actual.ringSize, expected.ringSize, file: file, line: line)
        XCTAssertEqual(actual.appearanceMode, expected.appearanceMode, file: file, line: line)
        XCTAssertEqual(actual.appLanguage, expected.appLanguage, file: file, line: line)
    }

    func testEveryConfigurationStoredPropertyIsCoveredByPreservationAudit() {
        let config = makeNonDefaultConfiguration()
        let actualProperties = Set(Mirror(reflecting: config).children.compactMap(\.label))
        XCTAssertEqual(
            actualProperties,
            Self.auditedStoredProperties,
            "LauncherConfiguration 新增或修改了字段：请同步更新 ConfigurationFieldPreservationTests 与所有配置拷贝/同步路径。"
        )
        XCTAssertNotEqual(config.visibleSlotCount, LauncherConfiguration.defaultVisibleSlotCount)
        XCTAssertNotEqual(config.entranceDurationMilliseconds, LauncherConfiguration.defaultEntranceDurationMilliseconds)
        XCTAssertNotEqual(config.hapticFeedbackEnabled, LauncherConfiguration.defaultHapticFeedbackEnabled)
        XCTAssertNotEqual(config.showCenterLabelOnHover, LauncherConfiguration.defaultShowCenterLabelOnHover)
        XCTAssertNotEqual(config.returnToPreviousAppEnabled, LauncherConfiguration.defaultReturnToPreviousAppEnabled)
        XCTAssertNotEqual(config.showAppBadges, LauncherConfiguration.defaultShowAppBadges)
        XCTAssertNotEqual(config.showDockIcon, LauncherConfiguration.defaultShowDockIcon)
        let menuBarHiddenConfig = makeNonDefaultConfiguration(showDockIcon: true, showMenuBarIcon: false)
        XCTAssertNotEqual(menuBarHiddenConfig.showMenuBarIcon, LauncherConfiguration.defaultShowMenuBarIcon)
        XCTAssertNotEqual(config.ringSize, LauncherConfiguration.defaultRingSize)
        XCTAssertNotEqual(config.appearanceMode, LauncherConfiguration.defaultAppearanceMode)
        XCTAssertNotEqual(config.appLanguage, LauncherConfiguration.defaultAppLanguage)
    }

    func testNormalizedPreservesAllNonDefaultPreferencesWhileClampingAndPadding() {
        var raw = makeNonDefaultConfiguration()
        raw.slots = Array(raw.slots.prefix(2))
        raw.visibleSlotCount = LauncherConfiguration.visibleSlotRange.upperBound + 10
        raw.entranceDurationMilliseconds = LauncherConfiguration.entranceDurationRange.upperBound + 500

        let normalized = raw.normalized()

        XCTAssertEqual(normalized.slots.count, LauncherConfiguration.slotCapacity)
        XCTAssertEqual(normalized.visibleSlotCount, LauncherConfiguration.visibleSlotRange.upperBound)
        XCTAssertEqual(normalized.entranceDurationMilliseconds, LauncherConfiguration.entranceDurationRange.upperBound)
        XCTAssertEqual(normalized.hapticFeedbackEnabled, raw.hapticFeedbackEnabled)
        XCTAssertEqual(normalized.showCenterLabelOnHover, raw.showCenterLabelOnHover)
        XCTAssertEqual(normalized.returnToPreviousAppEnabled, raw.returnToPreviousAppEnabled)
        XCTAssertEqual(normalized.showAppBadges, raw.showAppBadges)
        XCTAssertEqual(normalized.showDockIcon, raw.showDockIcon)
        XCTAssertEqual(normalized.showMenuBarIcon, raw.showMenuBarIcon)
        XCTAssertEqual(normalized.ringSize, raw.ringSize)
        XCTAssertEqual(normalized.appearanceMode, raw.appearanceMode)
        XCTAssertEqual(normalized.appLanguage, raw.appLanguage)
    }

    func testSlotReorderingPreservesAllNonDefaultPreferencesAndHiddenTail() {
        let config = makeNonDefaultConfiguration()
        let moved = SlotReordering.moveSlot(in: config, from: 0, to: 1)

        assertPreferencesMatch(moved, config)
        XCTAssertEqual(moved.slots[0].action, config.slots[1].action)
        XCTAssertEqual(moved.slots[1].action, config.slots[0].action)
        XCTAssertEqual(moved.slots[6].action, config.slots[6].action)
    }

    func testRingPreviewSlotSwapPreservesAllNonDefaultPreferencesAndHiddenTail() {
        let config = makeNonDefaultConfiguration()
        let swapped = RingPreviewSlotSwap.swap(in: config, source: 0, destination: 2)

        assertPreferencesMatch(swapped, config)
        XCTAssertEqual(swapped.slots[0].action, config.slots[2].action)
        XCTAssertEqual(swapped.slots[2].action, config.slots[0].action)
        XCTAssertEqual(swapped.slots[6].action, config.slots[6].action)
    }

    func testSlotActionWriterPreservesAllNonDefaultPreferences() {
        let config = makeNonDefaultConfiguration()
        let targetID = config.slots[2].id
        let written = SlotActionWriter.apply(action: .systemAction(.lockScreen), toSlotID: targetID, in: config)

        assertPreferencesMatch(written, config)
        XCTAssertEqual(written.slots[2].action, .systemAction(.lockScreen))
    }

    func testJSONRoundTripPreservesAllNonDefaultPreferences() throws {
        for config in [
            makeNonDefaultConfiguration(showDockIcon: false, showMenuBarIcon: true),
            makeNonDefaultConfiguration(showDockIcon: true, showMenuBarIcon: false)
        ] {
            let data = try config.encoded()
            let decoded = try LauncherConfiguration.decoded(from: data)
            XCTAssertEqual(decoded, config)
        }
    }
}
