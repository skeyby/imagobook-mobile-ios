import OpenBookCore
import SwiftUI

struct PhotoProfileView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var profile: PersonProfile
    @State private var feed: PhotoFeed?
    private let api: APIClient
    let account: AccountNavigation
    let onOpenPost: ((Post, Int, PostContentConsent?) -> Void)?

    init(personID: String, api: APIClient, account: AccountNavigation,
         onOpenPost: ((Post, Int, PostContentConsent?) -> Void)? = nil) {
        _profile = State(initialValue: PersonProfile(source: .person(personID), api: api))
        _feed = State(initialValue: PhotoFeed(source: .person(personID), api: api))
        self.api = api
        self.account = account
        self.onOpenPost = onOpenPost
    }

    init(mention: PostMention, api: APIClient, account: AccountNavigation,
         onOpenPost: ((Post, Int, PostContentConsent?) -> Void)? = nil) {
        _profile = State(initialValue: PersonProfile(source: .mention(mention), api: api))
        self.api = api
        self.account = account
        self.onOpenPost = onOpenPost
    }

    var body: some View {
        Group {
            if let feed {
                PhotoPostList(feed: feed, emptyTitle: "Nessuna foto o video disponibile",
                              onOpenProfile: account.openAuthor, onOpenPost: onOpenPost) {
                    PhotoProfileHeader(profile: profile, reload: loadProfile)
                }
                .id(feed.source)
            } else {
                ScrollView { PhotoProfileHeader(profile: profile, reload: loadProfile) }
                    .background { FeedAppearance.background(for: colorScheme).ignoresSafeArea() }
            }
        }
        .accountRefresh(account, isLoading: profile.isLoading || feed?.isLoading == true, action: refresh)
        .navigationTitle(profile.person?.displayName ?? "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
        .task {
            if profile.person == nil { await loadProfile() }
        }
        .task(id: [profile.person?.id, store.account.person?.id]) {
            await loadFollow()
        }
    }

    private func refresh() async {
        let session = store.sessionRevision
        let previousFeed = feed
        await loadProfile()
        // A newly resolved mention creates its own feed and starts its initial load.
        guard session == store.sessionRevision, !Task.isCancelled, let feed, feed === previousFeed else { return }
        await loadFollow()
        guard session == store.sessionRevision, !Task.isCancelled, self.feed === feed else { return }
        await store.loadPhotos(feed, reset: true)
    }

    private func loadFollow() async {
        guard !Task.isCancelled, let person = profile.person else { return }
        await store.follows.load(personID: person.id, accountID: store.account.person?.id,
                                 credentials: store.authorizedCredentials)
    }

    private func loadProfile() async {
        await profile.load(credentials: store.authorizedCredentials)
        guard case .mention = profile.source else { return }
        guard let id = profile.person?.id else { feed = nil; return }
        if feed?.source != .person(id) {
            feed = PhotoFeed(source: .person(id), api: api)
        }
    }
}

private struct PhotoProfileHeader: View {
    let profile: PersonProfile
    let reload: () async -> Void

    var body: some View {
        VStack(spacing: 12) {
            if let person = profile.person {
                ProfilePortrait(person: person)
                    .id(person.id)

                Text(person.handle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("profile-handle")
                if let summary = person.personProfile.personSummary, !summary.isEmpty {
                    SocialText(source: summary, baseURL: person.personUri)
                        .font(FeedAppearance.captionFont)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("profile-biography")
                }
            }
            if profile.isLoading { ProgressView("Caricamento profilo…") }
            if let error = profile.errorMessage {
                Text(error).foregroundStyle(.secondary)
                Button("Riprova a caricare il profilo") { Task { await reload() } }
                    .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
        .textSelection(.enabled)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile-header")
    }
}

struct ProfileActionRow<Follow: View, Portrait: View>: View {
    let shareItem: String
    let shareLabel: String
    let shareID: String
    @ViewBuilder let follow: () -> Follow
    @ViewBuilder let portrait: (CGFloat) -> Portrait
    private let diameter = FeedAppearance.portraitDiameter

    var body: some View {
        let controlSize = FeedCircleButtonStyle.profile.diameter
        HStack(alignment: .bottom, spacing: 20) {
            ZStack { follow() }
                .frame(width: controlSize, height: controlSize)

            portrait(diameter)
                .modifier(FeedCircleFrame(diameter: diameter))

            ShareLink(item: shareItem) {
                Image(systemName: "square.and.arrow.up")
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: 21, weight: .medium))
            }
            .buttonStyle(FeedCircleButtonStyle.profile)
            .accessibilityLabel(shareLabel)
            .accessibilityIdentifier(shareID)
            .help("Condividi \(shareItem)")
        }
        .textSelection(.disabled)
    }
}

private struct ProfilePortrait: View {
    @EnvironmentObject private var store: AppStore
    @State private var showsStatus = false
    @State private var confirmation: Removal?

