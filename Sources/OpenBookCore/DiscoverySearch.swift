import Foundation
import Observation

public struct DiscoveryQuery: Equatable, Sendable {
    enum Scope: String { case profile, hashtag }

    let term: String
    let scope: Scope?

    public init?(_ input: String) {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let scope: Scope? = switch term.first {
        case "@": .profile
        case "#": .hashtag
        default: nil
        }
        let useful = term.drop(while: { $0 == "@" || $0 == "#" || $0.isWhitespace })
        guard useful.count >= 2 else { return nil }
        self.term = term
        self.scope = scope
    }
}

public struct DiscoveryResults: Decodable, Sendable {
    public struct Tag: Decodable, Sendable {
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

    private enum CodingKeys: String, CodingKey { case profiles, hashtags }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        var people = Set<String>()
        profiles = try values.decodeIfPresent([PersonReference].self, forKey: .profiles)?.filter {
            !$0.isDeleted && $0.personStatus != "inactive" && people.insert($0.id.lowercased()).inserted
        }
        var tags = Set<PostHashtag>()
        hashtags = try values.decodeIfPresent([Tag].self, forKey: .hashtags)?.filter { tags.insert($0.tag).inserted }
        guard profiles != nil || hashtags != nil else {
            throw DecodingError.dataCorruptedError(forKey: .profiles, in: values, debugDescription: "Missing search results")
        }
    }

    func scoped(to query: DiscoveryQuery) throws -> Self {
        var result = self
        switch query.scope {
        case .profile:
            guard profiles != nil else { throw SearchCapabilityError.unsupported }
            result.hashtags = nil
        case .hashtag:
            guard hashtags != nil else { throw SearchCapabilityError.unsupported }
            result.profiles = nil
        case nil: break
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
        case idle, loading, results(DiscoveryResults), unavailable, invalid, failure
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

    public init(debounce: Duration = .milliseconds(300)) {
        self.debounce = debounce
    }

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    public func updateQuery(_ query: String) {
        let previousTerm = term
        self.query = query
        guard term != previousTerm else { return }
        request = nil
        state = .idle
        resume()
    }

    private func resume() {
        guard case .idle = state, request == nil, let term = DiscoveryQuery(term) else { return }
        request = Request(term: term, delay: debounce)
    }

    public func submit() {
        guard let term = DiscoveryQuery(term) else { return }
        switch state {
        case .loading, .results, .invalid: return
        case .idle, .unavailable, .failure:
            state = .idle
            request = Request(term: term, delay: .zero)
        }
    }

    public func cancelPending() {
        guard request != nil else { return }
        request = nil
        state = .idle
    }

    public func load(_ request: Request, lookup: (DiscoveryQuery) async throws -> DiscoveryResults) async {
        guard self.request == request else { return }
        defer { if self.request == request { self.request = nil } }
        do {
            try await Task.sleep(for: request.delay)
            try Task.checkCancellation()
            guard self.request == request else { return }
            state = .loading
            let results = try await lookup(request.term)
            try Task.checkCancellation()
            guard self.request == request else { return }
            state = .results(results)
        } catch {
            guard self.request == request else { return }
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                state = .idle
            } else if error is ProfileSearchHint {
                state = .invalid
            } else if error is SearchCapabilityError {
                state = .unavailable
            } else if case OpenBookError.http(let status, _) = error, [404, 405, 410, 501].contains(status) {
                state = .unavailable
            } else {
                state = .failure
            }
        }
    }
}
