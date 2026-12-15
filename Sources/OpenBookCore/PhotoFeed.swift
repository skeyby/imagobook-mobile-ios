import Foundation
import Observation

extension Post {
    public var photos: [Media] {
        (postAttachments ?? []).filter { $0.mediaMimeType.lowercased().hasPrefix("image/") }
    }
}

/// Server pages stay intact; only their presentation is filtered.
@MainActor @Observable
public final class PhotoFeed {
    public private(set) var timeline = PostTimeline()
    public private(set) var isLoading = false
    public private(set) var errorMessage: String?
    public private(set) var needsRestart = false
    public var posts: [Post] { timeline.posts.filter { !$0.photos.isEmpty } }
    @ObservationIgnored private let api: APIClient

    public init(api: APIClient = APIClient()) { self.api = api }

    public func load(reset: Bool, credentials: () async throws -> Credentials) async {
        guard !isLoading, reset || (timeline.hasNext && !needsRestart && errorMessage == nil) else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        var updated = reset ? PostTimeline() : timeline
        do {
            repeat {
                let auth = try await credentials()
                try Task.checkCancellation()
                let previousIDs = Set(updated.posts.map(\.id))
                let page = try await api.timeline(nextPage: updated.nextPage, credentials: auth)
                try Task.checkCancellation()
                updated.apply(page, replacing: false)
                // Skip pages without new photographs, including duplicate-only pages.
                if page.posts.contains(where: { !previousIDs.contains($0.id) && !$0.photos.isEmpty }) { break }
            } while updated.hasNext
            timeline = updated
            needsRestart = false
        } catch is CancellationError { }
        catch let error as URLError where error.code == .cancelled { }
        catch {
            // Preserve progress through non-photo pages so Retry resumes at the failed page.
            if !reset { timeline = updated }
            if case OpenBookError.http(let status, _) = error {
                needsRestart = status == 422
                if [401, 403].contains(status) { timeline.clear() }
            }
            errorMessage = error.localizedDescription
        }
    }

    public func retry(credentials: () async throws -> Credentials) async {
        guard !isLoading else { return }
        let restart = needsRestart || !timeline.hasLoaded
        errorMessage = nil
        await load(reset: restart, credentials: credentials)
    }
}
