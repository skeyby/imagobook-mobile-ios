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
        let parsed = (try? AttributedString(markdown: source, options: .init(
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        ), baseURL: baseURL)) ?? AttributedString(source)
        // CommonMark can discard an entire HTML-like block. Keep it as literal text.
        guard !parsed.characters.isEmpty else { return AttributedString(source) }
        var text = formattedBlocks(parsed)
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

    // Keep a single attributed value for caption truncation, selection and social links.
    private static func formattedBlocks(_ parsed: AttributedString) -> AttributedString {
        var result = AttributedString()
        var seenItems = Set<Int>()
        var previousList = false
        for (intent, range) in parsed.runs[\.presentationIntent] {
            let components = intent?.components ?? []
            var block = AttributedString(parsed[range])
            block.presentationIntent = nil
            let depth = components.filter {
                switch $0.kind { case .orderedList, .unorderedList: true; default: false }
            }.count
            if !result.characters.isEmpty {
                result.append(AttributedString(previousList && depth > 0 ? "\n" : "\n\n"))
            }
            previousList = depth > 0
            if components.contains(where: { $0.kind == .blockQuote }) {
                result.append(AttributedString("│ "))
            }
            if let index = components.firstIndex(where: {
                if case .listItem = $0.kind { return true }
                return false
            }), case .listItem(let ordinal) = components[index].kind,
               seenItems.insert(components[index].identity).inserted {
                let ordered = components.dropFirst(index + 1).first?.kind == .orderedList
                let prefix = String(repeating: "  ", count: max(0, depth - 1))
                result.append(AttributedString(prefix + (ordered ? "\(ordinal). " : "• ")))
            }
            for run in Array(block.runs).reversed() where run.inlinePresentationIntent?.contains(.softBreak) == true {
                block.replaceSubrange(run.range, with: AttributedString("\n"))
            }
            switch components.first?.kind {
            case .header:
                for run in Array(block.runs) {
                    block[run.range].inlinePresentationIntent = (run.inlinePresentationIntent ?? []).union(.stronglyEmphasized)
                }
            case .codeBlock:
                block.inlinePresentationIntent = .code
            case .thematicBreak:
                block = AttributedString("———")
            default: break
            }
            result.append(block)
        }
        return result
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
