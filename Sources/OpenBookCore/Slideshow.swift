import Foundation
import Observation

/// A feed presentation with shared post reactions. Protected posts never enter the slide list.
@MainActor @Observable
public final class Slideshow {
    public struct Slide: Sendable {
        public let post: Post
        public let media: Media
        public let position: Int
        public let count: Int

        static func slides(for post: Post) -> [Slide] {
            guard !post.postCW, !post.postAuthor.isDeleted else { return [] }
            let media = post.visualMedia.filter { $0.publicURL != nil }
            return media.enumerated().map {
                Slide(post: post, media: $0.element, position: $0.offset + 1, count: media.count)
            }
        }
    }

    private let api: APIClient
    private var feed: PhotoFeed
    private var lastRefresh = ContinuousClock.now
    private let likes: PostReactions
    private var slides: [Slide] = []
    private var index = 0
    private var firstBatchCount = 0
    private var processed = 0
    private var loading = false
    public var errorMessage: String? { feed.errorMessage }
    public var current: Slide? { slides.indices.contains(index) ? slides[index] : nil }

    public var source: PhotoFeedSource { feed.source }

    public init(source: PhotoFeedSource = .timeline, api: APIClient = APIClient(), likes: PostReactions) {
        self.api = api
        self.likes = likes
        feed = PhotoFeed(source: source, api: api)
    }

    public enum Action: Sendable { case refresh, check, previous, next, retry }

    /// Check at the slide boundary, never in the middle of a playing video.
    public func automaticAction(after interval: Duration, now: ContinuousClock.Instant = .now) -> Action {
        if index + 1 >= slides.count && !feed.timeline.hasNext { return .refresh }
        return now - lastRefresh >= interval ? .check : .next
    }

    public func perform(_ action: Action, credentials: () async throws -> Credentials,
                        hidden: (Post) -> Bool) async {
        guard !loading, !Task.isCancelled else { return }
        loading = true
        defer { loading = false }

        switch action {
        case .previous:
            index = max(0, index - 1)
            return
        case .refresh:
            await load(action, credentials: credentials, hidden: hidden)
            return
        case .check:
            // A quiet feed must not keep showing just the first few minutes.
            let fresh = Slideshow(source: source, api: api, likes: likes)
            await fresh.load(.refresh, credentials: credentials, hidden: hidden)
            guard !Task.isCancelled else { return }
            lastRefresh = .now
            if fresh.errorMessage != nil || !matchesStart(of: fresh, hidden: hidden) {
                feed = fresh.feed
                slides = fresh.slides
                firstBatchCount = fresh.firstBatchCount
                processed = fresh.processed
                index = 0
                return
            }
        case .retry:
            let resuming = !slides.isEmpty && !feed.needsRestart && feed.timeline.hasLoaded
            let previousCount = slides.count
            await load(.retry, credentials: credentials, hidden: hidden)
            guard resuming, !Task.isCancelled, errorMessage == nil, slides.count == previousCount else { return }
            await load(.refresh, credentials: credentials, hidden: hidden)
            return
        case .next: break
        }

        guard errorMessage == nil else { return }
        if index + 1 < slides.count {
            index += 1
            return
        }
        if feed.timeline.hasNext {
            let previousCount = slides.count
            await load(.next, credentials: credentials, hidden: hidden)
            guard !Task.isCancelled, errorMessage == nil, slides.count == previousCount else { return }
        }
        // The last server pages may have contained only text or protected posts.
        await load(.refresh, credentials: credentials, hidden: hidden)
    }

    private func matchesStart(of fresh: Slideshow, hidden: (Post) -> Bool) -> Bool {
        guard !fresh.slides.isEmpty, fresh.slides.count == firstBatchCount,
              fresh.feed.timeline.hasNext || fresh.slides.count == slides.count,
              !slides.contains(where: { hidden($0.post) }) else { return false }
        return zip(slides, fresh.slides).allSatisfy { old, new in
            old.post.id == new.post.id && old.media == new.media &&
                old.post.postEditedAt == new.post.postEditedAt && old.post.postContent == new.post.postContent
        }
    }

    private func load(_ action: Action, credentials: () async throws -> Credentials,
                      hidden: (Post) -> Bool) async {
        let reset = action == .refresh || (action == .retry && (feed.needsRestart || !feed.timeline.hasLoaded))
        if reset { lastRefresh = .now }
        var first = true
        repeat {
            let revision = likes.revision
            let result: [Post]?
            if first && action == .retry {
                result = await feed.retry(credentials: credentials)
            } else {
                result = await feed.load(reset: first && action == .refresh, credentials: credentials)
            }
            guard !Task.isCancelled else { return }
            if first && reset {
                slides.removeAll()
                index = 0
                firstBatchCount = 0
                processed = 0
            }
            guard let result else { return }
            likes.ingest(result, ifRevision: revision)
            first = false
            let additions = feed.timeline.posts.dropFirst(processed).filter { !hidden($0) }.flatMap(Slide.slides)
            processed = feed.timeline.posts.count
            if !additions.isEmpty {
                if slides.isEmpty { firstBatchCount = additions.count }
                index = slides.count
                slides.append(contentsOf: additions)
                return
            }
        } while feed.timeline.hasNext
    }
}
