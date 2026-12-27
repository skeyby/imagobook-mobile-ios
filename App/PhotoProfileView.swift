import OpenBookCore
import SwiftUI

struct PhotoProfileView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var profile: PersonProfile
    @State private var feed: PhotoFeed?
    @State private var checkedID: String?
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

    private var restricted: Bool {
        if case .person(let id) = profile.source { return store.blocks.restricted(id) }
        return profile.person.map { store.blocks.restricted($0.id) } ?? false
    }

    var body: some View {
        ZStack {
            if let feed, !restricted, let person = profile.person, checkedID == person.id {
                PhotoPostList(feed: feed, emptyTitle: L10n.text("profile.noMedia"),
                              onOpenProfile: account.openAuthor, onOpenPost: onOpenPost) {
                    PhotoProfileHeader(profile: profile, reload: loadProfile)
                }
                .id(feed.source)
            } else {
                ScrollView {
                    PhotoProfileHeader(profile: profile, reload: loadProfile)
                    if let person = profile.person, !restricted, checkedID != person.id { ProgressView() }
                }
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
        .onChange(of: restricted) { _, hidden in
            guard !hidden, let person = profile.person else { return }
            feed = PhotoFeed(source: .person(person.id), api: api)
            Task { await loadFollow(checkBlock: false) }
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
        guard session == store.sessionRevision, !Task.isCancelled, self.feed === feed, !restricted else { return }
        await store.loadPhotos(feed, reset: true)
    }

    private func loadFollow(checkBlock: Bool = true) async {
        guard !Task.isCancelled, let person = profile.person else { return }
        let session = store.sessionRevision
        if checkBlock, store.supportsBlock(person) {
            await store.blocks.refresh(id: person.id, credentials: store.authorizedCredentials)
        }
        guard !Task.isCancelled, session == store.sessionRevision, profile.person?.id == person.id else { return }
        checkedID = person.id
        guard store.blocks.canInteract(person.id) else { return }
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
    @EnvironmentObject private var store: AppStore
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
                if store.blocks.restricted(person.id) {
                    Text(store.blocks.blocking(person.id) ? L10n.text("block.badge") : L10n.text("block.unavailable"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                } else if let summary = person.personProfile.personSummary, !summary.isEmpty {
                    SocialText(source: summary, baseURL: person.personUri)
                        .font(FeedAppearance.captionFont)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("profile-biography")
                }
            }
            if profile.isLoading { ProgressView(L10n.text("profile.loading")) }
            if let error = profile.errorMessage {
                Text(error).foregroundStyle(.secondary)
                Button(L10n.text("profile.retry")) { Task { await reload() } }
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
    let shareTarget: ShareTarget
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

            ShareMenu(target: shareTarget, label: shareLabel, identifier: shareID)
        }
        .textSelection(.disabled)
    }
}

private struct ProfilePortrait: View {
    @EnvironmentObject private var store: AppStore
    @State private var showsStatus = false
    @State private var confirmation: Removal?

    private enum Removal: String, Identifiable {
        case withdraw, unfollow

        var title: String { self == .withdraw ? L10n.text("follow.withdraw") : L10n.text("follow.stop") }

        var id: String { rawValue }
        var action: FollowAction { self == .withdraw ? .withdraw : .unfollow }
    }
    let person: Person

    private var id: String { person.id.lowercased() }
    private var accountID: String? { store.account.person?.id.lowercased() }
    private var status: FollowStatus? { store.follows.states[id] }
    private var busy: Bool { store.follows.busy.contains(id) || !store.blocks.canInteract(id) }
    private var canRequest: Bool {
        status == FollowStatus.none && person.personStatus != "inactive" && !person.personAttributes.personSuspended
    }

    private var appearance: (symbol: String, label: String) {
        switch status {
        case .some(.none):
            if !canRequest { return ("person.crop.circle.badge.xmark", L10n.text("follow.unavailable")) }
            return ("person.badge.plus", person.personAttributes.personFollowApproval ? L10n.text("follow.request") : L10n.text("follow.action"))
        case .pending: return ("clock", L10n.text("follow.awaiting"))
        case .accepted: return ("checkmark", L10n.text("follow.already"))
        case nil: return ("arrow.clockwise", L10n.text("follow.refresh"))
        }
    }

    var body: some View {
        ProfileActionRow(shareTarget: .person(person), shareLabel: L10n.text("profile.share"), shareID: "profile-share") {
            if let accountID, accountID != id {
                if store.blocks.blocking(id) {
                    BlockButton(id: id, name: person.displayName, portrait: true)
                        .buttonStyle(FeedCircleButtonStyle.profile)
                        .help(L10n.text("block.undo"))
                } else if !store.blocks.restricted(id) {
                    followButton
                }
            }
        } portrait: { diameter in
            PersonAvatarView(url: person.personProfile.personAvatar, size: diameter)
                .accessibilityLabel(L10n.text("profile.avatar"))
                .accessibilityIdentifier("profile-avatar")
        }
        if let accountID, accountID != id, !store.blocks.restricted(id), let message = store.follows.errors[id] {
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
        .accessibilityLabel(busy ? L10n.text("follow.updating") : appearance.label)
        .help(appearance.label)
        .popover(isPresented: $showsStatus) {
            VStack(spacing: 12) {
                Text(appearance.label).font(.subheadline.weight(.medium))
                Button(L10n.text("action.refreshStatus")) {
                    showsStatus = false
                    update(.load)
                }
                if status == .pending || status == .accepted {
                    let removal: Removal = status == .pending ? .withdraw : .unfollow
                    Button(removal.title, role: .destructive) { confirmation = removal }
                        .accessibilityIdentifier("profile-follow-remove")
                }
            }
            .disabled(busy)
            .alert(item: $confirmation) { removal in
                let question = removal == .withdraw
                    ? L10n.text("follow.confirmWithdraw", person.handle)
                    : L10n.text("follow.confirmStop", person.handle)
                return Alert(title: Text(question),
                             primaryButton: .destructive(Text(removal.title)) {
                                 showsStatus = false
                                 update(removal.action)
                             },
                             secondaryButton: .cancel(Text(L10n.text("action.cancel"))))
            }
            .padding()
            .presentationCompactAdaptation(.popover)
        }
    }

    private func update(_ action: FollowAction) {
        let session = store.sessionRevision
        Task {
            guard session == store.sessionRevision, store.blocks.canInteract(id) else { return }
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
