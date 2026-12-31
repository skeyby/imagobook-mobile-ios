import Foundation
import Testing
@testable import OpenBookCore

private func fixturePosts() throws -> [[String: Any]] {
    let url = Bundle.module.url(forResource: "posts-timeline", withExtension: "json", subdirectory: "Fixtures")!
    return try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
}

private func postObject(_ number: Int, images: Bool) throws -> [String: Any] {
    var post = try fixturePosts()[0]
    post["postId"] = String(format: "01900000-0000-7000-8000-%012d", number)
    post["postAttachments"] = images ? [
        ["mediaId": "01900000-0000-7000-8000-000000000101", "mediaUrl": "https://media.example/photo.jpg",
         "mediaPreviewUrl": "https://media.example/preview.jpg", "mediaMimeType": "image/jpeg",
         "mediaWidth": 1200, "mediaHeight": 800, "mediaAltText": "Una fotografia"]
    ] : []
    return post
}

private let boundary = "2026-12-15T10:00:00.123456+02:00"
private func nextPage(_ number: Int) throws -> URL {
    try Instance("https://example.org").url("/rest/v1/posts", query: [
        .init(name: "engine", value: "timeline"), .init(name: "sort", value: "postTimelineAt"),
        .init(name: "direction", value: "desc"), .init(name: "limit", value: "20"),
        .init(name: "after", value: String(format: "01900000-0000-7000-8000-%012d", number)),
        .init(name: "afterAt", value: boundary)
    ])
}

private final class TimelineProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        #expect(request.value(forHTTPHeaderField: "Accept-Language") == L10n.bundle.preferredLocalizations.first)
        do {
            let scenario = request.value(forHTTPHeaderField: "X-Scenario") ?? "photos"
            if scenario == "detail" {
                var post = try postObject(1, images: true)
                post["postCW"] = true
                post.removeValue(forKey: "postAnnounce")
                post.removeValue(forKey: "postTimelineAt")
                let data = try JSONSerialization.data(withJSONObject: post)
                client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
                return
            }
            if let status = Int(scenario) {
                client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
                client?.urlProtocolDidFinishLoading(self)
                return
            }
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems ?? []
            let value: (String) -> String? = { name in query.first { $0.name == name }?.value }
            if scenario == "world" || scenario == "tags" {
                #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token")
                let path = scenario == "world" ? "/rest/v1/posts" : "/rest/v1/me/hashtags"
                #expect(request.url?.path == path)
                var headers: [String: String] = [:]
                let data: Data
                if scenario == "world" {
                    #expect(value("engine") == "world")
                    #expect(value("sort") == "postPublishedAt")
                    #expect(value("afterAt") == nil)
                    let post = try postObject(value("after") == nil ? 1 : 2, images: value("after") != nil)
                    if value("after") == nil {
                        headers["Link"] = "<https://example.org/rest/v1/posts?engine=world&sort=postPublishedAt&after=01900000-0000-7000-8000-000000000001>; rel=\"next\""
                    }
                    data = try JSONSerialization.data(withJSONObject: [post])
                } else {
                    let first = value("after") == nil
                    if first {
                        headers["Link"] = "<https://example.org/rest/v1/me/hashtags?after=music&direction=asc&sort=hashtagName>; rel=\"next\""
                    } else {
                        #expect(value("after") == "music")
                    }
                    data = try JSONSerialization.data(withJSONObject: [
                        ["hashtagName": first ? "music" : "travel", "followStatus": "accepted"]
                    ])
                }
                client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers)!, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
                return
            }
            let protectedUpdate = scenario == "longFeed" && request.value(forHTTPHeaderField: "Authorization") == "Bearer updated-token"
            guard request.url?.path == "/rest/v1/posts", request.url?.host == "example.org",
                  protectedUpdate || request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token",
                  value("engine") == "timeline", value("sort") == "postTimelineAt", value("direction") == "desc",
                  value("limit") == "20", value("after") == nil || value("afterAt") == boundary else {
                throw OpenBookError.message("Unexpected timeline request")
            }
            let hasCursor = value("after") != nil
            var status = 200
            var posts: [[String: Any]]
            var headers = ["Content-Type": "application/json"]
            if scenario == "slideshow" {
                if hasCursor {
                    var post = try postObject(3, images: true)
                    let photo = (post["postAttachments"] as! [[String: Any]])[0]
                    var video = photo
                    video["mediaId"] = "01900000-0000-7000-8000-000000000102"
                    video["mediaMimeType"] = "video/mp4"
                    video["mediaUrl"] = "https://media.example/clip.mp4"
                    var audio = photo
                    audio["mediaMimeType"] = "audio/aac"
                    post["postAttachments"] = [photo, audio, video]
                    var interactions = try #require(post["postMyInteractions"] as? [String: Any])
                    interactions["postLiked"] = true
                    post["postMyInteractions"] = interactions
                    posts = [post, post, try postObject(4, images: true)]
                } else {
                    var sensitive = try postObject(1, images: true)
                    sensitive["postCW"] = true
                    posts = [sensitive, try postObject(2, images: true)]
                    headers["Link"] = "<\(try nextPage(2))>; rel=\"next\""
                }
            } else if scenario == "longFeed" {
                let cursor = value("after")
                if cursor == nil {
                    posts = [try postObject(1, images: true), try postObject(2, images: true)]
                    if protectedUpdate { posts[1]["postCW"] = true }
                    headers["Link"] = "<\(try nextPage(2))>; rel=\"next\""
                } else if cursor == (try postObject(2, images: true))["postId"] as? String {
                    posts = [try postObject(3, images: false), try postObject(4, images: false)]
                    headers["Link"] = "<\(try nextPage(4))>; rel=\"next\""
                } else if cursor == (try postObject(4, images: false))["postId"] as? String {
                    posts = [try postObject(5, images: true)]
                    headers["Link"] = "<\(try nextPage(5))>; rel=\"next\""
                } else {
                    posts = [try postObject(6, images: true)]
                }
            } else if scenario == "empty" {
                posts = []
                // Empty server pages must stop even if the server supplies a next link.
                headers["Link"] = "<\(try nextPage(1))>; rel=\"next\""
            } else if scenario == "error" && hasCursor {
                status = 503; posts = []
            } else if scenario == "invalidCursor" && hasCursor {
                status = 422; posts = []
            } else if !hasCursor {
                posts = [try postObject(1, images: scenario != "skip")]
                if scenario == "videoOnly" {
                    var video = (posts[0]["postAttachments"] as! [[String: Any]])[0]
                    video["mediaMimeType"] = "VIDEO/MP4"
                    video["mediaUrl"] = "https://media.example/clip.mp4"
                    posts[0]["postAttachments"] = [video]
                }
                headers["Link"] = "<\(try nextPage(1))>; rel=\"next\""
            } else {
                posts = [try postObject(2, images: true), try postObject(2, images: true)]
                if scenario == "repeat" { headers["Link"] = "<\(try nextPage(1))>; rel=\"next\"" }
            }
            let data = try JSONSerialization.data(withJSONObject: status == 200 ? posts : [])
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() { }
}

