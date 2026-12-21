import AppKit
import CoreGraphics
import XCTest
@testable import RingApp
@testable import RingCore

@MainActor
final class PerformanceOptimizationV2Tests: XCTestCase {
    private final class TestClock: @unchecked Sendable {
        private let lock = NSLock()
        private var value: TimeInterval

        init(_ initial: TimeInterval = 100) {
            self.value = initial
        }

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

    private final class CounterBox: @unchecked Sendable {
        private let lock = NSLock()
        private var _count = 0
        private var _queriedPIDs: [pid_t] = []

        func increment() {
            lock.lock()
            _count += 1
            lock.unlock()
        }

        func recordPID(_ pid: pid_t) {
            lock.lock()
            _queriedPIDs.append(pid)
            lock.unlock()
        }

        var count: Int {
            lock.lock()
            defer { lock.unlock() }
            return _count
        }

        var queriedPIDs: [pid_t] {
            lock.lock()
            defer { lock.unlock() }
            return _queriedPIDs
        }
    }

    func testRingCenterViewRendersNonEmptyBitmapAndReusesLRUAcrossSlotSwitches() throws {
        RingCenterView.clearBitmapCacheForTesting()
        let view = RingCenterView(frame: NSRect(x: 0, y: 0, width: 92, height: 92))
        view.configure(unit: 0.5, textWidth: 76, isDark: false)

        view.text = RingCenterText(title: "Safari", action: "松手启动")
        let contents1 = try XCTUnwrap(view.layer?.contents)
        XCTAssertEqual(CFGetTypeID(contents1 as AnyObject), CGImage.typeID)
        let cg1 = unsafeBitCast(contents1 as AnyObject, to: CGImage.self)
        XCTAssertEqual(cg1.width, 184)
        XCTAssertEqual(cg1.height, 184)
        XCTAssertEqual(RingCenterView.cachedBitmapCountForTesting, 1)

        // Verify non-empty rendered pixels in the CGImage bitmap.
        let bytes = try XCTUnwrap(cg1.dataProvider?.data as Data?)
        XCTAssertTrue(bytes.contains(where: { $0 != 0 }))

        view.text = RingCenterText(title: "Mail", action: "松手启动")
        XCTAssertEqual(RingCenterView.cachedBitmapCountForTesting, 2)

        // Switching back to Safari must hit LRU cache with exact same CGImage instance.
        view.text = RingCenterText(title: "Safari", action: "松手启动")
        XCTAssertEqual(RingCenterView.cachedBitmapCountForTesting, 2)
        let contentsBack = try XCTUnwrap(view.layer?.contents)
        XCTAssertTrue((contentsBack as AnyObject) === (contents1 as AnyObject))

        // Clearing text clears layer contents immediately.
        view.text = nil
        XCTAssertNil(view.layer?.contents)

        // Prewarming more than 64 entries must stay bounded at 64.
        let manyTexts = (0..<70).map { RingCenterText(title: "App \($0)", action: "Click") }
        view.prewarm(texts: manyTexts, unit: 0.5, textWidth: 76, boundsSize: CGSize(width: 92, height: 92), isDark: false, scale: 2)
        XCTAssertLessThanOrEqual(RingCenterView.cachedBitmapCountForTesting, 64)
    }

    func testSystemAppearanceCacheAvoidsRepeatedUserDefaultsReadsAndUpdatesOnRefresh() {
        var reads = 0
        var darkMode = false
        let cache = SystemAppearanceCache(observeNotifications: false) {
            reads += 1
            return darkMode ? ["AppleInterfaceStyle": "Dark"] : [:]
        }

        XCTAssertFalse(cache.isDark)
        XCTAssertEqual(reads, 1)

        // Repeated reads use cached value without invoking UserDefaults provider.
        _ = cache.isDark
        _ = cache.isDark
        XCTAssertEqual(reads, 1)

        darkMode = true
        XCTAssertTrue(cache.refresh())
        XCTAssertTrue(cache.isDark)
        XCTAssertEqual(reads, 2)
    }

