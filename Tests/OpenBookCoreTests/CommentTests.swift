import Foundation
import Testing
@testable import OpenBookCore

private let postID = "01900000-0000-7000-8000-000000000002"
private func id(_ value: Int) -> String { String(format: "01900000-0000-7000-8000-%012d", value) }
private func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!)
}
private func document(_ number: Int, parent: Int? = nil, post: String = postID) throws -> [String: Any] {
    var value = try JSONSerialization.jsonObject(with: fixture("comment")) as! [String: Any]
    value["commentId"] = id(number)
    value["commentParentId"] = parent.map { id($0) as Any } ?? NSNull()
    value["commentPostId"] = post
    return value
}
private func comment(_ number: Int, parent: Int? = nil) throws -> OpenBookCore.Comment {
    try JSONDecoder().decode(OpenBookCore.Comment.self, from: JSONSerialization.data(withJSONObject: document(number, parent: parent)))
}

private final class Backend: @unchecked Sendable {
    static let shared = Backend()
    private let lock = NSLock()
    private var scenarios: [String: String] = [:]
    private var history: [String: [URLRequest]] = [:]
    func set(_ key: String, _ scenario: String) { lock.lock(); defer { lock.unlock() }; scenarios[key] = scenario }
    func calls(_ key: String) -> [URLRequest] { lock.lock(); defer { lock.unlock() }; return history[key] ?? [] }
    func respond(_ request: URLRequest) throws -> (Int, Data, [String: String]) {
        let key = request.value(forHTTPHeaderField: "X-Test-Key")!
        lock.lock()
        history[key, default: []].append(request)
        let scenario = scenarios[key] ?? "pages"
        lock.unlock()
        guard request.url?.host == "example.org",
              request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token" else {
            throw OpenBookError.message("Unexpected request")
        }
        if request.httpMethod == "POST" {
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
            if request.url?.lastPathComponent == "reports" {
                #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
                #expect(request.value(forHTTPHeaderField: "Accept-Language") == L10n.language)
                let json = try JSONDecoder().decode([String: String].self, from: body)
                if request.url?.path == "/rest/v1/posts/\(postID)/reports" {
                    #expect(json == ["reason": "spam"])
                } else {
                    #expect(request.url?.path == "/rest/v1/posts/\(postID)/comments/\(id(4))/reports")
                    #expect(json == ["reason": "harassment", "details": "Ripetuto 🐈"])
                }
                if scenario == "timeout" { throw URLError(.timedOut) }
                return (Int(scenario) ?? 204, Data(), [:])
            }
            guard request.url?.absoluteString == "https://example.org/rest/v1/posts/\(postID)/comments",
                  request.value(forHTTPHeaderField: "Content-Type") == "application/json",
                  try JSONDecoder().decode([String: String].self, from: body) == ["commentContent": "**Ciao**\n@a@example.org"]
            else { throw URLError(.badURL) }
            if scenario == "created" { return (201, try JSONSerialization.data(withJSONObject: document(8)), [:]) }
            if scenario == "timeout" { throw URLError(.timedOut) }
            if scenario == "verify" { return (403, Data(#"{"code":"emailVerificationRequired"}"#.utf8), [:]) }
            return (Int(scenario) ?? 201, Data("malformed".utf8), [:])
        }
        guard request.httpMethod == "GET" else { throw URLError(.badURL) }
        var status = 200
        var headers = ["Content-Type": "application/json"]
        let data: Data
        if request.url!.path.hasSuffix("/comments") {
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems ?? []
            let after = query.first { $0.name == "after" }?.value
            if let code = Int(scenario) { status = code }
            if scenario == "legacy" || scenario == "missing" { status = 404 }
            if scenario == "malformed" { return (200, Data("not json".utf8), headers) }
            let objects: [[String: Any]]
            if scenario == "empty" { objects = [] }
            else if scenario == "wrong-post" { objects = [try document(4, post: id(99))] }
            else if after == nil { objects = [try document(4), try document(5, parent: 4)] }
            else { objects = [try document(5, parent: 4), try document(6, parent: 7)] }
            if after != nil && scenario == "hidden" {
                var placeholder = try document(5, parent: 4)
                placeholder["commentHidden"] = true
                return (200, try JSONSerialization.data(withJSONObject: [placeholder, document(6, parent: 5)]), headers)
            }
            if after == nil || scenario == "repeat" || scenario == "empty" {
                let query = after == nil ? "after=\(id(5))&sort=commentPublishedAt&direction=asc&limit=20" : "limit=20&direction=asc&sort=commentPublishedAt&after=\(id(5))"
                headers["Link"] = "<https://example.org/rest/v1/posts/\(postID)/comments?\(query)>; rel=\"next\""
            }
            data = try JSONSerialization.data(withJSONObject: objects)
        } else {
            if scenario == "missing" || scenario == "403" { status = scenario == "missing" ? 404 : 403 }
            var value = (try JSONSerialization.jsonObject(with: fixture("posts-timeline")) as! [[String: Any]])[0]
            if scenario == "wrong-post" { value["postId"] = id(99) }
            data = try JSONSerialization.data(withJSONObject: value)
        }
        return (status, data, headers)
    }
}
private final class Transport: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (code, data, headers) = try Backend.shared.respond(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: headers)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() { }
}

@MainActor @Suite struct CommentTests {
    private func setup(_ scenario: String = "pages") throws -> (String, APIClient, Credentials) {
        let key = UUID().uuidString
        Backend.shared.set(key, scenario)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Transport.self]; config.httpAdditionalHeaders = ["X-Test-Key": key]
        let token = try JSONDecoder().decode(TokenResponse.self, from: Data(#"{"access_token":"test-token","token_type":"Bearer","expires_in":3600}"#.utf8))
        return (key, APIClient(session: URLSession(configuration: config)), try Credentials(instance: Instance("https://example.org"), clientID: "test", token: token))
    }

    @Test func creationRequiresTextAndAcceptsMalformedCreatedResponse() async throws {
        let (key, api, auth) = try setup()
        let composer = CommentComposer(postID: postID, api: api)
        composer.text = "  \n "
        let empty = await composer.send { auth }
        #expect(!empty && Backend.shared.calls(key).isEmpty)
        composer.text = "**Ciao**\n@a@example.org"
        let sent = await composer.send {
            let duplicate = await composer.send { auth }
            #expect(!duplicate)
            return auth
        }
        #expect(sent && composer.text.isEmpty && !composer.isSending)
        #expect(Backend.shared.calls(key).count == 1)
    }

    @Test(arguments: ["timeout", "503", "408", "202"])
    func uncertainWriteRequiresExplicitRetry(scenario: String) async throws {
        let (key, api, auth) = try setup(scenario)
        let composer = CommentComposer(postID: postID, api: api)
        composer.text = "**Ciao**\n@a@example.org"
        let first = await composer.send { auth }
        let replay = await composer.send { auth }
        #expect(!first && !replay && composer.uncertain && composer.hasDraft)
        #expect(Backend.shared.calls(key).count == 1)
        Backend.shared.set(key, "201")
        let retry = await composer.send(confirmRetry: true) { auth }
        #expect(retry && !composer.uncertain && !composer.hasDraft)
        #expect(Backend.shared.calls(key).count == 2)
    }

    @Test(arguments: ["verify", "422", "405", "501"])
    func rejectionPreservesDraft(scenario: String) async throws {
        let (_, api, auth) = try setup(scenario)
        let composer = CommentComposer(postID: postID, api: api)
        composer.text = "**Ciao**\n@a@example.org"
        let sent = await composer.send { auth }
        #expect(!sent && !composer.uncertain && composer.hasDraft && composer.message != nil)
        if scenario == "verify" { #expect(composer.message == OpenBookError.http(403, L10n.text("composer.verifyEmail")).localizedDescription) }
    }

    @Test func confirmedCommentRespectsPaginationAndIsShownOnce() async throws {
        let (_, api, auth) = try setup("created")
        let feed = CommentFeed(postID: postID, api: api)
        let composer = CommentComposer(postID: postID, api: api)
        await feed.load(reset: true) { auth }
        let cursor = try #require(feed.nextPage)
        composer.text = "**Ciao**\n@a@example.org"
        _ = await composer.send(onCreated: { if let created = $0 { feed.appendCreated(created) } }) { auth }
        #expect(feed.nextPage == cursor && feed.comments.count == 2)
        await feed.load(reset: false) { auth }
        #expect(feed.comments.last?.id == id(8))
        feed.appendCreated(try comment(8))
        #expect(feed.comments.map(\.id) == [id(4), id(5), id(6), id(8)])
    }

    @Test func creationDuringLastPageSurvivesOlderReadAndDeduplicatesServerResult() async throws {
        let (_, api, auth) = try setup()
        let feed = CommentFeed(postID: postID, api: api)
        await feed.load(reset: true) { auth }
        await feed.load(reset: false) {
            feed.appendCreated(try comment(6))
            feed.appendCreated(try comment(8))
            return auth
        }
        #expect(feed.comments.map(\.id) == [id(4), id(5), id(6), id(8)])
    }

    @Test func refreshRetainsOnlyConcurrentCreations() async throws {
        let (key, api, auth) = try setup()
        let feed = CommentFeed(postID: postID, api: api)
        await feed.load(reset: true) { auth }
        feed.appendCreated(try comment(8))
        Backend.shared.set(key, "empty")
        await feed.load(reset: true) {
            feed.appendCreated(try comment(9))
            return auth
        }
        #expect(feed.comments.map(\.id) == [id(9)])
    }

    @Test func pendingCreationsCannotCrossConsentReset() async throws {
        let (key, api, auth) = try setup()
        let feed = CommentFeed(postID: postID, api: api)
        await feed.load(reset: true) { auth }
        feed.appendCreated(try comment(8))
        feed.reset()
        Backend.shared.set(key, "empty")
        await feed.load(reset: true) { auth }
        #expect(feed.comments.isEmpty)
    }

    @Test func officialCommentExamplesKeepOptionalMetadata() throws {
        let value = try JSONDecoder().decode(OpenBookCore.Comment.self, from: fixture("comment"))
        #expect(value.id == id(4) && value.commentPostId == postID && value.commentParentId == nil)
        #expect(value.commentAttachments == nil && value.commentCustomEmojis == nil && value.commentEditedAt == nil)
        let page = try JSONDecoder().decode([OpenBookCore.Comment].self, from: fixture("comments-page"))
        #expect(page.count == 1 && page[0].commentCounters.commentLikesCount == 0)
    }

    @Test func loadsAscendingServerPagesAndDeduplicatesWithoutChangingContinuation() async throws {
        let (key, api, auth) = try setup()
        let feed = CommentFeed(postID: postID, api: api)
        await feed.load(reset: true) { auth }
        let next = try #require(feed.nextPage)
        await feed.load(reset: false) { auth }
        #expect(feed.comments.map(\.id) == [id(4), id(5), id(6)])
        #expect(feed.hasLoaded && !feed.hasNext && feed.availability == .available)
        let calls = Backend.shared.calls(key)
        #expect(calls.count == 2 && calls[1].url == next)
        #expect(calls.allSatisfy { $0.value(forHTTPHeaderField: "If-None-Match") == nil })
        let query = URLComponents(url: calls[0].url!, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(query.contains(.init(name: "sort", value: "commentPublishedAt")))
        #expect(query.contains(.init(name: "direction", value: "asc")))
    }

    @Test(arguments: ["empty", "repeat"]) func emptyPagesAndRepeatedAnchorsStop(scenario: String) async throws {
        let (_, api, auth) = try setup(scenario)
        let feed = CommentFeed(postID: postID, api: api)
        await feed.load(reset: true) { auth }
        if feed.hasNext { await feed.load(reset: false) { auth } }
        #expect(feed.hasLoaded && !feed.hasNext && feed.errorMessage == nil)
    }

    @Test func rejectsUntrustedCommentPagesBeforeSendingCredentials() async throws {
        let (key, api, auth) = try setup()
        let valid = "https://example.org/rest/v1/posts/\(postID)/comments?after=\(id(5))&sort=commentPublishedAt&direction=asc"
        for unsafe in [valid.replacingOccurrences(of: "example.org", with: "other.example"),
                       valid.replacingOccurrences(of: postID, with: id(99)),
                       valid.replacingOccurrences(of: "direction=asc", with: "direction=desc"),
                       valid + "&afterAt=2026-01-01T00:00:00Z", valid + "&after=\(id(6))",
                       valid.replacingOccurrences(of: "https://", with: "https://user:password@"),
                       valid.replacingOccurrences(of: "/comments?", with: "/%63omments?")] {
            await #expect(throws: (any Error).self) { _ = try await api.comments(postID: postID, nextPage: URL(string: unsafe)!, credentials: auth) }
        }
        #expect(Backend.shared.calls(key).isEmpty)
    }

    @Test(arguments: ["legacy", "405", "501"]) func detectsUnsupportedCommentsAndCanRecover(scenario: String) async throws {
        let (key, api, auth) = try setup(scenario)
        let feed = CommentFeed(postID: postID, api: api)
        await feed.load(reset: true) { auth }
        #expect(feed.availability == .unsupported && !feed.hasLoaded && feed.errorMessage == nil)
        #expect(Backend.shared.calls(key).count == (scenario == "legacy" ? 2 : 1))
        Backend.shared.set(key, "pages")
        await feed.load(reset: true) { auth }
        #expect(feed.availability == .available && feed.hasLoaded)
    }

    @Test(arguments: ["missing", "401", "403", "429", "503", "malformed", "wrong-post", "422"])
    func accessAndTransportErrorsAreNotEmptyOrUnsupported(scenario: String) async throws {
        let (_, api, auth) = try setup(scenario)
        let feed = CommentFeed(postID: postID, api: api)
        await feed.load(reset: true) { auth }
        #expect(feed.availability == .unknown && !feed.hasLoaded && feed.errorMessage != nil)
        #expect(feed.needsRestart == (scenario == "422"))
    }

    @Test func groupsRepliesRetainsOrphansAndReattachesThemWhenParentArrives() throws {
        let child = try comment(5, parent: 4)
        let orphan = CommentThread.rows(in: [child])
        #expect(orphan.count == 1 && orphan[0].depth == 1 && orphan[0].parentUnavailable)
        let rows = CommentThread.rows(in: [child, try comment(6), try comment(4), try comment(7, parent: 4)])
        #expect(rows.map(\.id) == [id(6), id(4), id(5), id(7)])
        #expect(rows.map(\.depth) == [0, 0, 1, 1] && !rows[2].parentUnavailable)
    }

    @Test func cyclesAndDuplicatesCannotHideOrDuplicateReplies() throws {
        let rows = CommentThread.rows(in: [try comment(4, parent: 5), try comment(5, parent: 4), try comment(6, parent: 6), try comment(4)])
        #expect(rows.count == 3 && Set(rows.map(\.id)) == [id(4), id(5), id(6)])
    }

    @Test func revokingConsentBeforeCredentialsArrivePreventsTheRead() async throws {
        let (key, api, auth) = try setup()
        let feed = CommentFeed(postID: postID, api: api)
        var release: CheckedContinuation<Credentials, Never>?
        let task = Task { await feed.load(reset: true) { await withCheckedContinuation { release = $0 } } }
        while release == nil { await Task.yield() }
        feed.reset()
        release?.resume(returning: auth)
        _ = await task.value
        #expect(Backend.shared.calls(key).isEmpty && !feed.hasLoaded && !feed.isLoading)
    }

    @Test func detailVerifiesIdentityAndDropsInaccessibleContent() async throws {
        let (key, api, auth) = try setup()
        let detail = PostDetail(postID: postID, api: api)
        await detail.load { auth }
        #expect(detail.post?.id == postID)
        Backend.shared.set(key, "403")
        await detail.load { auth }
        #expect(detail.post == nil && detail.errorMessage != nil)
        Backend.shared.set(key, "wrong-post")
        await detail.load { auth }
        #expect(detail.post == nil && detail.errorMessage != nil)
    }

    @Test func consentTracksProtectedTextAndAttachmentsButNotReactions() throws {
        let data = try fixture("posts-timeline")
        var value = (try JSONSerialization.jsonObject(with: data) as! [[String: Any]])[0]
        func post() throws -> Post { try JSONDecoder().decode(Post.self, from: JSONSerialization.data(withJSONObject: value)) }
        let original = try PostContentConsent(post: post())
        value["postMyInteractions"] = ["postLiked": true, "postAnnounced": false, "postDirectAnnounced": false]
        #expect(try PostContentConsent(post: post()) == original)
        value["postCW"] = !original.requiresConsent
        #expect(try PostContentConsent(post: post()) != original)
        value["postCW"] = original.requiresConsent
        value["postContent"] = "Changed protected text"
        #expect(try PostContentConsent(post: post()) != original)
        value["postContent"] = original.text
        value["postAttachments"] = []
        #expect(try PostContentConsent(post: post()) != original)
    }
}

@Suite struct DetailPresentationTests {
    private func sample() throws -> [String: Any] {
        let fixtures = try JSONSerialization.jsonObject(with: fixture("posts-timeline")) as! [[String: Any]]
        return fixtures[0]
    }

    private func decode(_ value: [String: Any]) throws -> Post {
        try JSONDecoder().decode(Post.self, from: JSONSerialization.data(withJSONObject: value))
    }

    @Test func sensitivePostWithoutReasonRequiresConsentAndHasGenericPreview() throws {
        var value = try sample()
        value["postCW"] = true
        for reason: Any? in [nil, NSNull(), "", "  \n "] {
            value["postCWText"] = reason
            let post = try decode(value)
            let consent = PostContentConsent(post: post)
            #expect(consent.requiresConsent)
            guard case .warning(let title) = post.quotePreview else {
                Issue.record("Sensitive preview exposed content")
                continue
            }
            #expect(title == L10n.text("warning.title"))
            var changed = value
            changed["postCWText"] = "Spoiler"
            #expect(try consent != PostContentConsent(post: decode(changed)))
        }
    }

    @Test func metadataPreservesTimestampAndOmitsInvalidFields() throws {
        var value = try sample()
        let date = try decode(value).publishedDate
        #expect(date != nil)
        let raw = "2026-10-25T14:00:00.000000+02:00"
        value["postPublishedAt"] = raw
        value["postGenerator"] = ["name": " Camera ", "platform": " iOS ", "version": "secret"]
        value["postAttributes"] = ["postLocation": ["locationName": " Helsinki ", "locationRegion": "helsinki", "locationCountryName": "Finland"]]
        let post = try decode(value)
        #expect(post.postPublishedAt == raw && post.publishedDate == date)
        #expect(post.postGenerator?.label == "Camera (iOS)")
        #expect(post.postAttributes.postLocation?.label == "Helsinki, Finland")
        value["postPublishedAt"] = "invalid"
        for invalid in [false, ["name": " ", "platform": "iOS"], ["name": String(repeating: "A", count: 65)]] as [Any] {
            value["postGenerator"] = invalid
            let result = try decode(value)
            #expect(result.postGenerator?.label == nil && result.publishedDate == nil)
        }
    }

    @Test func quoteIsOneLevelAndIndependentOfFeedMedia() throws {
        var parent = try sample()
        parent["postCW"] = true
        parent["postAttachments"] = []
        var quote = try sample()
        quote["postId"] = id(5)
        quote["postVisibility"] = "unlisted"
        quote["postCW"] = true
        quote["postCWText"] = " Spoiler "
        quote["postQuotedPost"] = try sample()
        quote["postAttachments"] = [["mediaId":"1", "mediaUrl":"https://example.org/a", "mediaPreviewUrl":"https://example.org/b", "mediaMimeType":"image/png"]]
        parent["postQuotedPost"] = quote
        let post = try decode(parent)
        let original = try #require(post.quotedPost)
        #expect(original.postCW && original.quotedPost == nil)
        guard case .warning("Spoiler") = original.quotePreview else {
            Issue.record("Protected quotes must expose only their warning")
            return
        }
        #expect(post.visualMedia.isEmpty && original.visualMedia.count == 1)
        quote["postContent"] = "changed"
        parent["postQuotedPost"] = quote
        #expect(try PostContentConsent(post: post) != PostContentConsent(post: decode(parent)))
        quote["postCW"] = false
        quote["postContent"] = "[example](https://example.org)"
        guard case let .content(_, excerpt, url, video) = try decode(quote).quotePreview else {
            Issue.record("Missing quote preview")
            return
        }
        #expect(!video && url?.absoluteString == "https://example.org/a")
        #expect(String(excerpt.characters) == "example" && excerpt.runs.allSatisfy { $0.link == nil })
        for visibility in ["private", "followers", "direct", "future"] {
            quote["postVisibility"] = visibility
            parent["postQuotedPost"] = quote
            #expect(try decode(parent).quotedPost == nil)
        }
        parent["postQuotedPost"] = try sample()
        #expect(try decode(parent).quotedPost == nil)
        parent["postQuotedPost"] = ["bad": true]
        #expect(try decode(parent).quotedPost == nil)
    }
}

extension CommentTests {
    @Test func reportTargetsRespectOwnershipAndThread() throws {
        let post = try #require(JSONDecoder().decode([Post].self, from: fixture("posts-timeline")).first)
        let booster = try #require(post.postAnnounce?.announceAuthor.id)
        #expect(ReportTarget(post: post, viewerID: nil) == nil)
        #expect(ReportTarget(post: post, viewerID: post.postAuthor.id) == nil)
        #expect(ReportTarget(post: post, viewerID: booster)?.author.id == post.postAuthor.id)

        var value = try document(4)
        value["commentAuthor"] = ["personId": id(8), "personName": "Reply", "personDomain": "example.org", "personUsername": "reply"]
        func decode() throws -> OpenBookCore.Comment {
            try JSONDecoder().decode(OpenBookCore.Comment.self, from: JSONSerialization.data(withJSONObject: value))
        }
        let reply = try decode()
        #expect(ReportTarget(post: post, comment: reply, viewerID: id(8)) == nil)
        #expect(ReportTarget(post: post, comment: reply, viewerID: post.postAuthor.id)?.author.id == id(8))
        value["commentPostId"] = id(99)
        #expect(try ReportTarget(post: post, comment: decode(), viewerID: booster) == nil)
        value["commentPostId"] = post.id
        value["commentAuthor"] = ["personId": id(8), "personStatus": "deleted"]
        #expect(try ReportTarget(post: post, comment: decode(), viewerID: booster) == nil)

        var original = (try JSONSerialization.jsonObject(with: fixture("posts-timeline")) as! [[String: Any]])[0]
        original["postVisibility"] = "direct"
        let direct = try JSONDecoder().decode(Post.self, from: JSONSerialization.data(withJSONObject: original))
        #expect(ReportTarget(post: direct, viewerID: booster) == nil)
        #expect(ReportTarget(post: direct, comment: reply, viewerID: booster) == nil)
    }

    @Test func hiddenDuplicateReplacesVisibleCommentAndKeepsReplies() async throws {
        let (_, api, auth) = try setup("hidden")
        let feed = CommentFeed(postID: postID, api: api)
        await feed.load(reset: true) { auth }
        await feed.load(reset: false) { auth }
        let rows = CommentThread.rows(in: feed.comments)
        #expect(rows.map(\.depth) == [0, 1, 2])
        let hidden = try #require(rows.first { $0.id == id(5) }?.comment)
        #expect(hidden.commentHidden == true)
        let post = try #require(JSONDecoder().decode([Post].self, from: fixture("posts-timeline")).first)
        #expect(ReportTarget(post: post, comment: hidden, viewerID: id(8)) == nil)
    }

    @Test func reportRequestBodiesAndRoutes() async throws {
        let (key, api, auth) = try setup()
        let post = try #require(JSONDecoder().decode([Post].self, from: fixture("posts-timeline")).first)
        let target = try #require(ReportTarget(post: post, viewerID: id(8)))
        let child = try #require(ReportTarget(post: post, comment: comment(4), viewerID: id(8)))
        try await api.report(target, draft: NewReport(reason: .spam, details: " \n "), credentials: auth)
        try await api.report(child, draft: NewReport(reason: .harassment, details: "  Ripetuto 🐈\n"), credentials: auth)
        #expect(Backend.shared.calls(key).count == 2)
        let limit = String(repeating: "a", count: 999) + "🐈"
        _ = try NewReport(reason: .other, details: limit)
        #expect(throws: OpenBookError.self) { try NewReport(reason: .other, details: limit + "a") }
    }

    @Test(arguments: ["timeout", "200", "202", "400", "401", "403", "404", "405", "410", "415", "422", "429", "500", "501", "503"])
    func reportFailureNeverReplaysOrDisablesOtherTargets(scenario: String) async throws {
        let (key, api, auth) = try setup(scenario)
        let post = try #require(JSONDecoder().decode([Post].self, from: fixture("posts-timeline")).first)
        let target = try #require(ReportTarget(post: post, viewerID: id(8)))
        let draft = try NewReport(reason: .spam, details: "")
        do {
            try await api.report(target, draft: draft, credentials: auth)
            Issue.record("Only 204 confirms a report")
        } catch {
            let expected: String = switch scenario {
            case "400", "415", "422": L10n.text("report.invalid")
            case "401": L10n.text("auth.revoked")
            case "403": L10n.text("server.forbidden")
            case "404", "405", "410", "501": L10n.text("report.unavailable")
            case "429": L10n.text("server.rateLimit")
            default: L10n.text("report.uncertain")
            }
            #expect(error.localizedDescription == expected)
        }
        #expect(Backend.shared.calls(key).count == 1)
        Backend.shared.set(key, "204")
        let child = try #require(ReportTarget(post: post, comment: comment(4), viewerID: id(8)))
        try await api.report(child, draft: NewReport(reason: .harassment, details: "Ripetuto 🐈"), credentials: auth)
        #expect(Backend.shared.calls(key).count == 2)
    }
}
