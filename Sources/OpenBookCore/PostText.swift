import Foundation

public struct PostMention: Hashable, Sendable {
    public let username: String
    public let domain: String
    public var handle: String { "@\(username)@\(domain)" }

    func matches(_ profile: PersonReference) -> Bool {
        username.lowercased() == profile.personUsername.lowercased() &&
            domain.lowercased() == profile.personDomain.lowercased()
    }
}

public struct PostHashtag: Hashable, Sendable {
    static let namePattern = #"[\p{L}\p{N}_]{1,100}"#
    private static let canonicalName = try! NSRegularExpression(pattern: "\\A\(namePattern)\\z")

    public let name: String
    public var title: String { "#\(name)" }

    public init?(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed).lowercased()
        guard Self.canonicalName.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil else { return nil }
        self.name = name
    }
}

/// Inline Markdown for the shared caption, with the sibling client's social-link rules.
public struct PostText: Sendable {
    public enum Destination: Hashable, Sendable {
        case mention(PostMention)
        case hashtag(PostHashtag)
    }
    public let text: AttributedString
    public let destinations: [URL: Destination]

    /// In feed captions, only mentions and hashtags have their own tap destination.
    public var previewText: AttributedString {
        var preview = text
        for (link, range) in text.runs[\.link] {
            if let link, destinations[link] == nil { preview[range].link = nil }
        }
        return preview
    }

    private static let navigationPattern: NSRegularExpression = {
        let beforeMention = #"(?<![\p{L}\p{M}\p{N}_@/+.-])"#
        let username = #"[\p{L}\p{N}_][\p{L}\p{M}\p{N}_.-]*"#
        let domainLabel = #"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?"#
        let afterMention = #"(?![\p{L}\p{M}\p{N}_@/-]|\.+[\p{L}\p{M}\p{N}_@-]|:[0-9])"#
        let mention = beforeMention + "@(?<username>\(username))@(?<domain>\(domainLabel)(?:\\.\(domainLabel))*)" + afterMention
        let beforeTag = #"(?<![\p{L}\p{M}\p{N}_/#&;])"#
        let afterTag = #"(?![\p{L}\p{M}\p{N}_])"#
        let hashtag = beforeTag + "#(?<tag>\(PostHashtag.namePattern))" + afterTag
        return try! NSRegularExpression(pattern: mention + "|" + hashtag)
    }()
    private static let linkDetector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    public init(_ source: String, baseURL: URL? = nil) {
        var text = MarkdownText.parse(source, baseURL: baseURL)
        // Markdown may turn the tail of a federated handle into an email.
        for run in Array(text.runs) where run.link?.scheme?.lowercased() == "mailto" {
            if run.range.lowerBound != text.startIndex,
               text.characters[text.characters.index(before: run.range.lowerBound)] == "@" {
                text[run.range].link = nil
            }
        }
        let plain = String(text.characters)
        let webLinks = Self.linkDetector.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)).compactMap { match -> NSRange? in
            guard let scheme = match.url?.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
            return match.range
        }
        var destinations: [URL: Destination] = [:]
        Self.addNavigationLinks(to: &text, destinations: &destinations, excluding: webLinks)
        text.imageURL = nil
        self.text = text
        self.destinations = destinations
    }

    private static func addNavigationLinks(to text: inout AttributedString, destinations: inout [URL: Destination],
                                           excluding excludedRanges: [NSRange] = []) {
        let plain = String(text.characters)
        for match in navigationPattern.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) {
            guard !excludedRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }),
                  let sourceRange = Range(match.range, in: plain),
                  let range = Range(sourceRange, in: text),
                  let destination = destination(for: match, in: plain),
                  canLink(destination, in: range, of: text),
                  let link = URL(string: "imago-link:\(destinations.count)") else { continue }
            destinations[link] = destination
            text[range].link = link
        }
    }

    private static func destination(for match: NSTextCheckingResult, in plain: String) -> Destination? {
        if let tagRange = Range(match.range(withName: "tag"), in: plain), let tag = PostHashtag(String(plain[tagRange])) {
            return .hashtag(tag)
        }
        guard let username = Range(match.range(withName: "username"), in: plain),
              let domain = Range(match.range(withName: "domain"), in: plain) else { return nil }
        return .mention(PostMention(username: String(plain[username]), domain: String(plain[domain])))
    }

    private static func canLink(_ destination: Destination, in range: Range<AttributedString.Index>, of text: AttributedString) -> Bool {
        let runs = text[range].runs
        guard !runs.contains(where: { $0.imageURL != nil || $0.inlinePresentationIntent?.contains(.code) == true }) else { return false }
        guard runs.contains(where: { $0.link != nil }) else { return true }
        // Imported hashtag links may have a pure #tag label. Keep longer labels and media links as authored.
        guard case .hashtag = destination else { return false }
        return text.runs[\.link].contains { link, linkedRange in
            linkedRange == range && ["http", "https"].contains(link?.scheme?.lowercased() ?? "")
        }
    }
}
