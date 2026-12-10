import CryptoKit
import Foundation
import RingCore

/// Talks to the project's own GitHub releases: it reads published releases only, and it never
/// hands the app a file it could not verify against the digest GitHub published.
final class UpdateClient: Sendable {
    enum ReleasesFetchResponse: Sendable {
        case modified(releases: [ReleaseInfo], etag: String?)
        case notModified(etag: String?)
    }

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// The release list, not "/latest": the policy filters drafts and pre-releases itself, so the
    /// rule lives in one testable place instead of depending on an endpoint's semantics.
    func fetchReleases(completion: @escaping @Sendable (Result<[ReleaseInfo], UpdateFailure>) -> Void) {
        fetchReleases(ifNoneMatch: nil) { result in
            switch result {
            case .failure(let failure):
                completion(.failure(failure))
            case .success(.modified(let releases, _)):
                completion(.success(releases))
            case .success(.notModified):
                completion(.failure(.downloadFailed(RingLocalization.text(.updateNoReleasesReturned))))
            }
        }
    }

    func fetchReleases(ifNoneMatch etag: String?,
                       completion: @escaping @Sendable (Result<ReleasesFetchResponse, UpdateFailure>) -> Void) {
        var request = URLRequest(url: UpdatePolicy.releasesURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Ring-UpdateChecker", forHTTPHeaderField: "User-Agent")
        if let etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        } else {
            request.cachePolicy = .reloadIgnoringLocalCacheData
        }
        request.timeoutInterval = 30
        session.dataTask(with: request) { data, response, error in
            if let error {
                completion(.failure(.downloadFailed(error.localizedDescription)))
                return
            }
            if let http = response as? HTTPURLResponse {
                let responseETag = http.value(forHTTPHeaderField: "ETag")
                if http.statusCode == 304 {
                    completion(.success(.notModified(etag: responseETag ?? etag)))
                    return
                }
                if !(200...299).contains(http.statusCode) {
                    completion(.failure(.downloadFailed(RingLocalization.format(.updateClientHTTPError, http.statusCode))))
                    return
                }
                guard let data else {
                    completion(.failure(.downloadFailed(RingLocalization.text(.updateClientNoData))))
                    return
                }
                do {
                    let releases = try JSONDecoder().decode([ReleaseInfo].self, from: data)
                    completion(.success(.modified(releases: releases, etag: responseETag)))
                } catch {
                    completion(.failure(.downloadFailed(RingLocalization.format(.updateClientDecodeFailed, error.localizedDescription))))
                }
                return
            }
            guard let data else {
                completion(.failure(.downloadFailed(RingLocalization.text(.updateClientNoData))))
                return
            }
            do {
                let releases = try JSONDecoder().decode([ReleaseInfo].self, from: data)
                completion(.success(.modified(releases: releases, etag: nil)))
            } catch {
                completion(.failure(.downloadFailed(RingLocalization.format(.updateClientDecodeFailed, error.localizedDescription))))
            }
        }.resume()
    }

    /// Thread-safe handle to an active download; `cancel()` delegates to thread-safe URLSession APIs.
    final class Download: @unchecked Sendable {
        private let task: URLSessionDownloadTask
        private let session: URLSession
        init(task: URLSessionDownloadTask, session: URLSession) {
            self.task = task
            self.session = session
        }
        func cancel() {
            task.cancel()
            session.invalidateAndCancel()
        }
    }

    /// Downloads one asset with progress and checks it against the release's digest. Cancelling
    /// leaves nothing behind.
    func download(_ candidate: UpdateCandidate,
                  into directory: URL,
                  progress: @escaping @Sendable (Double) -> Void,
                  completion: @escaping @Sendable (Result<URL, UpdateFailure>) -> Void) -> Download? {
        guard let url = candidate.asset.downloadURL else {
            completion(.failure(.downloadFailed(RingLocalization.text(.updateClientInvalidURL))))
            return nil
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The release asset name comes from the network: only a plain file name is used, so a name
        // like "../../x" or one with a slash cannot choose where the download lands.
        let safeName = candidate.asset.name
            .split(separator: "/").last.map(String.init)?
            .replacingOccurrences(of: "..", with: "_") ?? "Ring-update.dmg"
        let destination = directory.appendingPathComponent(safeName, isDirectory: false)
        let delegate = DownloadDelegate(destination: destination,
                                        expectedDigest: candidate.digest,
                                        progress: progress,
                                        completion: completion)
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: queue)
        var request = URLRequest(url: url)
        request.timeoutInterval = 120
        let task = session.downloadTask(with: request)
        task.resume()
        return Download(task: task, session: session)
    }

    /// SHA-256 of a file, streamed so a disk image never has to be held in memory.
    static func sha256(of file: URL) throws -> String {
        var hasher = SHA256()
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Thread-safe URLSession download delegate; `completionGate` guarantees single-shot completion
/// invoked strictly outside any lock.
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let expectedDigest: String
    private let progress: @Sendable (Double) -> Void
    private let completion: @Sendable (Result<URL, UpdateFailure>) -> Void
    private let completionGate = SingleShotCompletionGate()

    init(destination: URL,
         expectedDigest: String,
         progress: @escaping @Sendable (Double) -> Void,
         completion: @escaping @Sendable (Result<URL, UpdateFailure>) -> Void) {
        self.destination = destination
        self.expectedDigest = expectedDigest
        self.progress = progress
        self.completion = completion
    }

    private func finish(_ result: Result<URL, UpdateFailure>) {
        guard completionGate.claim() else { return }
        completion(result)
    }

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        progress(min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The temporary file is removed as soon as this returns, so it is moved and verified here.
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            let actual = try UpdateClient.sha256(of: destination)
            guard let expected = UpdatePolicy.expectedDigestHex(expectedDigest) else {
                finish(.failure(.downloadFailed(RingLocalization.text(.updateClientInvalidDigest))))
                return
            }
            guard actual == expected else {
                try? FileManager.default.removeItem(at: destination)
                finish(.failure(.digestMismatch(expected: expected, actual: actual)))
                return
            }
            finish(.success(destination))
        } catch {
            try? FileManager.default.removeItem(at: destination)
            finish(.failure(.downloadFailed(error.localizedDescription)))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let cancelled = (error as? URLError)?.code == .cancelled
        finish(.failure(.downloadFailed(cancelled ? RingLocalization.text(.updateClientCancelled) : error.localizedDescription)))
    }
}
