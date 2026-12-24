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
            guard request.url?.host == "example.org", request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token" else { throw OpenBookError.message("Unexpected request") }
            let scenario = request.value(forHTTPHeaderField: "X-Scenario")!
            let url = request.url!
            if url.path == "/rest/v1/persons/\(personID)/messages" {
                var body = request.httpBody ?? Data()
                if let stream = request.httpBodyStream {
                    stream.open()
                    defer { stream.close() }
                    var buffer = [UInt8](repeating: 0, count: 512)
                    while true {
                        let count = stream.read(&buffer, maxLength: 512)
                        if count <= 0 { break }
                        body.append(contentsOf: buffer.prefix(count))
                    }
                }
                let json = try JSONSerialization.jsonObject(with: body) as? [String: Any]
                #expect(json?.count == 2)
                #expect(json?["messageContent"] as? String == "Hello 🌻")
                #expect(json?["messageShare"] as? [String: String] == ["shareType": "post", "postId": anchor])
                if scenario == "timeout" { throw URLError(.timedOut) }
                let verifyEmail = scenario == "verify-email"
                let status = verifyEmail ? 403 : Int(scenario)!
                let responseBody = verifyEmail ? #"{"code":"emailVerificationRequired"}"# : "malformed"
                let reply = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(responseBody.utf8))
                client?.urlProtocolDidFinishLoading(self)
                return
            }
            if url.path == "/rest/v1/hashtags/fotografía_2/follow" {
                try respondToFollow(url, scenario: scenario)
                return
            }
            guard request.httpMethod == "GET" else { throw URLError(.badURL) }
            let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
            var status = 200
            var headers = ["Content-Type": "application/json"]
            let value: Any
            if url.path == "/rest/v1/search" {
                if scenario == "longer-search" {
                    #expect(query == ["q": "al", "type": "profile"])
                    let reply = HTTPURLResponse(url: url, statusCode: 422, httpVersion: nil, headerFields: nil)!
                    client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
                    client?.urlProtocol(self, didLoad: Data(#"{"title":"Unprocessable Content","status":422,"errors":{"q":["Too short"]}}"#.utf8))
                    client?.urlProtocolDidFinishLoading(self)
                    return
                }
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
    private func respondToFollow(_ url: URL, scenario: String) throws {
        guard url.query == nil, request.httpBody == nil, request.httpBodyStream == nil else { throw URLError(.badURL) }
        let status: Int
        let body: Data
        switch request.httpMethod {
        case "GET":
            status = scenario.hasPrefix("legacy-") ? Int(scenario.dropFirst("legacy-".count))! : 200
            switch scenario {
            case "pending": body = Data(#"{"followStatus":"pending"}"#.utf8)
            case "html": body = Data("<html></html>".utf8)
            case "followed": body = try fixture("hashtag-follow-accepted")
            default: body = try fixture("hashtag-follow-none")
            }
        case "PUT":
            status = scenario == "existing" ? 200 : 201
            body = try fixture(scenario == "invalid" ? "hashtag-follow-none" : "hashtag-follow-accepted")
        case "DELETE":
            status = scenario == "missing-delete" ? 404 : 204
            body = Data()
        default: throw URLError(.badURL)
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !body.isEmpty { client?.urlProtocol(self, didLoad: body) }
        client?.urlProtocolDidFinishLoading(self)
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
    @Test func outgoingReferenceContainsOnlyTheSelectedIdentifier() throws {
        let id = try #require(UUID(uuidString: anchor))
        let tag = try #require(PostHashtag("#Fotografía_2"))
        let cases: [(MessageShare, [String: String])] = [
            (.post(id), ["shareType": "post", "postId": anchor]),
            (.person(id), ["shareType": "person", "personId": anchor]),
            (.hashtag(tag), ["shareType": "hashtag", "hashtagName": "fotografía_2"])
        ]
        for (reference, expected) in cases {
            let payload = try SharePayload(share: reference, text: " \n ")
            let fields = try JSONDecoder().decode([String: [String: String]].self, from: JSONEncoder().encode(payload))
            #expect(fields == ["messageShare": expected])
        }
        let message = String(repeating: "a", count: 5000)
        #expect(try SharePayload(share: .post(id), text: "  \(message) ").messageContent == message)
        #expect(throws: OpenBookError.self) { try SharePayload(share: .post(id), text: message + "a") }
    }

    @Test func recipientSearchWaitsForTwoCharactersAndExplainsStricterLimits() async throws {
        for input in ["", "  ", "a", " a ", "👩‍💻"] {
            #expect(ShareRecipient.searchTerm(input) == nil)
        }
        let query = try #require(ShareRecipient.searchTerm(" al "))
        let (api, auth, key) = try setup("longer-search")
        do {
            _ = try await api.searchProfiles(query: query, credentials: auth)
            Issue.record("Expected a search hint")
        } catch let hint as ProfileSearchHint {
            #expect(hint.localizedDescription == L10n.text("share.searchInvalid"))
            #expect(!hint.localizedDescription.contains("422"))
        }
        #expect(LinkTransport.history.calls(key).count == 1)
    }

    @Test func recipientSearchExcludesSelfDuplicatesAndUnavailableAccounts() async throws {
        let (api, auth, key) = try setup("duplicate")
        let profiles = try await api.searchProfiles(query: "@alex@example.org", credentials: auth)
        let account = try #require(UUID(uuidString: anchor))
        var candidates = profiles
        for status in ["deleted", "inactive", "active"] {
            let item = ["personId": status == "active" ? anchor : UUID().uuidString,
                        "personUsername": "skip", "personName": "Skip", "personDomain": "example.org", "personStatus": status]
            candidates.append(try JSONDecoder().decode(PersonReference.self, from: JSONEncoder().encode(item)))
        }
        let recipients = ShareRecipient.candidates(candidates, excluding: account)
        #expect(recipients.map(\.profile.id) == [personID])
        #expect(LinkTransport.history.calls(key).count == 1)
    }

    @Test(arguments: ["201", "403", "verify-email", "404", "422", "408", "503", "200", "timeout"])
    func privateShareIsOneWriteAndOnly201ConfirmsIt(_ scenario: String) async throws {
        let (api, auth, key) = try setup(scenario)
        let recipient = try #require(UUID(uuidString: personID))
        let post = try #require(UUID(uuidString: anchor))
        let draft = ShareDraft()
        draft.text = "  Hello 🌻  "
        await draft.send(.post(post), to: recipient, api: api) {
            await draft.send(.post(post), to: recipient, api: api) { Issue.record("Concurrent send"); return auth }
            return auth
        }
        let uncertain = ["408", "503", "200", "timeout"].contains(scenario)
        #expect(draft.sent == (scenario == "201"))
        if scenario == "verify-email" { #expect(draft.errorMessage == L10n.text("share.verifyEmail")) }
        if scenario == "403" { #expect(draft.errorMessage == L10n.text("share.rejected")) }
        #expect((draft.errorMessage == nil) == draft.sent)
        #expect(draft.needsConfirmation(for: recipient) == uncertain)
        #expect(!draft.needsConfirmation(for: post))
        #expect(draft.text == "  Hello 🌻  ")
        if uncertain || draft.sent {
            await draft.send(.post(post), to: recipient, api: api) { Issue.record("Automatic replay"); return auth }
        }
        let calls = LinkTransport.history.calls(key)
        #expect(calls.count == 1)
        let request = try #require(calls.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://example.org/rest/v1/persons/\(personID)/messages")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Accept-Language") == L10n.language)
        if uncertain {
            await draft.send(.post(post), to: recipient, api: api, confirmRetry: true) { auth }
            #expect(LinkTransport.history.calls(key).count == 2)
        }
    }

    @Test func changedSessionBeforeSubmissionDoesNotSend() async throws {
        let (api, _, key) = try setup()
        let id = try #require(UUID(uuidString: anchor))
        let draft = ShareDraft()
        await draft.send(.post(id), to: id, api: api) { throw CancellationError() }
        #expect(!draft.sent && !draft.needsConfirmation(for: id))
        #expect(LinkTransport.history.calls(key).isEmpty)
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

    @Test(arguments: ["legacy-404", "legacy-405", "legacy-501"])
    func unavailableFollowLeavesMediaFeedUsable(_ scenario: String) async throws {
        let (api, auth, key) = try setup(scenario)
        let tag = PostHashtag("#Fotografía_2")!
        let follows = HashtagFollows(api: api)
        let feed = PhotoFeed(source: .hashtag(tag), api: api)
        await follows.perform(.load, tag: tag) { auth }
        #expect(follows.states[tag] == .unavailable)
        await follows.perform(.request, tag: tag) { Issue.record("Unexpected write"); return auth }
        await feed.load(reset: true) { auth }
        #expect(feed.posts.count == 1 && feed.errorMessage == nil)
        #expect(LinkTransport.history.calls(key).map { $0.url!.lastPathComponent } == ["follow", "posts", "posts"])
    }

    @Test(arguments: ["new", "existing", "missing-delete"])
    func hashtagMutationsRequireConfirmedState(_ scenario: String) async throws {
        let (api, auth, key) = try setup(scenario)
        let tag = PostHashtag("#Fotografía_2")!
        let follows = HashtagFollows(api: api)
        await follows.perform(.request, tag: tag) { Issue.record("No initial status"); return auth }
        await follows.perform(.load, tag: tag) { auth }
        #expect(follows.states[tag] == .notFollowing)
        await follows.perform(.request, tag: tag) {
            await follows.perform(.request, tag: tag) { Issue.record("Duplicate write"); return auth }
            return auth
        }
        #expect(follows.states[PostHashtag("fotografía_2")!] == .following)
        await follows.perform(.unfollow, tag: tag) { auth }
        #expect(follows.states[tag] == (scenario == "missing-delete" ? .unavailable : .notFollowing))
        #expect(LinkTransport.history.calls(key).map(\.httpMethod) == ["GET", "PUT", "DELETE"])
    }

    @Test func alreadyFollowedHashtagDoesNotSendAnotherPut() async throws {
        let (api, auth, key) = try setup("followed")
        let tag = PostHashtag("fotografía_2")!
        let follows = HashtagFollows(api: api)
        await follows.perform(.load, tag: tag) { auth }
        #expect(follows.states[tag] == .following)
        await follows.perform(.request, tag: tag) { Issue.record("Already following"); return auth }
        #expect(LinkTransport.history.calls(key).map(\.httpMethod) == ["GET"])
    }

    @Test(arguments: ["pending", "legacy-503", "html", "invalid"])
    func unconfirmedHashtagStateRequiresAnotherRead(_ scenario: String) async throws {
        let (api, auth, key) = try setup(scenario)
        let tag = PostHashtag("fotografía_2")!
        let follows = HashtagFollows(api: api)
        await follows.perform(.load, tag: tag) { auth }
        if scenario == "invalid" { await follows.perform(.request, tag: tag) { auth } }
        guard case .failed = follows.states[tag] else { Issue.record("Expected retry"); return }
        await follows.perform(.request, tag: tag) { Issue.record("Unexpected write"); return auth }
        #expect(LinkTransport.history.calls(key).count == (scenario == "invalid" ? 2 : 1))
    }

    @Test func credentialFailureDoesNotDisableHashtagSupport() async throws {
        let (api, auth, key) = try setup()
        let tag = PostHashtag("fotografía_2")!
        let follows = HashtagFollows(api: api)
        await follows.perform(.load, tag: tag) { throw OpenBookError.http(404, "Token endpoint") }
        guard case .failed = follows.states[tag] else { Issue.record("Expected retry"); return }
        await follows.perform(.load, tag: tag) { auth }
        #expect(follows.states[tag] == .notFollowing)
        #expect(LinkTransport.history.calls(key).map(\.httpMethod) == ["GET"])
    }

    @Test func sessionChangeStopsHashtagWrite() async throws {
        let (api, auth, key) = try setup()
        let tag = PostHashtag("fotografía_2")!
        let follows = HashtagFollows(api: api)
        await follows.perform(.load, tag: tag) { auth }
        await follows.perform(.request, tag: tag) { follows.reset(); return auth }
        #expect(follows.states.isEmpty && follows.busy.isEmpty)
        #expect(LinkTransport.history.calls(key).count == 1)
    }
}
