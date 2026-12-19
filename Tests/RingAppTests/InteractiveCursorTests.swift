import AppKit
import SwiftUI
import XCTest
@testable import RingApp
@testable import RingCore

@MainActor
final class InteractiveCursorTests: XCTestCase {
    private final class NoopHotKeyRegistrar: HotKeyRegistrar {
        func prepareHotKey(_ combination: HotKeyCombination) throws {}
        func commitPreparedHotKey() {}
        func discardPreparedHotKey() {}
        func unregisterHotKey() {}
        func renewHotKey(_ combination: HotKeyCombination) throws {}
    }

    private final class NoopTapKeySink: TapKeySink {
        var tapKey: TapKey?
        var canSampleKeys: Bool { true }
        func resetSamplingBaseline() {}
    }

    private final class ToggleState: ObservableObject {
        @Published var isDisabled: Bool = false
        @Published var tapCount: Int = 0
    }

    private struct CursorButtonFixture: View {
        @ObservedObject var state: ToggleState

        var body: some View {
            HStack(spacing: 20) {
                Button("Enabled") {
                    state.tapCount += 1
                }
                .buttonStyle(.plain)
                .frame(width: 100, height: 32)
                .pointingHandCursor()
                .accessibilityLabel("Enabled")

                Button("Toggleable") {
                    state.tapCount += 1
                }
                .buttonStyle(.plain)
                .frame(width: 100, height: 32)
                .pointingHandCursor()
                .disabled(state.isDisabled)
            }
            .padding(20)
            .frame(width: 260, height: 72)
        }
    }

    private struct FolderRowFixture: View {
        @State var items: [FolderItem]
        @State var draggedItemID: UUID?
        @State var dragStartIndex: Int?
        @State var dragTranslationY: CGFloat = 0
        @State var hoveredItemID: UUID?
        let iconProvider: SlotIconProvider

        var body: some View {
            FolderItemRowView(
                item: items[0],
                folderItems: $items,
                iconProvider: iconProvider,
                isDark: false,
                isEditing: false,
                draggedItemID: $draggedItemID,
                dragStartIndex: $dragStartIndex,
                dragTranslationY: $dragTranslationY,
                hoveredItemID: $hoveredItemID,
                coordinateSpaceName: "TestSpace",
                rowHeight: 34,
                rowStride: 38,
                onEdit: {},
                onDelete: {},
                onResetDrag: {}
            )
            .frame(width: 380, height: 34)
        }
    }

    func testInteractiveCursorNSViewHitTestIsTransparentAndHandlesStateAndWindowRemoval() throws {
        let window = makeWindow(size: NSSize(width: 300, height: 200))
        let contentView = try XCTUnwrap(window.contentView)

        let cursorView = InteractiveCursorNSView(frame: NSRect(x: 40, y: 40, width: 120, height: 40))
        contentView.addSubview(cursorView)

        XCTAssertNil(cursorView.hitTest(NSPoint(x: 60, y: 20)))
        XCTAssertFalse(cursorView.isAccessibilityElement())

        let centerInWindow = NSPoint(x: 100, y: 60)
        XCTAssertTrue(InteractiveCursorCoordinator.topCursorProvider(in: window, at: centerInWindow) === cursorView)
        XCTAssertTrue(cursorView.activeCursorForHost === NSCursor.pointingHand)
        XCTAssertEqual(InteractiveCursorCoordinator.effectiveCursorRect(for: cursorView), cursorView.bounds)

        // Switching cursor kinds updates active cursor immediately.
        cursorView.update(kind: .openHand, isEnabled: true)
        XCTAssertTrue(cursorView.activeCursorForHost === NSCursor.openHand)
        cursorView.update(kind: .closedHand, isEnabled: true)
        XCTAssertTrue(cursorView.activeCursorForHost === NSCursor.closedHand)

        // Disabling removes cursor rect responsibility and reconciles to arrow.
        cursorView.update(kind: .closedHand, isEnabled: false)
        XCTAssertNil(cursorView.activeCursorForHost)
        XCTAssertNil(InteractiveCursorCoordinator.topCursorProvider(in: window, at: centerInWindow))
        XCTAssertTrue(InteractiveCursorCoordinator.reconcileCursor(in: window, atWindowPoint: centerInWindow) === NSCursor.arrow)

        // Re-enabling then removing from window cleans up cleanly.
        cursorView.update(kind: .pointingHand, isEnabled: true)
        XCTAssertTrue(InteractiveCursorCoordinator.topCursorProvider(in: window, at: centerInWindow) === cursorView)
        cursorView.removeFromSuperview()
        XCTAssertNil(cursorView.window)
        XCTAssertNil(InteractiveCursorCoordinator.topCursorProvider(in: window, at: centerInWindow))
        XCTAssertTrue(InteractiveCursorCoordinator.reconcileCursor(in: window, atWindowPoint: centerInWindow) === NSCursor.arrow)
    }

