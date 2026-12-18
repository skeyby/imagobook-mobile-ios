import OpenBookCore
import SwiftUI

struct PhotoProfileView: View {
    @EnvironmentObject private var store: AppStore
    @State private var profile: PersonProfile
    @State private var feed: PhotoFeed
    let onOpenProfile: (PersonReference) -> Void

    init(personID: String, api: APIClient, onOpenProfile: @escaping (PersonReference) -> Void) {
        _profile = State(initialValue: PersonProfile(source: .person(personID), api: api))
        _feed = State(initialValue: PhotoFeed(source: .person(personID), api: api))
        self.onOpenProfile = onOpenProfile
    }

    var body: some View {
        PhotoPostList(feed: feed, emptyTitle: "Nessuna foto o video disponibile",
                      onOpenProfile: onOpenProfile, refreshHeader: loadProfile) {
            PhotoProfileHeader(profile: profile, reload: loadProfile)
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
                    Text(ProfileBiography(summary, baseURL: person.personUri).text)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("profile-biography")
                        .environment(\.openURL, OpenURLAction { url in
                            ProfileBiography.allows(url) ? .systemAction(url) : .discarded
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