    private enum Removal: String, Identifiable {
        case withdraw = "Ritira richiesta"
        case unfollow = "Smetti di seguire"

        var id: String { rawValue }
        var action: FollowAction { self == .withdraw ? .withdraw : .unfollow }
    }
    let person: Person

    private var id: String { person.id.lowercased() }
    private var accountID: String? { store.account.person?.id.lowercased() }
    private var status: FollowStatus? { store.follows.states[id] }
    private var busy: Bool { store.follows.busy.contains(id) }
    private var canRequest: Bool {
        status == FollowStatus.none && person.personStatus != "inactive" && !person.personAttributes.personSuspended
    }

    private var appearance: (symbol: String, label: String) {
        switch status {
        case .some(.none):
            if !canRequest { return ("person.crop.circle.badge.xmark", "Follow non disponibile") }
            return ("person.badge.plus", person.personAttributes.personFollowApproval ? "Richiedi di seguire" : "Segui")
        case .pending: return ("clock", "Richiesta in attesa")
        case .accepted: return ("checkmark", "Segui già questo profilo")
        case nil: return ("arrow.clockwise", "Aggiorna stato del follow")
        }
    }

    var body: some View {
        ProfileActionRow(shareItem: person.handle, shareLabel: "Condividi profilo", shareID: "profile-share") {
            if let accountID, accountID != id { followButton }
        } portrait: { diameter in
            PersonAvatarView(url: person.personProfile.personAvatar, size: diameter)
                .accessibilityLabel("Foto profilo")
                .accessibilityIdentifier("profile-avatar")
        }
        if let accountID, accountID != id, let message = store.follows.errors[id] {
            Text(message).font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var followButton: some View {
        Button {
            if canRequest { update(.request) }
            else if status == nil { update(.load) }
            else { showsStatus = true }
        } label: {
            if busy { ProgressView().controlSize(.small) }
            else { icon(appearance.symbol) }
        }
        .buttonStyle(FeedCircleButtonStyle.profile)
        .disabled(busy)
        .accessibilityIdentifier("profile-follow")
        .accessibilityLabel(busy ? "Aggiornamento follow" : appearance.label)
        .help(appearance.label)
        .popover(isPresented: $showsStatus) {
            VStack(spacing: 12) {
                Text(appearance.label).font(.subheadline.weight(.medium))
                Button("Aggiorna stato") {
                    showsStatus = false
                    update(.load)
                }
                if status == .pending || status == .accepted {
                    let removal: Removal = status == .pending ? .withdraw : .unfollow
                    Button(removal.rawValue, role: .destructive) { confirmation = removal }
                        .accessibilityIdentifier("profile-follow-remove")
                }
            }
            .disabled(busy)
            .alert(item: $confirmation) { removal in
                let question = removal == .withdraw
                    ? "Vuoi ritirare la richiesta di seguire \(person.handle)?"
                    : "Vuoi smettere di seguire \(person.handle)?"
                return Alert(title: Text(question),
                             primaryButton: .destructive(Text(removal.rawValue)) {
                                 showsStatus = false
                                 update(removal.action)
                             },
                             secondaryButton: .cancel(Text("Annulla")))
            }
            .padding()
            .presentationCompactAdaptation(.popover)
        }
    }

    private func update(_ action: FollowAction) {
        let session = store.sessionRevision
        Task {
            guard session == store.sessionRevision else { return }
            await store.follows.perform(action, personID: id, accountID: accountID,
                                        credentials: store.authorizedCredentials)
        }
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: 21, weight: .medium))
    }
}
