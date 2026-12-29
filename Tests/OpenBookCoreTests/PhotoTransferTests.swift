import Foundation
import Testing
@testable import OpenBookCore

private final class PhotoProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let name = url.lastPathComponent
        if name == "pending" { return }
        let response = HTTPURLResponse(url: url, statusCode: name == "missing" ? 404 : 200,
                                       httpVersion: nil, headerFields: name == "large" ? ["Content-Length": "50"] : nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: name == "cacheable" ? .allowedInMemoryOnly : .notAllowed)
        if name != "empty" {
            client?.urlProtocol(self, didLoad: Data([1, 2]))
            client?.urlProtocol(self, didLoad: Data([3, 4]))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite struct PhotoTransferTests {
    private func makeSession(cache: URLCache? = nil) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = cache
        configuration.protocolClasses = [PhotoProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func load(_ name: String, limit: Int64 = 4) async throws -> Data {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        return try await PhotoTransfer.data(from: URL(string: "https://example.org/")!.appendingPathComponent(name),
                                            session: session, limit: limit)
    }

    @Test(arguments: ["file:///tmp/image", "https://user@example.org/avatar", "data:image/png;base64,AA=="])
    func rejectsNonWebOrCredentialedURLs(_ address: String) async throws {
        let url = try #require(URL(string: address))
        await #expect(throws: URLError(.badURL)) { try await PhotoTransfer.data(from: url) }
    }

    @Test func completePhotoAtLimit() async throws {
        let data = try await load("photo")
        #expect(data == Data([1, 2, 3, 4]))
    }

    @Test func respectsCacheStoragePolicy() async throws {
        let cache = URLCache(memoryCapacity: 1024 * 1024, diskCapacity: 0)
        let session = makeSession(cache: cache)
        defer { session.invalidateAndCancel() }
        for name in ["cacheable", "private"] {
            let url = try #require(URL(string: "https://example.org/\(name)"))
            let data = try await PhotoTransfer.data(from: url, session: session, limit: 4)
            let cached = cache.cachedResponse(for: URLRequest(url: url))
            #expect(cached?.data == (name == "cacheable" ? data : nil))
        }
    }

    @Test(arguments: ["large", "unknown"])
    func rejectsOversizeEvenWithoutLength(_ name: String) async {
        await #expect(throws: URLError(.dataLengthExceedsMaximum)) { try await load(name, limit: 3) }
    }

    @Test func rejectsInvalidResponses() async {
        await #expect(throws: URLError(.badServerResponse)) { try await load("missing") }
        await #expect(throws: URLError(.cannotDecodeContentData)) { try await load("empty") }
    }

    @Test func cancellationStopsPendingTransfer() async throws {
        let transfer = Task { try await load("pending") }
        try await Task.sleep(for: .milliseconds(50))
        transfer.cancel()
        await #expect(throws: Error.self) { try await transfer.value }
    }
}
