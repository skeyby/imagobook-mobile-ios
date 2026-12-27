import Foundation

public struct Post: Decodable, Identifiable, Sendable {
    public var id: String { postId }
    public let postId: String
    public let postUri: URL
    public let postAuthor: PersonReference
    public let postName: String?
    public let postContent: String
    public let postCW: Bool
    public let postCWText: String?
    public let postLanguage: String?
    public let postVisibility: String
    public let postPublishedAt: String
    public fileprivate(set) var postTimelineAt: String?
    public fileprivate(set) var postAnnounce: Announce?
    public let postEditedAt: String?
    public let postSourceUri: String?
    public let postGenerator: Generator?

    /// Self-reported, never a verified identity. REST versions are write-only.
    public struct Generator: Decodable, Sendable {
        public let name: String?
        public let platform: String?

        private enum CodingKeys: CodingKey { case name, platform }

        public init(from decoder: Decoder) throws {
            let fields = try? decoder.container(keyedBy: CodingKeys.self)
            func field(_ key: CodingKeys, limit: Int) -> String? {
                guard let value = try? fields?.decode(String.self, forKey: key) else { return nil }
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                return (1...limit).contains(trimmed.unicodeScalars.count) ? trimmed : nil
            }
            name = field(.name, limit: 64)
            platform = field(.platform, limit: 32)
        }

        public var label: String? {
            guard let name else { return nil }
            return platform.map { "\(name) (\($0))" } ?? name
        }
    }

    public var publishedDate: Date? {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return parser.date(from: postPublishedAt) ?? ISO8601DateFormatter().date(from: postPublishedAt)
    }

    private let postQuotedPost: Quote?

    public var quotedPost: Post? {
        guard let original = postQuotedPost?.original,
              ["public", "unlisted"].contains(original.postVisibility),
              UUID(uuidString: original.id) != nil,
              original.id.lowercased() != id.lowercased() else { return nil }
        return original
    }

    /// The card opens a new detail. Never expose a protected excerpt or media URL to its view.
    public enum QuotePreview: Sendable {
        case warning(String)
        case content(PersonReference, AttributedString, URL?, isVideo: Bool)
    }

    public var quotePreview: QuotePreview {
        if postCW {
            let warning = postCWText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return .warning(warning.isEmpty ? L10n.text("warning.title") : warning)
        }
        var excerpt = MarkdownText(postContent, baseURL: postUri).text
        excerpt.link = nil
        let first = visualMedia.first
        let video = first?.isVideo == true
        return .content(postAuthor, excerpt, video ? first?.imagePreviewURL : first?.photoURL, isVideo: video)
    }

    // Only the immediate original is embedded. A malformed quote must not drop its parent.
    private final class Quote: Decodable, Sendable {
        let original: Post?

        init(from decoder: Decoder) throws {
            if decoder.codingPath.dropLast().contains(where: { $0.stringValue == "postQuotedPost" }) {
                original = nil
            } else {
                original = try? Post(from: decoder)
            }
        }
    }

    public let postCustomEmojis: [String: URL]?
    public let postAttachments: [Media]?
    public let postAttributes: Attributes
    public let postCounters: Counters
    public let postMyInteractions: Interactions

    public struct Announce: Decodable, Sendable {
        public let announceAuthor: PersonReference
        public let announcePublishedAt: String
    }
    public struct Attributes: Decodable, Sendable {
        public let postLocation: Location?
    }
    public struct Counters: Decodable, Sendable {
        public let postLikesCount: Int
        public let postCommentsCount: Int
        public let postAnnouncesCount: Int
    }
    public struct Interactions: Decodable, Sendable {
        public let postLiked: Bool
        public let postAnnounced: Bool
        public let postDirectAnnounced: Bool
        public let postBookmarked: Bool?
    }
}

public struct Media: Decodable, Identifiable, Equatable, Sendable {
    public var id: String { mediaId }
    public let mediaId: String
    public let mediaUrl: URL
    public let mediaPreviewUrl: URL
    public let mediaMimeType: String
    public let mediaWidth: Int?
    public let mediaHeight: Int?
    public let mediaAltText: String?
    public let mediaExif: MediaExif?
}

/// Publisher-supplied display strings. Ignore malformed optional fields independently.
public struct MediaExif: Decodable, Equatable, Sendable {
    public let camera: String?
    public let lens: String?
    public let settings: String?
    public let additional: String?
    public var isEmpty: Bool { camera == nil && lens == nil && settings == nil && additional == nil }

