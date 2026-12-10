import AppKit
import Foundation
import RingCore
import UniformTypeIdentifiers

enum CustomIconImportError: Error, Equatable {
    case fileNotFound
    case fileTooLarge(maxBytes: Int)
    case unreadableImage
    case writeFailed

    var message: String {
        switch self {
        case .fileNotFound:
            return RingLocalization.text(.customIconFileNotFound)
        case .fileTooLarge(let maxBytes):
            let megabytes = max(1, maxBytes / (1024 * 1024))
            return RingLocalization.format(.customIconFileTooLarge, megabytes)
        case .unreadableImage:
            return RingLocalization.text(.customIconUnreadableImage)
        case .writeFailed:
            return RingLocalization.text(.customIconWriteFailed)
        }
    }
}

/// Manages local custom icon images stored as normalized 256×256 PNGs under `<dataDir>/custom-icons/`.
enum CustomIconImageStore {
    static let directoryName = "custom-icons"
    static let maxSourceFileBytes = 10 * 1024 * 1024
    static let outputPixelSide = 256

    static var allowedContentTypes: [UTType] {
        var types: [UTType] = [.png, .jpeg, .heic, .tiff, .icns]
        if let webp = UTType(filenameExtension: "webp") {
            types.append(webp)
        }
        return types
    }

    static func directory(in dataDirectory: URL) -> URL {
        dataDirectory.appendingPathComponent(directoryName, isDirectory: true)
    }

    @MainActor
    static func pickLocalImageFile() -> URL? {
        let panel = NSOpenPanel()
        panel.title = RingLocalization.text(.openPanelChooseImageTitle)
        panel.prompt = RingLocalization.text(.openPanelChooseButton)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.allowedContentTypes = allowedContentTypes
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// Reads an image from `sourceURL`, center-crops & scales it to 256×256 PNG, and atomically writes
    /// `<dataDirectory>/custom-icons/<uuid>.png`. Returns only the filename on success.
    static func importImage(from sourceURL: URL, into dataDirectory: URL) -> Result<String, CustomIconImportError> {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: sourceURL.path) else {
            return .failure(.fileNotFound)
        }
        if let resourceValues = try? sourceURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) {
            if resourceValues.isRegularFile == false {
                return .failure(.unreadableImage)
            }
            if let size = resourceValues.fileSize, size > maxSourceFileBytes {
                return .failure(.fileTooLarge(maxBytes: maxSourceFileBytes))
            }
        }
        guard let data = try? Data(contentsOf: sourceURL, options: [.mappedIfSafe]) else {
            return .failure(.unreadableImage)
        }
        if data.count > maxSourceFileBytes {
            return .failure(.fileTooLarge(maxBytes: maxSourceFileBytes))
        }
        guard let pngData = normalizedSquarePNGData(from: data) else {
            return .failure(.unreadableImage)
        }

        let storeDir = directory(in: dataDirectory)
        let fileName = "\(UUID().uuidString).png"
        let targetURL = storeDir.appendingPathComponent(fileName, isDirectory: false)
        do {
            try fileManager.createDirectory(at: storeDir, withIntermediateDirectories: true)
            try pngData.write(to: targetURL, options: .atomic)
            return .success(fileName)
        } catch {
            return .failure(.writeFailed)
        }
    }

    static func normalizedSquarePNGData(from data: Data, pixelSide: Int = outputPixelSide) -> Data? {
        guard let sourceImage = NSImage(data: data), sourceImage.isValid else {
            return nil
        }
        let sourceSize = effectiveSourceSize(for: sourceImage)
        guard sourceSize.width > 0, sourceSize.height > 0, pixelSide > 0 else {
            return nil
        }
        let targetSide = CGFloat(pixelSide)
        let targetSize = NSSize(width: targetSide, height: targetSide)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: pixelSide,
                                         pixelsHigh: pixelSide,
                                         bitsPerSample: 8,
                                         samplesPerPixel: 4,
                                         hasAlpha: true,
                                         isPlanar: false,
                                         colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0,
                                         bitsPerPixel: 0) else {
            return nil
        }
        rep.size = targetSize

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: targetSize).fill()

        // Aspect-fill (center crop) so rectangular images fill the square slot silhouette cleanly.
        let scale = max(targetSide / sourceSize.width, targetSide / sourceSize.height)
        let drawWidth = sourceSize.width * scale
        let drawHeight = sourceSize.height * scale
        let drawRect = NSRect(x: (targetSide - drawWidth) / 2,
                              y: (targetSide - drawHeight) / 2,
                              width: drawWidth,
                              height: drawHeight)
        sourceImage.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        return rep.representation(using: .png, properties: [:])
    }

    private static func effectiveSourceSize(for image: NSImage) -> NSSize {
        if image.size.width > 0, image.size.height > 0 {
            return image.size
        }
        for rep in image.representations where rep.pixelsWide > 0 && rep.pixelsHigh > 0 {
            return NSSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return .zero
    }

    static func pruneOrphanedCustomIconsInBackground(
        dataDirectory: URL,
        configuration: LauncherConfiguration,
        gracePeriodSeconds: TimeInterval = CustomIconCacheCleanupPolicy.defaultGracePeriodSeconds
    ) {
        let storeDir = directory(in: dataDirectory)
        let referenced = CustomIconCacheCleanupPolicy.referencedFileNames(in: configuration)
        Task.detached(priority: .utility) {
            pruneOrphanedCustomIcons(
                in: storeDir,
                referencedFileNames: referenced,
                gracePeriodSeconds: gracePeriodSeconds
            )
        }
    }

    static func pruneOrphanedCustomIcons(
        in storeDirectory: URL,
        referencedFileNames: Set<String>,
        now: Date = Date(),
        gracePeriodSeconds: TimeInterval = CustomIconCacheCleanupPolicy.defaultGracePeriodSeconds
    ) {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: storeDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        var existingFiles: [(fileName: String, modifiedAt: Date?)] = []
        for url in entries {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            guard values?.isRegularFile != false else { continue }
            existingFiles.append((fileName: url.lastPathComponent, modifiedAt: values?.contentModificationDate))
        }
        let orphaned = CustomIconCacheCleanupPolicy.orphanedFileNames(
            existingFiles: existingFiles,
            referencedFileNames: referencedFileNames,
            now: now,
            gracePeriodSeconds: gracePeriodSeconds
        )
        for fileName in orphaned {
            try? fileManager.removeItem(at: storeDirectory.appendingPathComponent(fileName, isDirectory: false))
        }
    }
}
