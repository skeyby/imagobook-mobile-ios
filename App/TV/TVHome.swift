import OpenBookCore
import SwiftUI
import UIKit

struct TVHome: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("tv.refreshMinutes") private var refreshMinutes = 15
    @State private var choosingInterval = false
    @State private var show: Slideshow
    @State private var action: Slideshow.Action? = .refresh
    @State private var paused = false
    @State private var menu = false
    @State private var choosing = false
    @State private var caption = false
    @State private var confirmingDisconnect = false
    @State private var slideID = UUID()
    @State private var captionDeadline: ContinuousClock.Instant?

    init(api: APIClient, likes: PostReactions) {
        _show = State(initialValue: Slideshow(api: api, likes: likes))
    }

    // Keep the display awake across slide transitions and page requests.
    private var slideshowActive: Bool {
        phase == .active && !paused && !menu && !choosing && !caption &&
            !confirmingDisconnect && store.errorMessage == nil &&
            show.current != nil && show.errorMessage == nil
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if choosing {
                TVSources(current: show.source) { source in
                    choosing = false
                    menu = false
                    guard source != show.source else { return }
                    show = Slideshow(source: source, api: store.api, likes: store.likes)
                    paused = false
                    action = .refresh
                }
                .onExitCommand { choosing = false }
            } else if let slide = show.current, show.errorMessage == nil {
                presentation(slide)
                if action != nil { ProgressView() }
            } else if action != nil {
                ProgressView()
            } else {
                VStack(spacing: 32) {
                    Image(systemName: show.errorMessage == nil ? "photo.stack" : "exclamationmark.triangle")
                        .font(.largeTitle)
                    Text(show.errorMessage ?? L10n.text("tv.empty"))
                    Button(show.errorMessage == nil ? L10n.text("action.refresh") : L10n.text("action.retry")) {
                        action = show.errorMessage == nil ? .refresh : .retry
                    }
                    sourceButton
                    intervalButton
                    disconnect
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 1050)
                .task(id: phase == .active && !choosingInterval && !confirmingDisconnect ? refreshMinutes : nil) {
                    guard phase == .active, !choosingInterval, !confirmingDisconnect, show.errorMessage == nil else { return }
                    do { try await Task.sleep(for: refreshInterval) } catch { return }
                    move(.refresh)
                }
            }
        }
        .onChange(of: slideshowActive, initial: true) { _, active in
            UIApplication.shared.isIdleTimerDisabled = active
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .task(id: action) {
            guard let action else { return }
            if action == .refresh || action == .check {
                await store.loadBlocks(reset: true)
                let pages = store.blocks.pages
                while !Task.isCancelled, pages === store.blocks.pages, !pages.isLoading,
                      pages.next != nil, pages.errorMessage == nil, !pages.retryFromStart {
                    await store.loadBlocks(reset: false)
                }
            }
            guard !Task.isCancelled else { return }
            await show.perform(action, credentials: store.authorizedCredentials, hidden: store.blocks.hides)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.55)) {
                slideID = UUID()
                self.action = nil
            }
        }
        .confirmationDialog(L10n.text("account.disconnectPrompt"), isPresented: $confirmingDisconnect,
                            titleVisibility: .visible) {
            Button(L10n.text("account.disconnect"), role: .destructive) { store.disconnect() }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        }
    }

    private func presentation(_ slide: Slideshow.Slide) -> some View {
        let liked = store.likes.state(for: slide.post).active
        return ZStack {
            TVSlideView(slide: slide, playing: slideshowActive && action == nil,
                        paused: paused, liked: liked) { [id = slideID] in
                guard slideID == id, slideshowActive else { return }
                move(show.automaticAction(after: refreshInterval))
            }
            .id(slideID)
            .transition(.opacity)
            .ignoresSafeArea()
            if menu {
                VStack(spacing: 34) {
                    Image(.imagoBookLogo).resizable().scaledToFit().frame(width: 350)
                    Button(L10n.text("tv.back")) { menu = false }
                    sourceButton
                    intervalButton
                    Button(L10n.text("action.refresh")) {
                        menu = false
                        move(.refresh)
                    }
                    disconnect
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.8), ignoresSafeAreaEdges: .all)
                .onExitCommand { menu = false }
            } else if caption {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        Text(slide.post.postAuthor.displayName).font(.title2.bold())
                        let text = MarkdownText(slide.post.postContent, baseURL: slide.post.postUri).text
                        Text(text.characters.isEmpty ? AttributedString(slide.media.mediaAltText ?? L10n.text("tv.noCaption")) : text)
                            .environment(\.openURL, OpenURLAction { _ in .discarded })
                    }
                    .frame(width: 1160, alignment: .leading)
                    .padding(64)
                }
                .frame(maxWidth: .infinity)
                .background(.black.opacity(0.85), ignoresSafeAreaEdges: .all)
                .focusable()
                .onTapGesture { caption = false }
                .onExitCommand { caption = false }
            } else {
                Color.clear
                    .contentShape(Rectangle())
                    .focusable()
                    .accessibilityLabel(slide.media.mediaAltText ?? slide.post.postAuthor.displayName)
                    .accessibilityHint(L10n.text("tv.remote"))
                    .accessibilityValue(L10n.text(liked ? "like.confirmed" : "like.none"))
                    .accessibilityAction(named: Text(L10n.text(liked ? "post.unlike" : "post.like"))) {
                        toggleLike(slide.post)
                    }
                    .onTapGesture { select(slide.post) }
                    .task(id: captionDeadline) {
                        guard let captionDeadline else { return }
                        do {
                            try await Task.sleep(until: captionDeadline, clock: .continuous)
                        } catch { return }
                        guard self.captionDeadline == captionDeadline, phase == .active, action == nil else { return }
                        self.captionDeadline = nil
                        caption = true
                    }
                    .onDisappear { captionDeadline = nil }
                    .onChange(of: phase) { captionDeadline = nil }
                    .onPlayPauseCommand { paused.toggle() }
                    .onMoveCommand { direction in
                        if direction == .right { move(.next) }
                        if direction == .left { move(.previous) }
                    }
                    .onExitCommand { if action == nil { menu = true } }
            }
        }
    }

    // Defer only the caption. The player and slideshow timer keep running.
    private func select(_ post: Post) {
        guard action == nil else { return }
        if let deadline = captionDeadline, ContinuousClock.now <= deadline {
            captionDeadline = nil
            toggleLike(post)
        } else {
            captionDeadline = .now.advanced(by: .milliseconds(300))
        }
    }

    private func toggleLike(_ post: Post) {
        let session = store.sessionRevision
        let likes = store.likes
        guard !likes.pending.contains(post.id), store.blocks.canInteract(post.postAuthor.id) else { return }
        Task {
            guard session == store.sessionRevision else { return }
            if likes.needsRefresh.contains(post.id) {
                await likes.refresh(post: post, credentials: store.authorizedCredentials)
            } else {
                await likes.toggle(post: post) {
                    try await store.interactionCredentials(authorID: post.postAuthor.id, session: session)
                }
            }
            if session == store.sessionRevision, let error = likes.errors[post.id] {
                store.errorMessage = error
            }
        }
    }

    private func move(_ direction: Slideshow.Action) {
        guard action == nil else { return }
        captionDeadline = nil
        action = direction
    }

    private var sourceButton: some View {
        Button { choosing = true } label: {
            HStack(spacing: 16) {
                Text(L10n.text("tv.show"))
                Text(verbatim: "·")
                Text(show.source.tvTitle).lineLimit(1)
                Image(systemName: "chevron.forward").font(.caption)
            }
        }
        .frame(maxWidth: 760)
    }

    private var refreshInterval: Duration { .seconds(refreshMinutes * 60) }

    private var intervalButton: some View {
        Button { choosingInterval = true } label: {
            HStack(spacing: 16) {
                Text(L10n.text("tv.autoRefresh"))
                Text(verbatim: "·")
                Text(L10n.text("tv.minutes", refreshMinutes))
                Image(systemName: "chevron.forward").font(.caption)
            }
        }
        .confirmationDialog(L10n.text("tv.autoRefresh"), isPresented: $choosingInterval, titleVisibility: .visible) {
            ForEach([5, 15, 30, 60], id: \.self) { minutes in
                Button(L10n.text("tv.minutes", minutes)) { refreshMinutes = minutes }
            }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        }
    }

    private var disconnect: some View {
        Button(L10n.text("account.disconnectInstance")) { confirmingDisconnect = true }
    }
}

