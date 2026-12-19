import OpenBookCore
import SwiftUI

struct PhotoProfileView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var profile: PersonProfile
    @State private var feed: PhotoFeed?
    private let api: APIClient
    let onOpenProfile: (PersonReference) -> Void
    let onOpenPost: ((Post, Int, PostContentConsent?) -> Void)?

    init(personID: String, api: APIClient, onOpenProfile: @escaping (PersonReference) -> Void,
         onOpenPost: ((Post, Int, PostContentConsent?) -> Void)? = nil) {
        _profile = State(initialValue: PersonProfile(source: .person(personID), api: api))
        _feed = State(initialValue: PhotoFeed(source: .person(personID), api: api))
        self.api = api
        self.onOpenProfile = onOpenProfile
        self.onOpenPost = onOpenPost
    }

    init(mention: PostMention, api: APIClient, onOpenProfile: @escaping (PersonReference) -> Void,
         onOpenPost: ((Post, Int, PostContentConsent?) -> Void)? = nil) {
        _profile = State(initialValue: PersonProfile(source: .mention(mention), api: api))
        self.api = api
        self.onOpenProfile = onOpenProfile
        self.onOpenPost = onOpenPost
    }

    var body: some View {
        Group {
            if let feed {
                PhotoPostList(feed: feed, emptyTitle: "Nessuna foto o video disponibile",
                              onOpenProfile: onOpenProfile, onOpenPost: onOpenPost, refreshHeader: {
                    await loadProfile()
                    return self.feed === feed
                }) {
                    PhotoProfileHeader(profile: profile, reload: loadProfile)
                }
                .id(feed.source)
            } else {
                ScrollView { PhotoProfileHeader(profile: profile, reload: loadProfile) }
                    .background { FeedAppearance.background(for: colorScheme).ignoresSafeArea() }
            }
        }
        .navigationTitle(profile.person?.displayName ?? "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
        .task {
            if profile.person == nil { await loadProfile() }
        }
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
                PersonAvatarView(url: person.personProfile.personAvatar, size: 88)
                .accessibilityLabel("Foto profilo")
                .accessibilityIdentifier("profile-avatar")

                Text(person.handle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("profile-handle")
                if let summary = person.personProfile.personSummary, !summary.isEmpty {
                    Text(MarkdownText(summary, baseURL: person.personUri).text)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("profile-biography")
                        .environment(\.openURL, OpenURLAction { url in
                            MarkdownText.allows(url) ? .systemAction(url) : .discarded
                        })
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
