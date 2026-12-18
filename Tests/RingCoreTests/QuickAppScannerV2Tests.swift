import Foundation
import XCTest
@testable import RingCore

final class QuickAppScannerV2Tests: XCTestCase {
    func testFastStandardizePathMatchesURLStandardizedAcrossVariants() {
        let paths = [
            "/Applications/Safari.app",
            "/Applications/My.Dot.App.app",
            "/Applications/TrailingSlash.app/",
            "/Applications//DoubleSlash.app",
            "/Applications/./DotSeg.app",
            "/Applications/../Applications/ParentSeg.app",
            "/",
            "~/Applications/HomeApp.app",
            "relative/Sub.app"
        ]
        for path in paths {
            XCTAssertEqual(
                QuickAppScanner.fastStandardizePath(path),
                URL(fileURLWithPath: path).standardized.path,
                "Mismatch for path: \(path)"
            )
        }
    }

    func testPreparedCacheMergeMatchesFullProcessDiscoveredAcrossEdgeCases() throws {
        let root = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let appsDirA = root.appendingPathComponent("AppsA", isDirectory: true)
        let appsDirB = root.appendingPathComponent("AppsB", isDirectory: true)
        for (dir, name, bid) in [
            (appsDirA, "Alpha", "com.test.alpha"),
            (appsDirA, "DupName", "com.test.dup.a"),
            (appsDirA, "Mail", "com.test.mail"),
            (appsDirA, "Zeta", "com.test.zeta"),
            (appsDirB, "DupName", "com.test.dup.b")
        ] {
            let contents = dir.appendingPathComponent("\(name).app/Contents", isDirectory: true)
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "CFBundleIdentifier": bid,
                "CFBundleName": name
            ]
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
        }

        let cache = QuickAppDiskScanCache(ttlSeconds: 60)
        let cachedScanner = QuickAppScanner(standardDirectories: [appsDirA, appsDirB], diskCache: cache)
        let uncachedScanner = QuickAppScanner(standardDirectories: [appsDirA, appsDirB], diskCache: nil)

        let diskOnlyItems = uncachedScanner.scanDiskApplications()

        // 1. Empty running list
        XCTAssertEqual(
            cachedScanner.scan(running: []),
            uncachedScanner.processDiscovered(running: [], installed: diskOnlyItems)
        )

        // 2. Running subset + external running app + duplicate name collision + trailing slash path
        let alphaPath = appsDirA.appendingPathComponent("Alpha.app").path
        let mailPath = appsDirA.appendingPathComponent("Mail.app").path
        let externalRunning = QuickAppScanner.DiscoveredItem(
            name: "Zeta",
            path: "/System/Applications/Zeta.app",
            bundleIdentifier: "com.apple.zeta",
            isRunning: true
        )
        let runningInput = [
            QuickAppScanner.DiscoveredItem(name: "Mail", path: mailPath + "/", bundleIdentifier: nil, isRunning: true),
            QuickAppScanner.DiscoveredItem(name: "Alpha", path: alphaPath, bundleIdentifier: "com.test.alpha", isRunning: true),
            externalRunning
        ]

        let expected = uncachedScanner.processDiscovered(running: runningInput, installed: diskOnlyItems)
        let actual = cachedScanner.scan(running: runningInput)
        XCTAssertEqual(actual, expected)
    }
}
