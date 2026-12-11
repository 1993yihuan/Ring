import CoreGraphics
import Foundation
import Testing
@testable import RingCore

struct ExternalDropModelTests {
    @Test
    func externalDropParserValidatesWebDeepLinksAndRejectsPlainTextOrUnsafeSchemes() {
        #expect(ExternalDropParser.parseURLString("") == nil)
        #expect(ExternalDropParser.parseURLString("   \n  ") == nil)
        #expect(ExternalDropParser.parseURLString("hello world") == nil)
        #expect(ExternalDropParser.parseURLString("普通文本") == nil)
        #expect(ExternalDropParser.parseURLString("javascript:alert(1)") == nil)
        #expect(ExternalDropParser.parseURLString("file:///Applications/Safari.app") == nil)

        let webWithTitle = ExternalDropParser.parseURLString("https://www.github.com/1993yihuan/Ring", title: "  Ring Repo  ")
        #expect(webWithTitle == .webURL(
            normalizedURLString: "https://www.github.com/1993yihuan/Ring",
            displayName: "Ring Repo",
            isWebPage: true
        ))

        let bareDomain = ExternalDropParser.parseURLString("linear.app", title: nil)
        #expect(bareDomain == .webURL(
            normalizedURLString: "https://linear.app",
            displayName: "linear.app",
            isWebPage: true
        ))

        let deepLink = ExternalDropParser.parseURLString("obsidian://open?vault=Notes", title: nil)
        #expect(deepLink == .webURL(
            normalizedURLString: "obsidian://open?vault=Notes",
            displayName: "open",
            isWebPage: false
        ))

        #expect(ExternalDropParser.shouldBackfillPageTitle(currentDisplayName: "github.com", urlString: "https://www.github.com/1993yihuan/Ring"))
        #expect(!ExternalDropParser.shouldBackfillPageTitle(currentDisplayName: "Ring Repo", urlString: "https://www.github.com/1993yihuan/Ring"))
    }

    @Test
    func externalDropParserRejectsSelfApplicationAndAcceptsOtherFiles() {
        let ownApp = URL(fileURLWithPath: "/Applications/Ring.app")
        let otherApp = URL(fileURLWithPath: "/Applications/Safari.app")

        #expect(ExternalDropParser.parseFileURL(
            ownApp,
            candidateBundleIdentifier: "com.jusda.Ring",
            ownBundleIdentifier: "com.jusda.Ring",
            ownBundlePath: "/Applications/Ring.app"
        ) == nil)

        #expect(ExternalDropParser.parseFileURL(
            URL(fileURLWithPath: "/Users/dev/Desktop/Ring.app"),
            candidateBundleIdentifier: "com.jusda.Ring",
            ownBundleIdentifier: "com.jusda.Ring",
            ownBundlePath: "/Applications/Ring.app"
        ) == nil)

        #expect(ExternalDropParser.parseFileURL(
            otherApp,
            candidateBundleIdentifier: "com.apple.Safari",
            ownBundleIdentifier: "com.jusda.Ring",
            ownBundlePath: "/Applications/Ring.app"
        ) == .fileURL(otherApp.standardizedFileURL))
    }

    @Test
    func externalDropGeometryTargetsSlotFramesAndRingSectorsWhileIgnoringHoleAndExterior() {
        let diameter: CGFloat = 324
        let hole: CGFloat = 152
        let radiusPercent: CGFloat = 0.362
        let size = CGSize(width: diameter, height: diameter)
        let center = CGPoint(x: diameter / 2, y: diameter / 2)

        // Center hole & outside ring return nil
        #expect(ExternalDropGeometry.targetSlotIndex(
            at: center,
            boundsSize: size,
            ringDiameter: diameter,
            holeDiameter: hole,
            slotRadiusPercent: radiusPercent,
            slotCount: 4
        ) == nil)
        #expect(ExternalDropGeometry.targetSlotIndex(
            at: CGPoint(x: 2, y: 2),
            boundsSize: size,
            ringDiameter: diameter,
            holeDiameter: hole,
            slotRadiusPercent: radiusPercent,
            slotCount: 4
        ) == nil)

        // Flipped (y-down): top=0, right=1, bottom=2, left=3 for 4 slots
        let topBand = CGPoint(x: center.x, y: center.y - 115)
        let rightBand = CGPoint(x: center.x + 115, y: center.y)
        let bottomBand = CGPoint(x: center.x, y: center.y + 115)
        let leftBand = CGPoint(x: center.x - 115, y: center.y)

        #expect(ExternalDropGeometry.targetSlotIndex(
            at: topBand,
            boundsSize: size,
            ringDiameter: diameter,
            holeDiameter: hole,
            slotRadiusPercent: radiusPercent,
            slotCount: 4
        ) == 0)
        #expect(ExternalDropGeometry.targetSlotIndex(
            at: rightBand,
            boundsSize: size,
            ringDiameter: diameter,
            holeDiameter: hole,
            slotRadiusPercent: radiusPercent,
            slotCount: 4
        ) == 1)
        #expect(ExternalDropGeometry.targetSlotIndex(
            at: bottomBand,
            boundsSize: size,
            ringDiameter: diameter,
            holeDiameter: hole,
            slotRadiusPercent: radiusPercent,
            slotCount: 4
        ) == 2)
        #expect(ExternalDropGeometry.targetSlotIndex(
            at: leftBand,
            boundsSize: size,
            ringDiameter: diameter,
            holeDiameter: hole,
            slotRadiusPercent: radiusPercent,
            slotCount: 4
        ) == 3)
    }
}
