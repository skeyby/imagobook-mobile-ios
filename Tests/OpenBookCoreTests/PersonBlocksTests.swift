import Foundation
import Testing
@testable import OpenBookCore

private let firstPerson = "01900000-0000-7000-8000-0000000000ab"
private let secondPerson = "01900000-0000-7000-8000-000000000009"

private final class BlockProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let (status, data, headers) = try response()
            let reply = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
            client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private func response() throws -> (Int, Data, [String: String]) {
        let url = request.url!
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture",
              !query.contains(where: { ["page", "cursor", "afterAt", "sort"].contains($0.name) }) else {
            return (400, Data(), [:])
        }
        let mode = request.value(forHTTPHeaderField: "X-Block-Fixture")
        if url.path == "/rest/v1/me/blocks" {
            if mode == "legacy" { return (404, Data(), [:]) }
            guard request.httpMethod == "GET", query.contains(.init(name: "limit", value: "20")) else {
                return (400, Data(), [:])
            }
            var owner = ["personUsername": "bob", "personName": "Bob", "personDomain": "example.org"]
            let last = mode != "loop" && query.contains(.init(name: "after", value: firstPerson))
            owner["personId"] = last ? secondPerson : firstPerson
            let link = last ? [:] : ["Link": "<?limit=20&after=\(firstPerson)>; rel=\"next\""]
            return (200, try JSONSerialization.data(withJSONObject: [owner]), link)
        }
        if url.path == "/rest/v1/persons/\(firstPerson)/block" || url.path == "/rest/v1/persons/\(secondPerson)/block" {
            guard request.httpBody == nil, request.httpBodyStream == nil,
                  ["PUT", "DELETE", "GET"].contains(request.httpMethod ?? "") else { return (400, Data(), [:]) }
            if mode == "missing" { return (404, Data(), [:]) }
            let state = ["blocking": request.httpMethod == "PUT" && mode != "mismatch", "blockedBy": mode == "mutual"]
            return (200, try JSONSerialization.data(withJSONObject: state), [:])
        }
        return (400, Data(), [:])
    }
}

