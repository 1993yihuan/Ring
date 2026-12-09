import AppKit
import Foundation
import RingCore

struct FetchedWebMetadata {
    let requestedURL: String
    let title: String?
    let cachedIconFileName: String?
    let previewImage: NSImage?
}

/// Fetches page `<title>` and best favicon asynchronously for the settings URL form.
/// Never called during ring invocation; writes normalized PNG icons into `<dataDir>/favicon-cache/`.
final class WebMetadataFetcher: Sendable {
    private static let maxHTMLBytes = 512 * 1024
    private static let maxIconBytes = 1024 * 1024
    private static let requestTimeout: TimeInterval = 5.0

    private let cacheDirectory: URL
    private let delegate: SessionDelegate
    private let session: URLSession

    init(dataDirectory: URL) {
        self.cacheDirectory = dataDirectory.appendingPathComponent("favicon-cache", isDirectory: true)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = Self.requestTimeout
        configuration.timeoutIntervalForResource = Self.requestTimeout
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Ring/1.0"
        ]
        let delegate = SessionDelegate()
        self.delegate = delegate
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    deinit {
        session.invalidateAndCancel()
    }

    @discardableResult
    func fetch(for rawURLString: String,
               completion: @escaping @MainActor @Sendable (String, FetchedWebMetadata?) -> Void) -> Task<Void, Never>? {
        guard case .valid(let normalized, let isWebPage) = WebURLValidator.validate(rawURLString),
              isWebPage,
              let url = URL(string: normalized) else {
            Task { @MainActor in completion(rawURLString, nil) }
            return nil
        }

        return Task.detached(priority: .userInitiated) { [session, delegate, cacheDirectory] in
            let metadata = await Self.performFetch(url: url,
                                                   requestedURL: normalized,
                                                   session: session,
                                                   delegate: delegate,
                                                   cacheDirectory: cacheDirectory)
            await MainActor.run {
                guard !Task.isCancelled else { return }
                completion(normalized, metadata)
            }
        }
    }

    private static func performFetch(url: URL,
                                     requestedURL: String,
                                     session: URLSession,
                                     delegate: SessionDelegate,
                                     cacheDirectory: URL) async -> FetchedWebMetadata? {
        var parsed = WebHTMLMetadata(title: nil, iconCandidates: [])

        if let (htmlData, finalURL) = await downloadBoundedData(from: url,
                                                                maxBytes: maxHTMLBytes,
                                                                session: session,
                                                                delegate: delegate) {
            if let html = decodeHTMLString(from: htmlData) {
                parsed = WebHTMLMetadataParser.parse(html: html, baseURL: finalURL)
            }
        } else {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: true)
            components?.path = "/favicon.ico"
            components?.query = nil
            components?.fragment = nil
            if let fallbackURL = components?.url {
                parsed = WebHTMLMetadata(title: nil, iconCandidates: [fallbackURL])
            }
        }

        if Task.isCancelled { return nil }

        var savedFileName: String?
        var savedImage: NSImage?
        for iconURL in parsed.iconCandidates {
            if Task.isCancelled { return nil }
            guard let (iconData, _) = await downloadBoundedData(from: iconURL,
                                                                maxBytes: maxIconBytes,
                                                                session: session,
                                                                delegate: delegate),
                  let normalized = normalizePNGIcon(from: iconData) else {
                continue
            }
            if let fileName = writePNGToCache(normalized.pngData, in: cacheDirectory) {
                savedFileName = fileName
                savedImage = normalized.image
                break
            }
        }

