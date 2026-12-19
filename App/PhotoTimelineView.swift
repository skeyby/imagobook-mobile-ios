import OpenBookCore
import Observation
import SwiftUI

private struct PostDestination: Hashable {
    let id = UUID()
    let source: Post
    let selection: Int
    let consent: PostContentConsent?
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

private enum ImagoRoute: Hashable {
    case profile(String)
    case mention(PostMention)
    case hashtag(PostHashtag)
    case post(PostDestination)
}

struct PhotoTimelineView: View {
    @EnvironmentObject private var store: AppStore
    @State private var feed: PhotoFeed
    @State private var path: [ImagoRoute] = []
    @State private var showsAccount = false
    @State private var availableWidth: CGFloat = 360
    @State private var header = ScrollHeaderState()
    @ScaledMetric(relativeTo: .headline) private var headerHeight = 54
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pixelLength) private var pixelLength
    let instanceHost: String

    init(instanceHost: String, api: APIClient) {
        self.instanceHost = instanceHost
        _feed = State(initialValue: PhotoFeed(api: api))
    }

    var body: some View {
        NavigationStack(path: $path) {
            PhotoPostList(feed: feed, emptyTitle: "Nessuna foto o video nella tua timeline", onOpenProfile: openProfile, onOpenPost: openPost,
                          onScrollOffsetChange: header.update) {
                Color.clear.frame(height: headerHeight).accessibilityHidden(true)
            }
                .overlay(alignment: .top) {
                    ZStack {
                        if header.isVisible {
                            Text("Imago")
                                .font(.headline)
                                .padding(.horizontal, 72)
                                .frame(maxWidth: .infinity)
                                .frame(height: headerHeight)
                                .background(.regularMaterial)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("home-title")
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .allowsHitTesting(false)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: header.isVisible)
                }
                .navigationTitle("Imago")
                #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
                #endif
                .navigationDestination(for: ImagoRoute.self) { route in
                    switch route {
                    case .profile(let personID):
                        PhotoProfileView(personID: personID, api: store.api, onOpenProfile: openProfile, onOpenPost: openPost)
                            .id(personID)
                    case .mention(let mention):
                        PhotoProfileView(mention: mention, api: store.api, onOpenProfile: openProfile, onOpenPost: openPost)
                            .id(mention)
                    case .hashtag(let tag):
                        HashtagPostView(tag: tag, api: store.api, onOpenProfile: openProfile, onOpenPost: openPost)
                            .id(tag)
                    case .post(let destination):
                        PostDetailView(source: destination.source, selection: destination.selection, consent: destination.consent,
                                       api: store.api, onOpenProfile: openProfile)
                            .id(destination.id)
                    }
                }
        }
        .environment(\.openPostText, openTextDestination)
        .overlay(alignment: .topTrailing) {
            accountButton.padding(.top, 5).padding(.trailing, 16)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
        .task {
            if store.account.person == nil && store.account.errorMessage == nil { await loadAccount() }
        }
    }

    private var accountButton: some View {
        Button { showsAccount.toggle() } label: {
            PersonAvatarView(url: store.account.person?.personProfile.personAvatar, size: 28)
                .accessibilityHidden(true)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
                .overlay {
                    Circle().strokeBorder(.primary.opacity(0.08), lineWidth: pixelLength)
                        .allowsHitTesting(false)
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.account.person.map { "Account di \($0.displayName)" } ?? "Account")
        .accessibilityIdentifier("account-menu")
        .popover(isPresented: $showsAccount, arrowEdge: .top) {
            AccountMenuView(instanceHost: instanceHost, isFeedLoading: feed.isLoading,
                            availableWidth: availableWidth,
                            refreshTitle: path.isEmpty ? "Aggiorna" : "Aggiorna Home",
                            onOpenProfile: { id in
                                showsAccount = false
                                openProfile(id: id)
                            }, onRefresh: {
                                showsAccount = false
                                Task {
                                    await loadAccount()
                                    await store.loadPhotos(feed, reset: true)
                                }
                            }, onDisconnect: {
                                showsAccount = false
                                store.disconnect()
                            })
                .presentationCompactAdaptation(.popover)
        }
    }

    private func openProfile(_ person: PersonReference) {
        openProfile(id: person.id)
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
        path.append(.post(PostDestination(source: post, selection: selection, consent: consent)))
    }

    private func loadAccount() async {
        await store.account.load(credentials: store.authorizedCredentials)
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
