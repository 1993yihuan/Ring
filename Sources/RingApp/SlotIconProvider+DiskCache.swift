import AppKit
import CoreGraphics
import Foundation
import RingCore

extension SlotIconProvider {
    private static let diskCacheMagic: UInt64 = 0x5249_4E47_4943_4F4E // "RINGICON"
    private static let diskCacheVersion: UInt32 = 1
    private static let diskBitmapSide = 128
    private static let diskBitmapPointSide: CGFloat = 64
    private static let diskHeaderBytes = 64
    private static let maxDiskCacheFiles = 256
    private static let diskCacheQueue = DispatchQueue(label: "com.jusda.ring.icon-disk-cache", qos: .utility)
    private static let sRGBSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let bgraBitmapInfo = CGBitmapInfo(
        rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    )
    static let generatedStaticStamp = FileStamp(
        inode: 1,
        mtimeSec: 1,
        mtimeNsec: 0,
        infoPlistMtimeSec: 0,
        infoPlistMtimeNsec: 0
    )

    var iconBitmapCacheDirectory: URL {
        dataDirectory.appendingPathComponent("icon-bitmap-cache", isDirectory: true)
    }

    func loadDiskCachedGeneratedIcon(cacheKey: String, expectedStamp: FileStamp = generatedStaticStamp) -> (image: NSImage, cgImage: CGImage)? {
        let fileURL = diskBitmapURL(forRawKey: "gen:\(cacheKey)")
        return loadDiskBitmap(at: fileURL, expectedStamp: expectedStamp)
    }

    func persistGeneratedIconToDisk(image: NSImage, cacheKey: String, stamp: FileStamp = generatedStaticStamp) -> CGImage? {
        guard let rasterized = rasterizeToDiskBitmap(image) else {
            return nil
        }
        let fileURL = diskBitmapURL(forRawKey: "gen:\(cacheKey)")
        scheduleDiskBitmapWrite(pixelBytes: rasterized.pixelBytes, to: fileURL, stamp: stamp)
        return rasterized.cgImage
    }

    private struct Hash128 {
        private(set) var low: UInt64 = 0xcbf2_9ce4_8422_2325
        private(set) var high: UInt64 = 0x8422_2325_cbf2_9ce4

        @inline(__always)
        mutating func mix(_ value: UInt64) {
            low ^= value
            low &*= 0x0000_0100_0000_01b3
            high &+= value &+ 0x9e37_79b9_7f4a_7c15
            high ^= high >> 30
            high &*= 0xbf58_476d_1ce4_e5b9
        }

        @inline(__always)
        mutating func mix(_ value: Int) {
            mix(UInt64(bitPattern: Int64(value)))
        }

        @inline(__always)
        mutating func mix(stamp: FileStamp, includeInfoPlist: Bool) {
            mix(stamp.inode)
            mix(stamp.mtimeSec)
            mix(stamp.mtimeNsec)
            if includeInfoPlist {
                mix(stamp.infoPlistMtimeSec)
                mix(stamp.infoPlistMtimeNsec)
            }
        }

        @inline(__always)
        mutating func mix(utf8 text: String) {
            for byte in text.utf8 {
                mix(UInt64(byte))
            }
        }

        var hexString: String {
            String(format: "%016llx%016llx", low, high)
        }
    }

    func folderChildrenStamp(for previewItems: [FolderItem]) -> FileStamp {
        var hash = Hash128()
        for item in previewItems {
            switch item.action {
            case .app(let app):
                if let s = Self.fileStamp(atPath: app.path, checkBundleInfoPlist: true) {
                    hash.mix(stamp: s, includeInfoPlist: true)
                } else {
                    hash.mix(0xDEAD_BEEF)
                }
            case .file(let file):
                if case .image(let fileName) = file.customIcon, CustomSlotIcon.isValidImageFileName(fileName) {
                    let p = customIconsDirectory.appendingPathComponent(fileName, isDirectory: false).path
                    if let s = Self.fileStamp(atPath: p, checkBundleInfoPlist: false) {
                        hash.mix(stamp: s, includeInfoPlist: false)
                    }
                } else if let s = Self.fileStamp(atPath: file.path, checkBundleInfoPlist: false) {
                    hash.mix(stamp: s, includeInfoPlist: false)
                } else {
                    hash.mix(0xDEAD_BEEF)
                }
            case .webURL(let web):
                if case .image(let fileName) = web.customIcon, CustomSlotIcon.isValidImageFileName(fileName) {
                    let p = customIconsDirectory.appendingPathComponent(fileName, isDirectory: false).path
                    if let s = Self.fileStamp(atPath: p, checkBundleInfoPlist: false) {
                        hash.mix(stamp: s, includeInfoPlist: false)
                    }
                } else if let fileName = web.cachedIconFileName, !fileName.isEmpty {
                    let p = faviconCacheDirectory.appendingPathComponent(fileName, isDirectory: false).path
                    if let s = Self.fileStamp(atPath: p, checkBundleInfoPlist: false) {
                        hash.mix(stamp: s, includeInfoPlist: false)
                    }
                }
            case .shortcut(let shortcut):
                if case .image(let fileName) = shortcut.customIcon, CustomSlotIcon.isValidImageFileName(fileName) {
                    let p = customIconsDirectory.appendingPathComponent(fileName, isDirectory: false).path
                    if let s = Self.fileStamp(atPath: p, checkBundleInfoPlist: false) {
                        hash.mix(stamp: s, includeInfoPlist: false)
                    }
                }
            case .systemAction:
                hash.mix(1)
            }
        }
        return FileStamp(
            inode: hash.low,
            mtimeSec: Int(truncatingIfNeeded: Int64(bitPattern: hash.high)),
            mtimeNsec: 0,
            infoPlistMtimeSec: previewItems.count,
            infoPlistMtimeNsec: 0
        )
    }

