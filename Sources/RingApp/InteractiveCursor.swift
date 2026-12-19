import AppKit
import SwiftUI

/// 支持的交互悬停光标类型。
enum InteractiveCursorKind: Equatable, Sendable {
    case pointingHand
    case openHand
    case closedHand

    @MainActor
    var nsCursor: NSCursor {
        switch self {
        case .pointingHand: return .pointingHand
        case .openHand: return .openHand
        case .closedHand: return .closedHand
        }
    }
}

/// 光标宿主视图的挂载层级：默认 `.overlay` 位于控件之上，父容器需让出子按钮时可用 `.background`。
enum InteractiveCursorPlacement: Equatable, Sendable {
    case overlay
    case background
}

extension View {
    /// 为可交互控件挂载轻量级 AppKit cursor rect 光标反馈。
    /// 注意：内部读取 `@Environment(\.isEnabled)`；若同时使用 `.disabled(...)`，请将本修饰符放在 `.disabled(...)` 内侧或显式传入 `enabled`。
    func interactiveCursor(
        _ kind: InteractiveCursorKind = .pointingHand,
        enabled: Bool = true,
        placement: InteractiveCursorPlacement = .overlay
    ) -> some View {
        modifier(InteractiveCursorModifier(kind: kind, enabled: enabled, placement: placement))
    }

    /// 为按钮、开关等可点击控件挂载手指光标（`.pointingHand`）。
    func pointingHandCursor(
        enabled: Bool = true,
        placement: InteractiveCursorPlacement = .overlay
    ) -> some View {
        interactiveCursor(.pointingHand, enabled: enabled, placement: placement)
    }
}

private struct InteractiveCursorModifier: ViewModifier {
    let kind: InteractiveCursorKind
    let enabled: Bool
    let placement: InteractiveCursorPlacement

    @Environment(\.isEnabled) private var environmentIsEnabled

    private var effectiveEnabled: Bool {
        enabled && environmentIsEnabled
    }

    func body(content: Content) -> some View {
        switch placement {
        case .overlay:
            content.overlay(cursorOverlay)
        case .background:
            content.background(cursorOverlay)
        }
    }

