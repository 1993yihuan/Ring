import AppKit
import QuartzCore
import XCTest
@testable import RingApp
@testable import RingCore

private final class StubHotKeyRegistrar: HotKeyRegistrar {
    func prepareHotKey(_ combination: HotKeyCombination) throws {}
    func commitPreparedHotKey() {}
    func discardPreparedHotKey() {}
    func unregisterHotKey() {}
    func renewHotKey(_ combination: HotKeyCombination) throws {}
}

private final class StubTapKeySink: TapKeySink {
    var tapKey: TapKey?
    var canSampleKeys: Bool { true }
    func resetSamplingBaseline() {}
}

private final class StubUpdateService: UpdateServicing {
    let quitsAfterInstall = false
    func fetchReleases(ifNoneMatch etag: String?,
                       completion: @escaping @Sendable (Result<UpdateClient.ReleasesFetchResponse, UpdateFailure>) -> Void) {}
    func prepare(_ candidate: UpdateCandidate,
                 progress: @escaping @Sendable (Double) -> Void,
                 completion: @escaping @Sendable (Result<UpdateInstaller.Prepared, UpdateFailure>) -> Void) -> (@Sendable () -> Void)? {
        nil
    }
    func install(_ prepared: UpdateInstaller.Prepared, target: URL) -> Result<Void, UpdateFailure> {
        .success(())
    }
}

@MainActor
final class AppearanceThemeTests: XCTestCase {
    func testAppearanceModeMapsToExpectedNSAppearance() {
        XCTAssertNil(AppearanceMode.system.nsAppearance)
        XCTAssertEqual(AppearanceMode.light.nsAppearance?.name, .aqua)
        XCTAssertEqual(AppearanceMode.dark.nsAppearance?.name, .darkAqua)
    }

    func testNSAppearanceRingIsDarkResolvesAquaAndDarkAqua() {
        let aqua = NSAppearance(named: .aqua)!
        let darkAqua = NSAppearance(named: .darkAqua)!
        XCTAssertFalse(aqua.ringIsDark)
        XCTAssertTrue(darkAqua.ringIsDark)
    }

    func testRingMaterialThemeLightPreservesExactCeramicValuesAndDarkDiffers() {
        let light = RingMaterialTheme.resolved(isDark: false)
        let dark = RingMaterialTheme.resolved(isDark: true)

        XCTAssertFalse(light.isDark)
        XCTAssertTrue(dark.isDark)

        // Light mode ceramic colors must remain exact for zero regression.
        XCTAssertEqual(light.bandTop, NSColor(srgbRed: 0xF6 / 255, green: 0xF2 / 255, blue: 0xEC / 255, alpha: 1))
        XCTAssertEqual(light.bandMid, NSColor(srgbRed: 0xEE / 255, green: 0xE9 / 255, blue: 0xE1 / 255, alpha: 1))
        XCTAssertEqual(light.bandBottom, NSColor(srgbRed: 0xE3 / 255, green: 0xDD / 255, blue: 0xD4 / 255, alpha: 1))
        XCTAssertEqual(light.bezel, NSColor(srgbRed: 0xC9 / 255, green: 0xC3 / 255, blue: 0xB9 / 255, alpha: 1))

        // Dark mode provides a distinct deep charcoal ceramic plate with softer highlights.
        XCTAssertNotEqual(light.bandMid, dark.bandMid)
        XCTAssertLessThan(dark.outerHighlight.alphaComponent, light.outerHighlight.alphaComponent)
        XCTAssertGreaterThan(dark.farShadow.opacity, light.farShadow.opacity)
    }

    func testHTMLSpecsDynamicNSColorsResolveForAquaAndDarkAqua() {
        let aqua = NSAppearance(named: .aqua)!
        let darkAqua = NSAppearance(named: .darkAqua)!

        var lightBG: NSColor?
        var darkBG: NSColor?
        aqua.performAsCurrentDrawingAppearance {
            lightBG = HTMLSpecs.windowBackgroundNS.usingColorSpace(.sRGB)
        }
        darkAqua.performAsCurrentDrawingAppearance {
            darkBG = HTMLSpecs.windowBackgroundNS.usingColorSpace(.sRGB)
        }

        XCTAssertNotNil(lightBG)
        XCTAssertNotNil(darkBG)
        XCTAssertNotEqual(lightBG, darkBG)
        XCTAssertGreaterThan(lightBG!.brightnessComponent, 0.9)
        XCTAssertLessThan(darkBG!.brightnessComponent, 0.2)
    }

