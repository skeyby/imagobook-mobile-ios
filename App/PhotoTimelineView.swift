import OpenBookCore
import Observation
import SwiftUI

struct PostDestination: Hashable {
    let id = UUID()
    let source: Post
    let selection: Int
    let consent: PostContentConsent?
    let composer: CommentComposer
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum ImagoRoute: Hashable {
    case settings, deleteAccount, blockedAccounts
    case profile(String)
    case mention(PostMention)
    case hashtag(PostHashtag)
    case post(PostDestination)
}

struct PhotoTimelineView: View {
    @EnvironmentObject private var store: AppStore
    @State private var feed: PhotoFeed
    @State private var discardPost: PostDestination?
    @State private var path: [ImagoRoute] = []
    @State private var availableWidth: CGFloat = 360
    @State private var moderation = BlockPresentation()
    @State private var search: SearchSession?
    @State private var returningSearches: [Int: SearchSession] = [:]
    @State private var composing = false
    @State private var header = ScrollHeaderState()
    @ScaledMetric(relativeTo: .headline) private var headerHeight = 54
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let instanceHost: String

    init(instanceHost: String, api: APIClient) {
        self.instanceHost = instanceHost
        _feed = State(initialValue: PhotoFeed(api: api))
    }

    var body: some View {
        navigation
            #if os(iOS)
            .ignoresSafeArea(.keyboard, edges: search == nil ? [] : .bottom)
            .allowsHitTesting(search == nil)
            .accessibilityHidden(search != nil)
            .overlay {
                if let search {
                    GeometryReader { geometry in
                        ZStack(alignment: .bottom) {
                            Color.black.opacity(0.25).ignoresSafeArea()
                                .onTapGesture { self.search = nil }
                                .accessibilityHidden(true)
                            panel(search, height: max(0, (geometry.size.height - 92) * 0.75))
                                .frame(maxWidth: 500)
                                .padding(12)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            #else
            .overlay(alignment: .topTrailing) {
                Color.clear.frame(width: 1, height: 1)
                    .popover(item: $search, arrowEdge: .top) { session in
                        panel(session, height: 360).frame(width: 340)
                    }
                    .padding(.trailing, 38)
            }
            #endif
            .onChange(of: path.count) { old, new in
                guard new < old else { return }
                search = returningSearches.removeValue(forKey: new)
                returningSearches = returningSearches.filter { $0.key < new }
            }
            .onChange(of: store.sessionRevision) {
                search = nil
                returningSearches.removeAll()
            }
    }

    private func panel(_ session: SearchSession, height: CGFloat) -> some View {
        SearchPanel(session: session, maxHeight: height, close: { search = nil }) { route in
            openResult(route, session: session)
        }
        .onAppear { store.videos.suspendForOverlay() }
        .onDisappear { store.videos.resumeAfterOverlay() }
    }

    private func openResult(_ route: ImagoRoute, session: SearchSession) {
        guard session === search else { return }
        search = nil
        guard path.last != route else { return }
        session.autofocus = false
        returningSearches[path.count] = session
        path.append(route)
    }

    private var navigation: some View {
        NavigationStack(path: $path) {
            PhotoPostList(feed: feed, emptyTitle: L10n.text("home.noMedia"), onOpenProfile: account.openAuthor, onOpenPost: openPost,
                          onScrollOffsetChange: header.update) {
                Color.clear.frame(height: headerHeight).accessibilityHidden(true)
            }
                .overlay(alignment: .top) {
                    ZStack {
                        if header.isVisible {
                            Image(.imagoSignature)
                                .resizable()
                                .scaledToFit()
                                .frame(height: headerHeight * 40 / 54)
                                .padding(.horizontal, 72)
                                .frame(maxWidth: .infinity)
                                .frame(height: headerHeight)
                                .background(.regularMaterial)
                                .accessibilityLabel("Imago")
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("home-title")
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .allowsHitTesting(false)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: header.isVisible)
                }
                .overlay(alignment: .topTrailing) {
                    AccountButton(account: account, isLoading: feed.isLoading || store.account.isLoading, refresh: refreshHome)
                        .padding(.top, 5).padding(.trailing, 16)
                }
                .overlay(alignment: .bottom) {
                    Button { composing = true } label: {
                        Image(systemName: "camera").font(.system(size: 36, weight: .medium))
                    }
                    .buttonStyle(FeedCircleButtonStyle(diameter: FeedAppearance.portraitDiameter))
                    .accessibilityLabel(L10n.text("composer.create"))
                    .accessibilityIdentifier("home-camera")
                    .help(L10n.text("composer.create"))
                    #if os(iOS)
                    .padding(.bottom, 4)
                    #else
                    .padding(.bottom, 12)
                    #endif
                }
                #if os(iOS)
                .fullScreenCover(isPresented: $composing) { composer }
                #else
                .sheet(isPresented: $composing) { composer.frame(minWidth: 430, minHeight: 570) }
                #endif
                .refreshable { await refreshHome() }
                .navigationTitle("Imago")
                #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
                #endif
                .navigationDestination(for: ImagoRoute.self) { route in
                    destination(for: route)
                        .navigationBarBackButtonHidden()
                        #if os(iOS)
                        .simultaneousGesture(edgeBackGesture(for: route))
                        #endif
                        .toolbar {
                            ToolbarItem(placement: .navigation) {
                                BackButton { goBack(from: route) }
                                    .disabled(route == .deleteAccount && store.deletion.busy)
                            }
                            .flatBackground()
                        }
                }
        }
        #if os(macOS)
        .focusedSceneValue(\.openSettingsAction, path.last == .settings || path.last == .blockedAccounts || path.last == .deleteAccount || composing || search != nil ? nil : openSettings)
        #endif
        .environment(moderation)
        .modifier(BlockConfirmation(navigation: moderation))
        .photoZoomHost()
        .task {
            if !store.blocks.pages.hasLoaded && !store.blocks.unsupported && store.blocks.pages.errorMessage == nil {
                await store.loadBlocks(reset: true)
            }
        }
        .alert(L10n.text("comment.discard"), isPresented: Binding(
            get: { discardPost != nil }, set: { if !$0 { discardPost = nil } }
        ), presenting: discardPost) { post in
            Button(L10n.text("draft.discard"), role: .destructive) {
                if path.last == .post(post), !post.composer.isSending { path.removeLast() }
            }
            Button(L10n.text("composer.continue"), role: .cancel) {}
        }
        .environment(\.openPostText, openTextDestination)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
        .task {
            if store.account.person == nil && store.account.errorMessage == nil { await loadAccount() }
        }
    }

    private var composer: some View {
        let session = store.sessionRevision
        return PhotoComposerView(session: session) {
            Task {
                await feed.waitUntilIdle()
                guard session == store.sessionRevision, !Task.isCancelled else { return }
                await store.loadPhotos(feed, reset: true)
            }
        }
        .onAppear { store.videos.suspendForOverlay() }
        .onDisappear { store.videos.resumeAfterOverlay() }
    }

    @ViewBuilder
    private func destination(for route: ImagoRoute) -> some View {
        switch route {
        case .settings:
            SettingsView(instanceHost: instanceHost)
        case .blockedAccounts:
            BlockedAccountsView(openProfile: openProfile(id:))
        case .deleteAccount:
            AccountDeletionView()
        case .profile(let personID):
            PhotoProfileView(personID: personID, api: store.api, account: account, onOpenPost: openPost)
                .id(personID)
        case .mention(let mention):
            PhotoProfileView(mention: mention, api: store.api, account: account, onOpenPost: openPost)
                .id(mention)
        case .hashtag(let tag):
            HashtagPostView(tag: tag, api: store.api, account: account, onOpenPost: openPost)
                .id(tag)
        case .post(let destination):
            PostDetailView(source: destination.source, selection: destination.selection, consent: destination.consent,
                           api: store.api, account: account, composer: destination.composer, openQuote: { openPost($0, 0, nil) })
                .id(destination.id)
        }
    }

    #if os(iOS)
    // Hiding the native back item disables its edge gesture. Leave normal
    // horizontal drags to the carousel and vertical drags to the feed.
    private func edgeBackGesture(for route: ImagoRoute) -> some Gesture {
        DragGesture(minimumDistance: 16).onEnded { drag in
            let rtl = layoutDirection == .rightToLeft
            let edge = rtl ? availableWidth - drag.startLocation.x : drag.startLocation.x
            let travel = rtl ? -drag.translation.width : drag.translation.width
            guard path.last == route, edge <= 20, travel > 60,
                  travel > 2 * abs(drag.translation.height) else { return }
            goBack(from: route)
        }
    }
    #endif

    private func goBack(from route: ImagoRoute) {
        guard path.last == route else { return }
        if route == .deleteAccount && store.deletion.busy { return }
        if case .post(let post) = route {
            guard !post.composer.isSending else { return }
            if post.composer.hasDraft {
                discardPost = post
                return
            }
        }
        path.removeLast()
    }

    private var account: AccountNavigation {
        AccountNavigation(instanceHost: instanceHost, availableWidth: availableWidth, openProfile: openProfile(id:), openSettings: openSettings,
                          openSearch: { search = SearchSession() })
    }

    private func openSettings() {
        guard path.last != .settings, path.last != .blockedAccounts, path.last != .deleteAccount else { return }
        path.append(.settings)
    }

    private func refreshHome() async {
        let session = store.sessionRevision
        await loadAccount()
        guard session == store.sessionRevision, !Task.isCancelled else { return }
        await store.loadPhotos(feed, reset: true)
    }

    private func openTextDestination(_ destination: PostText.Destination) {
        let route: ImagoRoute
        switch destination {
        case .mention(let mention): route = .mention(mention)
        case .hashtag(let tag): route = .hashtag(tag)
        }
        guard path.last != route else { return }
        path.append(route)
    }

    private func openProfile(id personID: String) {
        let id = personID.lowercased()
        guard path.last != .profile(id) else { return }
        path.append(.profile(id))
    }

    private func openPost(_ post: Post, _ selection: Int, _ consent: PostContentConsent?) {
        if case .post(let current) = path.last, current.source.id.lowercased() == post.id.lowercased() { return }
        path.append(.post(PostDestination(source: post, selection: selection, consent: consent,
                                          composer: CommentComposer(postID: post.id, api: store.api))))
    }

    private func loadAccount() async {
        await store.account.load(credentials: store.authorizedCredentials)
    }
}

extension ToolbarContent {
    @ToolbarContentBuilder
    func flatBackground() -> some ToolbarContent {
        if #available(iOS 26, macOS 26, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}

private struct BackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.backward")
                .font(.system(size: 19, weight: .semibold))
        }
        .buttonStyle(FeedCircleButtonStyle.navigation)
        .accessibilityLabel(L10n.text("action.back"))
        .accessibilityIdentifier("navigation-back")
        .help(L10n.text("action.back"))
        #if os(macOS)
        .keyboardShortcut("[", modifiers: .command)
        #endif
    }
}

struct AccountNavigation {
    let instanceHost: String
    let availableWidth: CGFloat
    let openProfile: (String) -> Void
    let openSettings: () -> Void
    let openSearch: () -> Void

    func openAuthor(_ person: PersonReference) {
        guard !person.isDeleted else { return }
        openProfile(person.id)
    }
}

extension View {
    func accountRefresh(_ account: AccountNavigation, isLoading: Bool,
                        action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        self.refreshable { await action() }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    AccountButton(account: account, isLoading: isLoading, refresh: action)
                }
                .flatBackground()
            }
    }
}

/// Each navigation bar anchors its own popover.
private struct AccountButton: View {
    @EnvironmentObject private var store: AppStore
    @State private var showsAccount = false
    @State private var searchAfterDismissal = false
    @State private var refreshSession: Int?
    let account: AccountNavigation
    let isLoading: Bool
    let refresh: @MainActor () async -> Void

    var body: some View {
        Button { showsAccount.toggle() } label: {
            PersonAvatarView(url: store.account.person?.personProfile.personAvatar, size: FeedCircleButtonStyle.navigation.diameter)
                .accessibilityHidden(true)
        }
        .buttonStyle(FeedCircleButtonStyle.navigation)
        .overlay {
            if refreshSession != nil {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.background.opacity(0.85), in: Circle())
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(store.account.person.map { L10n.text("account.named", $0.displayName) } ?? L10n.text("account.title"))
        .accessibilityIdentifier("account-menu")
        .popover(isPresented: $showsAccount, arrowEdge: .top) {
            AccountMenuView(instanceHost: account.instanceHost, isLoading: isLoading || refreshSession != nil,
                            availableWidth: account.availableWidth,
                            onOpenProfile: { id in
                                showsAccount = false
                                account.openProfile(id)
                            }, onSearch: {
                                searchAfterDismissal = true
                                showsAccount = false
                            }, onRefresh: {
                                showsAccount = false
                                refreshSession = store.sessionRevision
                            }, onSettings: {
                                showsAccount = false
                                account.openSettings()
                            })
                .presentationCompactAdaptation(.popover)
                .onDisappear {
                    guard searchAfterDismissal else { return }
                    searchAfterDismissal = false
                    account.openSearch()
                }
        }
        .task(id: refreshSession) {
            guard let session = refreshSession else { return }
            defer { refreshSession = nil }
            guard session == store.sessionRevision, !Task.isCancelled else { return }
            await refresh()
        }
    }
}

/// Direction tracking is not observable: only visibility changes redraw the
/// header. Its overlay never changes the scroll view's height or offset.
@MainActor @Observable
private final class ScrollHeaderState {
    private(set) var isVisible = true
    @ObservationIgnored private var previousOffset: CGFloat = 0
    @ObservationIgnored private var direction = 0
    @ObservationIgnored private var directionStart: CGFloat = 0

    func update(_ offset: CGFloat) {
        let delta = offset - previousOffset
        defer { previousOffset = offset }
        if offset <= 4 {
            isVisible = true
            direction = 0
            directionStart = offset
            return
        }
        guard abs(delta) > 0.1 else { return }
        let nextDirection = delta > 0 ? 1 : -1
        if nextDirection != direction {
            directionStart = previousOffset
            direction = nextDirection
        }
        let distance = abs(offset - directionStart)
        if direction > 0 && offset > 54 && distance >= 16 { isVisible = false }
        if direction < 0 && distance >= 12 { isVisible = true }
    }
}
