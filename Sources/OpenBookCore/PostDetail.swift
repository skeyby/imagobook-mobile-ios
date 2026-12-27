import Foundation
import Observation

@MainActor @Observable
public final class PostDetail {
    public let postID: String
    public private(set) var post: Post?
    public private(set) var isUnavailable = false
    public private(set) var isLoading = false
    public private(set) var errorMessage: String?
    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private var generation = 0

    public init(postID: String, api: APIClient = APIClient()) {
        self.postID = postID
        self.api = api
    }

    public func reset() {
        generation += 1
        isUnavailable = false
        post = nil; isLoading = false; errorMessage = nil
    }

    @discardableResult
    public func load(credentials: () async throws -> Credentials) async -> Post? {
        guard !isLoading else { return nil }
        isUnavailable = false
        isLoading = true; errorMessage = nil
        let generation = generation
        defer { if generation == self.generation { isLoading = false } }
        do {
            let auth = try await credentials()
            try Task.checkCancellation()
            guard generation == self.generation else { return nil }
            let fresh = try await api.post(id: postID, credentials: auth)
            try Task.checkCancellation()
            guard generation == self.generation else { return nil }
            post = fresh
            return fresh
        } catch is CancellationError { }
        catch let error as URLError where error.code == .cancelled { }
        catch {
            guard generation == self.generation else { return nil }
            if case OpenBookError.http(let code, _) = error, [401, 403, 404].contains(code) {
                post = nil
                isUnavailable = true
            }
            errorMessage = error.localizedDescription
        }
        return nil
    }
}
