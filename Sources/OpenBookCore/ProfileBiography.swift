import Foundation

/// Native inline Markdown keeps biography line breaks and literal code. Images
/// stay explicit alt-text links; parsing never starts downloads.
public struct ProfileBiography: Sendable {
    public let text: AttributedString

    public init(_ source: String, baseURL: URL? = nil) {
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
        text.imageURL = nil
        self.text = text
    }

    public static func allows(_ url: URL) -> Bool {
        ["http", "https", "mailto", "tel"].contains(url.scheme?.lowercased() ?? "")
    }
}
