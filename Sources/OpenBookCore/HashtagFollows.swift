import Foundation
import Observation

/// Shared by every occurrence of a tag, independently of its media feed.
@MainActor @Observable
public final class HashtagFollows {
    public enum State: Equatable, Sendable {
        case notFollowing, following, unavailable
        case failed(String)
    }

    public private(set) var states: [PostHashtag: State] = [:]
    public private(set) var busy: Set<PostHashtag> = []
    private let api: APIClient
    @ObservationIgnored private var generation = 0

    public init(api: APIClient) { self.api = api }

    public func reset() {
        generation += 1
        states = [:]
        busy = []
    }

    public func perform(_ action: FollowAction, tag: PostHashtag,
                        credentials: () async throws -> Credentials) async {
        guard !Task.isCancelled, !busy.contains(tag) else { return }
        switch action {
        case .load: break
        case .request: guard states[tag] == .notFollowing else { return }
        case .unfollow: guard states[tag] == .following else { return }
        case .withdraw: return
        }

        let session = generation
        busy.insert(tag)
        defer { if session == generation { busy.remove(tag) } }
        let auth: Credentials
        do {
            auth = try await credentials()
        } catch {
            guard session == generation, !Task.isCancelled else { return }
            states[tag] = .failed(error.localizedDescription)
            return
        }
        guard session == generation, !Task.isCancelled else { return }
        do {
            let status = try await api.followStatus(tag: tag, action: action, credentials: auth)
            guard session == generation, action != .load || !Task.isCancelled else { return }
            states[tag] = status == .accepted ? .following : .notFollowing
        } catch {
            guard session == generation else { return }
            if action == .load && Task.isCancelled { return }
            // Only this tag's follow endpoint is unavailable. Never disable the feed.
            if case OpenBookError.http(let code, _) = error, [404, 405, 501].contains(code) {
                states[tag] = .unavailable
            } else {
                states[tag] = .failed(action == .load
                    ? "Impossibile leggere lo stato del follow. Tocca la freccia per riprovare."
                    : "Modifica non confermata. Aggiorna lo stato prima di riprovare.")
            }
        }
    }
}
