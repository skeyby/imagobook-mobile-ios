import OpenBookCore
import SwiftUI

/// Home and profiles use the same scrolling container, rows and reaction state.
struct PhotoPostList<Header: View>: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.pixelLength) private var pixelLength
    let feed: PhotoFeed
    let emptyTitle: String
    let onOpenProfile: (PersonReference) -> Void
    let refreshHeader: (() async -> Void)?
    let onScrollOffsetChange: ((CGFloat) -> Void)?
    @Namespace private var scrollSpace
    @State private var viewportHeight: CGFloat = 0
    @State private var videoViewport: CGRect = .zero
    @State private var isFeedActive = false
    private let header: () -> Header

    init(feed: PhotoFeed, emptyTitle: String, onOpenProfile: @escaping (PersonReference) -> Void,
         refreshHeader: (() async -> Void)? = nil, onScrollOffsetChange: ((CGFloat) -> Void)? = nil,
         @ViewBuilder header: @escaping () -> Header) {
        self.feed = feed
        self.emptyTitle = emptyTitle
        self.onOpenProfile = onOpenProfile
        self.refreshHeader = refreshHeader
        self.onScrollOffsetChange = onScrollOffsetChange
        self.header = header
    }

    var body: some View {
        let posts = feed.posts
        let space = scrollSpace
        let viewport = viewportHeight
        ScrollView {
            LazyVStack(spacing: 3 * pixelLength) {
                header()
                ForEach(posts) { post in
                    PhotoPostView(post: post, onOpenProfile: onOpenProfile)
                        .task(id: feed.timeline.nextPage) {
                            guard post.id == posts.last?.id else { return }
                            await store.loadPhotos(feed, reset: false)
                        }
                }
                if let error = feed.errorMessage {
                    VStack(spacing: 12) {
                        Text(error).foregroundStyle(.secondary)
                        Button(feed.needsRestart ? "Ricarica dall’inizio" : "Riprova") {
                            Task { await store.retryPhotos(feed) }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(24)
                } else if feed.timeline.hasLoaded && posts.isEmpty && !feed.isLoading {
                    ContentUnavailableView(emptyTitle, systemImage: "photo", description: Text("I post con immagini o video appariranno qui."))
                        .padding(.vertical, 40)
                }
                if feed.isLoading { ProgressView("Caricamento…").padding(24) }
            }
            .frame(maxWidth: .infinity)
            .environment(\.videoFeedViewport, videoViewport)
            .environment(\.videoFeedIsActive, isFeedActive)
            .onGeometryChange(for: CGFloat.self) { geometry in
                // Clamp rubber banding at both ends so a bounce does not look
                // like a deliberate change of scrolling direction.
                min(max(0, -geometry.frame(in: .named(space)).minY),
                    max(0, geometry.size.height - viewport))
            } action: { onScrollOffsetChange?($0) }
        }
        .coordinateSpace(name: scrollSpace)
        .onGeometryChange(for: CGRect.self) { geometry in
            var frame = geometry.frame(in: .global)
            frame.origin.y += geometry.safeAreaInsets.top
            frame.size.height -= geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
            return frame
        } action: { videoViewport = $0 }
        .onAppear { isFeedActive = true }
        .onDisappear { isFeedActive = false }
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.height - geometry.safeAreaInsets.top - geometry.safeAreaInsets.bottom
        } action: { viewportHeight = $0 }
        .background(colorScheme == .dark ? Color.black : Color.white)
        .refreshable {
            if let refreshHeader { await refreshHeader() }
            await store.loadPhotos(feed, reset: true)
        }
        .task {
            if !feed.timeline.hasLoaded { await store.loadPhotos(feed, reset: true) }
        }
    }
}

private struct PhotoPostView: View {
    /// Consent applies to the warning and attachments actually shown, not every
    /// future revision of a post that happens to keep the same identifier.
    private struct RevealedContent: Equatable {
        let warning: String?
        let attachments: [Media]?
    }

    let post: Post
    let onOpenProfile: (PersonReference) -> Void
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.pixelLength) private var pixelLength
    @State private var revealedContent: RevealedContent?
    @State private var likeError: String?

    var body: some View {
        let frame = RoundedRectangle(cornerRadius: 4)
        let content = RevealedContent(warning: post.postCWText, attachments: post.postAttachments)
        VStack(alignment: .leading, spacing: 0) {
            if post.postCW && revealedContent != content {
                PhotoContentWarningView(photo: post.visualMedia.first, warning: post.postCWText) {
                    revealedContent = content
                }
                .id(post.visualMedia.first?.mediaPreviewUrl)
            } else {
                PhotoCarouselView(photos: post.visualMedia, author: post.postAuthor,
                                  isLiked: store.likes.state(for: post).liked,
                                  isLikePending: store.likes.pending.contains(post.id),
                                  onToggleLike: toggleLike,
                                  onOpenAuthor: { onOpenProfile(post.postAuthor) })
            }
        }
        .background(.primary.opacity(colorScheme == .dark ? 0.055 : 0.032), in: frame)
        .clipShape(frame)
        .overlay {
            frame.strokeBorder(.primary.opacity(colorScheme == .dark ? 0.05 : 0.035), lineWidth: pixelLength)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Post di \(post.postAuthor.personName)")
        .alert("Mi piace", isPresented: Binding(get: { likeError != nil }, set: { if !$0 { likeError = nil } })) {
            Button("Ricarica stato") { updateLike(refreshOnly: true) }
            Button("Chiudi", role: .cancel) { likeError = nil }
        } message: { Text(likeError ?? "") }
    }

    private func toggleLike() {
        updateLike(refreshOnly: store.likes.needsRefresh.contains(post.id))
    }

    private func updateLike(refreshOnly: Bool) {
        let session = store.sessionRevision
        Task {
            guard session == store.sessionRevision else { return }
            if refreshOnly {
                await store.likes.refresh(post: post, credentials: store.authorizedCredentials)
            } else {
                await store.likes.toggle(post: post, credentials: store.authorizedCredentials)
            }
            guard session == store.sessionRevision else { return }
            likeError = store.likes.errors[post.id]
        }
    }
}
