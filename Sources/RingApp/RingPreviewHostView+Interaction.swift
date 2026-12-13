import AppKit
import RingCore

extension RingPreviewHostView {
    // MARK: - 键盘导航全覆盖 (方向键/Tab/回车/Delete/Esc，支持 Tab 离环)

    override func keyDown(with event: NSEvent) {
        let count = slots.count
        guard count > 0 else {
            super.keyDown(with: event)
            return
        }

        switch event.keyCode {
        case 53: // Esc：清除焦点及点击选中详情回到空白
            if isDragging {
                cancelDrag()
            } else {
                focusedSlotIndex = nil
                onSelectedSlotChanged?(nil)
                updateFocusAndHub()
            }
        case 48: // Tab（仅移动键盘焦点，不触碰点击选中详情）
            let shift = event.modifierFlags.contains(.shift)
            let cur = focusedSlotIndex ?? 0
            if shift {
                if cur == 0 {
                    window?.selectPreviousKeyView(self)
                    return
                }
                let prev = cur - 1
                focusedSlotIndex = prev
                updateFocusAndHub()
            } else {
                if focusedSlotIndex == nil {
                    focusedSlotIndex = 0
                    updateFocusAndHub()
                    return
                }
                if cur >= count - 1 {
                    window?.selectNextKeyView(self)
                    return
                }
                let next = cur + 1
                focusedSlotIndex = next
                updateFocusAndHub()
            }
        case 123, 126: // Left / Up (圆环内循环，仅移动焦点)
            let cur = focusedSlotIndex ?? 0
            let prev = (cur - 1 + count) % count
            focusedSlotIndex = prev
            updateFocusAndHub()
        case 124, 125: // Right / Down (圆环内循环，仅移动焦点)
            let cur = focusedSlotIndex
            let next = cur.map { ($0 + 1) % count } ?? 0
            focusedSlotIndex = next
            updateFocusAndHub()
        case 36, 76, 49: // Return / Enter / Space
            if let idx = focusedSlotIndex, slots.indices.contains(idx) {
                if slots[idx].isFilled {
                    onEditSlotClicked?(idx, slots[idx].id)
                } else {
                    onEmptySlotClicked?(idx, slots[idx].id)
                }
            }
        case 51, 117: // Backspace / Delete
            if let idx = focusedSlotIndex, slots.indices.contains(idx), slots[idx].isFilled {
                onDeleteSlotClicked?(idx, slots[idx].id)
            }
        default:
            super.keyDown(with: event)
        }
    }

    // MARK: - 悬停 1.5× 放大与未放大图标命中

    private func iconHitRect(for index: Int) -> CGRect {
        let pt = pointForSlot(at: index)
        let iconInnerSize = (slots.count >= 7 ? 44.0 : 52.0) - 6.0
        return CGRect(x: pt.x - iconInnerSize / 2, y: pt.y - iconInnerSize / 2, width: iconInnerSize, height: iconInnerSize)
    }

    private func hoveredFilledIconIndex(at localPoint: NSPoint) -> Int? {
        guard !isDragging, !isPreviewAnimating, bounds.contains(localPoint) else { return nil }
        for i in 0..<slots.count where slots[i].isFilled {
            if iconHitRect(for: i).contains(localPoint) {
                return i
            }
        }
        return nil
    }

