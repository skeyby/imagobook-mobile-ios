import Foundation
import Testing
@testable import OpenBookCore

private final class SearchProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        let q = items.first { $0.name == "q" }?.value
        let scope = items.first { $0.name == "type" }?.value
        let valid = request.httpMethod == "GET" && url.host == "example.org" && url.path == "/rest/v1/search" &&
            request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token"
        var status = 200
        var data = Data()
        switch (q, scope) {
        case ("alex", nil), ("@alex@social.example", "profile"), ("#alex", "hashtag"):
            let file = Bundle.module.url(forResource: "profile-search", withExtension: "json", subdirectory: "Fixtures")!
            data = try! Data(contentsOf: file)
        case ("#old", "hashtag"): data = Data(#"{"profiles":[]}"#.utf8)
        case ("#unsupported", "hashtag"):
            status = 422
            data = Data(#"{"errors":{"type":["unsupported"]}}"#.utf8)
        case ("ab", nil): status = 422
        default: status = 400
        }
        let response = HTTPURLResponse(url: url, statusCode: valid ? status : 400, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor
@Suite struct DiscoverySearchTests {
    private func lookup(_ query: DiscoveryQuery) async throws -> DiscoveryResults {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SearchProtocol.self]
        let api = APIClient(session: URLSession(configuration: config))
        let token = try JSONDecoder().decode(TokenResponse.self, from: Data(#"{"access_token":"test-token","token_type":"Bearer","expires_in":3600}"#.utf8))
        let auth = try Credentials(instance: Instance("https://example.org"), clientID: "client", token: token)
        return try await api.search(query, credentials: auth)
    }

    @Test func scopesAndExactTag() async throws {
        let mixed = try await lookup(DiscoveryQuery(" alex ")!)
        #expect(mixed.profiles?.first?.displayName == "Alex Example")
        #expect(mixed.hashtags?.first?.tag.name == "alexandra")
        #expect(mixed.missingExactTag(for: "alex") == nil)
        let people = try await lookup(DiscoveryQuery("@alex@social.example")!)
        #expect(people.profiles?.count == 1 && people.hashtags == nil)
        let tags = try await lookup(DiscoveryQuery("#alex")!)
        #expect(tags.profiles == nil && tags.hashtags?.count == 1)
        #expect(tags.missingExactTag(for: "#Alex")?.name == "alex")
        #expect(tags.missingExactTag(for: "#Alexandra") == nil)
        #expect(tags.missingExactTag(for: "#not valid") == nil)
    }

    @Test func thresholdAndStaleResults() async throws {
        let search = DiscoverySearch(debounce: .zero)
        for short in [" ", "a ", " @a", "#a", "# x "] {
            search.updateQuery(short)
            search.submit()
            #expect(search.request == nil)
        }
        search.updateQuery("alex")
        let first = try #require(search.request)
        await search.load(first) { term in
            search.updateQuery("#alex")
            return try await lookup(term)
        }
        let next = try #require(search.request)
        #expect(next != first)
        await search.load(next) { term in
            search.cancelPending()
            return try await lookup(term)
        }
        guard case .idle = search.state else { Issue.record("Cancelled search published results"); return }
        #expect(search.request == nil)
    }

    @Test func distinguishesValidationAndMissingSection() async throws {
        let search = DiscoverySearch()
        for input in ["#old", "#unsupported", "ab"] {
            search.updateQuery(input)
            search.submit()
            let request = try #require(search.request)
            await search.load(request, lookup: lookup)
            switch (input, search.state) {
            case ("ab", .invalid), ("#old", .unavailable), ("#unsupported", .unavailable): break
            default: Issue.record("Unexpected state for \(input)")
            }
        }
    }

    @Test func removesDuplicatesAndDeletedProfiles() throws {
        let data = Data(#"{"profiles":[{"personId":"A","personStatus":"deleted"}],"hashtags":[{"hashtagName":"Foto","followStatus":"accepted"},{"hashtagName":"foto","followStatus":"none"}]}"#.utf8)
        let result = try JSONDecoder().decode(DiscoveryResults.self, from: data)
        #expect(result.profiles?.isEmpty == true)
        #expect(result.hashtags?.count == 1)
        #expect(result.hashtags?.first?.following == true)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(DiscoveryResults.self, from: Data("{}".utf8)) }
    }
}
