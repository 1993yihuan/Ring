import AppKit
import RingCore
import SwiftUI

// MARK: - 原生无刻度虚线 50ms 离散步进滑块（采用零刻度 AppKit 控件 + 精准 50ms 吸附与键盘/无障碍事件）

final class SnappingSlider: NSSlider, InteractiveCursorProviding {
    var onEditingChanged: ((Bool) -> Void)?
    var onValueChanged: ((Double) -> Void)?
    var step: Double = 50
    private var cursorTrackingArea: NSTrackingArea?
    private var isPointerTrackedInside: Bool = false

    var activeCursorForHost: NSCursor? {
        isEnabled ? .pointingHand : nil
    }

    override var isEnabled: Bool {
        didSet {
            guard oldValue != isEnabled else { return }
            InteractiveCursorCoordinator.handleStateChange(
                for: self,
                trackingArea: &cursorTrackingArea,
                isPointerTrackedInside: &isPointerTrackedInside
            )
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.numberOfTickMarks = 0
        self.isContinuous = true
        self.target = self
        self.action = #selector(sliderAction(_:))
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        self.numberOfTickMarks = 0
        self.isContinuous = true
        self.target = self
        self.action = #selector(sliderAction(_:))
    }

    override func accessibilityValue() -> Any? {
        return RingLocalization.format(.ringEntranceDurationUnitMs, Int(doubleValue))
    }

    override func accessibilityLabel() -> String? {
        return RingLocalization.text(.ringEntranceDuration)
    }

    private func snap(_ val: Double) -> Double {
        let clamped = min(max(val, minValue), maxValue)
        return (clamped / step).rounded() * step
    }

    @objc private func sliderAction(_ sender: NSSlider) {
        let snapped = snap(sender.doubleValue)
        if sender.doubleValue != snapped {
            sender.doubleValue = snapped
        }
        onValueChanged?(snapped)
    }

    override func mouseDown(with event: NSEvent) {
        onEditingChanged?(true)
        super.mouseDown(with: event)
        let snapped = snap(doubleValue)
        if doubleValue != snapped {
            doubleValue = snapped
        }
        onValueChanged?(snapped)
        onEditingChanged?(false)
    }

    override func mouseDragged(with event: NSEvent) {
        super.mouseDragged(with: event)
        let snapped = snap(doubleValue)
        if doubleValue != snapped {
            doubleValue = snapped
            onValueChanged?(snapped)
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 124 || event.keyCode == 126 { // Right / Up
            moveRight(nil)
        } else if event.keyCode == 123 || event.keyCode == 125 { // Left / Down
            moveLeft(nil)
        } else {
            super.keyDown(with: event)
        }
    }

    override func moveRight(_ sender: Any?) {
        onEditingChanged?(true)
        doubleValue = snap(doubleValue + step)
        onValueChanged?(doubleValue)
        onEditingChanged?(false)
    }

    override func moveLeft(_ sender: Any?) {
        onEditingChanged?(true)
        doubleValue = snap(doubleValue - step)
        onValueChanged?(doubleValue)
        onEditingChanged?(false)
    }

    override func accessibilityPerformIncrement() -> Bool {
        onEditingChanged?(true)
        doubleValue = snap(doubleValue + step)
        onValueChanged?(doubleValue)
        onEditingChanged?(false)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        onEditingChanged?(true)
        doubleValue = snap(doubleValue - step)
        onValueChanged?(doubleValue)
        onEditingChanged?(false)
        return true
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        InteractiveCursorCoordinator.resetCursorRects(for: self)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        InteractiveCursorCoordinator.updateTrackingArea(for: self, storage: &cursorTrackingArea)
    }

    override func cursorUpdate(with event: NSEvent) {
        if !InteractiveCursorCoordinator.handleCursorUpdate(with: event, for: self) {
            super.cursorUpdate(with: event)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        InteractiveCursorCoordinator.handleMouseEntered(
            with: event,
            for: self,
            isPointerTrackedInside: &isPointerTrackedInside
        )
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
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
            trackingArea: &cursorTrackingArea,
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

struct NativeCleanSlider: NSViewRepresentable {
    @Binding var value: Double
    var inRange: ClosedRange<Double> = 0...2000
    var step: Double = 50
    var onEditingChanged: ((Bool) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator: NSObject {
        var parent: NativeCleanSlider
        init(_ parent: NativeCleanSlider) { self.parent = parent }
    }

    func makeNSView(context: Context) -> SnappingSlider {
        let slider = SnappingSlider(frame: .zero)
        slider.minValue = inRange.lowerBound
        slider.maxValue = inRange.upperBound
        slider.doubleValue = value
        slider.step = step
        slider.numberOfTickMarks = 0
        slider.tickMarkPosition = .below
        slider.onValueChanged = { [self] val in
            value = val
        }
        slider.onEditingChanged = onEditingChanged
        return slider
    }

    func updateNSView(_ nsView: SnappingSlider, context: Context) {
        if nsView.doubleValue != value {
            nsView.doubleValue = value
        }
        let envEnabled = context.environment.isEnabled
        if nsView.isEnabled != envEnabled {
            nsView.isEnabled = envEnabled
        }
    }
}
