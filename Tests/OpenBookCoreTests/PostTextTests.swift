import Foundation
import Testing
@testable import OpenBookCore

@Suite struct PostTextTests {
    @Test func highlightsFullHandlesAndTagsKeepingStylesAndPunctuation() throws {
        let document = PostText("👋 (**@Élea_2**@Social.Example), #Fotografía_2 e [#Remote](https://social.example/tags/remote).\nSeconda riga.")
        #expect(String(document.text.characters) == "👋 (@Élea_2@Social.Example), #Fotografía_2 e #Remote.\nSeconda riga.")
        let mention = PostText.Destination.mention(PostMention(username: "Élea_2", domain: "Social.Example"))
        #expect(Set(document.destinations.values) == [mention, .hashtag(try #require(PostHashtag("fotografía_2"))), .hashtag(try #require(PostHashtag("remote")))])
        let emphasis = try #require(document.text.runs.first { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
        #expect(emphasis.link.flatMap { document.destinations[$0] } == mention)
    }

    @Test func literalCodeImagesURLsEmailAndExistingLinksAreNotSocialLinks() {
        let document = PostText("""
        `@code@example.org #codice` [@linked@example.org](https://example.org/profile)
        ![#foto @image@example.org](https://example.org/photo.png) [Leggi #articolo](https://example.org/article)
        https://example.org/@path@example.net https://example.org/doc#fragment
        alex@example.org @short x@not@example.org @double@example..org @extra@example.org@tail @port@example.org:8080
        x#interno ##doppio /#percorso [falso](imago-link:0) @valid@example.org #visibile

        ```text
        @block@example.org #blocco
        ```
        """)
        #expect(Set(document.destinations.values) == [.mention(PostMention(username: "valid", domain: "example.org")), .hashtag(PostHashtag("visibile")!)])
        #expect(document.text.runs.allSatisfy { $0.imageURL == nil })
        #expect(document.text.runs.contains { $0.link?.absoluteString == "mailto:alex@example.org" })
        #expect(!document.text.runs.contains { String(document.text[$0.range].characters) == "falso" && $0.link != nil })
    }

    @Test func profileAndCommentLinksKeepTheirOwnBaseURL() throws {
        for path in ["people/alex", "comments/42"] {
            let base = try #require(URL(string: "https://example.org/\(path)/"))
            let document = PostText("📷 [Album](photos)\n#Città di @alex@example.org · `#privato`", baseURL: base)
            #expect(Set(document.destinations.values) == [
                .hashtag(try #require(PostHashtag("città"))),
                .mention(PostMention(username: "alex", domain: "example.org"))
            ])
            let album = document.text.runs.first { String(document.text[$0.range].characters) == "Album" }
            #expect(album?.link == base.appendingPathComponent("photos"))
        }
    }

    @Test func normalizationBoundsAndExternalLinkSafety() throws {
        #expect(PostHashtag(" #FOTOGRAFÍA_2 ")?.name == "fotografía_2")
        for invalid in ["", "../posts", "x/y", "x?limit=1", String(repeating: "a", count: 101)] { #expect(PostHashtag(invalid) == nil) }
        let document = PostText("[ok](/about) [bad](javascript:alert) [credentials](https://u:p@example.org) #tag", baseURL: URL(string: "https://example.org/post"))
        #expect(document.text.runs.compactMap(\.link).filter { document.destinations[$0] == nil }.map(\.absoluteString) == ["https://example.org/about"])
        #expect(!MarkdownText.allows(URL(string: "imago-link:0")!))
    }
}
