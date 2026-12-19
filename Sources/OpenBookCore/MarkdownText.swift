import Foundation

/// Shared native Markdown for biographies and captions, preserving line breaks and literal code. Images
/// stay explicit alt-text links; parsing never starts downloads.
public struct MarkdownText: Sendable {
    public let text: AttributedString

    public init(_ source: String, baseURL: URL? = nil) {
        var text = Self.parse(source, baseURL: baseURL)
        text.imageURL = nil
        self.text = text
    }

    // Keep image markers until social-link detection can exclude their alt text.
    static func parse(_ source: String, baseURL: URL?) -> AttributedString {
        var text = (try? AttributedString(markdown: source, options: .init(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        ), baseURL: baseURL)) ?? AttributedString(source)
        for run in Array(text.runs) {
            if let link = run.link {
                let destination = link.absoluteURL
                text[run.range].link = Self.allows(destination) ? destination : nil
            }
            if let image = run.imageURL, Self.allows(image), text[run.range].link == nil {
                text[run.range].link = image.absoluteURL
            }
        }
        return text
    }

    public static func allows(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        switch scheme {
        case "https", "http": return url.host?.isEmpty == false && url.user == nil && url.password == nil
        case "mailto", "tel": return URLComponents(url: url, resolvingAgainstBaseURL: false)?.path.isEmpty == false
        default: return false
        }
    }
}
