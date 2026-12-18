import Foundation
import Observation

extension Post {
    public var photos: [Media] {
        (postAttachments ?? []).filter { $0.mediaMimeType.lowercased().hasPrefix("image/") }
    }
}

public enum PhotoFeedSource: Hashable, Sendable {
    case timeline
    case person(String)

    var path: String {
        switch self {
        case .timeline: "/rest/v1/posts"
        case .person(let id): "/rest/v1/persons/\(id.lowercased())/posts"
        }
    }

    var query: [URLQueryItem] {
        var items: [URLQueryItem] = [.init(name: "sort", value: "postTimelineAt"), .init(name: "direction", value: "desc")]
        if case .timeline = self { items += [.init(name: "engine", value: "timeline"), .init(name: "limit", value: "20")] }
        return items
    }

    func validate() throws {
        if case .person(let id) = self, UUID(uuidString: id) == nil {
            throw OpenBookError.message("Identificativo del profilo non valido.")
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
    public var posts: [Post] { timeline.posts.filter { !$0.photos.isEmpty } }
    @ObservationIgnored private let api: APIClient

    public init(source: PhotoFeedSource = .timeline, api: APIClient = APIClient()) {
        self.source = source
        self.api = api
    }

    @discardableResult
    public func load(reset: Bool, credentials: () async throws -> Credentials) async -> [Post]? {
        guard !isLoading, reset || (timeline.hasNext && !needsRestart && errorMessage == nil) else { return nil }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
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
                // Skip pages without new photographs, including duplicate-only pages.
                if page.posts.contains(where: { !previousIDs.contains($0.id) && !$0.photos.isEmpty }) { break }
            } while updated.hasNext
            timeline = updated
            needsRestart = false
            return fetched
        } catch is CancellationError { }
        catch let error as URLError where error.code == .cancelled { }
        catch {
            // Preserve progress through non-photo pages so Retry resumes at the failed page.
            if !reset { timeline = updated }
            if case OpenBookError.http(let status, _) = error {
                needsRestart = status == 422
                if [401, 403].contains(status) { timeline.clear() }
                if status == 404, case .person = source { timeline.clear() }
            }
            errorMessage = error.localizedDescription
        }
        return nil
    }

    @discardableResult
    public func retry(credentials: () async throws -> Credentials) async -> [Post]? {
        guard !isLoading else { return nil }
        let restart = needsRestart || !timeline.hasLoaded
        errorMessage = nil
        return await load(reset: restart, credentials: credentials)
    }
}
