import Foundation
import Observation

public enum SearchTab: CaseIterable, Sendable {
    case all, profiles, hashtags, posts

    fileprivate static func suggested(for input: String) -> Self {
        switch input.trimmingCharacters(in: .whitespacesAndNewlines).first {
        case "@": .profiles
        case "#": .hashtags
        default: .all
        }
    }
}

public struct DiscoveryQuery: Equatable, Sendable {
    enum Scope: String { case profile, hashtag, post }

    let term: String
    let scope: Scope?
    let resolve: Bool

    var continuation: URL?

    public init?(_ input: String, tab: SearchTab? = nil, resolve: Bool = false) {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let scope: Scope? = switch tab ?? SearchTab.suggested(for: term) {
        case .profiles: .profile
        case .hashtags: .hashtag
        case .posts: .post
        case .all: nil
        }
        let useful = term.drop(while: { $0 == "@" || $0 == "#" || $0.isWhitespace })
        guard useful.count >= 2 else { return nil }
        self.term = String(useful)
        self.scope = scope
        // The instance validates the domain and handles federation.
        self.resolve = resolve && (scope == nil || scope == .profile)
            && term.wholeMatch(of: #/@?[^@\s/:?#]+@[^@\s/:?#]+/#) != nil
    }
}

public struct DiscoveryResults: Decodable, Sendable {
    public struct Tag: Decodable, Sendable, Identifiable {
        public var id: String { tag.name }
        public let tag: PostHashtag
        public let following: Bool

        private enum CodingKeys: String, CodingKey { case hashtagName, followStatus }
        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            guard let tag = PostHashtag(try values.decode(String.self, forKey: .hashtagName)) else {
                throw DecodingError.dataCorruptedError(forKey: .hashtagName, in: values, debugDescription: "Invalid hashtag")
            }
            self.tag = tag
            following = try values.decode(String.self, forKey: .followStatus) == "accepted"
        }
    }

    public private(set) var profiles: [PersonReference]?
    public private(set) var hashtags: [Tag]?

    private var timeline: PostTimeline?
    private var removedIDs = Set<String>()
    public var posts: [Post] { timeline?.posts ?? [] }

    fileprivate mutating func reconcile(id: String, post: Post?) {
        // A later search page can repeat an item removed by a newer detail read.
        if let post, post.firstVisualMedia != nil {
            timeline?.reconcile(id: id, detail: post)
        } else {
            removedIDs.insert(id.lowercased())
            timeline?.reconcile(id: id, detail: nil)
        }
    }

    struct More: Decodable, Sendable {
        let profiles: Bool?
        let hashtags: Bool?
        let posts: Bool?
    }

    private let more: More?
    private let lastPerson: String?
    private let lastTag: String?
    private let lastPost: String?
    public internal(set) var next: URL?

    private enum CodingKeys: String, CodingKey { case profiles, hashtags, posts, hasMore }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        more = try values.decodeIfPresent(More.self, forKey: .hasMore)
        let rawProfiles = try values.decodeIfPresent([PersonReference].self, forKey: .profiles)
        let rawTags = try values.decodeIfPresent([Tag].self, forKey: .hashtags)
        if let posts = try values.decodeIfPresent([Post].self, forKey: .posts) {
            // The cursor belongs to the raw page, including any trailing text-only posts.
            lastPost = posts.last?.id
            let visual = posts.filter { $0.firstVisualMedia != nil }
            timeline = PostTimeline()
            timeline?.apply(PostsPage(posts: visual, nextPage: nil), replacing: true)
        } else {
            lastPost = nil
        }
        lastPerson = rawProfiles?.last?.id
        lastTag = rawTags?.last?.tag.name
        var people = Set<String>()
        profiles = rawProfiles?.filter {
            !$0.isDeleted && $0.personStatus != "inactive" && people.insert($0.id.lowercased()).inserted
        }
        var tags = Set<PostHashtag>()
        hashtags = rawTags?.filter { tags.insert($0.tag).inserted }
        guard profiles != nil || hashtags != nil || timeline != nil else {
            throw DecodingError.dataCorruptedError(forKey: .profiles, in: values, debugDescription: "Missing search results")
        }
    }

    func scoped(to query: DiscoveryQuery) throws -> Self {
        var result = self
        switch query.scope {
        case .profile:
            guard profiles != nil else { throw SearchCapabilityError.unsupported }
            result.hashtags = nil
            result.timeline = nil
        case .hashtag:
            guard hashtags != nil else { throw SearchCapabilityError.unsupported }
            result.profiles = nil
            result.timeline = nil
        case .post:
            guard timeline != nil else { throw SearchCapabilityError.unsupported }
            result.profiles = nil
            result.hashtags = nil
        case nil: break
        }
        return result
    }

    func cursor(for scope: DiscoveryQuery.Scope) -> String? {
        switch scope {
        case .profile: more?.profiles == true ? lastPerson : nil
        case .hashtag: more?.hashtags == true ? lastTag : nil
        case .post: more?.posts == true ? lastPost : nil
        }
    }

    fileprivate func appending(_ page: Self) -> Self {
        var result = page
        if var timeline, let incoming = page.timeline {
            let additions = incoming.posts.filter { !removedIDs.contains($0.id.lowercased()) }
            timeline.apply(PostsPage(posts: additions, nextPage: nil), replacing: false)
            result.removedIDs = removedIDs
            result.timeline = timeline
        }
        if let profiles {
            var ids = Set(profiles.map { $0.id.lowercased() })
            result.profiles = profiles + (page.profiles ?? []).filter { ids.insert($0.id.lowercased()).inserted }
        }
        if let hashtags {
            var tags = Set(hashtags.map(\.tag))
            result.hashtags = hashtags + (page.hashtags ?? []).filter { tags.insert($0.tag).inserted }
        }
        return result
    }

    public func missingExactTag(for query: String) -> PostHashtag? {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.hasPrefix("#"), let tag = PostHashtag(term), let hashtags,
              !hashtags.contains(where: { $0.tag == tag }) else { return nil }
        return tag
    }
}

