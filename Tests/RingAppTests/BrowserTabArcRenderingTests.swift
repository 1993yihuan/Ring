import AppKit
import XCTest
@testable import RingApp
@testable import RingCore

final class BrowserTabArcRenderingTests: XCTestCase {
    @MainActor
    func testNumberedTabIconsRenderAndDistinguishActiveTab() throws {
        let inactiveLight = BrowserTabNumberIcon.image(number: 3, isActive: false, isDark: false)
        let activeLight = BrowserTabNumberIcon.image(number: 3, isActive: true, isDark: false)
        let activeDark = BrowserTabNumberIcon.image(number: 10, isActive: true, isDark: true)

        XCTAssertEqual(inactiveLight.size, NSSize(width: 64, height: 64))
        XCTAssertEqual(activeDark.size, NSSize(width: 64, height: 64))
        let inactiveData = try XCTUnwrap(inactiveLight.tiffRepresentation)
        let activeData = try XCTUnwrap(activeLight.tiffRepresentation)
        let darkData = try XCTUnwrap(activeDark.tiffRepresentation)
        XCTAssertNotEqual(inactiveData, activeData)
        XCTAssertNotEqual(activeData, darkData)

        let newTabLight = BrowserTabNumberIcon.newTabImage(isDark: false)
        let newTabDark = BrowserTabNumberIcon.newTabImage(isDark: true)
        XCTAssertEqual(newTabLight.size, NSSize(width: 64, height: 64))
        XCTAssertNotEqual(try XCTUnwrap(newTabLight.tiffRepresentation),
                          try XCTUnwrap(newTabDark.tiffRepresentation))
        XCTAssertNotEqual(try XCTUnwrap(newTabLight.tiffRepresentation), inactiveData)
    }
}
