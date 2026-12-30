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
        case ("hidden@social.example", nil), ("hidden@social.example", "profile"):
            let resolve = items.first { $0.name == "resolve" }
            if resolve == nil {
                data = Data(#"{"profiles":[]}"#.utf8)
            } else if resolve?.value == "true", after == nil {
                data = Data(#"{"profiles":[{"personId":"01900000-0000-7000-8000-000000000003","personUsername":"hidden","personDomain":"social.example","personName":"Hidden"}],"hasMore":{"profiles":false}}"#.utf8)
            } else { status = 400 }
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
        case ("alex", "post"), ("mixed", nil), ("repeated", "post"), ("mismatch", "post"):
            let file = Bundle.module.url(forResource: "posts-timeline", withExtension: "json", subdirectory: "Fixtures")!
            let fixture = try! JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [[String: Any]]
            var photo = fixture[0]
            photo["postId"] = "01900000-0000-7000-8000-000000000004"
            photo["postAttachments"] = ["audio/aac", "image/jpeg", "video/mp4"].enumerated().map { index, mime in
                ["mediaId": String(index), "mediaMimeType": mime,
                 "mediaUrl": "https://example.org/media/\(index)", "mediaPreviewUrl": "https://example.org/thumb/\(index)"]
            }
            var video = photo
            video["postId"] = "01900000-0000-7000-8000-000000000005"
            video["postCW"] = true
            video["postAttachments"] = Array((photo["postAttachments"] as! [[String: String]]).suffix(1))
            let lastID = fixture.last!["postId"] as! String
            if q == "mixed" {
                let mixed: [String: Any] = [
                    "posts": fixture + [photo, video, photo], "hasMore": ["posts": true],
                    "profiles": [], "hashtags": [["hashtagName": "mixed", "followStatus": "none"]]
                ]
                data = try! JSONSerialization.data(withJSONObject: mixed)
            } else if q == "repeated" || q == "mismatch" {
                let cursor = q == "mismatch" ? (photo["postId"] as! String) : lastID
                headers["Link"] = "</rest/v1/search?q=\(q!)&type=post&after=\(cursor)>; rel=next"
                data = try! JSONSerialization.data(withJSONObject: [
                    "posts": [photo] + fixture, "hasMore": ["posts": true]
                ])
            } else if after == nil {
                headers["Link"] = "</rest/v1/search?q=alex&type=post&limit=20&after=\(lastID)>; rel=next"
                data = try! JSONSerialization.data(withJSONObject: ["posts": fixture, "hasMore": ["posts": true]])
            } else if after == lastID {
                data = try! JSONSerialization.data(withJSONObject: ["posts": [photo, video, photo], "hasMore": ["posts": false]])
            } else { status = 400 }
        case ("legacy", "post"), ("noLink", "post"):
            status = 422
            data = Data(#"{"errors":{"type":["unsupported"]}}"#.utf8)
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

    @Test(arguments: ["hidden@social.example", " @hidden@social.example "])
    func submitResolvesAfterEmptySuggestions(_ input: String) async throws {
        let search = DiscoverySearch(debounce: .zero)
        search.updateQuery(input)
        let local = try #require(search.request)
        await search.load(local, lookup: lookup)
        guard case .results(let suggestions) = search.state else {
            Issue.record("Missing suggestions")
            return
        }
        #expect(suggestions.profiles?.isEmpty == true)
        #expect(search.canResolve)
        search.submit()
        let exact = try #require(search.request)
        search.submit()
        #expect(search.request == exact)
        await search.load(exact, lookup: lookup)
        guard case .results(let results) = search.state else {
            Issue.record("Missing exact result")
            return
        }
        #expect(results.profiles?.first?.displayName == "Hidden")
        #expect(results.next == nil)
        #expect(!search.canResolve)
        search.updateQuery("@other@social.example")
        #expect(search.canResolve)
    }

    @Test func immediateSubmitSupersedesDebounceAndTabChangeReturnsToLocalSearch() async throws {
        let search = DiscoverySearch()
        search.updateQuery("hidden@social.example")
        let pending = try #require(search.request)
        search.submit()
        let exact = try #require(search.request)
        await search.load(pending) { _ in
            Issue.record("Superseded autocomplete reached the network")
            throw CancellationError()
        }
        await search.load(exact) { query in
            #expect(query.resolve && query.scope == nil)
            search.selectTab(.profiles)
            return try await lookup(query)
        }
        let local = try #require(search.request)
        await search.load(local, lookup: lookup)
        guard case .results(let results) = search.state else { Issue.record("Missing profiles"); return }
        #expect(results.profiles?.isEmpty == true)
        #expect(search.canResolve)
    }

    @Test func exactLookupRejectsEvenAValidLocalContinuation() async throws {
        var query = try #require(DiscoveryQuery("@hidden@social.example", resolve: true))
        query.continuation = URL(string: "https://example.org/rest/v1/search?q=hidden@social.example&type=profile&after=01900000-0000-7000-8000-000000000003")
        do {
            _ = try await lookup(query)
            Issue.record("Accepted a cursor on an exact lookup")
        } catch OpenBookError.message(let message) {
            #expect(message == L10n.text("page.wrongList"))
        }
    }

    @Test func lateAutocompleteCannotReplaceSubmittedAddress() async throws {
        let search = DiscoverySearch(debounce: .zero)
        search.updateQuery("@hidden@social.example")
        let local = try #require(search.request)
        await search.load(local) { query in
            search.submit()
            let exact = try #require(search.request)
            await search.load(exact, lookup: lookup)
            return try await lookup(query)
        }
        guard case .results(let results) = search.state else {
            Issue.record("Missing result")
            return
        }
        #expect(results.profiles?.first?.displayName == "Hidden")
    }

    @Test func retryPreservesSearchMode() async throws {
        let search = DiscoverySearch(debounce: .zero)
        search.updateQuery("@hidden@social.example")
        for resolve in [false, true] {
            if resolve { search.submit() }
            let initial = try #require(search.request)
            await search.load(initial) { _ in throw URLError(.timedOut) }
            search.retry()
            let retry = try #require(search.request)
            await search.load(retry) { query in
                #expect(query.resolve == resolve)
                return try await lookup(query)
            }
        }
    }

    @Test func onlyFullProfileAddressesCanResolve() {
        for input in ["@alex", "alex@", "@@alex@example.org", "alex @example.org", "https://example.org/@alex", "#alex@example.org"] {
            #expect(DiscoveryQuery(input, tab: .all, resolve: true)?.resolve == false)
        }
        for tab in [SearchTab.posts, .hashtags] {
            #expect(DiscoveryQuery("alex@example.org", tab: tab, resolve: true)?.resolve == false)
        }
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
        for tab in [SearchTab.all, .profiles, .hashtags, .posts, .all] {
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
            case .posts:
                #expect(results.posts.isEmpty)
                #expect(results.next != nil)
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

    @Test func mixedSearchIncludesOnlyVisualPostsWithoutPagination() async throws {
        let page = try await lookup(DiscoveryQuery("mixed")!)
        #expect(page.hashtags?.first?.tag.name == "mixed")
        #expect(page.posts.count == 2)
        #expect(page.posts.first?.visualMedia.first?.isVideo == false)
        #expect(page.posts.last?.postCW == true)
        #expect(page.next == nil)
    }

    @Test func postSearchKeepsServerCursorAcrossTextOnlyPages() async throws {
        let search = DiscoverySearch(debounce: .zero, tab: .posts)
        search.updateQuery("alex")
        let first = try #require(search.request)
        await search.load(first, lookup: lookup)
        guard case .results(let page) = search.state else { Issue.record("Missing first page"); return }
        #expect(page.posts.isEmpty)
        let next = try #require(page.next)
        search.loadMore(next)
        let second = try #require(search.request)
        await search.load(second, lookup: lookup)
        guard case .results(let merged) = search.state else { Issue.record("Missing media"); return }
        #expect(merged.posts.count == 2)
        #expect(merged.posts.first?.visualMedia.map(\.id) == ["1", "2"])
        #expect(merged.posts.last?.visualMedia.first?.isVideo == true)
        #expect(merged.posts.last?.postCW == true)
        #expect(merged.next == nil)
        let post = try #require(merged.posts.first)
        search.reconcile(id: post.id, post: nil)
        guard case .results(let refreshed) = search.state else { Issue.record("Lost results"); return }
        #expect(refreshed.posts.count == 1)
    }

    @Test func repeatedPostPageCannotRestoreRemovedMediaOrKeepPaging() async throws {
        let search = DiscoverySearch(debounce: .zero, tab: .posts)
        search.updateQuery("repeated")
        let first = try #require(search.request)
        await search.load(first, lookup: lookup)
        guard case .results(let page) = search.state else { Issue.record("Missing first page"); return }
        let post = try #require(page.posts.first)
        let next = try #require(page.next)
        search.loadMore(next)
        let second = try #require(search.request)
        await search.load(second) { query in
            search.reconcile(id: post.id, post: nil)
            return try await lookup(query)
        }
        guard case .results(let merged) = search.state else { Issue.record("Lost results"); return }
        #expect(merged.posts.isEmpty)
        #expect(merged.next == nil)
    }

    @Test func rejectsCursorFromLastVisiblePostWhenRawPageEndsInText() async {
        do {
            _ = try await lookup(DiscoveryQuery("mismatch", tab: .posts)!)
            Issue.record("Accepted a continuation for the wrong post")
        } catch { #expect(error is OpenBookError) }
    }

    @Test func postSearchDoesNotAffectOtherCategories() async throws {
        let search = DiscoverySearch(debounce: .zero, tab: .posts)
        search.updateQuery("#legacy")
        #expect(search.tab == .posts)
        let request = try #require(search.request)
        await search.load(request, lookup: lookup)
        guard case .postsUnsupported = search.state else { Issue.record("Unsupported category"); return }
        search.selectTab(.all)
        let all = try #require(search.request)
        await search.load(all, lookup: lookup)
        guard case .results(let results) = search.state else { Issue.record("Lost mixed search"); return }
        #expect(results.posts.isEmpty && results.profiles?.count == 1)
    }

    @Test func oldServersDoNotPaginate() async throws {
        for term in ["legacy", "noLink"] {
            for tab in [SearchTab.all, .profiles, .hashtags] {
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
