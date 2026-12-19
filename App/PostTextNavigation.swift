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
            Text("Foto e video già noti a questa istanza.")
                .font(.caption).foregroundStyle(.secondary).padding(12)
        }
        .navigationTitle(tag.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
    }
}