    func loadDiskCachedPathIcon(
        path: String,
        checkBundleInfoPlist: Bool,
        expectedStamp: FileStamp
    ) -> (image: NSImage, cgImage: CGImage)? {
        let fileURL = diskBitmapURL(path: path, checkBundleInfoPlist: checkBundleInfoPlist)
        return loadDiskBitmap(at: fileURL, expectedStamp: expectedStamp)
    }

    private func loadDiskBitmap(
        at fileURL: URL,
        expectedStamp: FileStamp
    ) -> (image: NSImage, cgImage: CGImage)? {
        guard let data = try? Data(contentsOf: fileURL, options: [.mappedIfSafe]) else {
            return nil
        }
        let side = Self.diskBitmapSide
        let bytesPerRow = side * 4
        let expectedPixelBytes = side * bytesPerRow
        guard data.count == Self.diskHeaderBytes + expectedPixelBytes else {
            return nil
        }

        let headerValid = data.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            let magic = base.loadUnaligned(fromByteOffset: 0, as: UInt64.self)
            let version = base.loadUnaligned(fromByteOffset: 8, as: UInt32.self)
            let width = base.loadUnaligned(fromByteOffset: 12, as: UInt32.self)
            let height = base.loadUnaligned(fromByteOffset: 16, as: UInt32.self)
            let rowBytes = base.loadUnaligned(fromByteOffset: 20, as: UInt32.self)
            let inode = base.loadUnaligned(fromByteOffset: 24, as: UInt64.self)
            let mtimeSec = base.loadUnaligned(fromByteOffset: 32, as: Int64.self)
            let mtimeNsec = base.loadUnaligned(fromByteOffset: 40, as: Int64.self)
            let plistSec = base.loadUnaligned(fromByteOffset: 48, as: Int64.self)
            let plistNsec = base.loadUnaligned(fromByteOffset: 56, as: Int64.self)

            return magic == Self.diskCacheMagic
                && version == Self.diskCacheVersion
                && width == UInt32(side)
                && height == UInt32(side)
                && rowBytes == UInt32(bytesPerRow)
                && inode == expectedStamp.inode
                && mtimeSec == Int64(expectedStamp.mtimeSec)
                && mtimeNsec == Int64(expectedStamp.mtimeNsec)
                && plistSec == Int64(expectedStamp.infoPlistMtimeSec)
                && plistNsec == Int64(expectedStamp.infoPlistMtimeNsec)
        }
        guard headerValid else { return nil }

        let pixelData = data.subdata(in: Self.diskHeaderBytes..<data.count)
        guard let provider = CGDataProvider(data: pixelData as CFData),
              let cgImage = CGImage(
                  width: side,
                  height: side,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: bytesPerRow,
                  space: Self.sRGBSpace,
                  bitmapInfo: Self.bgraBitmapInfo,
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              ) else {
            return nil
        }

