import AppKit
import RingCore

extension RingPreviewHostView {
    static let urlNamePasteboardType = NSPasteboard.PasteboardType("public.url-name")

    static func extractFirstDropItem(
        from pasteboard: NSPasteboard,
        fileManager: FileManager = .default,
        ownBundleIdentifier: String? = Bundle.main.bundleIdentifier,
        ownBundlePath: String? = Bundle.main.bundleURL.standardizedFileURL.path
    ) -> ExternalDropItem? {
        if let fileURLs = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !fileURLs.isEmpty {
            for rawURL in fileURLs {
                let resolvedURL = rawURL.standardizedFileURL
                guard fileManager.fileExists(atPath: resolvedURL.path) else { continue }
                let bundleID = resolvedURL.pathExtension.lowercased() == "app"
                    ? Bundle(url: resolvedURL)?.bundleIdentifier
                    : nil
                if let item = ExternalDropParser.parseFileURL(
                    resolvedURL,
                    candidateBundleIdentifier: bundleID,
                    ownBundleIdentifier: ownBundleIdentifier,
                    ownBundlePath: ownBundlePath
                ) {
                    return item
                }
            }
            return nil
        }

        let urlTitle = pasteboard.string(forType: urlNamePasteboardType)

        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            for url in urls where !url.isFileURL {
                if let item = ExternalDropParser.parseURLString(url.absoluteString, title: urlTitle) {
                    return item
                }
            }
        }

        if let urlString = pasteboard.string(forType: .URL),
           let item = ExternalDropParser.parseURLString(urlString, title: urlTitle) {
            return item
        }

        if let rawText = pasteboard.string(forType: .string),
           let item = ExternalDropParser.parseURLString(rawText, title: urlTitle) {
            return item
        }

        return nil
    }

    static func slotAction(from item: ExternalDropItem, fileManager: FileManager = .default) -> SlotAction {
        switch item {
        case .fileURL(let url):
            let standardized = url.standardizedFileURL
            let bookmark = SlotPathResolver.makeBookmarkData(for: standardized)
            let displayName = fileManager.displayName(atPath: standardized.path)
            if standardized.pathExtension.lowercased() == "app" {
                let bundleID = Bundle(url: standardized)?.bundleIdentifier
                return .app(AppReference(
                    bundleIdentifier: bundleID,
                    displayName: displayName,
                    path: standardized.path,
                    bookmarkData: bookmark
                ))
            }
            var isDir: ObjCBool = false
            fileManager.fileExists(atPath: standardized.path, isDirectory: &isDir)
            return .file(FileReference(
                path: standardized.path,
                displayName: displayName,
                isDirectory: isDir.boolValue,
                bookmarkData: bookmark
            ))

        case .webURL(let normalizedURLString, let displayName, _):
            return .webURL(WebURLReference(
                urlString: normalizedURLString,
                displayName: displayName
            ))
        }
    }

    func externalDropTargetSlotIndex(for draggingInfo: NSDraggingInfo) -> Int? {
        let localPoint = convert(draggingInfo.draggingLocation, from: nil)
        return ExternalDropGeometry.targetSlotIndex(
            at: localPoint,
            boundsSize: bounds.size,
            ringDiameter: HTMLSpecs.ringDiameter,
            holeDiameter: HTMLSpecs.holeDiameter,
            slotRadiusPercent: HTMLSpecs.slotRadiusPercent,
            slotCount: slots.count,
            isFlipped: isFlipped
        )
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateExternalDrag(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateExternalDrag(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        clearExternalDropHighlight()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard !isPreviewAnimating,
              !isDragging,
              Self.extractFirstDropItem(from: sender.draggingPasteboard) != nil,
              externalDropTargetSlotIndex(for: sender) != nil else {
            clearExternalDropHighlight()
            return false
        }
        return true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard !isPreviewAnimating,
              !isDragging,
              let targetIndex = externalDropTargetSlotIndex(for: sender),
              slots.indices.contains(targetIndex),
              let dropItem = Self.extractFirstDropItem(from: sender.draggingPasteboard) else {
            clearExternalDropHighlight()
            return false
        }

        let action = Self.slotAction(from: dropItem)
        clearExternalDropHighlight()
        focusedSlotIndex = targetIndex
        updateFocusAndHub()
        onExternalDrop?(targetIndex, action)
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        clearExternalDropHighlight()
    }

    func clearExternalDropHighlight() {
        isExternalDropActive = false
        if !isDragging {
            targetHighlightLayer.isHidden = true
        }
    }

    private func updateExternalDrag(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isPreviewAnimating,
              !isDragging,
              Self.extractFirstDropItem(from: sender.draggingPasteboard) != nil,
              let targetIndex = externalDropTargetSlotIndex(for: sender),
              slots.indices.contains(targetIndex) else {
            clearExternalDropHighlight()
            return []
        }

        isExternalDropActive = true
        clearHoverEnlargement(animated: false)

        let count = max(slots.count, 1)
        let iconSize: CGFloat = count >= 7 ? 44.0 : 52.0
        let cornerRadius: CGFloat = count >= 7 ? 12.0 : 13.0
        let pt = pointForSlot(at: targetIndex)
        let rect = CGRect(x: pt.x - iconSize / 2, y: pt.y - iconSize / 2, width: iconSize, height: iconSize)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        targetHighlightLayer.frame = bounds
        if slots[targetIndex].isFilled {
            targetHighlightLayer.path = CGPath(roundedRect: rect,
                                               cornerWidth: cornerRadius,
                                               cornerHeight: cornerRadius,
                                               transform: nil)
        } else {
            targetHighlightLayer.path = CGPath(ellipseIn: rect, transform: nil)
        }
        targetHighlightLayer.isHidden = false
        CATransaction.commit()

        return .copy
    }
}
