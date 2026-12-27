import Foundation
import Observation

public enum FollowStatus: String, Decodable, Sendable {
    case none, pending, accepted
}

public enum FollowAction: Sendable {
    case load, request, withdraw, unfollow

    var requiredStatus: FollowStatus? {
        switch self {
        case .load: nil
        case .request: FollowStatus.none
        case .withdraw: .pending
        case .unfollow: .accepted
        }
    }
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

    public func clearRelationship(_ id: String) {
        states[id.lowercased()] = nil
        errors[id.lowercased()] = nil
    }

    public func load(personID: String, accountID: String?, credentials: () async throws -> Credentials) async {
        await perform(.load, personID: personID, accountID: accountID, credentials: credentials)
    }

    public func request(personID: String, accountID: String?, credentials: () async throws -> Credentials) async {
        await perform(.request, personID: personID, accountID: accountID, credentials: credentials)
    }

    public func perform(_ action: FollowAction, personID: String, accountID: String?,
                        credentials: () async throws -> Credentials) async {
        let id = personID.lowercased()
        guard !Task.isCancelled, let accountID, id != accountID.lowercased(), !busy.contains(id) else { return }
        if let required = action.requiredStatus, states[id] != required { return }
        let session = generation
        busy.insert(id)
        errors[id] = nil
        defer { if session == generation { busy.remove(id) } }
        do {
            let auth = try await credentials()
            try Task.checkCancellation()
            guard session == generation else { return }
            // PUT can resend a pending request, and DELETE applies to both pending and accepted.
            if let required = action.requiredStatus {
                let fresh = try await api.followStatus(id: id, action: .load, credentials: auth)
                try Task.checkCancellation()
                guard session == generation else { return }
                if fresh != required {
                    states[id] = fresh
                    errors[id] = L10n.text("follow.changed")
                    return
                }
            }
            let status = try await api.followStatus(id: id, action: action, credentials: auth)
            guard session == generation, action != .load || !Task.isCancelled else { return }
            states[id] = status
        } catch {
            guard session == generation else { return }
            if action == .load && Task.isCancelled { return }
            // A remote request may already have been delivered. Only a GET can enable another write.
            states[id] = nil
            let message: String
            if case OpenBookError.http(422, _) = error {
                message = action == .request ? L10n.text("follow.forbidden") : L10n.text("profile.forbidden")
            } else {
                message = error.localizedDescription
            }
            errors[id] = action == .load ? message : L10n.text("error.refreshStatus", message)
        }
    }
}
