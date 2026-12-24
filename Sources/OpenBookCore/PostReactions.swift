import Foundation
import Observation

public struct PostReactionState: Sendable {
    public let active: Bool
    /// Nil while the write succeeded but the authoritative count is not yet available.
    public let count: Int?
}

@MainActor @Observable
public final class PostReactions {
    public private(set) var states: [String: PostReactionState] = [:]
    public private(set) var pending: Set<String> = []
    public private(set) var errors: [String: String] = [:]
    public private(set) var needsRefresh: Set<String> = []
    public private(set) var revision = 0
    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private var sessionGeneration = 0

    public enum Kind: Sendable { case like, boost }
    private let kind: Kind

    public init(_ kind: Kind, api: APIClient = APIClient()) {
        self.kind = kind
        self.api = api
    }

    public func state(for post: Post) -> PostReactionState {
        states[post.id] ?? snapshot(post)
    }

    private func snapshot(_ post: Post) -> PostReactionState {
        switch kind {
        case .like:
            PostReactionState(active: post.postMyInteractions.postLiked, count: post.postCounters.postLikesCount)
        case .boost:
            PostReactionState(active: post.postMyInteractions.postDirectAnnounced, count: post.postCounters.postAnnouncesCount)
        }
    }

    public func canToggle(_ post: Post) -> Bool {
        kind == .like || state(for: post).active || ["public", "unlisted"].contains(post.postVisibility)
    }

    public func ingest(_ posts: [Post], ifRevision expected: Int) {
        // A feed read started before a reaction must not overwrite its newer result.
        guard expected == revision else { return }
        for post in posts where !pending.contains(post.id) {
            states[post.id] = snapshot(post)
            errors[post.id] = nil
            needsRefresh.remove(post.id)
        }
    }

    public func reset() {
        sessionGeneration += 1
        revision += 1
        states = [:]; pending = []; errors = [:]; needsRefresh = []
    }

    public func toggle(post: Post, credentials: () async throws -> Credentials) async {
        guard canToggle(post), !pending.contains(post.id), !needsRefresh.contains(post.id) else { return }
        let current = state(for: post)
        let target = !current.active
        let generation = sessionGeneration
        states[post.id] = current
        pending.insert(post.id)
        errors[post.id] = nil
        revision += 1
        defer { if generation == sessionGeneration { pending.remove(post.id) } }
        var saved = false
        var submitted = false
        do {
            let credentials = try await credentials()
            try Task.checkCancellation()
            guard generation == sessionGeneration else { return }
            submitted = true
            switch kind {
            case .like: try await api.setLike(postID: post.id, liked: target, credentials: credentials)
            case .boost: try await api.setAnnounce(postID: post.id, announced: target, credentials: credentials)
            }
            guard generation == sessionGeneration else { return }
            saved = true
            revision += 1
            states[post.id] = PostReactionState(active: target, count: nil)
            needsRefresh.insert(post.id)
            let updated = try await api.post(id: post.id, credentials: credentials)
            guard generation == sessionGeneration else { return }
            accept(updated)
        } catch {
            guard generation == sessionGeneration else { return }
            if submitted && !saved {
                if case OpenBookError.http(let status, _) = error, (400..<500).contains(status), status != 408 {
                    // A definitive rejection keeps the previous server-confirmed state.
                } else {
                    needsRefresh.insert(post.id)
                    states[post.id] = PostReactionState(active: current.active, count: nil)
                    revision += 1
                }
            }
            if saved {
                errors[post.id] = kind == .like ? L10n.text("like.reloadFailed") : L10n.text("boost.reloadFailed")
            } else if needsRefresh.contains(post.id) {
                errors[post.id] = kind == .like ? L10n.text("like.uncertain") : L10n.text("boost.uncertain")
            } else {
                errors[post.id] = error.localizedDescription
            }
        }
    }

    /// Read-only recovery: never resends a successful write just to obtain the count.
    public func refresh(post: Post, credentials: () async throws -> Credentials) async {
        guard !pending.contains(post.id) else { return }
        let generation = sessionGeneration
        pending.insert(post.id)
        revision += 1
        defer { if generation == sessionGeneration { pending.remove(post.id) } }
        do {
            let credentials = try await credentials()
            guard generation == sessionGeneration else { return }
            let updated = try await api.post(id: post.id, credentials: credentials)
            guard generation == sessionGeneration else { return }
            accept(updated)
        } catch {
            if generation == sessionGeneration { errors[post.id] = error.localizedDescription }
        }
    }

    private func accept(_ post: Post) {
        states[post.id] = snapshot(post)
        errors[post.id] = nil
        needsRefresh.remove(post.id)
        revision += 1
    }
}
