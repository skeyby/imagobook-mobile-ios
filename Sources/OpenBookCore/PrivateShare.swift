import Foundation
import Observation

/// An outbound reference only. The server decides whether the recipient can open it.
public enum MessageShare: Encodable, Sendable {
    case person(UUID)
    case post(UUID)
    case hashtag(PostHashtag)

    private enum Key: CodingKey { case shareType, personId, postId, hashtagName }

    public func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: Key.self)
        switch self {
        case .person(let id):
            try fields.encode("person", forKey: .shareType)
            try fields.encode(id.uuidString.lowercased(), forKey: .personId)
        case .post(let id):
            try fields.encode("post", forKey: .shareType)
            try fields.encode(id.uuidString.lowercased(), forKey: .postId)
        case .hashtag(let tag):
            try fields.encode("hashtag", forKey: .shareType)
            try fields.encode(tag.name, forKey: .hashtagName)
        }
    }
}

struct SharePayload: Encodable {
    static let maxLength = 5000
    let messageShare: MessageShare
    let messageContent: String?

    init(share: MessageShare, text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.unicodeScalars.count <= Self.maxLength else {
            throw OpenBookError.message(L10n.text("share.limit"))
        }
        messageShare = share
        messageContent = trimmed.isEmpty ? nil : trimmed
    }
}

struct UnconfirmedShare: LocalizedError {
    var errorDescription: String? { L10n.text("share.uncertain") }
}

public struct ProfileSearchHint: LocalizedError {
    public var errorDescription: String? { L10n.text("share.searchInvalid") }
}

public struct ShareRecipient: Identifiable, Sendable {
    public let id: UUID
    public let profile: PersonReference

    public static func searchTerm(_ input: String) -> String? {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.count >= 2 ? term : nil
    }

    public static func candidates(_ profiles: [PersonReference], excluding account: UUID) -> [Self] {
        var seen: Set<UUID> = [account]
        return profiles.compactMap { person in
            guard !person.isDeleted, person.personStatus != "inactive",
                  let id = UUID(uuidString: person.id), seen.insert(id).inserted else { return nil }
            return Self(id: id, profile: person)
        }
    }
}

@MainActor @Observable
public final class ShareDraft {
    public var text = ""
    public private(set) var sending = false
    public private(set) var sent = false
    public private(set) var errorMessage: String?
    private var uncertain: Set<UUID> = []

    public init() {}

    public var tooLong: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count > SharePayload.maxLength
    }

    public func needsConfirmation(for recipient: UUID) -> Bool { uncertain.contains(recipient) }

    public func clearError() { errorMessage = nil }

    public func send(_ share: MessageShare, to recipient: UUID, api: APIClient, confirmRetry: Bool = false,
                     credentials: () async throws -> Credentials) async {
        guard !sending, !sent, !tooLong, confirmRetry || !needsConfirmation(for: recipient) else { return }
        sending = true
        errorMessage = nil
        defer { sending = false }
        do {
            let payload = try SharePayload(share: share, text: text)
            let auth = try await credentials()
            try Task.checkCancellation()
            try await api.sendShare(payload, to: recipient, credentials: auth)
            sent = true
        } catch {
            if error is UnconfirmedShare { uncertain.insert(recipient) }
            errorMessage = error.localizedDescription
        }
    }
}
