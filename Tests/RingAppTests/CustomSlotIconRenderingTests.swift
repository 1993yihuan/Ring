import AppKit
import XCTest
@testable import RingApp
@testable import RingCore

final class CustomSlotIconRenderingTests: XCTestCase {
    func testAllCatalogSymbolsResolveInAppKit() {
        XCTAssertGreaterThanOrEqual(CustomIconCatalog.symbols.count, 24)
        XCTAssertLessThanOrEqual(CustomIconCatalog.symbols.count, 36)
        for preset in CustomIconCatalog.symbols {
            let symbol = NSImage(systemSymbolName: preset.name, accessibilityDescription: preset.label)
            XCTAssertNotNil(symbol, "SF Symbol '\(preset.name)' should resolve on macOS")
        }
    }

    func testCustomIconImageStoreNormalizesAndImportsRectangularImage() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let sourceURL = scratch.appendingPathComponent("rect-source.png")
        let sourcePNG = try makeSolidPNGData(width: 400, height: 200, color: .systemTeal)
        try sourcePNG.write(to: sourceURL)

        let result = CustomIconImageStore.importImage(from: sourceURL, into: scratch)
        guard case .success(let fileName) = result else {
            return XCTFail("Expected import success, got \(result)")
        }
        XCTAssertTrue(CustomSlotIcon.isValidImageFileName(fileName))
        XCTAssertFalse(fileName.contains("/"))