private extension PhotoFeedSource {
    var tvTitle: String {
        switch self {
        case .timeline: L10n.text("tv.timeline")
        case .world: L10n.text("tv.world")
        case .hashtag(let tag): tag.title
        case .person(let id): id
        }
    }
}

private struct TVSources: View {
    @EnvironmentObject private var store: AppStore
    let current: PhotoFeedSource
    let select: (PhotoFeedSource) -> Void
    @State private var tags = CollectionPages<DiscoveryResults.Tag>()
    @State private var retry = 0

    var body: some View {
        VStack(spacing: 18) {
            Text(L10n.text("tv.show")).font(.title2.bold())
            ScrollView {
                LazyVStack(spacing: 26) {
                    row(.timeline, icon: "house")
                    row(.world, icon: "globe")
                    Text(L10n.text("tv.followedTags"))
                        .font(.headline).foregroundStyle(.secondary)
                        .padding(.top, 22)
                    ForEach(tags.items) { item in
                        row(.hashtag(item.tag), icon: "number")
                    }
                    if tags.isLoading {
                        ProgressView()
                    } else if let error = tags.errorMessage {
                        Text(error).font(.caption).multilineTextAlignment(.center)
                        Button(L10n.text("action.retry")) { retry += 1 }
                    } else if tags.hasLoaded && tags.items.isEmpty {
                        Text(L10n.text("tv.noTags")).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 40)
                .padding(.horizontal, 72)
            }
        }
        .frame(width: 940)
        .task(id: retry) {
            repeat {
                let loaded = await tags.load(reset: !tags.hasLoaded || tags.retryFromStart) { next in
                    try await store.api.followedHashtags(next: next, credentials: store.authorizedCredentials())
                }
                guard loaded else { return }
            } while tags.next != nil && !Task.isCancelled
        }
    }

    private func row(_ source: PhotoFeedSource, icon: String) -> some View {
        Button { select(source) } label: {
            HStack(spacing: 22) {
                Image(systemName: icon).frame(width: 48)
                if case .hashtag(let tag) = source {
                    Text(verbatim: tag.name).lineLimit(1)
                } else {
                    Text(source.tvTitle)
                }
                Spacer()
                if current == source { Image(systemName: "checkmark") }
            }
            .frame(maxWidth: .infinity)
        }
        .accessibilityAddTraits(current == source ? .isSelected : [])
    }
}