    private var cursorOverlay: some View {
        InteractiveCursorRepresentable(kind: kind, isEnabled: effectiveEnabled)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct InteractiveCursorRepresentable: NSViewRepresentable {
    let kind: InteractiveCursorKind
    let isEnabled: Bool

    func makeNSView(context: Context) -> InteractiveCursorNSView {
        let view = InteractiveCursorNSView(frame: .zero)
        view.update(kind: kind, isEnabled: isEnabled)
        return view
    }

    func updateNSView(_ nsView: InteractiveCursorNSView, context: Context) {
        nsView.update(kind: kind, isEnabled: isEnabled)
    }
}

@MainActor
protocol InteractiveCursorProviding: AnyObject {
    var activeCursorForHost: NSCursor? { get }
}

/// 统一管理 `InteractiveCursorNSView` 与原生 AppKit 控件（如 `SnappingSlider`）的 cursor rect、
/// 追踪区域以及悬停原地状态切换时的即时光标协调，防止外层 `NSHostingView` 覆写或关闭弹窗后残留。
@MainActor
enum InteractiveCursorCoordinator {
    static func effectiveCursorRect(for view: NSView) -> NSRect? {
        guard !view.bounds.isEmpty, !view.isHiddenOrHasHiddenAncestor else { return nil }
        if view.window?.isVisible == true {
            let visible = view.bounds.intersection(view.visibleRect)
            return (!visible.isNull && !visible.isEmpty) ? visible : nil
        }
        return view.bounds
    }

    static func resetCursorRects(for view: NSView & InteractiveCursorProviding) {
        view.discardCursorRects()
        guard let cursor = view.activeCursorForHost,
              let rect = effectiveCursorRect(for: view) else {
            return
        }
        view.addCursorRect(rect, cursor: cursor)
    }

    static func updateTrackingArea(
        for view: NSView & InteractiveCursorProviding,
        storage: inout NSTrackingArea?
    ) {
        if let existing = storage {
            view.removeTrackingArea(existing)
            storage = nil
        }
        guard view.activeCursorForHost != nil else { return }
        let area = NSTrackingArea(
            rect: view.bounds,
            options: [.cursorUpdate, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: view,
            userInfo: nil
        )
        view.addTrackingArea(area)
        storage = area
    }

    static func handleCursorUpdate(
        with event: NSEvent,
        for view: NSView & InteractiveCursorProviding
    ) -> Bool {
        guard let window = view.window else { return false }
        if let top = topCursorProvider(in: window, at: event.locationInWindow),
           let cursor = top.activeCursorForHost {
            cursor.set()
            return true
        }
        if let cursor = view.activeCursorForHost {
            cursor.set()
            return true
        }
        return false
    }

    static func handleMouseEntered(
        with event: NSEvent,
        for view: NSView & InteractiveCursorProviding,
        isPointerTrackedInside: inout Bool
    ) {
        isPointerTrackedInside = true
        reconcileCursor(in: view.window, atWindowPoint: event.locationInWindow)
    }

    static func handleMouseExited(
        with event: NSEvent,
        for view: NSView & InteractiveCursorProviding,
        isPointerTrackedInside: inout Bool
    ) {
        isPointerTrackedInside = false
        reconcileCursor(
            in: view.window,
            atWindowPoint: event.locationInWindow,
            excluding: view
        )
    }

    static func handleStateChange(
        for view: NSView & InteractiveCursorProviding,
        trackingArea: inout NSTrackingArea?,
        isPointerTrackedInside: inout Bool
    ) {
        let isEnabledNow = (view.activeCursorForHost != nil)
        view.window?.invalidateCursorRects(for: view)
        updateTrackingArea(for: view, storage: &trackingArea)

        if let window = view.window,
           isPointerTrackedInside || isPointerInside(view, in: window) {
            reconcileCursor(in: window, excluding: isEnabledNow ? nil : view)
            if !isEnabledNow {
                isPointerTrackedInside = false
            }
        }
    }

    static func handleViewWillMove(
        toWindow newWindow: NSWindow?,
        for view: NSView & InteractiveCursorProviding,
        isPointerTrackedInside: inout Bool
    ) {
        guard newWindow == nil, let departingWindow = view.window else { return }
        let wasInside = isPointerTrackedInside || isPointerInside(view, in: departingWindow)
        let wasEnabled = (view.activeCursorForHost != nil)
        isPointerTrackedInside = false
        departingWindow.invalidateCursorRects(for: view)
        if wasEnabled, wasInside {
            if departingWindow.isVisible {
                reconcileCursor(in: departingWindow, excluding: view)
            } else {
                NSCursor.arrow.set()
                if let parent = departingWindow.sheetParent, parent.isVisible {
                    reconcileCursor(in: parent)
                }
            }
        }
    }

    static func handleViewDidMoveToWindow(
        for view: NSView & InteractiveCursorProviding,
        trackingArea: inout NSTrackingArea?,
        isPointerTrackedInside: inout Bool
    ) {
        view.window?.invalidateCursorRects(for: view)
        updateTrackingArea(for: view, storage: &trackingArea)
        if let window = view.window,
           view.activeCursorForHost != nil,
           isPointerInside(view, in: window) {
            isPointerTrackedInside = true
            reconcileCursor(in: window)
        }
    }

    static func handleGeometryChange(
        for view: NSView & InteractiveCursorProviding,
        isPointerTrackedInside: inout Bool
    ) {
        view.window?.invalidateCursorRects(for: view)
        guard let window = view.window else { return }
        let insideNow = isPointerInside(view, in: window)
        if insideNow || isPointerTrackedInside {
            isPointerTrackedInside = insideNow && (view.activeCursorForHost != nil)
            reconcileCursor(in: window)
        }
    }

    static func isPointerInside(_ view: NSView, in window: NSWindow) -> Bool {
        let windowPoint = window.mouseLocationOutsideOfEventStream
        return isPoint(windowPoint, inside: view)
    }

    static func isPoint(_ windowPoint: NSPoint, inside view: NSView) -> Bool {
        guard !view.isHiddenOrHasHiddenAncestor else { return false }
        let localPoint = view.convert(windowPoint, from: nil)
        if let rect = effectiveCursorRect(for: view) {
            return rect.contains(localPoint)
        }
        return false
    }

    @discardableResult
    static func reconcileCursor(
        in window: NSWindow?,
        atWindowPoint explicitWindowPoint: NSPoint? = nil,
        excluding excludedView: NSView? = nil
    ) -> NSCursor? {
        guard let window, window.attachedSheet == nil else { return nil }

        let windowPoint = explicitWindowPoint ?? window.mouseLocationOutsideOfEventStream
        if let top = topCursorProvider(in: window, at: windowPoint, excluding: excludedView),
           let cursor = top.activeCursorForHost {
            cursor.set()
            return cursor
        }

        // 指针停留在文本输入框（I-Beam）上时绝不覆写为箭头。
        if let contentView = window.contentView,
           let hit = contentView.hitTest(windowPoint),
           hit is NSTextView || hit is NSTextField {
            return nil
        }

        NSCursor.arrow.set()
        return .arrow
    }

    static func topCursorProvider(
        in window: NSWindow,
        at windowPoint: NSPoint,
        excluding excludedView: NSView? = nil
    ) -> (NSView & InteractiveCursorProviding)? {
        guard let root = window.contentView else { return nil }
        return findTopCursorProvider(in: root, windowPoint: windowPoint, excluding: excludedView)
    }

    private static func findTopCursorProvider(
        in view: NSView,
        windowPoint: NSPoint,
        excluding excludedView: NSView?
    ) -> (NSView & InteractiveCursorProviding)? {
        if view === excludedView || view.isHidden || view.alphaValue <= 0.01 {
            return nil
        }
        for subview in view.subviews.reversed() {
            if let match = findTopCursorProvider(in: subview, windowPoint: windowPoint, excluding: excludedView) {
                return match
            }
        }
        if let provider = view as? (NSView & InteractiveCursorProviding),
           provider.activeCursorForHost != nil,
           isPoint(windowPoint, inside: view) {
            return provider
        }
        return nil
    }
}

/// 轻量透明的 AppKit 光标视图：`hitTest(_:)` 恒返回 `nil`，仅负责 cursor rect 与即时光标同步。
final class InteractiveCursorNSView: NSView, InteractiveCursorProviding {
    private(set) var cursorKind: InteractiveCursorKind = .pointingHand
    private(set) var isCursorEnabled: Bool = true
    private var trackingArea: NSTrackingArea?
    private var isPointerTrackedInside: Bool = false

    var activeCursorForHost: NSCursor? {
        isCursorEnabled ? cursorKind.nsCursor : nil
    }

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func isAccessibilityElement() -> Bool { false }

    func update(kind: InteractiveCursorKind, isEnabled: Bool) {
        let changed = (cursorKind != kind) || (isCursorEnabled != isEnabled)
        cursorKind = kind
        isCursorEnabled = isEnabled
        guard changed else { return }
        InteractiveCursorCoordinator.handleStateChange(
            for: self,
            trackingArea: &trackingArea,
            isPointerTrackedInside: &isPointerTrackedInside
        )
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        InteractiveCursorCoordinator.resetCursorRects(for: self)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        InteractiveCursorCoordinator.updateTrackingArea(for: self, storage: &trackingArea)
    }

    override func cursorUpdate(with event: NSEvent) {
        if !InteractiveCursorCoordinator.handleCursorUpdate(with: event, for: self) {
            super.cursorUpdate(with: event)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        InteractiveCursorCoordinator.handleMouseEntered(
            with: event,
            for: self,
            isPointerTrackedInside: &isPointerTrackedInside
        )
    }

    override func mouseExited(with event: NSEvent) {
        InteractiveCursorCoordinator.handleMouseExited(
            with: event,
            for: self,
            isPointerTrackedInside: &isPointerTrackedInside
        )
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        InteractiveCursorCoordinator.handleViewWillMove(
            toWindow: newWindow,
            for: self,
            isPointerTrackedInside: &isPointerTrackedInside
        )
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        InteractiveCursorCoordinator.handleViewDidMoveToWindow(
            for: self,
            trackingArea: &trackingArea,
            isPointerTrackedInside: &isPointerTrackedInside
        )
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        if changed {
            InteractiveCursorCoordinator.handleGeometryChange(
                for: self,
                isPointerTrackedInside: &isPointerTrackedInside
            )
        }
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        let changed = frame.origin != newOrigin
        super.setFrameOrigin(newOrigin)
        if changed {
            InteractiveCursorCoordinator.handleGeometryChange(
                for: self,
                isPointerTrackedInside: &isPointerTrackedInside
            )
        }
    }
}
