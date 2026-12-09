import CoreGraphics
import Foundation
import XCTest
@testable import RingCore

final class AppearanceModeTests: XCTestCase {
    func testAppearanceModeCasesDefaultsAndDisplayNames() {
        XCTAssertEqual(LauncherConfiguration.defaultAppearanceMode, .system)
        XCTAssertEqual(LauncherConfiguration.empty().appearanceMode, .system)
        XCTAssertEqual(AppearanceMode.allCases, [.system, .light, .dark])

        XCTAssertEqual(AppearanceMode.system.rawValue, "system")
        XCTAssertEqual(AppearanceMode.system.displayName, "跟随系统")

        XCTAssertEqual(AppearanceMode.light.rawValue, "light")
        XCTAssertEqual(AppearanceMode.light.displayName, "浅色")

        XCTAssertEqual(AppearanceMode.dark.rawValue, "dark")
        XCTAssertEqual(AppearanceMode.dark.displayName, "深色")
    }

    func testLegacyConfigurationWithoutAppearanceModeDefaultsToSystemAndValidatesDecoding() throws {
        let legacyJSON = """
        {
          "version": 1,
          "slots": []
        }
        """.data(using: .utf8)!
        let decodedLegacy = try LauncherConfiguration.decoded(from: legacyJSON)
        XCTAssertEqual(decodedLegacy.version, LauncherConfiguration.schemaVersion)
        XCTAssertEqual(decodedLegacy.appearanceMode, .system)

        for mode in AppearanceMode.allCases {
            var config = LauncherConfiguration.empty()
            config.appearanceMode = mode
            let data = try config.encoded()
            let roundTripped = try LauncherConfiguration.decoded(from: data)
            XCTAssertEqual(roundTripped.appearanceMode, mode)
        }

        let invalidStringJSON = """
        {"version": 1, "appearanceMode": "sepia", "slots": []}
        """.data(using: .utf8)!
        XCTAssertThrowsError(try LauncherConfiguration.decoded(from: invalidStringJSON)) { error in
            guard case ConfigurationError.decoding = error else {
                return XCTFail("Expected ConfigurationError.decoding, got \(error)")
            }
        }

        let invalidNumberJSON = """
        {"version": 1, "appearanceMode": 1, "slots": []}
        """.data(using: .utf8)!
        XCTAssertThrowsError(try LauncherConfiguration.decoded(from: invalidNumberJSON)) { error in
            guard case ConfigurationError.decoding = error else {
                return XCTFail("Expected ConfigurationError.decoding, got \(error)")
            }
        }
    }

    func testSystemAppearanceParsesAppleInterfaceStyleIndependentlyOfAppOverride() {
        XCTAssertFalse(SystemAppearance.isDark(appleInterfaceStyle: nil))
        XCTAssertFalse(SystemAppearance.isDark(appleInterfaceStyle: ""))
        XCTAssertFalse(SystemAppearance.isDark(appleInterfaceStyle: "Light"))
        XCTAssertTrue(SystemAppearance.isDark(appleInterfaceStyle: "Dark"))
        XCTAssertTrue(SystemAppearance.isDark(appleInterfaceStyle: "dark"))

        XCTAssertFalse(SystemAppearance.currentIsDark(globalDomainProvider: { nil }))
        XCTAssertFalse(SystemAppearance.currentIsDark(globalDomainProvider: { [:] }))
        XCTAssertTrue(SystemAppearance.currentIsDark(globalDomainProvider: { ["AppleInterfaceStyle": "Dark"] }))
    }

    func testFolderIconCacheKeyAndSubArcSignatureIncludeIsDarkDimension() throws {
        let items = [
            FolderItem(action: .systemAction(.lockScreen)),
            FolderItem(action: .systemAction(.toggleMute))
        ]
        let lightFolderKey = FolderIconCacheKey.folderSignature(items: items, side: 64, isDark: false)
        let darkFolderKey = FolderIconCacheKey.folderSignature(items: items, side: 64, isDark: true)
        XCTAssertNotEqual(lightFolderKey, darkFolderKey)
        XCTAssertEqual(lightFolderKey, FolderIconCacheKey.folderSignature(items: items, side: 64))

        let visibleFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let g1 = try XCTUnwrap(RingSubArcLayout.computeLayout(
            ringCenter: CGPoint(x: 500, y: 500),
            unit: 1.0,
            parentSlotIndex: 0,
            visibleSlotCount: 8,
            itemCount: 2,
            visibleFrame: visibleFrame
        ))
        let frame1 = g1.boundingRect(margin: 36 * g1.unit)
        let sigLight = SubArcLocalGeometrySignature(geometry: g1, panelOrigin: frame1.origin, boundsSize: frame1.size, scale: 2.0, isDark: false)
        let sigDark = SubArcLocalGeometrySignature(geometry: g1, panelOrigin: frame1.origin, boundsSize: frame1.size, scale: 2.0, isDark: true)
        XCTAssertNotEqual(sigLight, sigDark)
    }
}
