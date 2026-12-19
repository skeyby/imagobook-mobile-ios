import Foundation
import Observation

public enum FollowStatus: String, Decodable, Sendable {
    case none, pending, accepted
}

/// The same profile can appear multiple times in the navigation stack.
@MainActor @Observable
public final class PersonFollows {
    public private(set) var states: [String: FollowStatus] = [:]
    public private(set) var busy: Set<String> = []
    public private(set) var errors: [String: String] = [:]
    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private var generation = 0

    public init(api: APIClient = APIClient()) { self.api = api }

    public func reset() {
        generation += 1
        states = [:]
        busy = []
        errors = [:]
    }

    public func load(personID: String, accountID: String?, credentials: () async throws -> Credentials) async {
        await update(personID, accountID: accountID, requesting: false, credentials: credentials)
    }

    public func request(personID: String, accountID: String?, credentials: () async throws -> Credentials) async {
        await update(personID, accountID: accountID, requesting: true, credentials: credentials)
    }

    private func update(_ personID: String, accountID: String?, requesting: Bool,
                        credentials: () async throws -> Credentials) async {
        let id = personID.lowercased()
        guard !Task.isCancelled, let accountID, id != accountID.lowercased(), !busy.contains(id),
              !requesting || states[id] == FollowStatus.none else { return }
        let session = generation
        busy.insert(id)
        errors[id] = nil
        defer { if session == generation { busy.remove(id) } }
        do {
            let auth = try await credentials()
            try Task.checkCancellation()
            guard session == generation else { return }
            let status = try await api.followStatus(id: id, requesting: requesting, credentials: auth)
            guard session == generation, requesting || !Task.isCancelled else { return }
            states[id] = status
        } catch {
            guard session == generation else { return }
            if !requesting && Task.isCancelled { return }
            // A remote request may already have been delivered. Only a GET can enable another PUT.
            states[id] = nil
            let message: String
            if requesting, case OpenBookError.http(422, _) = error {
                message = "Non puoi seguire questo profilo."
            } else {
                message = error.localizedDescription
            }
            errors[id] = requesting ? "\(message) Aggiorna lo stato prima di riprovare." : message
        }
    }
}
