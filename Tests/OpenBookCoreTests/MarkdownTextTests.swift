import Foundation
import Testing
@testable import OpenBookCore

@Suite struct MarkdownTextTests {
    @Test func preservesLineBreaksStylesAndLiteralCode() {
        let bio = MarkdownText("Prima **riga**\nSeconda `:emoji: <test>`\n:unknown:")
        #expect(String(bio.text.characters) == "Prima riga\nSeconda :emoji: <test>\n:unknown:")
        #expect(bio.text.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
        #expect(bio.text.runs.contains { $0.inlinePresentationIntent?.contains(.code) == true })
    }

    @Test func imagesRemainLinkedAltTextAndUnsafeLinksAreRemoved() {
        let bio = MarkdownText("![Paesaggio](https://media.example/photo.jpg) [X](javascript:alert(1)) [Sito](/about)", baseURL: URL(string: "https://example.org/user/alex"))
        #expect(String(bio.text.characters) == "Paesaggio X Sito")
        #expect(bio.text.runs.allSatisfy { $0.imageURL == nil })
        let links = bio.text.runs.compactMap(\.link)
        #expect(links.contains(URL(string: "https://media.example/photo.jpg")!))
        #expect(links.contains(URL(string: "https://example.org/about")!))
        #expect(links.allSatisfy(MarkdownText.allows))
    }

    @Test func acceptsOnlyExternalSafeSchemes() {
        for value in ["https://example.org", "http://example.org", "mailto:alex@example.org", "tel:+358123"] {
            #expect(MarkdownText.allows(URL(string: value)!))
        }
        for value in ["javascript:alert(1)", "data:text/html,test", "file:///private/tmp/file", "https://u:p@example.org", "mailto:", "tel:", OAuth.redirectURI] {
            #expect(!MarkdownText.allows(URL(string: value)!))
        }
    }
}
