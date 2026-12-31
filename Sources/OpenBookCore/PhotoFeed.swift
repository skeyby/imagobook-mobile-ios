import Foundation
import Observation

extension Post {
    public var photos: [Media] {
        (postAttachments ?? []).filter(\.isImage)
    }

    public var visualMedia: [Media] { (postAttachments ?? []).filter(\.isVisual) }
    public var firstVisualMedia: Media? { postAttachments?.first(where: \.isVisual) }
}

extension Media {
    fileprivate var isVisual: Bool { isImage || isVideo }
    public var isImage: Bool { mediaMimeType.lowercased().hasPrefix("image/") }
    public var isVideo: Bool { mediaMimeType.lowercased().hasPrefix("video/") }

    /// A video URL is never an implicit image download, including behind a CW.
    public var imagePreviewURL: URL? {
        guard isImage || (isVideo && mediaPreviewUrl != mediaUrl),
              ["https", "http"].contains(mediaPreviewUrl.scheme?.lowercased() ?? ""),
              mediaPreviewUrl.host != nil, mediaPreviewUrl.user == nil, mediaPreviewUrl.password == nil else { return nil }
        return mediaPreviewUrl
    }

    /// Clear photos always use the full-size client variant, including HDR.
    public var photoURL: URL? { isImage ? publicURL : nil }

    public var videoURL: URL? {
        isVideo ? publicURL : nil
    }

    public var publicURL: URL? {
        guard ["https", "http"].contains(mediaUrl.scheme?.lowercased() ?? ""),
              mediaUrl.host != nil, mediaUrl.user == nil, mediaUrl.password == nil else { return nil }
        return mediaUrl
    }
}

public enum PhotoFeedSource: Hashable, Sendable {
    case timeline
    case world
    case person(String)
    case hashtag(PostHashtag)

    var engine: String? {
        switch self {
        case .timeline: "timeline"
        case .world: "world"
        case .hashtag, .person: nil
        }
    }

    var sort: String {
        switch self {
        case .world, .hashtag: "postPublishedAt"
        case .timeline, .person: "postTimelineAt"
        }
    }

    var path: String {
        switch self {
        case .timeline, .world: "/rest/v1/posts"
        case .person(let id): "/rest/v1/persons/\(id.lowercased())/posts"
        case .hashtag(let tag): "/rest/v1/hashtags/\(tag.name)/posts"
        }
    }

    var query: [URLQueryItem] {
        var items: [URLQueryItem] = [.init(name: "sort", value: sort), .init(name: "direction", value: "desc")]
        if let engine { items += [.init(name: "engine", value: engine), .init(name: "limit", value: "20")] }
        if case .hashtag = self { items.append(.init(name: "limit", value: "20")) }
        return items
    }

    func validate() throws {
        if case .person(let id) = self, UUID(uuidString: id) == nil {
            throw OpenBookError.message(L10n.text("profile.invalidID"))
        }
    }
}

/// Only live feeds of the signed-in session receive detail changes.
@MainActor
public final class PhotoFeeds {
    private let searches = NSHashTable<DiscoverySearch>.weakObjects()
    private let feeds = NSHashTable<PhotoFeed>.weakObjects()
    public init() {}
    public func register(_ feed: PhotoFeed) { feeds.add(feed) }
    public func register(_ search: DiscoverySearch) { searches.add(search) }
    public func reset() {
        feeds.removeAllObjects()
        searches.removeAllObjects()
    }

    public func reconcile(_ detail: PostDetail) {
        guard detail.post != nil || detail.isUnavailable else { return }
        for search in searches.allObjects {
            search.reconcile(id: detail.postID, post: detail.post)
        }
        for feed in feeds.allObjects {
            feed.reconcile(id: detail.postID, post: detail.post)
        }
    }
}

/// Server pages stay intact; only their presentation is filtered.
@MainActor @Observable
public final class PhotoFeed {
    public let source: PhotoFeedSource
    public private(set) var timeline = PostTimeline()
    public private(set) var isLoading = false
    public private(set) var errorMessage: String?
    public private(set) var needsRestart = false
    public var posts: [Post] { timeline.posts.filter { $0.firstVisualMedia != nil } }
    @ObservationIgnored private let api: APIClient

    @ObservationIgnored private var retryFromStart = false
    @ObservationIgnored private var detailChanges: [String: Post?] = [:]
    @ObservationIgnored private var idleWaiters: [CheckedContinuation<Void, Never>] = []

    fileprivate func reconcile(id: String, post: Post?) {
        timeline.reconcile(id: id, detail: post)
        // Reapply even removals to the snapshot captured before the request.
        if isLoading { detailChanges.updateValue(post, forKey: id.lowercased()) }
    }

    public func waitUntilIdle() async {
        while isLoading && !Task.isCancelled {
            await withCheckedContinuation { idleWaiters.append($0) }
        }
    }

    public init(source: PhotoFeedSource = .timeline, api: APIClient = APIClient()) {
        self.source = source
        self.api = api
    }

    @discardableResult
    public func load(reset: Bool, credentials: () async throws -> Credentials) async -> [Post]? {
        guard !isLoading, reset || (timeline.hasNext && !needsRestart && errorMessage == nil) else { return nil }
        isLoading = true
        errorMessage = nil
        defer {
            for (id, post) in detailChanges { timeline.reconcile(id: id, detail: post) }
            detailChanges.removeAll()
            isLoading = false
            for waiter in idleWaiters { waiter.resume() }
            idleWaiters.removeAll()
        }
        var updated = reset ? PostTimeline() : timeline
        var fetched: [Post] = []
        do {
            repeat {
                let auth = try await credentials()
                try Task.checkCancellation()
                let previousIDs = Set(updated.posts.map(\.id))
                let page = try await api.posts(source: source, nextPage: updated.nextPage, credentials: auth)
                try Task.checkCancellation()
                fetched.append(contentsOf: page.posts)
                updated.apply(page, replacing: false)
                // Skip pages without new images/videos, including duplicate-only pages.
                if page.posts.contains(where: { !previousIDs.contains($0.id) && $0.firstVisualMedia != nil }) { break }
            } while updated.hasNext
            timeline = updated
            needsRestart = false
            retryFromStart = false
            // The detail already supplied the newer reaction state to the shared stores.
            if !detailChanges.isEmpty {
                fetched.removeAll { detailChanges.keys.contains($0.id.lowercased()) }
            }
            return fetched
        } catch is CancellationError { }
        catch let error as URLError where error.code == .cancelled { }
        catch {
            retryFromStart = reset
            // Preserve progress through non-visual pages so Retry resumes at the failed page.
            if !reset { timeline = updated }
            if case OpenBookError.http(let status, _) = error {
                needsRestart = status == 422
                if [401, 403].contains(status) { timeline.clear() }
                if status == 404, case .person = source { timeline.clear() }
                if case .hashtag(let tag) = source, [404, 405, 501].contains(status) {
                    timeline.clear()
                    errorMessage = L10n.text("tags.noFeed", tag.title)
                    return nil
                }
            }
            errorMessage = error.localizedDescription
        }
        return nil
    }

    @discardableResult
    public func retry(credentials: () async throws -> Credentials) async -> [Post]? {
        guard !isLoading else { return nil }
        let restart = retryFromStart || needsRestart || !timeline.hasLoaded
        errorMessage = nil
        return await load(reset: restart, credentials: credentials)
    }
}
