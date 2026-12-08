import AppKit
import RingCore

extension RingPreviewHostView {
    func setPreviewAnimating(_ animating: Bool) {
        guard isPreviewAnimating != animating else { return }
        isPreviewAnimating = animating
        if animating {
            clearHoverEnlargement(animated: false)
        }
    }

    func playPreviewAnimation(entranceMilliseconds: Int,
                              reduceMotion: Bool) {
        pendingHoldTask?.cancel()
        pendingHoldTask = nil
        clearHoverEnlargement(animated: false)

        let spec = RingLaunchAnimation.spec(
            entranceMilliseconds: entranceMilliseconds,
            reduceMotion: reduceMotion)

        switch previewState.start(spec: spec) {
        case .immediateReset:
            resetPreviewLayer()
            setPreviewAnimating(false)
            onPreviewAnimatingChanged?(false)
        case .playEntrance(let generation):
            setPreviewAnimating(true)
            onPreviewAnimatingChanged?(true)
            resetPreviewLayer()
            playPreviewEntrance(spec: spec, generation: generation)
        }
    }

    func cancelPreviewAnimation() {
        pendingHoldTask?.cancel()
        pendingHoldTask = nil
        previewState.cancel()
        resetPreviewLayer()
        if isPreviewAnimating {
            setPreviewAnimating(false)
            onPreviewAnimatingChanged?(false)
            reconcileCursorAfterLayoutOrSlotsChange()
        }
    }

    private func resetPreviewLayer() {
        guard let hostLayer = layer else { return }
        RingLaunchLayerDriver.resetLayer(hostLayer)
    }

    private func playPreviewEntrance(spec: RingLaunchAnimationSpec, generation: Int) {
        guard let hostLayer = layer else {
            cancelPreviewAnimation()
            return
        }
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        RingLaunchLayerDriver.playGentleEntrance(on: hostLayer, centre: centre, spec: spec) { [weak self] in
            self?.previewEntranceFinished(spec: spec, generation: generation)
        }
    }

    private func previewEntranceFinished(spec: RingLaunchAnimationSpec, generation: Int) {
        guard previewState.entranceFinished(generation: generation) == .advance(generation: generation) else { return }
        pendingHoldTask?.cancel()
        let delayNanoseconds = UInt64(max(0, spec.previewHoldDuration) * 1_000_000_000)
        pendingHoldTask = Task { @MainActor [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard !Task.isCancelled else { return }
            self?.previewHoldFinished(spec: spec, generation: generation)
        }
    }

    private func previewHoldFinished(spec: RingLaunchAnimationSpec, generation: Int) {
        pendingHoldTask = nil
        guard previewState.holdFinished(generation: generation) == .advance(generation: generation),
              let hostLayer = layer else { return }
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        RingLaunchLayerDriver.playGentleExit(on: hostLayer, centre: centre, spec: spec) { [weak self] in
            self?.previewExitFinished(generation: generation)
        }
    }

    private func previewExitFinished(generation: Int) {
        guard previewState.exitFinished(generation: generation) == .advance(generation: generation) else { return }
        resetPreviewLayer()
        setPreviewAnimating(false)
        onPreviewAnimatingChanged?(false)
        reconcileCursorAfterLayoutOrSlotsChange()
    }

    func clearHoverEnlargement(animated: Bool = true) {
        guard hoveredEnlargedSlotIndex != nil || hoveredEnlargedSlotID != nil || hoveredEnlargedAction != nil else { return }
        hoveredEnlargedSlotIndex = nil
        hoveredEnlargedSlotID = nil
        hoveredEnlargedAction = nil
        applyEnlargement(animated: animated)
    }

    func setHoveredEnlargedSlotIndex(_ index: Int?) {
        guard !isDragging, !isPreviewAnimating,
              let index, slots.indices.contains(index), let action = slots[index].action else {
            clearHoverEnlargement(animated: true)
            return
        }
        if hoveredEnlargedSlotIndex == index && hoveredEnlargedSlotID == slots[index].id && hoveredEnlargedAction == action {
            return
        }
        hoveredEnlargedSlotIndex = index
        hoveredEnlargedSlotID = slots[index].id
        hoveredEnlargedAction = action
        applyEnlargement(animated: true)
    }

    func applyEnlargement(animated: Bool = true) {
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(0.18)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        } else {
            CATransaction.setDisableActions(true)
        }

        let count = max(slots.count, 1)
        for i in 0..<count {
            guard let sublayers = slotsContainerLayer.sublayers,
                  i < sublayers.count else { continue }
            let slotLayer = sublayers[i]
            if let enlarged = hoveredEnlargedSlotIndex, enlarged == i {
                slotLayer.zPosition = 10
                slotLayer.transform = CATransform3DMakeScale(1.5, 1.5, 1.0)
            } else {
                slotLayer.zPosition = 0
                slotLayer.transform = CATransform3DIdentity
            }
        }
        CATransaction.commit()
    }
}