    func testRunningAppBadgeMonitorIncrementalIndexAndAsyncCoalescedRefresh() {
        let alpha = AppReference(bundleIdentifier: "com.test.alpha", displayName: "Alpha", path: "/Applications/Alpha.app")
        let beta = AppReference(bundleIdentifier: "com.test.beta", displayName: "Beta", path: "/Applications/Beta.app")
        let folder = SlotFolder(name: "Work", items: [FolderItem(action: .app(beta))])
        let slots = [Slot(action: .app(alpha)), Slot(action: .folder(folder))]

        var initialRunning: [RunningAppInfo] = [
            RunningAppInfo(processIdentifier: 1001, bundleIdentifier: "com.test.alpha", bundlePath: "/Applications/Alpha.app")
        ]
        for pid in 2000..<2050 {
            initialRunning.append(RunningAppInfo(processIdentifier: pid_t(pid), bundleIdentifier: "com.unrelated.\(pid)", bundlePath: "/Applications/U\(pid).app"))
        }

        let counter = CounterBox()
        let monitor = RunningAppBadgeMonitor(
            runningAppsProvider: { initialRunning },
            statusLabelProvider: { pid in
                counter.recordPID(pid)
                switch pid {
                case 1001: return "2"
                case 1002: return "5"
                default: return "99"
                }
            }
        )

        var snapshots: [SlotBadgeSnapshot] = []
        let firstExpectation = expectation(description: "first async badge snapshot")
        let secondExpectation = expectation(description: "beta launch badge snapshot")
        let thirdExpectation = expectation(description: "beta terminate badge snapshot")

        monitor.onSnapshotChange = { snapshot in
            snapshots.append(snapshot)
            if snapshots.count == 1 {
                firstExpectation.fulfill()
            } else if snapshots.count == 2 {
                secondExpectation.fulfill()
            } else if snapshots.count == 3 {
                thirdExpectation.fulfill()
            }
        }

        // Only Alpha should be indexed out of 51 running apps.
        monitor.updateTargets(for: slots, showBadges: true, triggerRefresh: false)
        XCTAssertEqual(monitor.indexedTargetCountForTesting, 1)

        // Launching an unrelated app must not trigger indexing or LaunchServices queries.
        monitor.handleApplicationLaunched(RunningAppInfo(processIdentifier: 3000, bundleIdentifier: "com.unrelated.new", bundlePath: "/Applications/New.app"))
        XCTAssertEqual(monitor.indexedTargetCountForTesting, 1)

        monitor.requestRefresh()
        wait(for: [firstExpectation], timeout: 2.0)
        XCTAssertEqual(monitor.currentSnapshot.badge(for: alpha), .count(2))
        XCTAssertNil(monitor.currentSnapshot.badge(for: beta))
        XCTAssertEqual(counter.queriedPIDs, [1001])

        // Launching Beta indexes it in O(1) and refreshes only configured PIDs.
        monitor.handleApplicationLaunched(RunningAppInfo(processIdentifier: 1002, bundleIdentifier: "com.test.beta", bundlePath: "/Applications/Beta.app"))
        XCTAssertEqual(monitor.indexedTargetCountForTesting, 2)
        wait(for: [secondExpectation], timeout: 2.0)
        XCTAssertEqual(monitor.currentSnapshot.badge(for: beta), .count(5))
        XCTAssertFalse(counter.queriedPIDs.contains(where: { $0 >= 2000 }))

        // Terminating Beta updates snapshot cleanly.
        monitor.handleApplicationTerminated(processIdentifier: 1002)
        XCTAssertEqual(monitor.indexedTargetCountForTesting, 1)
        wait(for: [thirdExpectation], timeout: 2.0)
        XCTAssertNil(monitor.currentSnapshot.badge(for: beta))
        XCTAssertEqual(monitor.currentSnapshot.badge(for: alpha), .count(2))
    }

