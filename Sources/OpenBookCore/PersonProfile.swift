import Foundation
import Observation

@MainActor @Observable
public final class PersonProfile {
    public enum Source: Sendable {
        case currentAccount
        case person(String)
        case mention(PostMention)
    }

    public let source: Source
    public private(set) var person: Person?
    public private(set) var isLoading = false
    public private(set) var errorMessage: String?
    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private var generation = 0

    public init(source: Source, api: APIClient = APIClient()) {
        self.source = source
        self.api = api
    }

    public func reset() {
        generation += 1
        person = nil
        isLoading = false
        errorMessage = nil
    }

    public func load(credentials: () async throws -> Credentials) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        let generation = generation
        defer { if generation == self.generation { isLoading = false } }
        do {
            let auth = try await credentials()
            try Task.checkCancellation()
            guard generation == self.generation else { return }
            let person: Person
            switch source {
            case .currentAccount: person = try await api.me(credentials: auth)
            case .person(let id): person = try await api.person(id: id, credentials: auth)
            case .mention(let mention): person = try await api.person(mention: mention, credentials: auth)
            }
            try Task.checkCancellation()
            guard generation == self.generation else { return }
            self.person = person
        } catch is CancellationError { }
        catch let error as URLError where error.code == .cancelled { }
        catch {
            guard generation == self.generation else { return }
            if case .mention = source { person = nil }
            if case OpenBookError.http(let status, _) = error, [401, 403, 404].contains(status) { person = nil }
            errorMessage = error.localizedDescription
        }
    }
}