        if parsed.title == nil && savedFileName == nil {
            return nil
        }
        return FetchedWebMetadata(requestedURL: requestedURL,
                                  title: parsed.title,
                                  cachedIconFileName: savedFileName,
                                  previewImage: savedImage)
    }

    private static func downloadBoundedData(from url: URL,
                                            maxBytes: Int,
                                            session: URLSession,
                                            delegate: SessionDelegate) async -> (Data, URL)? {
        guard !Task.isCancelled else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = requestTimeout

        let dataTask = session.dataTask(with: request)
        let taskID = dataTask.taskIdentifier
        delegate.register(taskID: taskID, requestURL: url, maxBytes: maxBytes, task: dataTask)

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let shouldStart = delegate.attachContinuation(continuation,
                                                              to: taskID,
                                                              taskAlreadyCancelled: Task.isCancelled)
                if shouldStart {
                    dataTask.resume()
                } else {
                    continuation.resume(returning: nil)
                }
            }
        } onCancel: {
            delegate.cancelByCaller(taskID: taskID)
        }
    }

    private final class SessionDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private struct DownloadState {
            let requestURL: URL
            var finalURL: URL
            var buffer: BoundedByteBuffer
            var cancelledForSizeLimit = false
            var rejectedByResponse = false
            var continuation: CheckedContinuation<(Data, URL)?, Never>?
            weak var task: URLSessionDataTask?
        }

        private let lock = NSLock()
        private var states: [Int: DownloadState] = [:]

        func register(taskID: Int, requestURL: URL, maxBytes: Int, task: URLSessionDataTask) {
            lock.lock()
            states[taskID] = DownloadState(requestURL: requestURL,
                                           finalURL: requestURL,
                                           buffer: BoundedByteBuffer(maxBytes: maxBytes),
                                           task: task)
            lock.unlock()
        }

        func attachContinuation(_ continuation: CheckedContinuation<(Data, URL)?, Never>,
                                to taskID: Int,
                                taskAlreadyCancelled: Bool) -> Bool {
            lock.lock()
            if taskAlreadyCancelled {
                let removed = states.removeValue(forKey: taskID)
                lock.unlock()
                removed?.task?.cancel()
                return false
            }
            guard var state = states[taskID] else {
                lock.unlock()
                return false
            }
            state.continuation = continuation
            states[taskID] = state
            lock.unlock()
            return true
        }

        func cancelByCaller(taskID: Int) {
            lock.lock()
            let removed = states.removeValue(forKey: taskID)
            lock.unlock()

            removed?.task?.cancel()
            removed?.continuation?.resume(returning: nil)
        }

        func urlSession(_ session: URLSession,
                        dataTask: URLSessionDataTask,
                        didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            if let http = response as? HTTPURLResponse,
               !BoundedHTTPResponsePolicy.isAcceptableStatusCode(http.statusCode) {
                lock.lock()
                if var state = states[dataTask.taskIdentifier] {
                    state.rejectedByResponse = true
                    states[dataTask.taskIdentifier] = state
                }
                lock.unlock()
                completionHandler(.cancel)
                return
            }

            lock.lock()
            if var state = states[dataTask.taskIdentifier] {
                state.finalURL = response.url ?? state.requestURL
                states[dataTask.taskIdentifier] = state
            }
            lock.unlock()
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            var taskToCancel: URLSessionDataTask?
            lock.lock()
            if var state = states[dataTask.taskIdentifier],
               !state.rejectedByResponse,
               !state.cancelledForSizeLimit {
                if state.buffer.append(data) {
                    state.cancelledForSizeLimit = true
                    taskToCancel = state.task
                }
                states[dataTask.taskIdentifier] = state
            }
            lock.unlock()
            taskToCancel?.cancel()
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            lock.lock()
            let removed = states.removeValue(forKey: task.taskIdentifier)
            lock.unlock()

            guard let state = removed, let continuation = state.continuation else {
                return
            }
            if state.rejectedByResponse {
                continuation.resume(returning: nil)
            } else if state.cancelledForSizeLimit {
                continuation.resume(returning: (state.buffer.data, state.finalURL))
            } else if error != nil {
                continuation.resume(returning: nil)
            } else {
                continuation.resume(returning: (state.buffer.data, state.finalURL))
            }
        }

        func urlSession(_ session: URLSession, didBecomeInvalidWithError error: Error?) {
            lock.lock()
            let remaining = Array(states.values)
            states.removeAll()
            lock.unlock()

            for state in remaining {
                state.continuation?.resume(returning: nil)
            }
        }
    }

    private static func decodeHTMLString(from data: Data) -> String? {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let latin1 = String(data: data, encoding: .isoLatin1) {
            return latin1
        }
        var converted: NSString?
        _ = NSString.stringEncoding(for: data, encodingOptions: nil, convertedString: &converted, usedLossyConversion: nil)
        return converted as String?
    }

    private static func normalizePNGIcon(from data: Data) -> (pngData: Data, image: NSImage)? {
        guard let sourceImage = NSImage(data: data), sourceImage.isValid else {
            return nil
        }
        let targetSide: CGFloat = 128
        let targetSize = NSSize(width: targetSide, height: targetSide)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: Int(targetSide),
                                         pixelsHigh: Int(targetSide),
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

        let srcSize = sourceImage.size
        if srcSize.width > 0 && srcSize.height > 0 {
            let scale = min(targetSide / srcSize.width, targetSide / srcSize.height)
            let drawW = srcSize.width * scale
            let drawH = srcSize.height * scale
            let drawRect = NSRect(x: (targetSide - drawW) / 2,
                                  y: (targetSide - drawH) / 2,
                                  width: drawW,
                                  height: drawH)
            sourceImage.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        NSGraphicsContext.restoreGraphicsState()

        guard let pngData = rep.representation(using: .png, properties: [:]),
              let renderedImage = NSImage(data: pngData) else {
            return nil
        }
        return (pngData, renderedImage)
    }

    private static func writePNGToCache(_ data: Data, in cacheDirectory: URL) -> String? {
        do {
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            let fileName = "\(UUID().uuidString).png"
            let fileURL = cacheDirectory.appendingPathComponent(fileName, isDirectory: false)
            try data.write(to: fileURL, options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    static func pruneOrphanedFaviconsInBackground(
        dataDirectory: URL,
        configuration: LauncherConfiguration,
        gracePeriodSeconds: TimeInterval = FaviconCacheCleanupPolicy.defaultGracePeriodSeconds
    ) {
        let cacheDirectory = dataDirectory.appendingPathComponent("favicon-cache", isDirectory: true)
        let referenced = FaviconCacheCleanupPolicy.referencedFileNames(in: configuration)
        Task.detached(priority: .utility) {
            pruneOrphanedFavicons(
                in: cacheDirectory,
                referencedFileNames: referenced,
                gracePeriodSeconds: gracePeriodSeconds
            )
        }
    }

    static func pruneOrphanedFavicons(
        in cacheDirectory: URL,
        referencedFileNames: Set<String>,
        now: Date = Date(),
        gracePeriodSeconds: TimeInterval = FaviconCacheCleanupPolicy.defaultGracePeriodSeconds
    ) {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: cacheDirectory,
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
        let orphaned = FaviconCacheCleanupPolicy.orphanedFileNames(
            existingFiles: existingFiles,
            referencedFileNames: referencedFileNames,
            now: now,
            gracePeriodSeconds: gracePeriodSeconds
        )
        for fileName in orphaned {
            try? fileManager.removeItem(at: cacheDirectory.appendingPathComponent(fileName, isDirectory: false))
        }
    }
}
