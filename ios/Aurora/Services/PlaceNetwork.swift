import Foundation

/// How a place is reached over the network. The real one is `PlaceNetwork`; tests and the sample
/// library have one that makes up its answers.
protocol PlaceTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
    /// Downloads to `file`, unless the server refuses: then nothing is written, and the answer says
    /// so. `progress` is 0 to 1.
    func download(_ request: URLRequest, to file: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> HTTPURLResponse
    /// The same as `data`, for a thread that waits for the answer (`RemoteFile`). It must not need
    /// one of Swift's own threads for it: those may all be the ones that wait.
    func send(_ request: URLRequest, done: @escaping @Sendable (Result<(Data, HTTPURLResponse), Error>) -> Void)
}

extension PlaceTransport {
    func send(_ request: URLRequest, done: @escaping @Sendable (Result<(Data, HTTPURLResponse), Error>) -> Void) {
        Task {
            do { done(.success(try await data(for: request))) } catch { done(.failure(error)) }
        }
    }
}

/// Requests to the reader's own places. They have nothing to do with our servers, so they share
/// nothing with them: no cookies, no saved answers, no sign-in.
///
/// Books download in a background session, so an audiobook goes on coming while the phone is
/// locked or another app is in front, and iOS picks it up again after a dropped connection.
final class PlaceNetwork: NSObject, PlaceTransport, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = PlaceNetwork()

    private struct Waiting {
        var done: CheckedContinuation<HTTPURLResponse, Error>
        var progress: @Sendable (Double) -> Void
    }

    private let lock = NSLock()
    /// By where the file goes, which is also the task's description: it outlives the app.
    private var waiting: [String: Waiting] = [:]
    private var moveErrors: [String: Error] = [:]
    private let quick = quickSession()
    /// iOS allows one session of this name, so there is one of these: `shared`.
    private var downloads: URLSession!

    private override init() {
        super.init()
        downloads = downloadSession()
    }

    private static func quickSession() -> URLSession {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpShouldSetCookies = false
        settings.httpCookieAcceptPolicy = .never
        settings.urlCache = nil
        settings.waitsForConnectivity = false
        return URLSession(configuration: settings, delegate: SameHostOnly(), delegateQueue: nil)
    }

    private func downloadSession() -> URLSession {
        let settings = URLSessionConfiguration.background(withIdentifier: Self.downloadsName)
        settings.httpShouldSetCookies = false
        settings.httpCookieAcceptPolicy = .never
        settings.urlCache = nil
        settings.isDiscretionary = false
        // Long enough for a big audiobook over a slow line; then it says it didn't work.
        settings.timeoutIntervalForResource = 6 * 60 * 60
        return URLSession(configuration: settings, delegate: self, delegateQueue: nil)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await quick.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    func send(_ request: URLRequest, done: @escaping @Sendable (Result<(Data, HTTPURLResponse), Error>) -> Void) {
        quick.dataTask(with: request) { data, response, error in
            if let data, let http = response as? HTTPURLResponse { done(.success((data, http))) } else { done(.failure(error ?? URLError(.badServerResponse))) }
        }.resume()
    }

    func download(_ request: URLRequest, to file: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> HTTPURLResponse {
        let name = Self.name(of: file)
        // One the app started before it was closed may still be running.
        let running = await downloads.allTasks.first { $0.taskDescription == name && $0.state == .running }
        let task = running ?? {
            let task = downloads.downloadTask(with: request)
            task.taskDescription = name
            return task
        }()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                lock.withLock { waiting[name] = Waiting(done: done, progress: progress) }
                task.resume()
                // It ended before anyone waited for it (stopped at once, say).
                if task.state == .completed { finish(name, task, task.error) }
            }
        } onCancel: {
            task.cancel()
        }
    }

    /// The app's folder can have another path the next time it opens, so only what is inside it counts.
    private static func name(of file: URL) -> String {
        file.pathComponents.dropFirst(PlaceFiles.root.pathComponents.count).joined(separator: "/")
    }

    private static func file(named name: String) -> URL? {
        let steps = name.split(separator: "/").map(String.init)
        guard steps.count >= 2, !steps.contains("..") else { return nil }
        return steps.reduce(PlaceFiles.root) { $0.appendingPathComponent($1) }
    }

    // MARK: - What iOS says about a download

    static let downloadsName = "com.connoraleks.aurora.places"
    private var woken: (() -> Void)?

    /// iOS started the app again in the background because downloads ended.
    func wake(_ done: @escaping () -> Void) {
        lock.withLock { woken = done }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let done = lock.withLock { () -> (() -> Void)? in defer { woken = nil }; return woken }
        DispatchQueue.main.async { done?() }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten written: Int64, totalBytesExpectedToWrite expected: Int64) {
        guard expected > 0, let name = downloadTask.taskDescription else { return }
        lock.withLock { waiting[name]?.progress }?(min(1, Double(written) / Double(expected)))
    }

    /// The file is gone when this returns, so it is moved here, whether or not anyone waits for it.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let name = downloadTask.taskDescription, let file = Self.file(named: name),
              let answer = downloadTask.response as? HTTPURLResponse, (200 ..< 300).contains(answer.statusCode) else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: file)
            try FileManager.default.moveItem(at: location, to: file)
        } catch {
            lock.withLock { moveErrors[name] = error }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let name = task.taskDescription { finish(name, task, error) }
    }

    private func finish(_ name: String, _ task: URLSessionTask, _ error: Error?) {
        let (done, moveError) = lock.withLock { (waiting.removeValue(forKey: name)?.done, moveErrors.removeValue(forKey: name)) }
        if let error = error ?? moveError {
            done?.resume(throwing: error)
        } else if let answer = task.response as? HTTPURLResponse {
            done?.resume(returning: answer)
        } else {
            done?.resume(throwing: URLError(.badServerResponse))
        }
    }
}

/// A sign-in goes to the server it was typed for and nowhere that server points to.
private final class SameHostOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let from = task.originalRequest?.url, to = request.url
        let isSafe = from?.host == to?.host && (to?.scheme == "https" || (from?.scheme == to?.scheme && from?.port == to?.port))
        completionHandler(isSafe ? request : nil)
    }
}
