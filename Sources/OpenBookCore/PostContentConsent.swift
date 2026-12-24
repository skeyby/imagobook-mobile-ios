import Foundation

/// Consent belongs to the protected representation, not just the post ID.
public struct PostContentConsent: Equatable, Sendable {
    public let postID: String
    public let requiresConsent: Bool
    public let warning: String?
    public let attachments: [Media]?
    public let text: String

    private let location: String?
    private let generator: String?
    private indirect enum Embedded: Equatable, Sendable {
        case quote(PostContentConsent)
    }
    private let quote: Embedded?

    public init(post: Post) {
        postID = post.id.lowercased()
        requiresConsent = post.postCW
        warning = post.postCWText
        attachments = post.postAttachments
        text = post.postContent
        location = post.postAttributes.postLocation?.label
        generator = post.postGenerator?.label
        quote = post.quotedPost.map { .quote(PostContentConsent(post: $0)) }
    }
}