    func testRingViewAndSubArcViewIncrementalBadgeUpdatePreservesIcons() throws {
        let icon = NSImage(size: NSSize(width: 64, height: 64))
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let ringGeometry = try XCTUnwrap(RingLayout.geometry(
            slotCount: 3,
            mouse: CGPoint(x: 720, y: 450),
            screens: [screen],
            visibleFrames: [screen]
        ))

        let ringView = RingView(frame: NSRect(origin: .zero, size: ringGeometry.panelFrame.size))
        ringView.present(
            geometry: ringGeometry,
            items: [
                RingView.Item(name: "A", icon: icon, isFilled: true, badge: nil),
                RingView.Item(name: "B", icon: icon, isFilled: true, badge: nil),
                RingView.Item(name: "Empty", icon: nil, isFilled: false, badge: nil)
            ],
            mode: .angularClick,
            decision: nil
        )
        XCTAssertTrue(ringView.hasPreparedIconSignatureForTesting)
        ringView.updateBadges([.count(8), nil, nil])
        XCTAssertTrue(ringView.hasPreparedIconSignatureForTesting)
        XCTAssertFalse(try XCTUnwrap(ringView.badgeLayerForTesting(at: 0)).isHidden)
        XCTAssertTrue(try XCTUnwrap(ringView.badgeLayerForTesting(at: 1)).isHidden)

        let subGeometry = try XCTUnwrap(RingSubArcLayout.computeLayout(
            ringCenter: CGPoint(x: 500, y: 500),
            unit: 0.5,
            parentSlotIndex: 0,
            visibleSlotCount: 8,
            itemCount: 2,
            visibleFrame: screen
        ))
        let subFrame = subGeometry.boundingRect(margin: 36 * subGeometry.unit)
        let subView = RingSubArcView(frame: NSRect(origin: .zero, size: subFrame.size))
        subView.prepare(
            geometry: subGeometry,
            panelOrigin: subFrame.origin,
            items: [
                RingSubArcView.Item(name: "SubA", icon: icon, badge: nil),
                RingSubArcView.Item(name: "SubB", icon: icon, badge: nil)
            ],
            focusedIndex: nil
        )
        subView.updateBadges([nil, .dot])
        XCTAssertTrue(try XCTUnwrap(subView.badgeLayerForTesting(at: 0)).isHidden)
        XCTAssertFalse(try XCTUnwrap(subView.badgeLayerForTesting(at: 1)).isHidden)
    }

    func testRingSubArcViewWashSwitchingNeverRebuildsPaths() throws {
        let icon = NSImage(size: NSSize(width: 64, height: 64))
        let geometry = try XCTUnwrap(RingSubArcLayout.computeLayout(
            ringCenter: CGPoint(x: 500, y: 500),
            unit: 0.5,
            parentSlotIndex: 0,
            visibleSlotCount: 8,
            itemCount: 5,
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)
        ))
        let panelFrame = geometry.boundingRect(margin: 36 * geometry.unit)
        let view = RingSubArcView(frame: NSRect(origin: .zero, size: panelFrame.size))
        view.reduceMotion = true
        let items = (0..<5).map { RingSubArcView.Item(name: "Item \($0)", icon: icon) }
        view.prepare(geometry: geometry, panelOrigin: panelFrame.origin, items: items, focusedIndex: nil)

        let washLayers = view.washLayersForTesting
        XCTAssertEqual(washLayers.count, 3)
        let initialPathIDs = washLayers.map { $0.path.map(ObjectIdentifier.init) }
        XCTAssertFalse(initialPathIDs.contains(where: { $0 == nil }))