@MainActor @Suite struct PhotoFeedTests {
    private func credentials() throws -> Credentials {
        let token = try JSONDecoder().decode(TokenResponse.self, from: Data(#"{"access_token":"test-token","token_type":"Bearer","expires_in":3600}"#.utf8))
        return try Credentials(instance: Instance("https://example.org"), clientID: "test-client", token: token)
    }

    private func api(_ scenario: String = "photos") -> APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TimelineProtocol.self]
        configuration.httpAdditionalHeaders = ["X-Scenario": scenario]
        return APIClient(session: URLSession(configuration: configuration))
    }

    @Test func worldSlideshowContinuesPastTextOnlyPageWithoutTimelineCursor() async throws {
        let show = Slideshow(source: .world, api: api("world"), likes: PostReactions(.like))
        let auth = try credentials()
        await show.perform(.refresh, credentials: { auth }, hidden: { _ in false })
        #expect(show.current?.post.id.hasSuffix("002") == true)
        #expect(show.errorMessage == nil)
    }

    @Test func worldRejectsTimelineCursorAndEngine() async throws {
        let client = api("world")
        let auth = try credentials()
        let page = "https://example.org/rest/v1/posts?sort=postPublishedAt&after=01900000-0000-7000-8000-000000000001"
        for query in ["&engine=timeline", "&engine=world&afterAt=2026-01-01", ""] {
            await #expect(throws: (any Error).self) {
                _ = try await client.posts(source: .world, nextPage: URL(string: page + query)!, credentials: auth)
            }
        }
    }

    @Test func followedTagsUseTheirOwnCursorAndRejectOtherDestinations() async throws {
        let client = api("tags")
        let auth = try credentials()
        let first = try await client.followedHashtags(next: nil, credentials: auth)
        let second = try await client.followedHashtags(next: try #require(first.next), credentials: auth)
        #expect(first.items.map(\.id) == ["music"])
        #expect(second.items.map(\.id) == ["travel"])
        #expect(second.next == nil)
        for link in ["https://other.example/rest/v1/me/hashtags?after=music",
                     "https://example.org/rest/v1/me/blocks?after=music",
                     "https://example.org/rest/v1/me/hashtags?after=music&after=travel"] {
            await #expect(throws: OpenBookError.self) {
                try await client.followedHashtags(next: URL(string: link), credentials: auth)
            }
        }
    }

    @Test func slideshowSkipsProtectedAndHiddenPagesAndPreservesCarouselOrder() async throws {
        let show = Slideshow(api: api("slideshow"), likes: PostReactions(.like))
        let auth = try credentials()
        func step(_ action: Slideshow.Action) async {
            await show.perform(action, credentials: { auth }, hidden: { $0.id.hasSuffix("002") })
        }
        await step(.refresh)
        let first = try #require(show.current)
        #expect(first.post.id.hasSuffix("003"))
        #expect(first.position == 1 && first.count == 2 && first.media.isImage)
        await step(.next)
        #expect(show.current?.media.isVideo == true)
        #expect(show.current?.position == 2)
        await step(.previous)
        #expect(show.current?.position == 1)
        await step(.next)
        await step(.next)
        #expect(show.current?.post.id.hasSuffix("004") == true)
        await step(.next)
        #expect(show.current?.post.id == first.post.id)
        #expect(show.current?.position == 1)
    }

    @Test func slideshowSharesServerLikesAcrossAttachmentsAndReloads() async throws {
        let likes = PostReactions(.like)
        let show = Slideshow(api: api("slideshow"), likes: likes)
        let auth = try credentials()
        func step(_ action: Slideshow.Action) async {
            await show.perform(action, credentials: { auth }, hidden: { $0.id.hasSuffix("002") })
        }
        await step(.refresh)
        let photo = try #require(show.current)
        #expect(likes.states[photo.post.id]?.active == true)
        await step(.next)
        let video = try #require(show.current)
        #expect(video.media.isVideo)
        #expect(likes.state(for: video.post).active)
        likes.reset()
        await step(.refresh)
        #expect(likes.states[photo.post.id]?.active == true)
    }

    @Test func slideshowLoadsAtBoundaryAndRefreshesFromHome() async throws {
        let show = Slideshow(api: api("longFeed"), likes: PostReactions(.like))
        let auth = try credentials()
        var requests = 0
        func step(_ action: Slideshow.Action) async {
            await show.perform(action, credentials: { requests += 1; return auth }, hidden: { _ in false })
        }
        await step(.refresh)
        await step(.next)
        #expect(requests == 1)
        await step(.next)
        #expect(requests == 3)
        #expect(show.current?.post.id.hasSuffix("005") == true)
        await step(.refresh)
        #expect(show.current?.post.id.hasSuffix("001") == true)
        #expect(requests == 4)
    }

    @Test(arguments: [5, 15, 30, 60])
    func slideshowChecksAtIntervalAndContinuesWhenUnchanged(minutes: Int) async throws {
        let show = Slideshow(api: api("longFeed"), likes: PostReactions(.like))
        let auth = try credentials()
        var requests = 0
        func step(_ action: Slideshow.Action) async {
            await show.perform(action, credentials: { requests += 1; return auth }, hidden: { _ in false })
        }
        await step(.refresh)
        let interval = Duration.seconds(minutes * 60)
        let now = ContinuousClock.now
        #expect(show.automaticAction(after: interval, now: now + interval - .seconds(1)) == .next)
        let due = show.automaticAction(after: interval, now: now + interval)
        #expect(due == .check)
        await step(due)
        #expect(requests == 2)
        #expect(show.current?.post.id.hasSuffix("002") == true)
        #expect(show.automaticAction(after: interval) == .next)
        await step(.check)
        #expect(show.current?.post.id.hasSuffix("005") == true)
    }

    @Test func slideshowPeriodicCheckPicksUpNewLeadingMedia() async throws {
        let show = Slideshow(api: api("longFeed"), likes: PostReactions(.like))
        let auth = try credentials()
        await show.perform(.refresh, credentials: { auth }, hidden: { $0.id.hasSuffix("001") })
        #expect(show.current?.post.id.hasSuffix("002") == true)
        await show.perform(.check, credentials: { auth }, hidden: { _ in false })
        #expect(show.current?.post.id.hasSuffix("001") == true)
    }

    @Test func slideshowReadsServerAtEndEvenWhenLastPageIsHidden() async throws {
        let show = Slideshow(api: api(), likes: PostReactions(.like))
        let auth = try credentials()
        var requests = 0
        func step(_ action: Slideshow.Action, hideLast: Bool = false) async {
            await show.perform(action, credentials: { requests += 1; return auth },
                               hidden: { hideLast && $0.id.hasSuffix("002") })
        }
        await step(.refresh)
        await step(.next, hideLast: true)
        #expect(requests == 3)
        #expect(show.current?.post.id.hasSuffix("001") == true)
        await step(.next)
        #expect(show.current?.post.id.hasSuffix("002") == true)
        let end = show.automaticAction(after: .seconds(3600))
        #expect(end == .refresh)
        await step(end)
        #expect(requests == 5)
        #expect(show.current?.post.id.hasSuffix("001") == true)
    }

    @Test func refreshDropsNewlyProtectedLastPostEvenWithContinuation() async throws {
        let show = Slideshow(api: api("longFeed"), likes: PostReactions(.like))
        let auth = try credentials()
        let token = try JSONDecoder().decode(TokenResponse.self, from: Data(#"{"access_token":"updated-token","token_type":"Bearer","expires_in":3600}"#.utf8))
        let updated = try Credentials(instance: auth.instance, clientID: "test-client", token: token)
        await show.perform(.refresh, credentials: { auth }, hidden: { _ in false })
        await show.perform(.check, credentials: { updated }, hidden: { _ in false })
        #expect(show.current?.post.id.hasSuffix("001") == true)
        await show.perform(.next, credentials: { updated }, hidden: { _ in false })
        #expect(show.current?.post.id.hasSuffix("005") == true)
    }

    @Test func retryAtHiddenTailStartsNewCycleFromServer() async throws {
        let show = Slideshow(api: api(), likes: PostReactions(.like))
        let auth = try credentials()
        await show.perform(.refresh, credentials: { auth }, hidden: { _ in false })
        await show.perform(.next, credentials: { throw URLError(.timedOut) }, hidden: { _ in false })
        #expect(show.errorMessage != nil)
        var requests = 0
        await show.perform(.retry, credentials: { requests += 1; return auth }, hidden: { $0.id.hasSuffix("002") })
        #expect(requests == 2)
        #expect(show.errorMessage == nil)
        #expect(show.current?.post.id.hasSuffix("001") == true)
    }

    @Test func slideshowRetriesFailedRestartWithoutSkippingFirstPage() async throws {
        let show = Slideshow(api: api("longFeed"), likes: PostReactions(.like))
        let auth = try credentials()
        await show.perform(.refresh, credentials: { auth }, hidden: { _ in false })
        await show.perform(.next, credentials: { auth }, hidden: { _ in false })
        await show.perform(.refresh, credentials: { throw URLError(.notConnectedToInternet) }, hidden: { _ in false })
        #expect(show.errorMessage != nil)
        #expect(show.current == nil)
        await show.perform(.retry, credentials: { auth }, hidden: { _ in false })
        #expect(show.current?.post.id.hasSuffix("001") == true)
    }

    @Test func slideshowStopsOnPageErrorUntilExplicitRetry() async throws {
        let show = Slideshow(api: api("invalidCursor"), likes: PostReactions(.like))
        let auth = try credentials()
        var requests = 0
        func step(_ action: Slideshow.Action) async {
            await show.perform(action, credentials: { requests += 1; return auth }, hidden: { _ in false })
        }
        await step(.refresh)
        await step(.next)
        #expect(show.errorMessage != nil)
        await step(.next)
        #expect(requests == 2)
        await step(.retry)
        #expect(requests == 3)
        #expect(show.errorMessage == nil)
        #expect(show.current?.post.id.hasSuffix("001") == true)
    }

    @Test func skipsNonPhotoPageAndKeepsServerOrderAndDeduplication() async throws {
        let feed = PhotoFeed(api: api("skip"))
        let auth = try credentials()
        await feed.load(reset: true) { auth }
        #expect(feed.errorMessage == nil)
        #expect(feed.timeline.posts.count == 2)
        #expect(feed.posts.map(\.id) == [String(format: "01900000-0000-7000-8000-%012d", 2)])
        #expect(!feed.timeline.hasNext)
    }

    @Test func keepsOriginalContinuationAndAppendsNextPhotos() async throws {
        let feed = PhotoFeed(api: api())
        let auth = try credentials()
        await feed.load(reset: true) { auth }
        #expect(feed.posts.count == 1)
        #expect(feed.timeline.nextPage == (try nextPage(1)))
        await feed.load(reset: false) { auth }
        #expect(feed.posts.count == 2)
        #expect(!feed.timeline.hasNext)
    }

    @Test func returnsOnlyFetchedPostsForReactionStateIngestion() async throws {
        let feed = PhotoFeed(api: api("longFeed"))
        let auth = try credentials()
        let first = try #require(await feed.load(reset: true) { auth })
        #expect(first.count == 2)
        let more = try #require(await feed.load(reset: false) { auth })
        #expect(more.map(\.id) == [3, 4, 5].map { String(format: "01900000-0000-7000-8000-%012d", $0) })
        #expect(feed.timeline.posts.count == 5)
    }

    @Test func continuesPastNonPhotoPagesAfterAnAlreadyVisiblePage() async throws {
        let feed = PhotoFeed(api: api("longFeed"))
        let auth = try credentials()
        await feed.load(reset: true) { auth }
        #expect(feed.posts.count == 2)
        #expect(feed.timeline.nextPage == (try nextPage(2)))
        await feed.load(reset: false) { auth }
        #expect(feed.posts.map(\.id) == [1, 2, 5].map { String(format: "01900000-0000-7000-8000-%012d", $0) })
        #expect(feed.timeline.nextPage == (try nextPage(5)))
        await feed.load(reset: false) { auth }
        #expect(feed.posts.count == 4)
        #expect(feed.timeline.posts.count == 6)
        #expect(!feed.timeline.hasNext)
        #expect(feed.errorMessage == nil)
    }

    @Test(arguments: ["empty", "repeat"]) func emptyPagesAndRepeatedCursorsStop(scenario: String) async throws {
        let feed = PhotoFeed(api: api(scenario))
        let auth = try credentials()
        await feed.load(reset: true) { auth }
        if feed.timeline.hasNext { await feed.load(reset: false) { auth } }
        #expect(!feed.timeline.hasNext)
        #expect(feed.errorMessage == nil)
    }

    @Test(arguments: ["error", "invalidCursor"]) func paginationErrorsPreservePhotosAndAllowExplicitRecovery(scenario: String) async throws {
        let feed = PhotoFeed(api: api(scenario))
        let auth = try credentials()
        await feed.load(reset: true) { auth }
        await feed.load(reset: false) { auth }
        #expect(feed.posts.count == 1)
        #expect(feed.errorMessage != nil)
        #expect(feed.needsRestart == (scenario == "invalidCursor"))
        if feed.needsRestart {
            await feed.retry { auth }
            #expect(feed.errorMessage == nil)
            #expect(feed.posts.count == 1)
        }
    }

    @Test func refusesUntrustedPaginationBeforeSendingCredentials() async throws {
        let client = api()
        let auth = try credentials()
        let valid = try nextPage(1).absoluteString
        for unsafe in [valid.replacingOccurrences(of: "example.org", with: "other.example"),
                       valid.replacingOccurrences(of: "engine=timeline", with: "engine=world"),
                       valid.replacingOccurrences(of: "/rest/v1/posts", with: "/oauth/token"),
                       valid + "&engine=timeline"] {
            await #expect(throws: (any Error).self) {
                _ = try await client.posts(source: .timeline, nextPage: URL(string: unsafe)!, credentials: auth)
            }
        }
    }

    @Test func filtersAttachmentsByMediaTypeAndPreservesMixedPost() throws {
        var object = try postObject(1, images: true)
        var media = object["postAttachments"] as! [[String: Any]]
        var video = media[0]; video["mediaMimeType"] = "video/mp4"; video["mediaId"] = "video"
        var second = media[0]; second["mediaMimeType"] = "image/png"; second["mediaId"] = "second"
        media.append(video); media.append(second)
        object["postAttachments"] = media
        let post = try JSONDecoder().decode(Post.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(post.photos.map(\.id) == [media[0]["mediaId"] as! String, "second"])
        #expect(post.visualMedia.map(\.id) == [media[0]["mediaId"] as! String, "video", "second"])
        #expect(post.postAttachments?.count == 3)
    }

    @Test func videoOnlyPageIsVisibleWithoutSkippingItsContinuation() async throws {
        let feed = PhotoFeed(api: api("videoOnly"))
        let auth = try credentials()
        await feed.load(reset: true) { auth }
        #expect(feed.posts.count == 1)
        #expect(feed.posts.first?.photos.isEmpty == true)
        #expect(feed.posts.first?.visualMedia.first?.isVideo == true)
        #expect(feed.timeline.nextPage == (try nextPage(1)))
        await feed.load(reset: false) { auth }
        #expect(feed.posts.count == 2)
        #expect(!feed.timeline.hasNext)
    }

    @Test func clearPhotosUseFullResolutionAndNeverFallBackToTheWarningPreview() throws {
        let object = try postObject(1, images: true)
        var value = (object["postAttachments"] as! [[String: Any]])[0]
        func media() throws -> Media { try JSONDecoder().decode(Media.self, from: JSONSerialization.data(withJSONObject: value)) }
        value["mediaUrl"] = "https://media.example/full-hdr.avif"
        value["mediaMimeType"] = "image/avif"
        #expect(try media().photoURL?.lastPathComponent == "full-hdr.avif")
        #expect(try media().imagePreviewURL?.lastPathComponent == "preview.jpg")
        value["mediaUrl"] = "file:///private/tmp/not-public.jpg"
        #expect(try media().photoURL == nil)
        value["mediaUrl"] = "https://media.example/clip.mp4"
        value["mediaMimeType"] = "video/mp4"
        #expect(try media().photoURL == nil)
    }

    @Test func videoPreviewsDoNotTreatTheStreamAsAnImageAndURLsArePublicHTTPOnly() throws {
        var object = try postObject(1, images: true)
        var value = (object["postAttachments"] as! [[String: Any]])[0]
        value["mediaMimeType"] = "video/mp4"
        value["mediaUrl"] = "https://media.example/clip.mp4"
        value["mediaPreviewUrl"] = value["mediaUrl"]
        func media() throws -> Media { try JSONDecoder().decode(Media.self, from: JSONSerialization.data(withJSONObject: value)) }
        #expect(try media().imagePreviewURL == nil)
        #expect(try media().videoURL != nil)
        value["mediaPreviewUrl"] = "https://media.example/poster.jpg"
        #expect(try media().imagePreviewURL?.lastPathComponent == "poster.jpg")
        for unsafe in ["file:///private/tmp/clip.mp4", "https://secret:token@media.example/clip.mp4", "data:video/mp4,test"] {
            value["mediaUrl"] = unsafe
            #expect(try media().videoURL == nil)
        }
        value["mediaMimeType"] = "audio/mpeg"
        object["postAttachments"] = [value]
        let post = try JSONDecoder().decode(Post.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(post.visualMedia.isEmpty)
        #expect(post.postAttachments?.count == 1)
    }

    @Test func cancelledReadCannotPublishResults() async throws {
        let feed = PhotoFeed(api: api())
        let auth = try credentials()
        let task = Task { await feed.load(reset: true) { auth } }
        task.cancel()
        _ = await task.value
        #expect(!feed.timeline.hasLoaded)
        #expect(feed.posts.isEmpty)
        #expect(feed.errorMessage == nil)
    }

    @Test func detailWarningSurvivesOlderPageAndPreservesBoost() async throws {
        let auth = try credentials()
        let feed = PhotoFeed(api: api())
        let feeds = PhotoFeeds()
        feeds.register(feed)
        await feed.load(reset: true) { auth }
        let first = try #require(feed.posts.first)
        let detail = PostDetail(postID: first.id, api: api("detail"))
        await feed.load(reset: false) {
            await detail.load { auth }
            feeds.reconcile(detail)
            return auth
        }
        #expect(feed.posts.count == 2)
        #expect(feed.posts.first?.postCW == true)
        #expect(feed.posts.first?.postAnnounce?.announceAuthor.id == first.postAnnounce?.announceAuthor.id)
        #expect(feed.posts.first?.postTimelineAt == first.postTimelineAt)
    }

    @Test(arguments: [403, 404, 503])
    func unavailableDetailOnlyRemovesInaccessibleRows(status: Int) async throws {
        let auth = try credentials()
        let feed = PhotoFeed(api: api())
        let feeds = PhotoFeeds()
        feeds.register(feed)
        await feed.load(reset: true) { auth }
        let post = try #require(feed.posts.first)
        let detail = PostDetail(postID: post.id, api: api(String(status)))
        await detail.load { auth }
        feeds.reconcile(detail)
        #expect(feed.posts.isEmpty == (status != 503))
        #expect(feed.timeline.hasNext)
    }

    @Test(arguments: ["detail", "404"])
    func olderRefreshCannotReintroduceReconciledReactions(scenario: String) async throws {
        let auth = try credentials()
        let feed = PhotoFeed(api: api())
        let feeds = PhotoFeeds()
        feeds.register(feed)
        await feed.load(reset: true) { auth }
        let first = try #require(feed.posts.first)
        let detail = PostDetail(postID: first.id, api: api(scenario))
        let reactions = await feed.load(reset: true) {
            await detail.load { auth }
            feeds.reconcile(detail)
            return auth
        }
        #expect(reactions?.isEmpty == true)
        if scenario == "404" {
            #expect(feed.posts.isEmpty)
        } else {
            #expect(feed.posts.first?.postCW == true)
        }
    }

    @Test func retryAfterFailedRefreshStartsFromFirstPage() async throws {
        let auth = try credentials()
        let feed = PhotoFeed(api: api())
        await feed.load(reset: true) { auth }
        await feed.load(reset: false) { auth }
        #expect(!feed.timeline.hasNext)
        await feed.load(reset: true) { throw URLError(.timedOut) }
        #expect(feed.errorMessage != nil)
        #expect(feed.posts.count == 2)
        await feed.retry { auth }
        #expect(feed.errorMessage == nil)
        #expect(feed.posts.count == 1)
        #expect(feed.timeline.hasNext)
    }

    @Test func publicationRefreshWaitsForPagination() async throws {
        let auth = try credentials()
        let feed = PhotoFeed(api: api())
        await feed.load(reset: true) { auth }
        var refresh: Task<Void, Never>?
        await feed.load(reset: false) {
            refresh = Task {
                await feed.waitUntilIdle()
                #expect(feed.posts.count == 2)
                await feed.load(reset: true) { auth }
            }
            await Task.yield()
            return auth
        }
        await refresh?.value
        #expect(feed.posts.count == 1)
        #expect(feed.timeline.hasNext)
    }

    @Test func photoMetadataPreservesUnitsAndAvoidsRepeatedBrands() throws {
        let json = """
        {"make":"Nikon","model":"NIKON Z8","lensMake":"Nikon","lensModel":"Z 50mm",
         "focalLength":"50 mm","fNumber":"2.8","exposureTime":"1/250","iso":"ISO 400",
         "focalLengthIn35mmFilm":"50","exposureBiasValue":"-1","flash":"9"}
        """
        let exif = try JSONDecoder().decode(MediaExif.self, from: Data(json.utf8))
        #expect(exif.camera == "NIKON Z8")
        #expect(exif.lens == "Nikon Z 50mm")
        #expect(exif.settings == "50 mm · f/2.8 · 1/250 s · ISO 400")
        #expect(exif.additional == [L10n.text("exif.equivalent", "50 mm"), "-1 EV", L10n.text("exif.fired")].joined(separator: " · "))
    }

    @Test func partialAndMalformedExifDoNotBreakTheCarousel() throws {
        var object = try postObject(1, images: true)
        let image = try #require((object["postAttachments"] as? [[String: Any]])?.first)
        var partial = image
        partial["mediaExif"] = ["make": "  ", "model": 42, "fNumber": "f/4", "iso": "200",
                                "exposureTime": "1/60 s", "flash": "16"] as [String: Any]
        var invalid = image
        invalid["mediaExif"] = "invalid"
        object["postAttachments"] = [image, partial, invalid]
        let post = try JSONDecoder().decode(Post.self, from: JSONSerialization.data(withJSONObject: object))
        let photos = post.visualMedia
        try #require(photos.count == 3)
        #expect(photos[0].mediaExif == nil)
        #expect(photos[1].mediaExif?.camera == nil)
        #expect(photos[1].mediaExif?.settings == "f/4 · 1/60 s · ISO 200")
        #expect(photos[1].mediaExif?.additional == L10n.text("exif.notFired"))
        #expect(photos[2].mediaExif?.isEmpty == true)
    }
}
