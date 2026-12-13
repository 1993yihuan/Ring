import AppKit
import CoreGraphics
import XCTest
@testable import RingApp
@testable import RingCore

@MainActor
final class PerformanceFixesTests: XCTestCase {
    func testPrewarmDecodesAndCachesCGImagesForSlotsAndFolders() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let appA = scratch.appendingPathComponent("Alpha.app", isDirectory: true)
        let appB = scratch.appendingPathComponent("Beta.app", isDirectory: true)
        try makeStubAppBundle(at: appA, bundleIdentifier: "com.test.ring.prewarm.a")
        try makeStubAppBundle(at: appB, bundleIdentifier: "com.test.ring.prewarm.b")

        let refA = AppReference(bundleIdentifier: "com.test.ring.prewarm.a", displayName: "Alpha", path: appA.path)
        let refB = AppReference(bundleIdentifier: "com.test.ring.prewarm.b", displayName: "Beta", path: appB.path)
        let folder = SlotFolder(name: "Tools", items: [
            FolderItem(action: .app(refA)),
            FolderItem(action: .app(refB))
        ])

        let slots = [
            Slot(action: .app(refA)),
            Slot(action: .folder(folder)),
            Slot(action: .systemAction(.lockScreen)),
            Slot(action: .shortcut(ShortcutReference(shortcutName: "Run", displayName: "Run")))
        ]

        let provider = SlotIconProvider(dataDirectory: scratch)
        provider.prewarm(slots: slots, size: CGSize(width: 64, height: 64), isDark: false)
        provider.prewarmQueue.sync {}

