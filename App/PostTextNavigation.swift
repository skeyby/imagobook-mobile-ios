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
    let account: AccountNavigation
    let onOpenPost: (Post, Int, PostContentConsent?) -> Void
    @EnvironmentObject private var store: AppStore
    @State private var feed: PhotoFeed
    @State private var confirmUnfollow = false

    private var state: HashtagFollows.State? { store.hashtagFollows.states[tag] }
    private var busy: Bool { store.hashtagFollows.busy.contains(tag) }

    init(tag: PostHashtag, api: APIClient, account: AccountNavigation,
         onOpenPost: @escaping (Post, Int, PostContentConsent?) -> Void) {
        self.tag = tag
        self.account = account
        self.onOpenPost = onOpenPost
        _feed = State(initialValue: PhotoFeed(source: .hashtag(tag), api: api))
    }

    var body: some View {
        PhotoPostList(feed: feed, emptyTitle: L10n.text("tags.noMedia", tag.title),
                      onOpenProfile: account.openAuthor, onOpenPost: onOpenPost) {
            VStack(spacing: 12) {
                ProfileActionRow(shareTarget: .hashtag(tag), shareLabel: L10n.text("tags.share"), shareID: "hashtag-share") {
                    followButton
                } portrait: { diameter in
                    Image(systemName: "number")
                        .font(.system(size: 44, weight: .medium))
                        .modifier(FeedCircleFrame(diameter: diameter))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.primary)
                if state == .unavailable {
                    Text(L10n.text("tags.noFollow"))
                } else if case .failed(let message) = state {
                    Text(message)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .accountRefresh(account, isLoading: feed.isLoading || busy, action: refresh)
        .task(id: tag) { await loadFollow() }
        .navigationTitle(tag.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
    }

    private func loadFollow() async {
        await store.hashtagFollows.perform(.load, tag: tag, credentials: store.authorizedCredentials)
    }

    private func refresh() async {
        let session = store.sessionRevision
        await loadFollow()
        guard session == store.sessionRevision, !Task.isCancelled else { return }
        await store.loadPhotos(feed, reset: true)
    }

    private var appearance: (symbol: String, label: String) {
        switch state {
        case .following: ("checkmark", L10n.text("tags.unfollow", tag.title))
        case .notFollowing: ("plus", L10n.text("tags.follow", tag.title))
        case .unavailable: ("plus", L10n.text("follow.unavailable"))
        case .failed, nil: ("arrow.clockwise", L10n.text("tags.refreshFollow", tag.title))
        }
    }

    private var followButton: some View {
        Button {
            switch state {
            case .following: confirmUnfollow = true
            case .notFollowing: update(.request)
            case .failed, nil: update(.load)
            case .unavailable: break
            }
        } label: {
            if busy { ProgressView().controlSize(.small) }
            else {
                Image(systemName: appearance.symbol)
                    .font(.system(size: 21, weight: .medium))
                    .opacity(state == .unavailable ? 0.4 : 1)
            }
        }
        .buttonStyle(FeedCircleButtonStyle.profile)
        .disabled(busy || state == .unavailable)
        .accessibilityLabel(busy ? L10n.text("follow.updating") : appearance.label)
        .accessibilityIdentifier("hashtag-follow")
        .help(appearance.label)
        .alert(L10n.text("tags.confirmStop", tag.title), isPresented: $confirmUnfollow) {
            Button(L10n.text("follow.stop"), role: .destructive) { update(.unfollow) }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        }
    }

    private func update(_ action: FollowAction) {
        let session = store.sessionRevision
        Task {
            guard session == store.sessionRevision else { return }
            await store.hashtagFollows.perform(action, tag: tag, credentials: store.authorizedCredentials)
        }
    }
}
