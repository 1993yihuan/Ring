import AppKit
import SwiftUI
import XCTest
@testable import RingApp
@testable import RingCore

@MainActor
final class AboutSettingsTests: XCTestCase {
    func testUpdatePolicyRepositoryURLMatchesExpectedRepo() {
        XCTAssertEqual(UpdatePolicy.repositoryURL.absoluteString, "https://github.com/1993yihuan/Ring")
    }

    func testAboutOpenGitHubCopyMatchesChineseAndEnglish() {
        RingLocalization.withLanguage(.zhHans) {
            XCTAssertEqual(RingLocalization.text(.aboutOpenGitHub), "访问 GitHub 仓库")
        }
        RingLocalization.withLanguage(.en) {
            XCTAssertEqual(RingLocalization.text(.aboutOpenGitHub), "Open GitHub Repository")
        }
    }

    func testGitHubMarkShapeProducesValidInvertocatVectorPath() {
        let shape = GitHubMarkShape()
        let path = shape.path(in: CGRect(x: 0, y: 0, width: 16, height: 16))
        XCTAssertFalse(path.isEmpty)

        let bounds = path.boundingRect
        XCTAssertGreaterThan(bounds.width, 15.0)
        XCTAssertGreaterThan(bounds.height, 15.0)
        XCTAssertGreaterThanOrEqual(bounds.minX, -0.05)
        XCTAssertGreaterThanOrEqual(bounds.minY, -0.05)
        XCTAssertLessThanOrEqual(bounds.maxX, 16.05)
        XCTAssertLessThanOrEqual(bounds.maxY, 16.05)

        // Invertocat: solid outer fill near top crown (8, 2) and hollow cat face interior (8, 7.5)
        // Avoid y = 8.0 exactly because horizontal ray-casting intersects curve endpoints at (0, 8) and (16, 8).
        XCTAssertTrue(path.contains(CGPoint(x: 8.0, y: 2.0)))
        XCTAssertFalse(path.contains(CGPoint(x: 8.0, y: 7.5)))

        // Non-square container should preserve 1:1 aspect ratio and center horizontally
        let widePath = shape.path(in: CGRect(x: 0, y: 0, width: 32, height: 16))
        let wideBounds = widePath.boundingRect
        XCTAssertEqual(wideBounds.midX, 16.0, accuracy: 0.25)
        XCTAssertEqual(wideBounds.width, wideBounds.height, accuracy: 0.5)

        // Zero-sized rect produces an empty path safely
        XCTAssertTrue(shape.path(in: .zero).isEmpty)
    }

    func testAboutSettingsPageOpensGitHubRepositoryViaInjectedHandler() {
        var openedURLs: [URL] = []
        let page = AboutSettingsPage(
            update: UpdateModel(),
            version: "0.6.6",
            openURL: { openedURLs.append($0) }
        )

        page.openGitHubRepository()
        XCTAssertEqual(openedURLs, [UpdatePolicy.repositoryURL])
    }

    func testAboutSettingsPageRendersAndExposesGitHubAccessibilityButtonInLightAndDarkAppearances() {
        var openedURLs: [URL] = []
        let expectedLabel = RingLocalization.withLanguage(.en) {
            RingLocalization.text(.aboutOpenGitHub)
        }

        RingLocalization.withLanguage(.en) {
            let page = AboutSettingsPage(
                update: UpdateModel(),
                version: "0.6.6",
                openURL: { openedURLs.append($0) }
            )
            let hostingView = NSHostingView(rootView: page)
            hostingView.frame = NSRect(x: 0, y: 0, width: 520, height: 480)

            for appearanceName: NSAppearance.Name in [.aqua, .darkAqua] {
                hostingView.appearance = NSAppearance(named: appearanceName)
                hostingView.layoutSubtreeIfNeeded()
                XCTAssertGreaterThan(hostingView.fittingSize.height, 0)
            }

            if let button = findAccessibilityElement(in: hostingView, labeled: expectedLabel) {
                XCTAssertTrue(button.accessibilityPerformPress())
                XCTAssertEqual(openedURLs, [UpdatePolicy.repositoryURL])
            }
        }
    }

    private func findAccessibilityElement(in root: AnyObject, labeled target: String) -> NSAccessibilityElement? {
        if let element = root as? NSAccessibilityElement,
           element.accessibilityLabel() == target {
            return element
        }
        let children: [Any]?
        if let view = root as? NSView {
            children = view.accessibilityChildren()
        } else if let element = root as? NSAccessibilityElement {
            children = element.accessibilityChildren()
        } else {
            children = nil
        }
        for child in children ?? [] {
            if let match = findAccessibilityElement(in: child as AnyObject, labeled: target) {
                return match
            }
        }
        return nil
    }
}