        XCTAssertTrue(provider.hasCachedCGImageForTesting(provider.returnToPreviousAppIcon(size: CGSize(width: 64, height: 64))))
        XCTAssertTrue(provider.hasCachedCGImageForTesting(provider.systemActionIcon(for: .lockScreen, size: CGSize(width: 64, height: 64))))
        XCTAssertTrue(provider.hasCachedCGImageForTesting(provider.shortcutIcon(size: CGSize(width: 64, height: 64))))
        XCTAssertTrue(provider.hasCachedCGImageForTesting(provider.icon(forApp: refA, size: CGSize(width: 64, height: 64), allowStale: true)))
        XCTAssertTrue(provider.hasCachedCGImageForTesting(provider.icon(for: folder, size: CGSize(width: 64, height: 64), allowStale: true, isDark: false)))
        XCTAssertTrue(provider.hasCachedCGImageForTesting(provider.icon(forApp: refB, size: CGSize(width: 64, height: 64), allowStale: true)))
    }

    func testSubArcViewIsolatesRasterizedStaticPlateLayer() throws {
        let geometry = try XCTUnwrap(RingSubArcLayout.computeLayout(
            ringCenter: CGPoint(x: 500, y: 500),
            unit: 0.5,
            parentSlotIndex: 0,
            visibleSlotCount: 8,
            itemCount: 2,
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)
        ))
        let panelFrame = geometry.boundingRect(margin: 36 * geometry.unit)
        let view = RingSubArcView(frame: NSRect(origin: .zero, size: panelFrame.size))
        let icon = NSImage(size: NSSize(width: 64, height: 64))
        view.prepare(
            geometry: geometry,
            panelOrigin: panelFrame.origin,
            items: [
                RingSubArcView.Item(name: "A", icon: icon),
                RingSubArcView.Item(name: "B", icon: icon)
            ],
            focusedIndex: 0
        )

        let staticPlate = view.staticPlateLayerForTesting
        XCTAssertTrue(staticPlate.shouldRasterize)
        XCTAssertFalse(staticPlate.masksToBounds)
        XCTAssertEqual(staticPlate.rasterizationScale, 2, accuracy: 0.001)
        XCTAssertEqual(staticPlate.bounds.size, panelFrame.size)
        XCTAssertFalse(view.washHostLayerForTesting.superlayer === staticPlate)
        XCTAssertFalse(view.iconHostLayerForTesting.superlayer === staticPlate)
    }

    func testSlotIconProviderNegativeCachePreventsPenetrationAndRevalidatesOnExpiry() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        final class TestClock: @unchecked Sendable {
            private let lock = NSLock()
            private var value: TimeInterval = 100
            func get() -> TimeInterval {
                lock.lock()
                defer { lock.unlock() }
                return value
            }
            func set(_ next: TimeInterval) {
                lock.lock()
                value = next
                lock.unlock()
            }
        }

        let clock = TestClock()
        let provider = SlotIconProvider(dataDirectory: scratch, stampTTL: 30, now: { clock.get() })

        let missingAppURL = scratch.appendingPathComponent("LaterApp.app", isDirectory: true)
        let missingApp = AppReference(
            bundleIdentifier: "com.test.ring.negcache.app",
            displayName: "Later",
            path: missingAppURL.path
        )
        let expectedFallback = provider.fallbackIcon(name: "Later", size: CGSize(width: 64, height: 64))

        // Cold miss -> records negative cache and returns fallback.
        XCTAssertTrue(provider.icon(forApp: missingApp, allowStale: true) === expectedFallback)

        // Create app on disk while still within TTL: allowStale hit must stay on negative cache without disk stat.
        try makeStubAppBundle(at: missingAppURL, bundleIdentifier: "com.test.ring.negcache.app")
        clock.set(110)
        XCTAssertTrue(provider.icon(forApp: missingApp, allowStale: true) === expectedFallback)

        // Advance past TTL: allowStale returns fallback once and schedules background revalidation.
        clock.set(135)
        XCTAssertTrue(provider.icon(forApp: missingApp, allowStale: true) === expectedFallback)
        provider.prewarmQueue.sync {}
        XCTAssertFalse(provider.icon(forApp: missingApp, allowStale: true) === expectedFallback)

        // File negative cache + invalidateCache + sync expiry revalidation
        let missingFileURL = scratch.appendingPathComponent("later-doc.txt")
        let missingFile = FileReference(path: missingFileURL.path, displayName: "Doc", isDirectory: false)
        let defaultFileIcon = provider.icon(forFile: missingFile, allowStale: true)

        try Data("hello".utf8).write(to: missingFileURL)
        clock.set(145)
        // Within TTL, negative cache suppresses disk check.
        XCTAssertTrue(provider.icon(forFile: missingFile, allowStale: true) === defaultFileIcon)

        // After invalidateCache(), next lookup immediately picks up the newly created file.
        provider.invalidateCache()
        _ = provider.icon(forFile: missingFile, allowStale: false)
        // Verify another missing file synchronously revalidates when TTL expires and allowStale is false.
        let secondMissingURL = scratch.appendingPathComponent("sync-doc.txt")
        let secondFile = FileReference(path: secondMissingURL.path, displayName: "Sync", isDirectory: false)
        _ = provider.icon(forFile: secondFile, allowStale: false)
        try Data("sync".utf8).write(to: secondMissingURL)
        clock.set(180)
        let refreshed = provider.icon(forFile: secondFile, allowStale: false)
        XCTAssertNotNil(provider.cgImage(for: refreshed))
    }

    func testPreviewHostViewUsesCachedCGImageFromPrewarm() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let appURL = scratch.appendingPathComponent("PreviewApp.app", isDirectory: true)
        try makeStubAppBundle(at: appURL, bundleIdentifier: "com.test.ring.preview")
        let ref = AppReference(bundleIdentifier: "com.test.ring.preview", displayName: "PreviewApp", path: appURL.path)
        var slots = LauncherConfiguration.empty(visibleSlotCount: 4).slots
        slots[0].action = .app(ref)

        let provider = SlotIconProvider(dataDirectory: scratch)
        provider.prewarm(slots: slots, size: CGSize(width: 64, height: 64), isDark: false)
        provider.prewarmQueue.sync {}

        let host = RingPreviewHostView(frame: NSRect(x: 0, y: 0, width: HTMLSpecs.ringDiameter, height: HTMLSpecs.ringDiameter))
        host.iconProvider = provider
        host.update(slots: Array(slots.prefix(4)), brokenSlotIDs: [])
        host.layoutSubtreeIfNeeded()

        let slot0Layer = try XCTUnwrap(host.slotsContainerLayer.sublayers?.first)
        let iconLayer = try XCTUnwrap(slot0Layer.sublayers?.first)
        let contents = try XCTUnwrap(iconLayer.contents)
        XCTAssertEqual(CFGetTypeID(contents as AnyObject), CGImage.typeID)
    }

    func testHiddenPanelsDeferEffectiveAppearanceRebuildUntilNextPresent() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let ringGeometry = try XCTUnwrap(RingLayout.geometry(
            slotCount: 4,
            mouse: CGPoint(x: 720, y: 450),
            screens: [screen],
            visibleFrames: [screen]
        ))

        let materialView = RingMaterialView(frame: NSRect(origin: .zero, size: ringGeometry.panelFrame.size))
        materialView.prepare(geometry: ringGeometry)
        XCTAssertTrue(materialView.hasPreparedStateForTesting)
        materialView.appearance = AppearanceMode.dark.nsAppearance
        XCTAssertFalse(materialView.hasPreparedStateForTesting)
        materialView.prepare(geometry: ringGeometry)
        XCTAssertTrue(materialView.hasPreparedStateForTesting)
        XCTAssertEqual(materialView.washLayer.fillColor, RingMaterialTheme.dark.washFill.cgColor)

        let ringView = RingView(frame: NSRect(origin: .zero, size: ringGeometry.panelFrame.size))
        let icon = NSImage(size: NSSize(width: 64, height: 64))
        ringView.present(
            geometry: ringGeometry,
            items: [RingView.Item(name: "A", icon: icon, isFilled: true)],
            mode: .angularClick,
            decision: nil
        )
        XCTAssertTrue(ringView.hasPreparedIconSignatureForTesting)
        ringView.appearance = AppearanceMode.dark.nsAppearance
        XCTAssertFalse(ringView.hasPreparedIconSignatureForTesting)

        let subGeometry = try XCTUnwrap(RingSubArcLayout.computeLayout(
            ringCenter: CGPoint(x: 500, y: 500),
            unit: 0.5,
            parentSlotIndex: 0,
            visibleSlotCount: 8,
            itemCount: 1,
            visibleFrame: screen
        ))
        let panelFrame = subGeometry.boundingRect(margin: 36 * subGeometry.unit)
        let subArcView = RingSubArcView(frame: NSRect(origin: .zero, size: panelFrame.size))
        subArcView.prepare(
            geometry: subGeometry,
            panelOrigin: panelFrame.origin,
            items: [RingSubArcView.Item(name: "A", icon: icon)],
            focusedIndex: nil
        )
        XCTAssertTrue(subArcView.hasPreparedPlateSignatureForTesting)
        subArcView.appearance = AppearanceMode.dark.nsAppearance
        XCTAssertFalse(subArcView.hasPreparedPlateSignatureForTesting)
    }

    func testLauncherPrepareLaunchResolvesAppAndFilePathsOnlyOncePerClick() {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let launcher = Launcher()
        let missingApp = AppReference(
            bundleIdentifier: "com.test.single.resolve",
            displayName: "Missing",
            path: scratch.appendingPathComponent("Missing.app").path
        )
        var resolveAppCount = 0
        let preparedApp = launcher.prepareLaunch(
            for: .app(missingApp),
            resolveApp: { _ in
                resolveAppCount += 1
                return .missing
            }
        )
        XCTAssertEqual(resolveAppCount, 1)
        XCTAssertEqual(preparedApp.targetIdentity, LaunchTargetIdentity(appReference: missingApp))

        let appExp = expectation(description: "launch missing app via prepared")
        launcher.launch(preparedApp) { _, error in
            XCTAssertNotNil(error)
            appExp.fulfill()
        }
        wait(for: [appExp], timeout: 1.0)
        XCTAssertEqual(resolveAppCount, 1)

        let missingFile = FileReference(
            path: scratch.appendingPathComponent("Missing.txt").path,
            displayName: "Missing",
            isDirectory: false
        )
        var resolveFileCount = 0
        let preparedFile = launcher.prepareLaunch(
            for: .file(missingFile),
            resolveFile: { _ in
                resolveFileCount += 1
                return .missing
            }
        )
        XCTAssertEqual(resolveFileCount, 1)

        let fileExp = expectation(description: "launch missing file via prepared")
        launcher.launch(preparedFile) { _, error in
            XCTAssertNotNil(error)
            fileExp.fulfill()
        }
        wait(for: [fileExp], timeout: 1.0)
        XCTAssertEqual(resolveFileCount, 1)
    }

    private func makeStubAppBundle(at appURL: URL, bundleIdentifier: String) throws {
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleIdentifier,
            "CFBundleName": appURL.deletingPathExtension().lastPathComponent,
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))
    }
}