        for index in [0, 1, 2, 3, 4, nil, 2, 0] as [Int?] {
            view.focusedItemIndex = index
            let currentPathIDs = washLayers.map { $0.path.map(ObjectIdentifier.init) }
            XCTAssertEqual(currentPathIDs, initialPathIDs, "Wash CAShapeLayer paths must never rebuild on focus change")
            if let index {
                XCTAssertEqual(view.washHostLayerForTesting.opacity, 1, accuracy: 0.001)
                if index == 0 {
                    XCTAssertFalse(washLayers[0].isHidden)
                    XCTAssertTrue(washLayers[1].isHidden)
                    XCTAssertTrue(washLayers[2].isHidden)
                } else if index == 4 {
                    XCTAssertTrue(washLayers[0].isHidden)
                    XCTAssertTrue(washLayers[1].isHidden)
                    XCTAssertFalse(washLayers[2].isHidden)
                } else {
                    XCTAssertTrue(washLayers[0].isHidden)
                    XCTAssertFalse(washLayers[1].isHidden)
                    XCTAssertTrue(washLayers[2].isHidden)
                }
            } else {
                XCTAssertEqual(view.washHostLayerForTesting.opacity, 0, accuracy: 0.001)
            }
        }
    }

    func testSlotIconProviderDiskBitmapCachePersistsAndInvalidatesOnStampChange() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let appURL = scratch.appendingPathComponent("CachedApp.app", isDirectory: true)
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": "com.test.ring.diskcache",
            "CFBundleName": "CachedApp",
            "CFBundlePackageType": "APPL"
        ]
        let plistURL = contents.appendingPathComponent("Info.plist")
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: plistURL)

        let provider1 = SlotIconProvider(dataDirectory: scratch)
        let firstImage = try XCTUnwrap(provider1.workspaceIconIfPresent(
            atPath: appURL.path,
            checkBundleInfoPlist: true,
            allowStale: false
        ))
        XCTAssertTrue(provider1.hasCachedCGImageForTesting(firstImage))
        provider1.waitForDiskBitmapWritesForTesting()

        let cacheFiles = try FileManager.default.contentsOfDirectory(
            at: provider1.iconBitmapCacheDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertEqual(cacheFiles.filter { $0.pathExtension == "rbitmap" }.count, 1)

        // Fresh provider with empty in-memory cache should load directly from disk bitmap cache + populate cgImageCache.
        let provider2 = SlotIconProvider(dataDirectory: scratch)
        let diskHitImage = try XCTUnwrap(provider2.workspaceIconIfPresent(
            atPath: appURL.path,
            checkBundleInfoPlist: true,
            allowStale: false
        ))
        XCTAssertTrue(provider2.hasCachedCGImageForTesting(diskHitImage))

        // Mutating Info.plist mtime invalidates FileStamp on next fresh provider.
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1_900_000_000)],
            ofItemAtPath: plistURL.path
        )
        let stampAfter = try XCTUnwrap(SlotIconProvider.fileStamp(atPath: appURL.path, checkBundleInfoPlist: true))
        XCTAssertNil(provider2.loadDiskCachedPathIcon(
            path: appURL.path,
            checkBundleInfoPlist: true,
            expectedStamp: stampAfter
        ))
    }

    func testPrewarmOnlyGeneratesConfiguredSystemActions() {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let provider = SlotIconProvider(dataDirectory: scratch)
        let slots = [Slot(action: .systemAction(.lockScreen))]
        provider.prewarm(slots: slots, size: CGSize(width: 64, height: 64), isDark: false)
        provider.prewarmQueue.sync {}

        XCTAssertNotNil(provider.generatedIconCache.object(forKey: "badge:sys:lockScreen:64"))
        XCTAssertNil(provider.generatedIconCache.object(forKey: "badge:sys:sleep:64"))
        XCTAssertNil(provider.generatedIconCache.object(forKey: "badge:sys:displaySleep:64"))
        XCTAssertNil(provider.generatedIconCache.object(forKey: "badge:shortcut:64"))
        XCTAssertNotNil(provider.generatedIconCache.object(forKey: "badge:return:64"))
    }

    func testPrewarmDistinguishesCustomIconsForSameTarget() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let sampleFile = scratch.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: sampleFile)

        let customDir = scratch.appendingPathComponent(CustomIconImageStore.directoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: customDir, withIntermediateDirectories: true)
        let imgAName = "custom-a.png"
        let imgBName = "custom-b.png"
        for (fileName, color) in [(imgAName, NSColor.systemBlue), (imgBName, NSColor.systemRed)] {
            let rep = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 32,
                pixelsHigh: 32,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            color.setFill()
            NSRect(x: 0, y: 0, width: 32, height: 32).fill()
            NSGraphicsContext.restoreGraphicsState()
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try png.write(to: customDir.appendingPathComponent(fileName))
        }

        let provider = SlotIconProvider(dataDirectory: scratch)
        let slots: [Slot] = [
            Slot(action: .file(FileReference(
                path: sampleFile.path,
                displayName: "Notes A",
                isDirectory: false,
                customIcon: .symbol(name: "star.fill", color: .blue)
            ))),
            Slot(action: .file(FileReference(
                path: sampleFile.path,
                displayName: "Notes B",
                isDirectory: false,
                customIcon: .symbol(name: "bolt.fill", color: .orange)
            ))),
            Slot(action: .webURL(WebURLReference(
                urlString: "https://example.com",
                displayName: "Example A",
                customIcon: .symbol(name: "globe", color: .teal)
            ))),
            Slot(action: .webURL(WebURLReference(
                urlString: "https://example.com",
                displayName: "Example B",
                customIcon: .image(fileName: imgAName)
            ))),
            Slot(action: .shortcut(ShortcutReference(
                shortcutName: "Daily Sync",
                customIcon: .symbol(name: "wand.and.stars", color: .purple)
            ))),
            Slot(action: .shortcut(ShortcutReference(
                shortcutName: "Daily Sync",
                customIcon: .image(fileName: imgBName)
            )))
        ]

        provider.prewarm(slots: slots, size: CGSize(width: 64, height: 64), isDark: false)
        provider.prewarmQueue.sync {}

        let expectedSymbolKeys = [
            "custom-sym:star.fill:blue:64:light",
            "custom-sym:bolt.fill:orange:64:light",
            "custom-sym:globe:teal:64:light",
            "custom-sym:wand.and.stars:purple:64:light"
        ]
        for key in expectedSymbolKeys {
            let image = try XCTUnwrap(
                provider.generatedIconCache.object(forKey: key as NSString),
                "Expected prewarmed symbol icon for key \(key)"
            )
            XCTAssertTrue(provider.hasCachedCGImageForTesting(image))
        }

        for fileName in [imgAName, imgBName] {
            let stamp = try XCTUnwrap(SlotIconProvider.fileStamp(
                atPath: customDir.appendingPathComponent(fileName).path,
                checkBundleInfoPlist: false
            ))
            let key = "custom-img:\(fileName):\(stamp.inode):\(stamp.mtimeSec):\(stamp.mtimeNsec):64:light" as NSString
            let image = try XCTUnwrap(
                provider.generatedIconCache.object(forKey: key),
                "Expected prewarmed custom image icon for \(fileName)"
            )
            XCTAssertTrue(provider.hasCachedCGImageForTesting(image))
        }
    }

    func testLauncherWindowPIDSnapshotAvoidsSyncIPCWithinTTLAndExpiresCleanly() {
        let clock = TestClock(100)
        let counter = CounterBox()
        let launcher = Launcher(
            windowPIDsProvider: {
                counter.increment()
                return [4242]
            },
            nowProvider: { clock.get() }
        )

        launcher.prewarmOnScreenWindowPIDs()
        launcher.waitForWindowProbeForTesting()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(counter.count, 1)
        XCTAssertTrue(launcher.hasFreshOnScreenWindowCacheForTesting)

        // Within 2.0s TTL, cached resolution must not invoke windowPIDsProvider again.
        clock.set(101.2)
        let resolved = launcher.resolveOnScreenWindowPIDs(preferCached: true)
        XCTAssertEqual(resolved, [4242])
        XCTAssertEqual(counter.count, 1)

        // Beyond 2.0s TTL, snapshot expires and refreshes.
        clock.set(102.5)
        XCTAssertFalse(launcher.hasFreshOnScreenWindowCacheForTesting)
        _ = launcher.resolveOnScreenWindowPIDs(preferCached: true)
        XCTAssertEqual(counter.count, 2)
    }
}
