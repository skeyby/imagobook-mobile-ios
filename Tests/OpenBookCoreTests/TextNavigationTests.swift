import Foundation
import Testing
@testable import OpenBookCore

private func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!)
}
private let personID = "2f8c1653-5b14-4f82-a5b9-921e50fa4267"
private let anchor = "01900000-0000-7000-8000-000000000002"
private final class LinkTransport: URLProtocol, @unchecked Sendable {
    static let history = History()
    final class History: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String: [URLRequest]] = [:]
        func add(_ request: URLRequest) { lock.lock(); defer { lock.unlock() }; values[request.value(forHTTPHeaderField: "X-Key")!, default: []].append(request) }
        func calls(_ key: String) -> [URLRequest] { lock.lock(); defer { lock.unlock() }; return values[key] ?? [] }
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.history.add(request)
        do {
            guard request.httpMethod == "GET", request.url?.host == "example.org", request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token" else { throw OpenBookError.message("Unexpected request") }
            let scenario = request.value(forHTTPHeaderField: "X-Scenario")!
            let url = request.url!
            let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
            var status = 200
            var headers = ["Content-Type": "application/json"]
            let value: Any
            if url.path == "/rest/v1/search" {
                guard query == ["q": "@alex@example.org", "type": "profile"] else { throw OpenBookError.message("Unexpected search") }
                var profile: [String: Any] = ["personId": personID, "personUsername": "alex", "personDomain": "EXAMPLE.ORG", "personName": "Alex"]
                if scenario == "wrong-domain" { profile["personDomain"] = "elsewhere.org" }
                var profiles = scenario == "missing" ? [] : [profile]
                if scenario == "disappeared", let key = request.value(forHTTPHeaderField: "X-Key"),
                   Self.history.calls(key).count > 1 { profiles = [] }
                if scenario == "ambiguous" { var other = profile; other["personId"] = anchor; profiles.append(other) }
                if scenario == "duplicate" { profiles.append(profile) }
                if scenario == "503" { status = 503 }
                value = ["profiles": profiles]
            } else if url.path == "/rest/v1/persons/\(personID)" {
                var person = try JSONSerialization.jsonObject(with: fixture("person")) as! [String: Any]
                person["personDomain"] = scenario == "changed-handle" ? "elsewhere.org" : "example.org"
                value = person
            } else if url.path == "/rest/v1/hashtags/fotografía_2/posts" {
                guard query["sort"] == "postPublishedAt", query["direction"] == "desc", query["limit"] == "20", query["afterAt"] == nil, query["engine"] == nil else { throw OpenBookError.message("Unexpected hashtag page") }
                if let code = Int(scenario) { status = code }
                var post = (try JSONSerialization.jsonObject(with: fixture("posts-timeline")) as! [[String: Any]])[0]
                let more = query["after"] != nil
                if !more { post["postAttachments"] = [] }
                else {
                    post["postId"] = "01900000-0000-7000-8000-000000000003"
                    post["postAttachments"] = [["mediaId": "photo", "mediaUrl": "https://media.example/photo.png", "mediaPreviewUrl": "https://media.example/preview.png", "mediaMimeType": "image/png"]]
                }
                let next = try Instance("https://example.org").url(url.path, query: [.init(name: "sort", value: "postPublishedAt"), .init(name: "direction", value: "desc"), .init(name: "limit", value: "20"), .init(name: "after", value: anchor)])
                if !more || scenario == "repeat" || scenario == "empty" { headers["Link"] = "<\(next)>; rel=\"next\"" }
                if scenario == "cursor-error" && more { status = 422 }
                value = scenario == "empty" ? [] : [post]
            } else { throw OpenBookError.message("Unexpected destination") }
            let data = try JSONSerialization.data(withJSONObject: value)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() { }
}