        let storedURL = CustomIconImageStore.directory(in: scratch).appendingPathComponent(fileName)
        let storedData = try Data(contentsOf: storedURL)
        let storedRep = try XCTUnwrap(NSBitmapImageRep(data: storedData))
        XCTAssertEqual(storedRep.pixelsWide, CustomIconImageStore.outputPixelSide)
        XCTAssertEqual(storedRep.pixelsHigh, CustomIconImageStore.outputPixelSide)
    }

    func testCustomIconImageStoreRejectsMissingCorruptAndOversizedFiles() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let missingURL = scratch.appendingPathComponent("missing.png")
        XCTAssertEqual(CustomIconImageStore.importImage(from: missingURL, into: scratch), .failure(.fileNotFound))

        let corruptURL = scratch.appendingPathComponent("corrupt.png")
        try Data("not-an-image".utf8).write(to: corruptURL)
        XCTAssertEqual(CustomIconImageStore.importImage(from: corruptURL, into: scratch), .failure(.unreadableImage))

        let oversizedURL = scratch.appendingPathComponent("huge.png")
        let oversizedData = Data(repeating: 0, count: CustomIconImageStore.maxSourceFileBytes + 1)
        try oversizedData.write(to: oversizedURL)
        XCTAssertEqual(
            CustomIconImageStore.importImage(from: oversizedURL, into: scratch),
            .failure(.fileTooLarge(maxBytes: CustomIconImageStore.maxSourceFileBytes))
        )
    }

    func testSlotIconProviderRendersSymbolAndImageAndIsolatesLightDarkCaches() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let provider = SlotIconProvider(dataDirectory: scratch)
        let blueFolder = SlotFolder(
            name: "Dev",
            items: [],
            customIcon: .symbol(name: "hammer.fill", color: .blue)
        )
        let greenFolder = SlotFolder(
            name: "Dev",
            items: [],
            customIcon: .symbol(name: "hammer.fill", color: .green)
        )

        let lightBlue = provider.icon(for: blueFolder, size: CGSize(width: 64, height: 64), isDark: false)
        let darkBlue = provider.icon(for: blueFolder, size: CGSize(width: 64, height: 64), isDark: true)
        let lightGreen = provider.icon(for: greenFolder, size: CGSize(width: 64, height: 64), isDark: false)

        XCTAssertNotEqual(lightBlue.tiffRepresentation, darkBlue.tiffRepresentation)
        XCTAssertNotEqual(lightBlue.tiffRepresentation, lightGreen.tiffRepresentation)

        // Imported image applies to FileReference, WebURLReference, and SlotFolder
        let sourceURL = scratch.appendingPathComponent("avatar.png")
        try makeSolidPNGData(width: 120, height: 120, color: .systemOrange).write(to: sourceURL)
        guard case .success(let importedName) = CustomIconImageStore.importImage(from: sourceURL, into: scratch) else {
            return XCTFail("Failed to import test image")
        }

        let customFile = FileReference(path: "/tmp/nonexistent-dir", displayName: "Work", isDirectory: true, customIcon: .image(fileName: importedName))
        let defaultFile = FileReference(path: "/tmp/nonexistent-dir", displayName: "Work", isDirectory: true, customIcon: nil)
        XCTAssertNotEqual(
            provider.icon(forFile: customFile, size: CGSize(width: 64, height: 64)).tiffRepresentation,
            provider.icon(forFile: defaultFile, size: CGSize(width: 64, height: 64)).tiffRepresentation
        )

        let customWeb = WebURLReference(urlString: "https://example.com", displayName: "Portal", customIcon: .image(fileName: importedName))
        let defaultWeb = WebURLReference(urlString: "https://example.com", displayName: "Portal", customIcon: nil)
        XCTAssertNotEqual(
            provider.icon(forWebURL: customWeb, size: CGSize(width: 64, height: 64)).tiffRepresentation,
            provider.icon(forWebURL: defaultWeb, size: CGSize(width: 64, height: 64)).tiffRepresentation
        )
    }

    func testSlotIconProviderFallsBackGracefullyWhenCustomIconMissingCorruptOrUnknown() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let provider = SlotIconProvider(dataDirectory: scratch)

        // 1. Missing image file falls back to web letter fallback / default file / folder 2x2
        let missingWeb = WebURLReference(
            urlString: "https://example.com",
            displayName: "Ring",
            customIcon: .image(fileName: "missing-icon.png")
        )
        let defaultWeb = WebURLReference(urlString: "https://example.com", displayName: "Ring", customIcon: nil)
        XCTAssertEqual(
            provider.icon(forWebURL: missingWeb, size: CGSize(width: 64, height: 64)).tiffRepresentation,
            provider.icon(forWebURL: defaultWeb, size: CGSize(width: 64, height: 64)).tiffRepresentation
        )

        // 2. Corrupt PNG on disk falls back without crashing
        let customDir = CustomIconImageStore.directory(in: scratch)
        try FileManager.default.createDirectory(at: customDir, withIntermediateDirectories: true)
        try Data("bad-png".utf8).write(to: customDir.appendingPathComponent("corrupt.png"))

        let corruptFile = FileReference(
            path: "/tmp/nonexistent-file",
            displayName: "Notes",
            isDirectory: false,
            customIcon: .image(fileName: "corrupt.png")
        )
        let defaultFile = FileReference(path: "/tmp/nonexistent-file", displayName: "Notes", isDirectory: false, customIcon: nil)
        XCTAssertEqual(
            provider.icon(forFile: corruptFile, size: CGSize(width: 64, height: 64)).tiffRepresentation,
            provider.icon(forFile: defaultFile, size: CGSize(width: 64, height: 64)).tiffRepresentation
        )

        // 3. Unknown symbol falls back to folder 2x2 thumbnail
        let folderItems = [FolderItem(action: .systemAction(.lockScreen))]
        let badSymbolFolder = SlotFolder(
            name: "Tools",
            items: folderItems,
            customIcon: .symbol(name: "ring.nonexistent.symbol.test", color: .red)
        )
        let defaultFolder = SlotFolder(name: "Tools", items: folderItems, customIcon: nil)
        XCTAssertEqual(
            provider.icon(for: badSymbolFolder, size: CGSize(width: 64, height: 64), isDark: false).tiffRepresentation,
            provider.icon(for: defaultFolder, size: CGSize(width: 64, height: 64), isDark: false).tiffRepresentation
        )

        // 4. Folder customIcon overrides 2x2 thumbnail and clearing it restores 2x2 thumbnail
        let symbolFolder = SlotFolder(
            name: "Tools",
            items: folderItems,
            customIcon: .symbol(name: "folder.fill", color: .indigo)
        )
        XCTAssertNotEqual(
            provider.icon(for: symbolFolder, size: CGSize(width: 64, height: 64), isDark: false).tiffRepresentation,
            provider.icon(for: defaultFolder, size: CGSize(width: 64, height: 64), isDark: false).tiffRepresentation
        )
    }

    func testCustomIconStorePrunesOnlyExpiredOrphanedPNGs() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let storeDir = CustomIconImageStore.directory(in: scratch)
        try FileManager.default.createDirectory(at: storeDir, withIntermediateDirectories: true)

        let keepURL = storeDir.appendingPathComponent("keep.png")
        let recentURL = storeDir.appendingPathComponent("recent.png")
        let orphanURL = storeDir.appendingPathComponent("orphan.png")
        try Data([1]).write(to: keepURL)
        try Data([2]).write(to: recentURL)
        try Data([3]).write(to: orphanURL)

        let now = Date()
        let oldDate = now.addingTimeInterval(-300)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: keepURL.path)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: orphanURL.path)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-10)], ofItemAtPath: recentURL.path)

        CustomIconImageStore.pruneOrphanedCustomIcons(
            in: storeDir,
            referencedFileNames: ["keep.png"],
            now: now,
            gracePeriodSeconds: 60
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: keepURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: recentURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanURL.path))
    }

    func testSlotIconProviderRendersShortcutCustomIconAndFallsBackGracefully() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let provider = SlotIconProvider(dataDirectory: scratch)
        let defaultRef = ShortcutReference(shortcutName: "Quick Note", displayName: "Quick Note")
        let defaultImg = provider.icon(for: SlotAction.shortcut(defaultRef), size: CGSize(width: 64, height: 64), isDark: false)

        let symbolRef = ShortcutReference(
            shortcutName: "Quick Note",
            displayName: "Quick Note",
            customIcon: .symbol(name: "bolt.fill", color: .amber)
        )
        let lightSymbol = provider.icon(for: SlotAction.shortcut(symbolRef), size: CGSize(width: 64, height: 64), isDark: false)
        let darkSymbol = provider.icon(forShortcut: symbolRef, size: CGSize(width: 64, height: 64), isDark: true)
        XCTAssertNotEqual(lightSymbol.tiffRepresentation, defaultImg.tiffRepresentation)
        XCTAssertNotEqual(lightSymbol.tiffRepresentation, darkSymbol.tiffRepresentation)

        let sourceURL = scratch.appendingPathComponent("shortcut-badge.png")
        try makeSolidPNGData(width: 120, height: 120, color: .systemPurple).write(to: sourceURL)
        guard case .success(let importedName) = CustomIconImageStore.importImage(from: sourceURL, into: scratch) else {
            return XCTFail("Failed to import test image")
        }
        let imageRef = ShortcutReference(
            shortcutName: "Quick Note",
            displayName: "Quick Note",
            customIcon: .image(fileName: importedName)
        )
        let imageRendered = provider.icon(for: SlotAction.shortcut(imageRef), size: CGSize(width: 64, height: 64), isDark: false)
        XCTAssertNotEqual(imageRendered.tiffRepresentation, defaultImg.tiffRepresentation)

        let missingImageRef = ShortcutReference(
            shortcutName: "Quick Note",
            displayName: "Quick Note",
            customIcon: .image(fileName: "missing.png")
        )
        XCTAssertEqual(
            provider.icon(for: SlotAction.shortcut(missingImageRef), size: CGSize(width: 64, height: 64), isDark: false).tiffRepresentation,
            defaultImg.tiffRepresentation
        )

        let unknownSymbolRef = ShortcutReference(
            shortcutName: "Quick Note",
            displayName: "Quick Note",
            customIcon: .symbol(name: "ring.nonexistent.shortcut.symbol", color: .blue)
        )
        XCTAssertEqual(
            provider.icon(for: SlotAction.shortcut(unknownSymbolRef), size: CGSize(width: 64, height: 64), isDark: false).tiffRepresentation,
            defaultImg.tiffRepresentation
        )
    }

    private func makeSolidPNGData(width: Int, height: Int, color: NSColor) throws -> Data {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        rep.size = NSSize(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }
}