    private enum Field: String, CodingKey {
        case make, model, lensMake, lensModel, focalLength, focalLengthIn35mmFilm
        case fNumber, exposureTime, iso, exposureBiasValue, flash
    }

    public init(from decoder: Decoder) throws {
        let fields = try? decoder.container(keyedBy: Field.self)
        func value(_ key: Field) -> String? {
            guard let raw = try? fields?.decode(String.self, forKey: key) else { return nil }
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...128).contains(text.unicodeScalars.count),
                  text.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
            return text
        }
        func equipment(_ make: String?, _ model: String?) -> String? {
            guard let make else { return model }
            guard let model else { return make }
            return model.lowercased().hasPrefix(make.lowercased()) ? model : "\(make) \(model)"
        }
        func withUnit(_ key: Field, _ unit: String) -> String? {
            guard let text = value(key) else { return nil }
            let fraction = key == .exposureTime && text.wholeMatch(of: /[0-9]+\/[0-9]+/) != nil
            return Double(text) != nil || fraction ? "\(text) \(unit)" : text
        }
        func joined(_ values: String?...) -> String? {
            let text = values.compactMap { $0 }.joined(separator: " · ")
            return text.isEmpty ? nil : text
        }

        camera = equipment(value(.make), value(.model))
        lens = equipment(value(.lensMake), value(.lensModel))
        let aperture = value(.fNumber).map { Double($0) == nil ? $0 : "f/\($0)" }
        let iso = value(.iso).map { $0.uppercased().hasPrefix("ISO") ? $0 : "ISO \($0)" }
        settings = joined(withUnit(.focalLength, "mm"), aperture, withUnit(.exposureTime, "s"), iso)
        let equivalent = withUnit(.focalLengthIn35mmFilm, "mm").map { L10n.text("exif.equivalent", $0) }
        let flash = value(.flash).map { text in
            guard let bits = UInt(text) else { return L10n.text("exif.flash", text) }
            return bits & 1 == 1 ? L10n.text("exif.fired") : L10n.text("exif.notFired")
        }
        additional = joined(equivalent, withUnit(.exposureBiasValue, "EV"), flash)
    }
}

public struct Location: Decodable, Sendable {
    public var label: String? {
        var parts: [String] = []
        for field in [locationName, locationRegion, locationCountryName] {
            guard let value = field?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty, !parts.contains(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) else { continue }
            parts.append(value)
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    public let locationName: String?
    public let locationRegion: String?
    public let locationCountryCode: String?
    public let locationCountryName: String?
    public let locationLatitude: Double?
    public let locationLongitude: Double?
}

public struct PostsPage: Sendable {
    public let posts: [Post]
    public let nextPage: URL?
    public init(posts: [Post], nextPage: URL?) {
        self.posts = posts
        self.nextPage = nextPage
    }
}

/// Keeps server ordering, without rebuilding the engine-specific pagination boundary.
public struct PostTimeline: Sendable {
    private enum Continuation: Hashable, Sendable {
        case cursor(String, String?)
        case link(URL)

        init(_ url: URL) {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let after = query.first(where: { $0.name == "after" })?.value {
                self = .cursor(after.lowercased(), query.first(where: { $0.name == "afterAt" })?.value)
            } else {
                self = .link(url)
            }
        }
    }

    public private(set) var posts: [Post] = []
    public private(set) var nextPage: URL?
    public private(set) var hasLoaded = false
    public var hasNext: Bool { nextPage != nil }
    private var seenPages: Set<Continuation> = []

    public init() { }

    public mutating func apply(_ page: PostsPage, replacing: Bool) {
        if replacing { posts = []; seenPages = [] }
        var seen = Set(posts.map(\.id))
        posts.append(contentsOf: page.posts.filter { seen.insert($0.id).inserted })
        if !page.posts.isEmpty, let next = page.nextPage, seenPages.insert(Continuation(next)).inserted {
            nextPage = next
        } else { nextPage = nil }
        hasLoaded = true
    }

    mutating func reconcile(id: String, detail: Post?) {
        guard let index = posts.firstIndex(where: { $0.id.lowercased() == id.lowercased() }) else { return }
        guard var fresh = detail else {
            posts.remove(at: index)
            return
        }
        // The canonical detail has no information about this feed's boost or position.
        fresh.postTimelineAt = posts[index].postTimelineAt
        fresh.postAnnounce = posts[index].postAnnounce
        posts[index] = fresh
    }

    public mutating func clear() { self = PostTimeline() }
}
