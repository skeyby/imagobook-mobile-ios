import OpenBookCore
import SwiftUI

/// A native anchored popover lets account rows display a real avatar and size
/// to the name. Very long names truncate only at the available window width.
struct AccountMenuView: View {
    @EnvironmentObject private var store: AppStore
    let instanceHost: String
    let isLoading: Bool
    let availableWidth: CGFloat
    let onOpenProfile: (String) -> Void
    let onSearch: () -> Void
    let onRefresh: () -> Void
    let onSettings: () -> Void
    @ScaledMetric(relativeTo: .body) private var avatarSize = 28

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(instanceHost)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)

            if let person = store.account.person {
                Button { onOpenProfile(person.id) } label: {
                    HStack(spacing: 12) {
                        PersonAvatarView(url: person.personProfile.personAvatar, size: avatarSize)
                            .accessibilityHidden(true)
                            .accessibilityIdentifier("account-profile-avatar")
                        Text(person.displayName)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .accessibilityIdentifier("account-profile-name")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("my-profile")
            } else if store.account.isLoading {
                Label(L10n.text("account.loading"), systemImage: "person.crop.circle")
                    .padding(10)
            }

            if let error = store.account.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                Button {
                    Task { await store.account.load(credentials: store.authorizedCredentials) }
                } label: {
                    row(L10n.text("account.retry"), systemImage: "arrow.clockwise")
                }
                .disabled(store.account.isLoading)
            }

            Button(action: onSearch) { row(L10n.text("search.title"), systemImage: "magnifyingglass") }
                .accessibilityIdentifier("account-search")
            Button(action: onRefresh) { row(L10n.text("action.refresh"), systemImage: "arrow.clockwise") }
                .disabled(isLoading)

            Divider()
            Button(action: onSettings) {
                row(L10n.text("settings.title"), systemImage: "gearshape")
            }
        }
        .buttonStyle(.plain)
        .padding(8)
        .frame(minWidth: 240, maxWidth: max(240, availableWidth - 32))
        .fixedSize(horizontal: true, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("account-popover")
    }

    private func row(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .frame(width: avatarSize)
                .accessibilityHidden(true)
            Text(title).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .contentShape(Rectangle())
    }
}
