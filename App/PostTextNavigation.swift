import OpenBookCore
import SwiftUI

private struct OpenPostTextKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable (PostText.Destination) -> Void = { _ in }
}

extension EnvironmentValues {
    var openPostText: @MainActor @Sendable (PostText.Destination) -> Void {
        get { self[OpenPostTextKey.self] }
        set { self[OpenPostTextKey.self] = newValue }
    }
}

extension PostText {
    @MainActor
    func openLink(_ url: URL, allowExternal: Bool, navigate: (Destination) -> Void) -> OpenURLAction.Result {
        if let destination = destinations[url] {
            navigate(destination)
            return .handled
        }
        return allowExternal && MarkdownText.allows(url) ? .systemAction(url) : .discarded
    }
}

struct SocialText: View {
    let source: String
    let baseURL: URL?
    @Environment(\.openPostText) private var openPostText

    var body: some View {
        let document = PostText(source, baseURL: baseURL)
        Text(document.text)
            .environment(\.openURL, OpenURLAction { url in
                document.openLink(url, allowExternal: true, navigate: openPostText)
            })
    }
}

struct HashtagPostView: View {
    let tag: PostHashtag
    let onOpenProfile: (PersonReference) -> Void
    let onOpenPost: (Post, Int, PostContentConsent?) -> Void
    @State private var feed: PhotoFeed

    init(tag: PostHashtag, api: APIClient, onOpenProfile: @escaping (PersonReference) -> Void,
         onOpenPost: @escaping (Post, Int, PostContentConsent?) -> Void) {
        self.tag = tag
        self.onOpenProfile = onOpenProfile
        self.onOpenPost = onOpenPost
        _feed = State(initialValue: PhotoFeed(source: .hashtag(tag), api: api))
    }

    var body: some View {
        PhotoPostList(feed: feed, emptyTitle: "Nessuna foto o video per \(tag.title)",
                      onOpenProfile: onOpenProfile, onOpenPost: onOpenPost) {
            VStack(spacing: 12) {
                ProfileActionRow(shareItem: tag.title, shareLabel: "Condividi hashtag", shareID: "hashtag-share") {
                    Button(action: {}) {
                        Image(systemName: "plus")
                            .font(.system(size: 21, weight: .medium))
                            .opacity(0.4)
                    }
                    .buttonStyle(FeedCircleButtonStyle.profile)
                    .disabled(true)
                    .accessibilityLabel("Segui \(tag.title)")
                    .accessibilityIdentifier("hashtag-follow")
                } portrait: { _ in
                    Image(systemName: "number")
                        .font(.system(size: 44, weight: .medium))
                        .accessibilityHidden(true)
                }
                Text("OpenBook non supporta ancora il follow degli hashtag.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(tag.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
    }
}
