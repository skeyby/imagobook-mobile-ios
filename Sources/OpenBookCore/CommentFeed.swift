import Foundation
import Observation

/// Thread pagination, adapted from the sibling client.
@MainActor @Observable
public final class CommentFeed {
    public enum Availability: Equatable, Sendable { case unknown, available, unsupported }
    public let postID: String
    public private(set) var availability: Availability = .unknown
    public private(set) var comments: [Comment] = []
    public private(set) var nextPage: URL?
    public private(set) var hasLoaded = false
    public private(set) var isLoading = false
    public private(set) var errorMessage: String?
    public private(set) var needsRestart = false
    public var hasNext: Bool { nextPage != nil }
    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var seenAnchors: Set<String> = []
    @ObservationIgnored private var resetRequested = false
    @ObservationIgnored private var pendingCreations: [Comment] = []

    public init(postID: String, api: APIClient = APIClient()) { self.postID = postID; self.api = api }

    /// A page already in flight can predate the write. Keep confirmed comments
    /// until the last page, letting server order and representations win.
    public func appendCreated(_ comment: Comment) {
        guard availability == .available,
              comment.commentPostId.lowercased() == postID.lowercased(),
              !pendingCreations.contains(where: { $0.id.lowercased() == comment.id.lowercased() }) else { return }
        pendingCreations.append(comment)
        if !isLoading { mergeCreations() }
    }

    private func mergeCreations() {
        guard !hasNext, !pendingCreations.isEmpty else { return }
        var ids = Set(comments.map { $0.id.lowercased() })
        comments.append(contentsOf: pendingCreations.filter { ids.insert($0.id.lowercased()).inserted })
        pendingCreations.removeAll()
    }

    public func reset() {
        generation += 1
        clear()
        availability = .unknown; isLoading = false; errorMessage = nil
        needsRestart = false; resetRequested = false
    }

    @discardableResult
    public func load(reset: Bool, retry: Bool = false, credentials: () async throws -> Credentials) async -> [Comment]? {
        if isLoading {
            if reset { resetRequested = true }
            return nil
        }
        guard reset || (hasNext && !needsRestart && (errorMessage == nil || retry)) else { return nil }
        isLoading = true; errorMessage = nil
        let generation = generation
        let pendingBeforeRead = pendingCreations.count
        var result: [Comment]?
        do {
            let auth = try await credentials()
            try Task.checkCancellation()
            guard generation == self.generation else { return nil }
            let page = try await api.comments(postID: postID, nextPage: reset ? nil : nextPage, credentials: auth)
            try Task.checkCancellation()
            guard generation == self.generation else { return nil }
            if !resetRequested {
                if reset {
                    // A fresh read supersedes earlier writes, including comments
                    // that may have since been removed on the server.
                    pendingCreations.removeFirst(pendingBeforeRead)
                    clearPages()
                    needsRestart = false
                }
                // Overlapping pages can redact an earlier comment. Preserve its thread position.
                var positions = Dictionary(uniqueKeysWithValues: comments.indices.map { (comments[$0].id.lowercased(), $0) })
                for comment in page.comments {
                    let id = comment.id.lowercased()
                    if let index = positions[id] {
                        if comment.commentHidden == true { comments[index] = comment }
                    } else {
                        positions[id] = comments.count
                        comments.append(comment)
                    }
                }
                if !page.comments.isEmpty, let next = page.nextPage {
                    let anchor = URLComponents(url: next, resolvingAgainstBaseURL: false)?.queryItems?
                        .first { $0.name == "after" }?.value?.lowercased() ?? next.absoluteString
                    nextPage = seenAnchors.insert(anchor).inserted ? next : nil
                } else { nextPage = nil }
                hasLoaded = true; availability = .available
                result = page.comments
            }
        } catch is CancellationError { }
        catch let error as URLError where error.code == .cancelled { }
        catch {
            guard generation == self.generation else { return nil }
            errorMessage = error.localizedDescription
            if case OpenBookError.http(let code, _) = error {
                if code == 422 { needsRestart = true }
                if [401, 403, 404, 405, 501].contains(code) { clear(); availability = .unknown }
                if [405, 501].contains(code) { markUnsupported() }
                if code == 404 {
                    do {
                        let auth = try await credentials()
                        try Task.checkCancellation()
                        guard generation == self.generation else { return nil }
                        _ = try await api.post(id: postID, credentials: auth)
                        try Task.checkCancellation()
                        guard generation == self.generation else { return nil }
                        markUnsupported()
                    } catch { /* An unreadable parent remains an access/resource error. */ }
                }
            }
        }
        guard generation == self.generation else { return nil }
        isLoading = false
        let restart = resetRequested
        resetRequested = false
        if restart && !Task.isCancelled { return await load(reset: true, credentials: credentials) }
        mergeCreations()
        return result
    }

    private func clear() {
        pendingCreations.removeAll()
        clearPages()
    }

    private func clearPages() {
        comments = []; nextPage = nil; seenAnchors = []; hasLoaded = false
    }
    private func markUnsupported() {
        availability = .unsupported; errorMessage = nil; needsRestart = false; resetRequested = false
    }
}

/// One in-memory draft per post detail. A failed read never changes the outcome of a write.
@MainActor @Observable
public final class CommentComposer {
    public var text = "" {
        didSet { if !isSending && !uncertain { message = nil } }
    }
    public private(set) var isSending = false
    public private(set) var uncertain = false
    public private(set) var message: String?
    public var hasDraft: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private let postID: String
    private let api: APIClient

    public init(postID: String, api: APIClient) {
        self.postID = postID
        self.api = api
    }

    public func send(confirmRetry: Bool = false, onCreated: (Comment?) -> Void = { _ in },
                     credentials: () async throws -> Credentials) async -> Bool {
        guard hasDraft, !isSending, !uncertain || confirmRetry else { return false }
        let content = text
        isSending = true
        message = nil
        defer { isSending = false }
        do {
            let auth = try await credentials()
            try Task.checkCancellation()
            let created = try await api.createComment(postID: postID, content: content, credentials: auth)
            uncertain = false
            if text == content { text = "" }
            message = L10n.text("comment.published")
            onCreated(created)
            return true
        } catch is UnconfirmedPublication {
            uncertain = true
            message = L10n.text("comment.uncertain")
        } catch {
            message = error.localizedDescription
        }
        return false
    }
}
