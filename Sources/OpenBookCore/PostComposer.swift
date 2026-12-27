import Foundation
import Observation

public enum PostVisibility: String, CaseIterable, Identifiable, Codable, Sendable {
    case `public`, unlisted, followers
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .public: L10n.text("visibility.public")
        case .unlisted: L10n.text("visibility.unlisted")
        case .followers: L10n.text("visibility.followers")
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

public struct PostWarning: Sendable {
    public static let limit = 255
    public var enabled: Bool
    public var reason: String

    public init(enabled: Bool = false, reason: String = "") {
        self.enabled = enabled
        self.reason = reason
    }

    public var length: Int { trimmed.unicodeScalars.count }
    public var isValid: Bool { !enabled || length <= Self.limit }
    var trimmed: String { reason.trimmingCharacters(in: .whitespacesAndNewlines) }

    func validatedReason() throws -> String? {
        guard isValid else { throw OpenBookError.message(L10n.text("warning.tooLong")) }
        return enabled && !trimmed.isEmpty ? trimmed : nil
    }
}

struct NewPost: Encodable, Sendable {
    struct Attributes: Encodable, Sendable {
        public let postLocation: PostCoordinates
    }

    public let postContent: String
    public let postVisibility: PostVisibility
    let postCW: Bool?
    let postCWText: String?
    let postAttachments: [NewPostAttachment]
    let postGenerator: PostGenerator
    public let postAttributes: Attributes?

    init(content: String, visibility: PostVisibility, attachments: [NewPostAttachment],
         generator: PostGenerator, location: PostCoordinates? = nil, warning: PostWarning = .init()) throws {
        let hasText = !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard !attachments.isEmpty, hasText || content.isEmpty else {
            throw OpenBookError.message(L10n.text("composer.missingAttachment"))
        }
        postContent = content
        postVisibility = visibility
        postCW = warning.enabled ? true : nil
        postCWText = try warning.validatedReason()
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
        L10n.text("composer.uncertain")
    }
}

/// One instance per submission so late delegate callbacks cannot affect a retry.
@MainActor @Observable
public final class PostUploadProgress {
    /// nil while preparing, 100 while waiting for server confirmation.
    public private(set) var percent: Int?

    func record(sent: Int64, total: Int64) {
        guard total > 0, sent >= 0 else { return }
        let value = sent >= total ? 100 : min(99, Int(Double(sent) * 100 / Double(total)))
        if value > (percent ?? -1) { percent = value }
    }
}

@MainActor @Observable
public final class PostComposer {
    public private(set) var attachments: [DraftAttachment]
    public private(set) var selectedIndex = 0
    public var selected: DraftAttachment { attachments[selectedIndex] }
    public private(set) var uploadProgress: PostUploadProgress?
    public var content = ""
    public var visibility: PostVisibility = .public
    public var location: PostCoordinates?
    public var warning = PostWarning()
    public private(set) var isSubmitting = false
    public private(set) var uncertain = false
    public private(set) var errorMessage: String?
    public private(set) var publication: PostCreation?
    private let api: APIClient
    private let generator: PostGenerator

    public init(file: DraftMediaFile, api: APIClient, generator: PostGenerator) {
        self.generator = generator
        attachments = [DraftAttachment(file: file)]
        self.api = api
    }

    private var editable: Bool { !isSubmitting && !uncertain && publication == nil }

    public var firstInvalidAltIndex: Int? {
        attachments.firstIndex { $0.altText.unicodeScalars.count > 1000 }
    }

    public var canSubmit: Bool { editable && firstInvalidAltIndex == nil && warning.isValid }

    public func select(_ index: Int) {
        guard editable, attachments.indices.contains(index) else { return }
        selectedIndex = index
    }

    public func append(_ files: [DraftMediaFile]) {
        guard editable, !files.isEmpty else { return }
        var ids = Set(attachments.map(\.id))
        guard files.allSatisfy({ ids.insert($0.id).inserted }) else { return }
        let first = attachments.count
        attachments.append(contentsOf: files.map { DraftAttachment(file: $0) })
        selectedIndex = first
        errorMessage = nil
    }

    public func setAltText(_ value: String, for id: UUID) {
        guard editable, let index = attachments.firstIndex(where: { $0.id == id }) else { return }
        attachments[index].altText = value
    }

    public func moveSelected(by offset: Int) {
        guard editable, offset == -1 || offset == 1, attachments.indices.contains(selectedIndex + offset) else { return }
        attachments.swapAt(selectedIndex, selectedIndex + offset)
        selectedIndex += offset
    }

    public func remove(id: UUID) {
        guard editable, attachments.count > 1,
              let index = attachments.firstIndex(where: { $0.id == id }) else { return }
        if index < selectedIndex { selectedIndex -= 1 }
        else { selectedIndex = min(selectedIndex, attachments.count - 2) }
        attachments.remove(at: index)
        errorMessage = nil
    }

    func makePost() throws -> NewPost {
        let metadata = try attachments.enumerated().map { index, item in
            try NewPostAttachment(filePart: "attachment\(index + 1)", altText: item.altText.isEmpty ? nil : item.altText)
        }
        let empty = content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return try NewPost(content: empty ? "" : content, visibility: visibility, attachments: metadata,
                           generator: generator, location: location, warning: warning)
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
            errorMessage = L10n.text("video.failed")
        }
    }

    public func submit(credentials: () async throws -> Credentials) async {
        guard canSubmit else { return }
        errorMessage = nil
        isSubmitting = true
        let progress = PostUploadProgress()
        uploadProgress = progress
        defer { isSubmitting = false; uploadProgress = nil }
        do {
            let draft = try makePost()
            let auth = try await credentials()
            try Task.checkCancellation()
            publication = try await api.createPost(draft, files: attachments, credentials: auth, progress: progress)
        } catch {
            uncertain = error is UnconfirmedPublication
            errorMessage = !uncertain && Task.isCancelled ? nil : error.localizedDescription
        }
    }
}