enum SearchCapabilityError: Error { case unsupported }

@MainActor @Observable
public final class DiscoverySearch {
    public enum State {
        case idle, loading, results(DiscoveryResults), unavailable, postsUnsupported, invalid, failure
    }

    public struct Request: Equatable, Sendable {
        fileprivate let id = UUID()
        fileprivate let term: DiscoveryQuery
        fileprivate let delay: Duration
    }

    public private(set) var query = ""
    public private(set) var state: State = .idle
    public private(set) var request: Request?
    private let debounce: Duration
    public enum PageError { case failed, expired }
    public private(set) var pageError: PageError?
    public private(set) var tab: SearchTab
    private var submittedAddress = false
    public var canResolve: Bool {
        !submittedAddress && DiscoveryQuery(term, tab: tab, resolve: true)?.resolve == true
    }

    private var seenCursors = Set<String>()

    public init(debounce: Duration = .milliseconds(300), tab: SearchTab = .all) {
        self.tab = tab
        self.debounce = debounce
    }

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    public func updateQuery(_ query: String) {
        let previousTerm = term
        self.query = query
        guard term != previousTerm else { return }
        let suggested = SearchTab.suggested(for: term)
        if term.isEmpty || (tab != .posts && suggested != SearchTab.suggested(for: previousTerm)) {
            tab = suggested
        }
        restart(delay: debounce)
    }

    func reconcile(id: String, post: Post?) {
        guard case .results(var results) = state, results.posts.contains(where: { $0.id.lowercased() == id.lowercased() }) else { return }
        results.reconcile(id: id, post: post)
        state = .results(results)
    }

    public func selectTab(_ value: SearchTab) {
        guard tab != value else { return }
        tab = value
        restart()
    }

    public func resumeIfNeeded() {
        guard case .idle = state, request == nil else { return }
        restart()
    }

    public func restart(delay: Duration = .zero) {
        start(DiscoveryQuery(term, tab: tab), delay: delay)
    }

    private func start(_ query: DiscoveryQuery?, delay: Duration = .zero) {
        submittedAddress = query?.resolve == true
        state = .idle
        seenCursors.removeAll()
        pageError = nil
        request = query.map { Request(term: $0, delay: delay) }
    }

    public func loadMore(_ url: URL, retry: Bool = false) {
        guard request == nil, case .results(let results) = state, results.next == url,
              pageError == nil || (retry && pageError == .failed),
              var query = DiscoveryQuery(term, tab: tab) else { return }
        pageError = nil
        query.continuation = url
        request = Request(term: query, delay: .zero)
    }

    public func submit() {
        guard request?.term.resolve != true,
              let query = DiscoveryQuery(term, tab: tab, resolve: true) else { return }
        switch state {
        case .loading, .results, .invalid:
            guard query.resolve && !submittedAddress else { return }
        case .idle, .unavailable, .postsUnsupported, .failure: break
        }
        start(query)
    }

    public func retry() {
        guard case .failure = state else { return }
        start(DiscoveryQuery(term, tab: tab, resolve: submittedAddress))
    }

    public func cancelPending() {
        guard let current = request else { return }
        if current.term.continuation == nil { state = .idle }
        request = nil
    }

    public func load(_ request: Request, lookup: (DiscoveryQuery) async throws -> DiscoveryResults) async {
        guard self.request == request else { return }
        defer { if self.request == request { self.request = nil } }
        do {
            try await Task.sleep(for: request.delay)
            try Task.checkCancellation()
            guard self.request == request else { return }
            if request.term.continuation == nil { state = .loading }
            var results = try await lookup(request.term)
            try Task.checkCancellation()
            guard self.request == request else { return }
            if results.next != nil, let scope = request.term.scope, let cursor = results.cursor(for: scope),
               !seenCursors.insert(cursor.lowercased()).inserted {
                results.next = nil
            }
            if request.term.continuation != nil, case .results(let previous) = state {
                results = previous.appending(results)
            }
            state = .results(results)
        } catch {
            guard self.request == request else { return }
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                if request.term.continuation == nil { state = .idle }
            } else if request.term.continuation != nil {
                pageError = error is ProfileSearchHint ? .expired : .failed
            } else if error is ProfileSearchHint {
                state = .invalid
            } else if error is SearchCapabilityError {
                state = request.term.scope == .post ? .postsUnsupported : .unavailable
            } else if case OpenBookError.http(let status, _) = error, [404, 405, 410, 501].contains(status) {
                state = .unavailable
            } else {
                state = .failure
            }
        }
    }
}