        let image = NSImage(
            cgImage: cgImage,
            size: NSSize(width: Self.diskBitmapPointSide, height: Self.diskBitmapPointSide)
        )
        return (image, cgImage)
    }

    func loadAndPersistWorkspaceIcon(
        atPath path: String,
        checkBundleInfoPlist: Bool,
        stamp: FileStamp
    ) -> (image: NSImage, cgImage: CGImage?) {
        let rawImage = NSWorkspace.shared.icon(forFile: path)
        guard let rasterized = rasterizeToDiskBitmap(rawImage) else {
            return (rawImage, nil)
        }
        let fileURL = diskBitmapURL(path: path, checkBundleInfoPlist: checkBundleInfoPlist)
        scheduleDiskBitmapWrite(
            pixelBytes: rasterized.pixelBytes,
            to: fileURL,
            stamp: stamp
        )
        return (rasterized.image, rasterized.cgImage)
    }

    func waitForDiskBitmapWritesForTesting() {
        Self.diskCacheQueue.sync {}
    }

    func clearDiskBitmapCacheForTesting() {
        Self.diskCacheQueue.sync {
            try? FileManager.default.removeItem(at: iconBitmapCacheDirectory)
        }
    }

    private func rasterizeToDiskBitmap(_ source: NSImage) -> (image: NSImage, cgImage: CGImage, pixelBytes: Data)? {
        let side = Self.diskBitmapSide
        let bytesPerRow = side * 4
        let byteCount = side * bytesPerRow
        var pixelBytes = Data(count: byteCount)

        let cgImage: CGImage? = pixelBytes.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: side,
                      height: side,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: Self.sRGBSpace,
                      bitmapInfo: Self.bgraBitmapInfo.rawValue
                  ) else {
                return nil
            }
            ctx.clear(CGRect(x: 0, y: 0, width: side, height: side))
            let pointSide = Self.diskBitmapPointSide
            let scale = CGFloat(side) / pointSide
            ctx.scaleBy(x: scale, y: scale)

            NSGraphicsContext.saveGraphicsState()
            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            nsCtx.imageInterpolation = .high
            NSGraphicsContext.current = nsCtx
            source.draw(
                in: NSRect(x: 0, y: 0, width: pointSide, height: pointSide),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
            NSGraphicsContext.restoreGraphicsState()
            return ctx.makeImage()
        }

        guard let cgImage else { return nil }
        let image = NSImage(
            cgImage: cgImage,
            size: NSSize(width: Self.diskBitmapPointSide, height: Self.diskBitmapPointSide)
        )
        return (image, cgImage, pixelBytes)
    }

    private func scheduleDiskBitmapWrite(
        pixelBytes: Data,
        to fileURL: URL,
        stamp: FileStamp
    ) {
        let directory = iconBitmapCacheDirectory
        Self.diskCacheQueue.async {
            let fileManager = FileManager.default
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

            let side = Self.diskBitmapSide
            let bytesPerRow = side * 4
            var payload = Data(count: Self.diskHeaderBytes)
            payload.withUnsafeMutableBytes { raw in
                guard let base = raw.baseAddress else { return }
                base.storeBytes(of: Self.diskCacheMagic, toByteOffset: 0, as: UInt64.self)
                base.storeBytes(of: Self.diskCacheVersion, toByteOffset: 8, as: UInt32.self)
                base.storeBytes(of: UInt32(side), toByteOffset: 12, as: UInt32.self)
                base.storeBytes(of: UInt32(side), toByteOffset: 16, as: UInt32.self)
                base.storeBytes(of: UInt32(bytesPerRow), toByteOffset: 20, as: UInt32.self)
                base.storeBytes(of: stamp.inode, toByteOffset: 24, as: UInt64.self)
                base.storeBytes(of: Int64(stamp.mtimeSec), toByteOffset: 32, as: Int64.self)
                base.storeBytes(of: Int64(stamp.mtimeNsec), toByteOffset: 40, as: Int64.self)
                base.storeBytes(of: Int64(stamp.infoPlistMtimeSec), toByteOffset: 48, as: Int64.self)
                base.storeBytes(of: Int64(stamp.infoPlistMtimeNsec), toByteOffset: 56, as: Int64.self)
            }
            payload.append(pixelBytes)
            try? payload.write(to: fileURL, options: .atomic)
            Self.pruneDiskBitmapCacheIfNeeded(in: directory, fileManager: fileManager)
        }
    }

    private static func pruneDiskBitmapCacheIfNeeded(in directory: URL, fileManager: FileManager) {
        guard let urls = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ), urls.count > maxDiskCacheFiles else {
            return
        }
        let sorted = urls.sorted { lhs, rhs in
            let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lDate < rDate
        }
        let removeCount = sorted.count - maxDiskCacheFiles
        for index in 0..<removeCount {
            try? fileManager.removeItem(at: sorted[index])
        }
    }

    private func diskBitmapURL(path: String, checkBundleInfoPlist: Bool) -> URL {
        diskBitmapURL(forRawKey: "\(checkBundleInfoPlist ? 1 : 0):\(path)")
    }

    private func diskBitmapURL(forRawKey keyString: String) -> URL {
        iconBitmapCacheDirectory.appendingPathComponent("\(Self.hashKey128(keyString)).rbitmap", isDirectory: false)
    }

    private static func hashKey128(_ text: String) -> String {
        var hash = Hash128()
        hash.mix(utf8: text)
        return hash.hexString
    }
}