    func testSwiftUIInteractiveCursorRespectsDynamicDisabledStateWithoutBlockingInteraction() throws {
        let state = ToggleState()
        let window = makeWindow(size: NSSize(width: 260, height: 72))
        let hostingView = NSHostingView(rootView: CursorButtonFixture(state: state))
        hostingView.frame = NSRect(x: 0, y: 0, width: 260, height: 72)
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()

        let cursorViews = collectViews(ofType: InteractiveCursorNSView.self, in: hostingView)
            .sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
        XCTAssertEqual(cursorViews.count, 2)

        let firstCenter = windowCenter(of: cursorViews[0])
        let secondCenter = windowCenter(of: cursorViews[1])

        XCTAssertTrue(InteractiveCursorCoordinator.topCursorProvider(in: window, at: firstCenter) === cursorViews[0])
        XCTAssertTrue(InteractiveCursorCoordinator.topCursorProvider(in: window, at: secondCenter) === cursorViews[1])
        XCTAssertTrue(cursorViews[1].activeCursorForHost === NSCursor.pointingHand)

        // Transparent cursor overlay must not intercept hit-testing or block underlying controls.
        XCTAssertNil(cursorViews[0].hitTest(NSPoint(x: cursorViews[0].bounds.midX, y: cursorViews[0].bounds.midY)))
        XCTAssertTrue(hostingView.hitTest(firstCenter) === hostingView)

        let controlContainer = NSView(frame: NSRect(x: 0, y: 0, width: 140, height: 40))
        let underlyingButton = NSButton(title: "Tap", target: nil, action: nil)
        underlyingButton.frame = NSRect(x: 10, y: 5, width: 120, height: 30)
        let overlayCursor = InteractiveCursorNSView(frame: underlyingButton.frame)
        controlContainer.addSubview(underlyingButton)
        controlContainer.addSubview(overlayCursor)
        XCTAssertTrue(controlContainer.hitTest(NSPoint(x: 70, y: 20)) === underlyingButton)

        // Dynamically disabling the second button switches its cursor off while keeping the first active.
        state.isDisabled = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hostingView.layoutSubtreeIfNeeded()

        XCTAssertTrue(InteractiveCursorCoordinator.topCursorProvider(in: window, at: firstCenter) === cursorViews[0])
        XCTAssertNil(cursorViews[1].activeCursorForHost)
        XCTAssertNil(InteractiveCursorCoordinator.topCursorProvider(in: window, at: secondCenter))
        XCTAssertTrue(InteractiveCursorCoordinator.reconcileCursor(in: window, atWindowPoint: secondCenter) === NSCursor.arrow)
    }

    func testFolderItemRowViewResolvesGrabHandOnRowAndPointingHandOnEditDeleteButtons() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let iconProvider = SlotIconProvider(dataDirectory: scratch)

        let webItem = FolderItem(action: .webURL(WebURLReference(urlString: "https://example.com", displayName: "Example")))
        let actionItem = FolderItem(action: .systemAction(.lockScreen))

        // 1. Two items (canReorder == true): row is openHand, Edit & Delete buttons are pointingHand.
        let window = makeWindow(size: NSSize(width: 400, height: 60))
        let reorderableHosting = NSHostingView(
            rootView: FolderRowFixture(items: [webItem, actionItem], draggedItemID: nil, iconProvider: iconProvider)
        )
        reorderableHosting.frame = NSRect(x: 0, y: 0, width: 400, height: 60)
        window.contentView = reorderableHosting
        reorderableHosting.layoutSubtreeIfNeeded()

