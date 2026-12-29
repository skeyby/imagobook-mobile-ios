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
        let after = items.first { $0.name == "after" }?.value
        var headers = [String: String]()
        var status = 200
        var data = Data()
        switch (q, scope) {
        case ("alex", nil), ("alex@social.example", "profile"), ("alexan", "hashtag"):
            let file = Bundle.module.url(forResource: "profile-search", withExtension: "json", subdirectory: "Fixtures")!
            data = try! Data(contentsOf: file)
        case ("alex", "profile"):
            data = Data(#"{"profiles":[{"personId":"01900000-0000-7000-8000-000000000002","personUsername":"alex2","personDomain":"social.example","personName":"Alex Two"}],"hasMore":{"profiles":true}}"#.utf8)
            headers["Link"] = "</rest/v1/search?q=alex&type=profile&after=01900000-0000-7000-8000-000000000002>; rel=next"
        case ("alex", "hashtag") where after == nil:
            data = Data(#"{"hashtags":[{"hashtagName":"alex","followStatus":"none"}],"hasMore":{"hashtags":true}}"#.utf8)
            headers["Link"] = "</rest/v1/search?q=alex&type=hashtag&limit=20&after=alex>; rel=next"
        case ("alex", "hashtag") where after == "alex":
            data = Data(#"{"hashtags":[{"hashtagName":"alex","followStatus":"none"},{"hashtagName":"alex2","followStatus":"none"}],"hasMore":{"hashtags":false}}"#.utf8)
        case ("legacy", _), ("noLink", _):
            data = Data(#"{"profiles":[{"personId":"01900000-0000-7000-8000-000000000001","personUsername":"alex","personDomain":"social.example","personName":"Alex"}],"hashtags":[{"hashtagName":"alex","followStatus":"none"}]}"#.utf8)
            if q == "legacy" { headers["Link"] = "<https://other.example/unsafe>; rel=next" }
        case ("unsafe", "hashtag"):
            data = Data(#"{"hashtags":[{"hashtagName":"unsafe","followStatus":"none"}],"hasMore":{"hashtags":true}}"#.utf8)
            headers["Link"] = "<https://other.example/rest/v1/search?q=unsafe&type=hashtag&after=unsafe>; rel=next"
        case ("old", "hashtag"): data = Data(#"{"profiles":[]}"#.utf8)
        case ("unsupported", "hashtag"):
            status = 422
            data = Data(#"{"errors":{"type":["unsupported"]}}"#.utf8)
        case ("ab", nil): status = 422
        default: status = 400
        }
        let response = HTTPURLResponse(url: url, statusCode: valid ? status : 400, httpVersion: nil, headerFields: headers)!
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
        let tags = try await lookup(DiscoveryQuery("#alexan")!)
        #expect(tags.profiles == nil && tags.hashtags?.count == 1)
        #expect(tags.missingExactTag(for: "#Alex")?.name == "alex")
        #expect(tags.missingExactTag(for: "#Alexandra") == nil)
        #expect(tags.missingExactTag(for: "#not valid") == nil)
    }

    @Test func eachTabFetchesItsOwnResults() async throws {
        let search = DiscoverySearch(debounce: .zero, tab: .all)
        search.updateQuery("alex")
        for tab in [SearchTab.all, .profiles, .hashtags, .all] {
            search.selectTab(tab)
            let request = try #require(search.request)
            await search.load(request, lookup: lookup)
            guard case .results(let results) = search.state else {
                Issue.record("Missing results for \(tab)")
                return
            }
            switch tab {
            case .all:
                #expect(results.profiles?.first?.displayName == "Alex Example")
                #expect(results.hashtags?.first?.tag.name == "alexandra")
                #expect(results.next == nil)
            case .profiles:
                #expect(results.profiles?.first?.displayName == "Alex Two")
                #expect(results.next != nil)
            case .hashtags:
                #expect(results.hashtags?.first?.tag.name == "alex")
                let next = try #require(results.next)
                search.loadMore(next)
                let more = try #require(search.request)
                await search.load(more, lookup: lookup)
                guard case .results(let page) = search.state else { Issue.record("Missing second page"); return }
                #expect(page.hashtags?.map { $0.tag.name } == ["alex", "alex2"])
                #expect(page.next == nil)
            }
        }
    }

    @Test func oldServersDoNotPaginate() async throws {
        for term in ["legacy", "noLink"] {
            for tab in SearchTab.allCases {
                let page = try await lookup(DiscoveryQuery(term, tab: tab)!)
                #expect(page.next == nil)
                #expect(page.profiles?.count == 1 || page.hashtags?.count == 1)
            }
        }
    }

    @Test func repeatedProfileCursorStopsAndDeduplicates() async throws {
        let search = DiscoverySearch(debounce: .zero, tab: .profiles)
        search.updateQuery("alex")
        let first = try #require(search.request)
        await search.load(first, lookup: lookup)
        guard case .results(let page) = search.state else { Issue.record("Missing profiles"); return }
        let next = try #require(page.next)
        search.loadMore(next)
        let second = try #require(search.request)
        await search.load(second, lookup: lookup)
        guard case .results(let merged) = search.state else { Issue.record("Lost first page"); return }
        #expect(merged.next == nil)
        #expect(merged.profiles?.count == 1)
    }

    @Test func rejectsCrossOriginSearchLink() async {
        do {
            _ = try await lookup(DiscoveryQuery("unsafe", tab: .hashtags)!)
            Issue.record("Accepted a cross-origin continuation")
        } catch { #expect(error is OpenBookError) }
    }

    @Test func changingTabSupersedesPendingQueryAndPreservesInput() async throws {
        let search = DiscoverySearch(debounce: .zero, tab: .all)
        search.updateQuery(" @alex")
        #expect(search.tab == .profiles)
        let first = try #require(search.request)
        await search.load(first) { term in
            search.selectTab(.hashtags)
            return try await lookup(term)
        }
        let next = try #require(search.request)
        await search.load(next, lookup: lookup)
        guard case .results(let results) = search.state else { Issue.record("Missing hashtags"); return }
        #expect(results.hashtags?.first?.tag.name == "alex")
        #expect(search.query == " @alex")
        search.updateQuery("#a")
        #expect(search.tab == .hashtags && search.request == nil)
        #expect(DiscoveryQuery(" @alex@social.example", tab: .profiles)?.term == "alex@social.example")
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

    @Test func returningResumesOnlyAnInterruptedSearch() async throws {
        let search = DiscoverySearch(debounce: .zero)
        search.updateQuery("alex")
        let initial = try #require(search.request)
        search.cancelPending()
        search.resumeIfNeeded()
        let resumed = try #require(search.request)
        #expect(resumed != initial)
        await search.load(resumed, lookup: lookup)
        search.resumeIfNeeded()
        #expect(search.request == nil)
        guard case .results = search.state else { Issue.record("Lost results on return"); return }
    }

    @Test func failedContinuationKeepsRowsAndRequiresExplicitRetry() async throws {
        let search = DiscoverySearch(debounce: .zero)
        search.updateQuery("#alex")
        let first = try #require(search.request)
        await search.load(first, lookup: lookup)
        guard case .results(let page) = search.state else { Issue.record("Missing first page"); return }
        let next = try #require(page.next)
        search.loadMore(next)
        let more = try #require(search.request)
        await search.load(more) { _ in throw URLError(.timedOut) }
        #expect(search.pageError == .failed)
        search.loadMore(next)
        #expect(search.request == nil)
        search.loadMore(next, retry: true)
        let retry = try #require(search.request)
        await search.load(retry) { _ in throw ProfileSearchHint() }
        #expect(search.pageError == .expired)
        guard case .results(let retained) = search.state else { Issue.record("Lost first page"); return }
        #expect(retained.hashtags?.first?.tag.name == "alex")
        search.restart()
        let restart = try #require(search.request)
        await search.load(restart, lookup: lookup)
        guard case .results(let reloaded) = search.state else { Issue.record("Reload failed"); return }
        #expect(reloaded.next == next && search.pageError == nil)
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