    func testSettingsModelPersistsAppearanceModeAndFiresOnConfigChange() throws {
        let tempDir = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SlotStore(directory: tempDir)
        let model = SettingsModel(config: .empty(), store: store)
        XCTAssertEqual(model.appearanceMode, .system)

        var receivedModes: [AppearanceMode] = []
        model.onConfigChange = { receivedModes.append($0.appearanceMode) }

        model.setAppearanceMode(.dark)
        XCTAssertEqual(model.appearanceMode, .dark)
        XCTAssertEqual(receivedModes, [.dark])
        XCTAssertEqual(try store.load().appearanceMode, .dark)

        model.setAppearanceMode(.light)
        XCTAssertEqual(model.appearanceMode, .light)
        XCTAssertEqual(receivedModes, [.dark, .light])
        XCTAssertEqual(try store.load().appearanceMode, .light)
    }

    func testFolderIconRendersDistinctLightAndDarkBitmaps() throws {
        let tempDir = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let provider = SlotIconProvider(dataDirectory: tempDir)
        let folder = SlotFolder(name: "Empty", items: [])

        let lightIcon = provider.icon(for: folder, size: CGSize(width: 64, height: 64), isDark: false)
        let darkIcon = provider.icon(for: folder, size: CGSize(width: 64, height: 64), isDark: true)

        XCTAssertFalse(lightIcon === darkIcon)

        let lightData = try XCTUnwrap(lightIcon.tiffRepresentation)
        let darkData = try XCTUnwrap(darkIcon.tiffRepresentation)
        XCTAssertNotEqual(lightData, darkData)
    }

    func testSettingsWindowDoesNotHardcodeLightAppearanceOverride() throws {
        let tempDir = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SlotStore(directory: tempDir)
        let trigger = TriggerController(
            store: TriggerStore(directory: tempDir),
            registrar: StubHotKeyRegistrar(),
            sink: StubTapKeySink()
        )
        let model = SettingsModel(config: .empty(), store: store)
        let root = SettingsRootView(model: model, trigger: trigger, version: "0.5.4")
        let window = root.makeWindow()
        XCTAssertNil(window.appearance)
    }

    func testUpdatePromptWindowDoesNotHardcodeLightAppearanceOverride() {
        let updateModel = UpdateModel(service: StubUpdateService())
        let controller = UpdatePromptWindowController(
            updateModel: updateModel,
            onRemindLater: { _ in },
            onSkipVersion: { _ in }
        )
        let candidate = UpdateCandidate(
            version: SemanticVersion(major: 0, minor: 5, patch: 5),
            notes: "测试更新说明",
            asset: ReleaseAssetInfo(
                name: "Ring-0.5.5-arm64.dmg",
                size: 1024,
                digest: "sha256:0000000000000000000000000000000000000000000000000000000000000000",
                browserDownloadURL: "https://example.invalid/Ring.dmg"
            ),
            digest: "sha256:0000000000000000000000000000000000000000000000000000000000000000"
        )
        let rootView = UpdatePromptView(
            update: updateModel,
            candidate: candidate,
            onRemindLater: {},
            onSkipVersion: {}
        )
        let window = controller.makeWindow(rootView: rootView)
        XCTAssertNil(window.appearance)
    }

    func testRingMaterialViewUpdatesWashAndPlateTintOnAppearanceChange() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let geometry = try XCTUnwrap(RingLayout.geometry(
            slotCount: 6,
            mouse: CGPoint(x: 720, y: 450),
            screens: [screen],
            visibleFrames: [screen]
        ))

        let view = RingMaterialView(frame: CGRect(origin: .zero, size: geometry.panelFrame.size))
        view.appearance = NSAppearance(named: .aqua)
        view.prepare(geometry: geometry)
        let lightWash = view.washLayer.fillColor

        view.appearance = NSAppearance(named: .darkAqua)
        view.prepare(geometry: geometry)
        let darkWash = view.washLayer.fillColor

        XCTAssertNotNil(lightWash)
        XCTAssertNotNil(darkWash)
        XCTAssertNotEqual(lightWash, darkWash)
        XCTAssertEqual(darkWash, RingMaterialTheme.dark.washFill.cgColor)
    }

    func testAppCoordinatorResolvesEffectiveRingIsDarkForAllAppearanceModes() {
        let coordinator = AppCoordinator()

        var lightConfig = LauncherConfiguration.empty()
        lightConfig.appearanceMode = .light
        coordinator.session.update(config: lightConfig)
        XCTAssertFalse(coordinator.effectiveRingIsDark)

        var darkConfig = LauncherConfiguration.empty()
        darkConfig.appearanceMode = .dark
        coordinator.session.update(config: darkConfig)
        XCTAssertTrue(coordinator.effectiveRingIsDark)

        var systemConfig = LauncherConfiguration.empty()
        systemConfig.appearanceMode = .system
        coordinator.session.update(config: systemConfig)
        XCTAssertEqual(coordinator.effectiveRingIsDark, SystemAppearance.currentIsDark())
    }
}