@MainActor @Suite struct TextNavigationTests {
    private func setup(_ scenario: String = "pages") throws -> (APIClient, Credentials, String) {
        let key = UUID().uuidString
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LinkTransport.self]
        configuration.httpAdditionalHeaders = ["X-Key": key, "X-Scenario": scenario]
        let token = try JSONDecoder().decode(TokenResponse.self, from: Data(#"{"access_token":"test-token","token_type":"Bearer","expires_in":3600}"#.utf8))
        return (APIClient(session: URLSession(configuration: configuration)), try Credentials(instance: Instance("https://example.org"), clientID: "test", token: token), key)
    }
    @Test func officialFixturesDecode() throws {
        struct Search: Decodable { let profiles: [PersonReference] }
        #expect(try JSONDecoder().decode(Search.self, from: fixture("profile-search")).profiles.count == 1)
        #expect(try JSONDecoder().decode([Post].self, from: fixture("hashtag-posts")).count == 1)
    }
    @Test(arguments: ["pages", "duplicate"]) func mentionsResolveAnExactHandleThenReadCanonicalPerson(_ scenario: String) async throws {
        let (api, auth, key) = try setup(scenario)
        let profile = PersonProfile(source: .mention(PostMention(username: "alex", domain: "example.org")), api: api)
        await profile.load { auth }
        #expect(profile.person?.id == personID)
        #expect(profile.errorMessage == nil)
        #expect(LinkTransport.history.calls(key).count == 2)
    }
    @Test func refreshingAnUnresolvedMentionDropsThePreviousIdentity() async throws {
        let (api, auth, key) = try setup("disappeared")
        let profile = PersonProfile(source: .mention(PostMention(username: "alex", domain: "example.org")), api: api)
        await profile.load { auth }
        #expect(profile.person?.id == personID)
        await profile.load { auth }
        #expect(profile.person == nil)
        #expect(profile.errorMessage != nil)
        #expect(LinkTransport.history.calls(key).count == 3)
    }

    @Test(arguments: ["missing", "wrong-domain", "ambiguous", "changed-handle", "503"]) func unresolvedMentionsNeverChooseAnArbitrarySearchResult(_ scenario: String) async throws {
        let (api, auth, key) = try setup(scenario)
        let profile = PersonProfile(source: .mention(PostMention(username: "alex", domain: "example.org")), api: api)
        await profile.load { auth }
        #expect(profile.person == nil)
        #expect(profile.errorMessage != nil)
        #expect(LinkTransport.history.calls(key).count == (scenario == "changed-handle" ? 2 : 1))
    }
    @Test(arguments: ["pages", "repeat", "empty", "cursor-error"]) func hashtagFeedKeepsItsOwnPaginationAndFiltersLocally(_ scenario: String) async throws {
        let (api, auth, key) = try setup(scenario)
        let feed = PhotoFeed(source: .hashtag(PostHashtag("Fotografía_2")!), api: api)
        await feed.load(reset: true) { auth }
        #expect(LinkTransport.history.calls(key).count == (scenario == "empty" ? 1 : 2))
        #expect(feed.posts.count == (["pages", "repeat"].contains(scenario) ? 1 : 0))
        #expect(feed.needsRestart == (scenario == "cursor-error"))
        #expect(feed.errorMessage == nil || scenario == "cursor-error")
        #expect(!feed.timeline.hasNext)
    }
    @Test func hashtagContinuationCannotEscapeTheOriginalSource() async throws {
        let (api, auth, key) = try setup()
        let tag = PostHashtag("Fotografía_2")!
        let url = auth.instance.url("/rest/v1/hashtags/\(tag.name)/posts", query: [.init(name: "sort", value: "postPublishedAt"), .init(name: "direction", value: "desc"), .init(name: "after", value: anchor)])
        for unsafe in [url.absoluteString.replacingOccurrences(of: "example.org", with: "elsewhere.org"), url.absoluteString + "&afterAt=now", url.absoluteString + "&engine=timeline", url.absoluteString + "&after=" + anchor, url.absoluteString.replacingOccurrences(of: "direction=desc", with: "direction=asc"), url.absoluteString.replacingOccurrences(of: "/posts?", with: "/other?")] {
            await #expect(throws: (any Error).self) { _ = try await api.posts(source: .hashtag(tag), nextPage: URL(string: unsafe)!, credentials: auth) }
        }
        #expect(LinkTransport.history.calls(key).isEmpty)
    }
    @Test(arguments: ["404", "405", "501", "503"]) func unavailableHashtagsAreErrorsRatherThanEmptyResults(_ scenario: String) async throws {
        let (api, auth, _) = try setup(scenario)
        let feed = PhotoFeed(source: .hashtag(PostHashtag("Fotografía_2")!), api: api)
        await feed.load(reset: true) { auth }
        #expect(!feed.timeline.hasLoaded)
        #expect(feed.errorMessage != nil)
    }
}