@MainActor @Suite struct PersonBlocksTests {
    private func setup(_ mode: String = "normal") throws -> (APIClient, Credentials) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BlockProtocol.self]
        configuration.httpAdditionalHeaders = ["X-Block-Fixture": mode]
        let token = try JSONDecoder().decode(TokenResponse.self, from: Data(#"{"access_token":"fixture","token_type":"Bearer","expires_in":3600}"#.utf8))
        let credentials = try Credentials(instance: Instance("https://example.org"), clientID: "client", token: token)
        return (APIClient(session: URLSession(configuration: configuration)), credentials)
    }

    @Test func blockedPeopleFollowLinkAndResetWithSession() async throws {
        let (api, auth) = try setup()
        let blocks = PersonBlocks(api: api)
        await blocks.load(reset: true) { auth }
        #expect(blocks.blocking(firstPerson))
        #expect(!blocks.blocking(secondPerson))
        await blocks.load(reset: false) { auth }
        #expect(blocks.pages.items.map(\.id) == [firstPerson, secondPerson])
        #expect(blocks.blocking(secondPerson))
        blocks.reset()
        #expect(blocks.canInteract(firstPerson))
        #expect(blocks.pages.items.isEmpty)
    }

    @Test func repeatedCursorPreservesKnownBlocksUntilRestart() async throws {
        let (api, auth) = try setup("loop")
        let blocks = PersonBlocks(api: api)
        try await blocks.set(true, id: secondPerson, viewerID: firstPerson) { auth }
        await blocks.load(reset: true) { auth }
        let revision = blocks.pages.refreshRevision
        let cursor = try #require(blocks.pages.next)
        await blocks.load(reset: false) { auth }
        #expect(blocks.pages.retryFromStart && blocks.pages.errorMessage != nil)
        #expect(blocks.blocking(secondPerson))
        await blocks.load(reset: false) { Issue.record("Cursor reused"); return auth }
        await blocks.load(reset: true) { auth }
        #expect(blocks.pages.next == cursor)
        #expect(blocks.pages.refreshRevision != revision)
        #expect(blocks.pages.errorMessage == nil)
    }

    @Test func cancelledListRefreshPreservesNewerProfileRead() async throws {
        let (api, auth) = try setup()
        let blocks = PersonBlocks(api: api)
        await blocks.load(reset: true) { auth }
        await blocks.refresh(id: firstPerson) { auth }
        await blocks.load(reset: true) { throw CancellationError() }
        await blocks.load(reset: false) { auth }
        #expect(!blocks.blocking(firstPerson))
        #expect(blocks.blocking(secondPerson))
    }

    @Test func unblockingDoesNotClearIncomingRestriction() async throws {
        let (api, auth) = try setup("mutual")
        let blocks = PersonBlocks(api: api)
        await blocks.refresh(id: firstPerson) { auth }
        #expect(!blocks.blocking(firstPerson) && blocks.restricted(firstPerson))
        try await blocks.set(true, id: firstPerson, viewerID: secondPerson) { auth }
        #expect(blocks.blocking(firstPerson))
        try await blocks.set(false, id: firstPerson, viewerID: secondPerson) { auth }
        #expect(!blocks.blocking(firstPerson))
        #expect(!blocks.canInteract(firstPerson))
    }

    @Test func missingPersonAndContradictoryResponseDoNotConfirmBlock() async throws {
        for mode in ["missing", "mismatch"] {
            let (api, auth) = try setup(mode)
            let blocks = PersonBlocks(api: api)
            do {
                try await blocks.set(true, id: firstPerson, viewerID: secondPerson) { auth }
                Issue.record("Unexpected block success")
            } catch {
                #expect(!blocks.unsupported && blocks.canInteract(firstPerson))
                #expect(blocks.revision == 0)
            }
        }
    }

    @Test func oldInstanceDisablesBlocksWithoutDisablingInteractions() async throws {
        let (api, auth) = try setup("legacy")
        let blocks = PersonBlocks(api: api)
        await blocks.load(reset: true) { auth }
        #expect(blocks.unsupported && blocks.canInteract(firstPerson))
        await blocks.refresh(id: firstPerson) { Issue.record("Unexpected status probe"); return auth }
        blocks.reset()
        #expect(!blocks.unsupported)
    }

    @Test func sessionChangeInvalidatesSuspendedBlock() async throws {
        let (api, auth) = try setup()
        let blocks = PersonBlocks(api: api)
        do {
            try await blocks.set(true, id: firstPerson, viewerID: secondPerson) {
                blocks.reset()
                return auth
            }
            Issue.record("Stale write accepted")
        } catch is CancellationError {
            #expect(blocks.canInteract(firstPerson))
        }
    }

    @Test func paginatedListCannotUndoNewerProfileStatus() async throws {
        let (api, auth) = try setup()
        let blocks = PersonBlocks(api: api)
        await blocks.load(reset: true) { auth }
        #expect(blocks.blocking(firstPerson))
        await blocks.refresh(id: firstPerson) { auth }
        #expect(!blocks.blocking(firstPerson))
        await blocks.load(reset: false) { auth }
        #expect(blocks.canInteract(firstPerson))
        #expect(blocks.blocking(secondPerson))
    }

    @Test func staleStatusCannotUndoConfirmedBlock() async throws {
        let (api, auth) = try setup()
        let blocks = PersonBlocks(api: api)
        await blocks.refresh(id: firstPerson) {
            try await blocks.set(true, id: firstPerson, viewerID: secondPerson) { auth }
            return auth
        }
        #expect(blocks.blocking(firstPerson))
        #expect(blocks.revision == 1)
    }

    @Test func hidesPostsByBlockedAuthorsAndBoosters() async throws {
        let (api, auth) = try setup()
        let blocks = PersonBlocks(api: api)
        let url = try #require(Bundle.module.url(forResource: "posts-timeline", withExtension: "json", subdirectory: "Fixtures"))
        let posts = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
        var value = posts[0]
        var boost = value["postAnnounce"] as! [String: Any]
        let author = ["personId": firstPerson, "personUsername": "bob", "personName": "Bob", "personDomain": "example.org"]
        boost["announceAuthor"] = author
        value["postAnnounce"] = boost
        func decode() throws -> Post {
            try JSONDecoder().decode(Post.self, from: JSONSerialization.data(withJSONObject: value))
        }
        let boosted = try decode()
        value["postAnnounce"] = nil
        let original = try decode()
        value["postAuthor"] = author
        let authored = try decode()
        try await blocks.set(true, id: firstPerson, viewerID: secondPerson) { auth }
        #expect(blocks.hides(boosted))
        #expect(!blocks.hides(original))
        #expect(blocks.hides(authored))
        try await blocks.set(false, id: firstPerson, viewerID: secondPerson) { auth }
        #expect(!blocks.hides(boosted))
        #expect(!blocks.hides(authored))
    }

    @Test func rejectsSelfAndInvalidPagesBeforeSending() async throws {
        let (api, auth) = try setup()
        let blocks = PersonBlocks(api: api)
        await #expect(throws: OpenBookError.self) {
            try await blocks.set(true, id: firstPerson, viewerID: firstPerson) {
                Issue.record("Self-block reached authorization")
                return auth
            }
        }
        let page = "https://example.org/rest/v1/me/blocks?limit=20&after=\(firstPerson)"
        for link in [page.replacingOccurrences(of: "example.org", with: "other.example"),
                     page.replacingOccurrences(of: "/blocks", with: "/other"),
                     page + "&after=\(secondPerson)", page + "&extra=1", page + "#fragment"] {
            let url = URL(string: link)!
            do {
                _ = try await api.blockedPeople(next: url, credentials: auth)
                Issue.record("Invalid link followed")
            } catch OpenBookError.message { }
        }
    }
}