    private func updateHoverEnlargement(at localPoint: NSPoint) {
        if let target = hoveredFilledIconIndex(at: localPoint) {
            setHoveredEnlargedSlotIndex(target)
        } else {
            clearHoverEnlargement(animated: true)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        lastKnownMouseLocalPoint = bounds.contains(localPoint) ? localPoint : nil
        updateHoverEnlargement(at: localPoint)
        syncCursor(at: localPoint)
    }

    override func mouseMoved(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        lastKnownMouseLocalPoint = bounds.contains(localPoint) ? localPoint : nil
        updateHoverEnlargement(at: localPoint)
        syncCursor(at: localPoint)
    }

    override func mouseExited(with event: NSEvent) {
        clearHoverEnlargement(animated: true)
        lastKnownMouseLocalPoint = nil
        if !isDragging && isHoldingSlotCursor {
            NSCursor.arrow.set()
            isHoldingSlotCursor = false
        }
    }

    // MARK: - 鼠标点击与安全拖拽

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let localPoint = convert(event.locationInWindow, from: nil)
        mouseDownPoint = localPoint
        isDragging = false

        if let clicked = slotIndex(at: localPoint) {
            focusedSlotIndex = clicked
            updateFocusAndHub()
            dragCandidateIndex = clicked
            pendingClickSlotIndex = clicked

            let now = ProcessInfo.processInfo.systemUptime
            // 严格同一槽位双击校验，彻底避免跨槽快速点击误触发双击
            if event.clickCount == 2 && lastClickedSlotIndex == clicked {
                if slots[clicked].isFilled {
                    onEditSlotClicked?(clicked, slots[clicked].id)
                } else {
                    onSelectedSlotChanged?(nil)
                    onEmptySlotClicked?(clicked, slots[clicked].id)
                }
                lastClickedSlotIndex = nil
                lastClickTime = 0
                return
            }
            lastClickedSlotIndex = clicked
            lastClickTime = now
        } else {
            dragCandidateIndex = nil
            pendingClickSlotIndex = nil
            lastClickedSlotIndex = nil
            focusedSlotIndex = nil
            updateFocusAndHub()
            onSelectedSlotChanged?(nil)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        // 空槽直接守卫，不激活拖拽状态
        guard let source = dragCandidateIndex,
              slots.indices.contains(source),
              slots[source].isFilled else { return }
        let localPoint = convert(event.locationInWindow, from: nil)

        if !isDragging {
            let dist = hypot(localPoint.x - mouseDownPoint.x, localPoint.y - mouseDownPoint.y)
            if dist > 4.0 { // 严格 4pt 拖拽阈值
                isDragging = true
                clearHoverEnlargement(animated: false)
                focusHighlightLayer.isHidden = true
                if let action = slots[source].action {
                    let resolver = iconProvider ?? SlotIconProvider(dataDirectory: FileManager.default.homeDirectoryForCurrentUser)
                    let ghostImage = resolver.icon(for: action,
                                                   size: CGSize(width: 64, height: 64),
                                                   allowStale: true,
                                                   isDark: effectiveAppearance.ringIsDark)
                    dragGhostLayer.contentsGravity = .resizeAspect
                    dragGhostLayer.contents = resolver.cgImage(for: ghostImage) ?? ghostImage
                }
                dragGhostLayer.frame = CGRect(x: localPoint.x - 26, y: localPoint.y - 26, width: 52, height: 52)
                dragGhostLayer.isHidden = false
                isHoldingSlotCursor = false
                NSCursor.closedHand.set()
                window?.invalidateCursorRects(for: self)
            }
        }

        if isDragging {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dragGhostLayer.position = localPoint
            if let target = slotIndex(at: localPoint), target != source {
                let count = max(slots.count, 1)
                let side = HTMLSpecs.ringDiameter
                let cx = (bounds.width - side) / 2 + side / 2
                let cy = (bounds.height - side) / 2 + side / 2
                let radius = HTMLSpecs.ringDiameter * HTMLSpecs.slotRadiusPercent
                let iconSize: CGFloat = count >= 7 ? 44.0 : 52.0
                let cornerRadius: CGFloat = count >= 7 ? 12.0 : 13.0

                let angleDeg = (360.0 / Double(count)) * Double(target) - 90.0
                let rad = angleDeg * .pi / 180.0
                let posX = cx + radius * CGFloat(cos(rad))
                let posY = cy + radius * CGFloat(sin(rad))
                let rect = CGRect(x: posX - iconSize / 2, y: posY - iconSize / 2, width: iconSize, height: iconSize)

                targetHighlightLayer.frame = bounds
                targetHighlightLayer.path = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
                targetHighlightLayer.isHidden = false
            } else {
                targetHighlightLayer.isHidden = true
            }
            CATransaction.commit()
        }
    }

    override func mouseUp(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        lastKnownMouseLocalPoint = bounds.contains(localPoint) ? localPoint : nil
        if isDragging {
            let source = dragCandidateIndex
            let target = slotIndex(at: localPoint)
            cancelDrag(restoringCursorAt: localPoint)
            if let s = source, let t = target, s != t {
                clearHoverEnlargement(animated: false)
                onSwapSlots?(s, t)
                focusedSlotIndex = t
                updateFocusAndHub()
            }
            return
        }

        // 仅主动点击已填槽图标才选中并在中央显示详情（不维持放大）；空槽点击清空选中并直启选择器
        if let clicked = pendingClickSlotIndex, clicked == slotIndex(at: localPoint) {
            if slots[clicked].isFilled {
                if iconHitRect(for: clicked).contains(localPoint) {
                    onSelectedSlotChanged?(clicked)
                } else {
                    onSelectedSlotChanged?(nil)
                }
            } else {
                onSelectedSlotChanged?(nil)
                onEmptySlotClicked?(clicked, slots[clicked].id)
            }
        }
        pendingClickSlotIndex = nil
        dragCandidateIndex = nil
    }

    func cancelDrag() {
        let restorePoint = currentLocalMousePoint().flatMap { bounds.contains($0) ? $0 : nil } ?? lastKnownMouseLocalPoint
        cancelDrag(restoringCursorAt: restorePoint)
    }

    private func cancelDrag(restoringCursorAt localPoint: NSPoint?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isDragging = false
        dragCandidateIndex = nil
        dragGhostLayer.isHidden = true
        targetHighlightLayer.isHidden = true
        CATransaction.commit()
        if let localPoint, isPointOverOccupiedSlot(localPoint) {
            NSCursor.pointingHand.set()
            isHoldingSlotCursor = true
        } else {
            NSCursor.arrow.set()
            isHoldingSlotCursor = false
        }
        window?.invalidateCursorRects(for: self)
        updateFocusAndHub()
    }
}
