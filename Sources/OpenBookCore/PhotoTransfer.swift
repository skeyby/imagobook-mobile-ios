import Foundation

/// Data tasks participate in URLCache. Stream the response to a temporary file
/// so a photo without a Content-Length cannot grow an unbounded Data buffer.
public enum PhotoTransfer {
    private static let session: URLSession = {
        let cache = URLCache.shared
        cache.diskCapacity = max(cache.diskCapacity, 256 * 1024 * 1024)
        cache.memoryCapacity = max(cache.memoryCapacity, 16 * 1024 * 1024)
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = cache
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: configuration)
    }()

    public static func data(from url: URL) async throws -> Data {
        try await data(from: url, session: session, limit: 64 * 1024 * 1024)
    }

    static func data(from url: URL, session: URLSession, limit: Int64) async throws -> Data {
        try Task.checkCancellation()
        guard let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              url.host != nil, url.user == nil, url.password == nil else {
            throw URLError(.badURL)
        }
        let file = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        guard FileManager.default.createFile(atPath: file.path, contents: nil) else {
            throw URLError(.cannotCreateFile)
        }
        defer { try? FileManager.default.removeItem(at: file) }
        let output = try FileHandle(forWritingTo: file)
        defer { try? output.close() }
        let task = session.dataTask(with: url)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (completion: CheckedContinuation<Void, Error>) in
                task.delegate = Writer(output: output, limit: limit, completion: completion)
                if Task.isCancelled { task.cancel() } else { task.resume() }
            }
        } onCancel: {
            // Cancellation before installing the delegate is handled above.
            if task.delegate != nil { task.cancel() }
        }
        try Task.checkCancellation()
        return try Data(contentsOf: file, options: .mappedIfSafe)
    }

    // One writer per task. Only the serial session delegate queue mutates its state.
    private final class Writer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private var received: Int64 = 0
        private var failure: Error?
        let output: FileHandle
        let limit: Int64
        let completion: CheckedContinuation<Void, Error>

        init(output: FileHandle, limit: Int64, completion: CheckedContinuation<Void, Error>) {
            self.output = output
            self.limit = limit
            self.completion = completion
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if !(200...299).contains(status) {
                failure = URLError(.badServerResponse)
            } else if response.expectedContentLength > limit {
                failure = URLError(.dataLengthExceedsMaximum)
            }
            completionHandler(failure == nil ? .allow : .cancel)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard failure == nil else { return }
            do {
                guard data.count <= limit - received else { throw URLError(.dataLengthExceedsMaximum) }
                try output.write(contentsOf: data)
                received += Int64(data.count)
            } catch {
                failure = error
                dataTask.cancel()
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            completion.resume(with: Result {
                if let error = failure ?? error { throw error }
                guard received > 0 else { throw URLError(.cannotDecodeContentData) }
            })
        }
    }
}