        let cursorViews = collectViews(ofType: InteractiveCursorNSView.self, in: reorderableHosting)
        let rowViews = cursorViews.filter { $0.cursorKind == .openHand }
        let buttonViews = cursorViews.filter { $0.cursorKind == .pointingHand }
            .sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }

        XCTAssertEqual(rowViews.count, 1)
        XCTAssertEqual(buttonViews.count, 2)

        let rowView = rowViews[0]
        let editButtonView = buttonViews[0]
        let deleteButtonView = buttonViews[1]

        // Left side of row (away from buttons) resolves to openHand.
        let rowRect = rowView.convert(rowView.bounds, to: nil)
        let rowLeftPoint = NSPoint(x: rowRect.minX + 24, y: rowRect.midY)
        XCTAssertTrue(InteractiveCursorCoordinator.topCursorProvider(in: window, at: rowLeftPoint)?.activeCursorForHost === NSCursor.openHand)

        // Over Edit and Delete buttons, pointingHand must win over the row background openHand.
        let editPoint = windowCenter(of: editButtonView)
        let deletePoint = windowCenter(of: deleteButtonView)
        XCTAssertTrue(InteractiveCursorCoordinator.topCursorProvider(in: window, at: editPoint) === editButtonView)
        XCTAssertTrue(InteractiveCursorCoordinator.topCursorProvider(in: window, at: deletePoint) === deleteButtonView)
        XCTAssertTrue(InteractiveCursorCoordinator.reconcileCursor(in: window, atWindowPoint: editPoint) === NSCursor.pointingHand)

        // Even if AppKit sends cursorUpdate to rowView while pointer is over Edit button, it must not clobber pointingHand.
        let eventAtEdit = try XCTUnwrap(NSEvent.enterExitEvent(
            with: .cursorUpdate,
            location: editPoint,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            trackingNumber: 0,
            userData: nil
        ))
        XCTAssertTrue(InteractiveCursorCoordinator.handleCursorUpdate(with: eventAtEdit, for: rowView))

        // 2. Actively dragging: row becomes closedHand and buttons yield to closedHand.
        let draggingHosting = NSHostingView(
            rootView: FolderRowFixture(items: [webItem, actionItem], draggedItemID: webItem.id, iconProvider: iconProvider)
        )
        draggingHosting.frame = NSRect(x: 0, y: 0, width: 400, height: 60)
        window.contentView = draggingHosting
        draggingHosting.layoutSubtreeIfNeeded()

        let draggingProviders = collectViews(ofType: InteractiveCursorNSView.self, in: draggingHosting)
        let closedHandView = try XCTUnwrap(draggingProviders.first { $0.cursorKind == .closedHand })
        let closedPoint = windowCenter(of: closedHandView)
        XCTAssertTrue(InteractiveCursorCoordinator.topCursorProvider(in: window, at: closedPoint)?.activeCursorForHost === NSCursor.closedHand)
        XCTAssertTrue(draggingProviders.filter { $0.cursorKind == .pointingHand }.allSatisfy { $0.activeCursorForHost == nil })

        // 3. Single item (canReorder == false): row has no cursor (arrow), Delete button keeps pointingHand.
        let singleHosting = NSHostingView(
            rootView: FolderRowFixture(items: [webItem], draggedItemID: nil, iconProvider: iconProvider)
        )
        singleHosting.frame = NSRect(x: 0, y: 0, width: 400, height: 60)
        window.contentView = singleHosting
        singleHosting.layoutSubtreeIfNeeded()

        let singleViews = collectViews(ofType: InteractiveCursorNSView.self, in: singleHosting)
        let singleRowView = try XCTUnwrap(singleViews.first { $0.cursorKind == .openHand })
        XCTAssertNil(singleRowView.activeCursorForHost)
        let singleRowRect = singleRowView.convert(singleRowView.bounds, to: nil)
        XCTAssertNil(InteractiveCursorCoordinator.topCursorProvider(
            in: window,
            at: NSPoint(x: singleRowRect.minX + 24, y: singleRowRect.midY)
        ))
        let singleButtons = singleViews.filter { $0.cursorKind == .pointingHand }
        XCTAssertEqual(singleButtons.count, 2)
        XCTAssertTrue(singleButtons.allSatisfy { $0.activeCursorForHost === NSCursor.pointingHand })
    }

    func testSnappingSliderRespectsIsEnabledAndReconcilePreservesTextFieldIBeam() throws {
        let window = makeWindow(size: NSSize(width: 360, height: 160))
        let root = try XCTUnwrap(window.contentView)

        let slider = SnappingSlider(frame: NSRect(x: 20, y: 90, width: 200, height: 24))
        slider.minValue = 0
        slider.maxValue = 2000
        slider.doubleValue = 200
        root.addSubview(slider)

        let textField = NSTextField(frame: NSRect(x: 20, y: 20, width: 200, height: 26))
        textField.isEditable = true
        root.addSubview(textField)

        let sliderCenter = windowCenter(of: slider)
        XCTAssertTrue(slider.activeCursorForHost === NSCursor.pointingHand)
        XCTAssertTrue(InteractiveCursorCoordinator.topCursorProvider(in: window, at: sliderCenter) === slider)
        XCTAssertTrue(InteractiveCursorCoordinator.reconcileCursor(in: window, atWindowPoint: sliderCenter) === NSCursor.pointingHand)

        slider.isEnabled = false
        XCTAssertNil(slider.activeCursorForHost)
        XCTAssertNil(InteractiveCursorCoordinator.topCursorProvider(in: window, at: sliderCenter))
        XCTAssertTrue(InteractiveCursorCoordinator.reconcileCursor(in: window, atWindowPoint: sliderCenter) === NSCursor.arrow)

        // Exiting onto an editable NSTextField must return nil (never override I-Beam with arrow).
        let textFieldCenter = windowCenter(of: textField)
        XCTAssertNil(InteractiveCursorCoordinator.reconcileCursor(in: window, atWindowPoint: textFieldCenter))
    }

    func testSharedSettingsComponentsAndUpdatePromptMountExpectedCursorProviders() {
        let window = makeWindow(size: NSSize(width: 560, height: 480))

        let segmented = SettingsSegmentedControl(
            options: AppearanceMode.allCases,
            selection: .system,
            itemWidth: 64,
            trackWidth: 196,
            label: { $0.displayName },
            accessibilityLabel: { $0.displayName },
            onSelect: { _ in }
        )
        let segmentedHost = NSHostingView(rootView: segmented)
        segmentedHost.frame = NSRect(x: 0, y: 0, width: 220, height: 44)
        window.contentView = segmentedHost
        segmentedHost.layoutSubtreeIfNeeded()
        let segmentedCursors = collectViews(ofType: InteractiveCursorNSView.self, in: segmentedHost)
        XCTAssertEqual(segmentedCursors.count, AppearanceMode.allCases.count)
        XCTAssertTrue(segmentedCursors.allSatisfy { $0.activeCursorForHost === NSCursor.pointingHand })

        let toggleEnabledHost = NSHostingView(
            rootView: SettingsToggleRow(title: "A", subtitle: "B", isOn: .constant(true), isDisabled: false)
        )
        toggleEnabledHost.frame = NSRect(x: 0, y: 0, width: 400, height: 60)
        window.contentView = toggleEnabledHost
        toggleEnabledHost.layoutSubtreeIfNeeded()
        let enabledToggleCursors = collectViews(ofType: InteractiveCursorNSView.self, in: toggleEnabledHost)
        XCTAssertEqual(enabledToggleCursors.count, 1)
        XCTAssertTrue(enabledToggleCursors[0].activeCursorForHost === NSCursor.pointingHand)

        let toggleDisabledHost = NSHostingView(
            rootView: SettingsToggleRow(title: "A", subtitle: "B", isOn: .constant(true), isDisabled: true)
        )
        toggleDisabledHost.frame = NSRect(x: 0, y: 0, width: 400, height: 60)
        window.contentView = toggleDisabledHost
        toggleDisabledHost.layoutSubtreeIfNeeded()
        let disabledToggleCursors = collectViews(ofType: InteractiveCursorNSView.self, in: toggleDisabledHost)
        XCTAssertEqual(disabledToggleCursors.count, 1)
        XCTAssertNil(disabledToggleCursors[0].activeCursorForHost)

        let candidate = UpdateCandidate(
            version: SemanticVersion(major: 0, minor: 6, patch: 8),
            notes: "Bug fixes",
            asset: ReleaseAssetInfo(
                name: "Ring.zip",
                size: 1024,
                digest: "sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
                browserDownloadURL: "https://example.com/Ring.zip"
            ),
            digest: "sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
        )
        let promptHost = NSHostingView(
            rootView: UpdatePromptView(update: UpdateModel(), candidate: candidate, onRemindLater: {}, onSkipVersion: {})
        )
        promptHost.frame = NSRect(x: 0, y: 0, width: 430, height: 340)
        window.contentView = promptHost
        promptHost.layoutSubtreeIfNeeded()
        let promptCursors = collectViews(ofType: InteractiveCursorNSView.self, in: promptHost)
        XCTAssertEqual(promptCursors.count, 3)
        XCTAssertTrue(promptCursors.allSatisfy { $0.activeCursorForHost === NSCursor.pointingHand })
    }

    func testSlotRingPreviewCenterHubDisablesCursorDuringAnimationAndKeepsSidebarHostingViews() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let iconProvider = SlotIconProvider(dataDirectory: scratch)
        let slots = [
            Slot(action: .systemAction(.lockScreen)),
            Slot(),
            Slot()
        ]

        let window = makeWindow(size: NSSize(width: 420, height: 420))
        let idleHost = NSHostingView(
            rootView: SlotRingPreview(
                slots: slots,
                iconProvider: iconProvider,
                selectedSlotIndex: .constant(0),
                isPreviewAnimating: false
            )
        )
        idleHost.frame = NSRect(x: 0, y: 0, width: 420, height: 420)
        window.contentView = idleHost
        idleHost.layoutSubtreeIfNeeded()
        let idleHubCursors = collectViews(ofType: InteractiveCursorNSView.self, in: idleHost)
        XCTAssertEqual(idleHubCursors.count, 2)
        XCTAssertTrue(idleHubCursors.allSatisfy { $0.activeCursorForHost === NSCursor.pointingHand })

        let animatingHost = NSHostingView(
            rootView: SlotRingPreview(
                slots: slots,
                iconProvider: iconProvider,
                selectedSlotIndex: .constant(0),
                isPreviewAnimating: true
            )
        )
        animatingHost.frame = NSRect(x: 0, y: 0, width: 420, height: 420)
        window.contentView = animatingHost
        animatingHost.layoutSubtreeIfNeeded()
        let animatingHubCursors = collectViews(ofType: InteractiveCursorNSView.self, in: animatingHost)
        XCTAssertEqual(animatingHubCursors.count, 2)
        XCTAssertTrue(animatingHubCursors.allSatisfy { $0.activeCursorForHost == nil })

        // Regression check: SidebarPointingHandHostingView & RingPreviewHostView remain intact in SettingsRootView.
        let store = SlotStore(directory: scratch)
        let settingsModel = SettingsModel(config: .empty(), store: store, iconProvider: iconProvider)
        let trigger = TriggerController(
            store: TriggerStore(directory: scratch),
            registrar: NoopHotKeyRegistrar(),
            sink: NoopTapKeySink()
        )
        let rootHost = NSHostingView(
            rootView: SettingsRootView(model: settingsModel, trigger: trigger, initialSelection: .ring, version: "0.6.8")
        )
        rootHost.frame = NSRect(x: 0, y: 0, width: 880, height: 600)
        let rootWindow = makeWindow(size: NSSize(width: 880, height: 600))
        rootWindow.contentView = rootHost
        rootHost.layoutSubtreeIfNeeded()

        XCTAssertGreaterThanOrEqual(collectViews(ofType: RingPreviewHostView.self, in: rootHost).count, 1)
        XCTAssertGreaterThanOrEqual(collectViews(ofType: SnappingSlider.self, in: rootHost).count, 1)
        XCTAssertTrue(containsSidebarHostingView(in: rootHost))

        // TriggersSettingsPage: 2 choice rows + 1 record button + 1 reset button; pressing Record disables choice rows & reset.
        let triggersHost = NSHostingView(rootView: TriggersSettingsPage(trigger: trigger))
        triggersHost.frame = NSRect(x: 0, y: 0, width: 560, height: 480)
        let triggersWindow = makeWindow(size: NSSize(width: 560, height: 480))
        triggersWindow.contentView = triggersHost
        triggersHost.layoutSubtreeIfNeeded()

        let triggersCursorsBefore = collectViews(ofType: InteractiveCursorNSView.self, in: triggersHost)
        XCTAssertEqual(triggersCursorsBefore.count, 4)
        XCTAssertTrue(triggersCursorsBefore.allSatisfy { $0.activeCursorForHost === NSCursor.pointingHand })
    }

    private func containsSidebarHostingView(in root: NSView) -> Bool {
        if String(describing: type(of: root)).contains("SidebarPointingHandHostingView") {
            return true
        }
        return root.subviews.contains { containsSidebarHostingView(in: $0) }
    }

    private func makeWindow(size: NSSize) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        return window
    }

    private func windowCenter(of view: NSView) -> NSPoint {
        let rect = view.convert(view.bounds, to: nil)
        return NSPoint(x: rect.midX, y: rect.midY)
    }

    private func collectViews<T: NSView>(ofType type: T.Type, in root: NSView) -> [T] {
        var result: [T] = []
        if let matched = root as? T {
            result.append(matched)
        }
        for subview in root.subviews {
            result.append(contentsOf: collectViews(ofType: type, in: subview))
        }
        return result
    }
}
