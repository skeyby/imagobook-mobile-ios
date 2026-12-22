import Foundation
import Observation

public enum PostVisibility: String, CaseIterable, Identifiable, Codable, Sendable {
    case `public`, unlisted, followers
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .public: "Pubblico"
        case .unlisted: "Non in elenco"
        case .followers: "Solo follower"
        }
    }
}

public struct PostCoordinates: Encodable, Equatable, Sendable {
    public let locationLatitude: Double
    public let locationLongitude: Double

    public init?(latitude: Double, longitude: Double) {
        guard (-90.0...90.0).contains(latitude), (-180.0...180.0).contains(longitude) else { return nil }
        locationLatitude = latitude
        locationLongitude = longitude
    }
}

public struct PostGenerator: Encodable, Sendable {
    public enum Platform: String, Encodable, Sendable {
        case iOS, iPadOS, macOS
    }

    let name = "ImagoBook"
    let platform: Platform
    let version: String?

    public init(platform: Platform, version: String?) {
        self.platform = platform
        let value = version?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.version = (1...32).contains(value.unicodeScalars.count) ? value : nil
    }
}

struct NewPost: Encodable, Sendable {
    struct Attributes: Encodable, Sendable {
        public let postLocation: PostCoordinates
    }

    public let postContent: String
    public let postVisibility: PostVisibility
    let postAttachments: [NewPostAttachment]
    let postGenerator: PostGenerator
    public let postAttributes: Attributes?

    init(content: String, visibility: PostVisibility, attachments: [NewPostAttachment],
         generator: PostGenerator, location: PostCoordinates? = nil) throws {
        let hasText = !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard !attachments.isEmpty, hasText || content.isEmpty else {
            throw OpenBookError.message("Seleziona un allegato e inserisci una descrizione o lasciala vuota.")
        }
        postContent = content
        postVisibility = visibility
        postAttachments = attachments
        postGenerator = generator
        postAttributes = location.map { Attributes(postLocation: $0) }
    }
}

public enum PublicationStatus: String, Decodable, Sendable {
    case pending, processing, failed, published
}

public enum PostCreation: Equatable, Sendable {
    case published
    case deferred(monitorID: String?)
}

struct UnconfirmedPublication: LocalizedError {
    var errorDescription: String? {
        "Invio non confermato. Il post potrebbe essere già stato ricevuto. Un nuovo invio può creare un duplicato."
    }
}

@MainActor @Observable
public final class PostComposer {
    public let file: DraftMediaFile
    public var content = ""
    public var altText = ""
    public var visibility: PostVisibility = .public
    public var location: PostCoordinates?
    public private(set) var isSubmitting = false
    public private(set) var uncertain = false
    public private(set) var errorMessage: String?
    public private(set) var publication: PostCreation?
    private let api: APIClient
    private let generator: PostGenerator

    public init(file: DraftMediaFile, api: APIClient, generator: PostGenerator) {
        self.generator = generator
        self.file = file
        self.api = api
    }

    public var canSubmit: Bool {
        !isSubmitting && !uncertain && publication == nil && altText.unicodeScalars.count <= 1000
    }

    public func allowAnotherAttempt() {
        guard !isSubmitting else { return }
        uncertain = false
        errorMessage = nil
    }

    public func checkPublication(credentials: () async throws -> Credentials) async throws {
        guard case .deferred(let id?) = publication else { return }
        let auth = try await credentials()
        try Task.checkCancellation()
        let status = try await api.publicationStatus(id: id, credentials: auth)
        try Task.checkCancellation()
        guard publication == .deferred(monitorID: id) else { return }
        switch status {
        case .pending, .processing: break
        case .published: publication = .published
        case .failed:
            publication = nil
            errorMessage = "Elaborazione del video non riuscita. La bozza è ancora qui, puoi modificarla o riprovare."
        }
    }

    public func submit(credentials: () async throws -> Credentials) async {
        guard canSubmit else { return }
        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let metadata = try NewPostAttachment(filePart: "attachment1", altText: altText.isEmpty ? nil : altText)
            let empty = content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let draft = try NewPost(content: empty ? "" : content,
                                    visibility: visibility, attachments: [metadata],
                                    generator: generator, location: location)
            let auth = try await credentials()
            try Task.checkCancellation()
            publication = try await api.createPost(draft, file: file, credentials: auth)
        } catch {
            uncertain = error is UnconfirmedPublication
            errorMessage = error.localizedDescription
        }
    }
}
