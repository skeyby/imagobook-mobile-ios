import OpenBookCore
import SwiftUI

@MainActor
final class SearchSession: Identifiable {
    let id = UUID()
    let search = DiscoverySearch()
    var autofocus = true
    var anchor: String?
}

struct SearchPanel: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Bool
    @State private var anchor: String?
    @ScaledMetric private var rowHeight: CGFloat = 56
    @ScaledMetric private var headingHeight: CGFloat = 28
    let session: SearchSession
    let maxHeight: CGFloat
    let close: () -> Void
    let select: (ImagoRoute) -> Void

    private var search: DiscoverySearch { session.search }

    var body: some View {
        let request = search.request
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(spacing: 0) {
            #if os(macOS)
            field
            #endif
            content
            #if os(iOS)
            field
            #endif
        }
        .padding(10)
        .background(FeedAppearance.caption(for: scheme), in: shape)
        .clipShape(shape)
        .overlay { FeedOutline(shape: shape) }
        .accessibilityAction(.escape, close)
        .onAppear { anchor = session.anchor }
        .task {
            if session.autofocus { focused = true }
        }
        .task(id: request) {
            guard let request else { return }
            let revision = store.sessionRevision
            await search.load(request) { query in
                let credentials = try await store.authorizedCredentials()
                guard revision == store.sessionRevision, !Task.isCancelled else { throw CancellationError() }
                return try await store.api.search(query, credentials: credentials)
            }
        }
        .onDisappear { search.cancelPending() }
    }

    private var field: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(L10n.text("search.placeholder"), text: Binding(get: { search.query }, set: {
                    anchor = nil
                    search.updateQuery($0)
                }))
                .textFieldStyle(.plain)
                .focused($focused)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .submitLabel(.search)
                .onSubmit { search.submit(); focused = false }
                .accessibilityIdentifier("search-field")
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(FeedAppearance.background(for: scheme), in: Capsule())
            Button(action: close) { Image(systemName: "xmark").font(.body.weight(.medium)) }
                .buttonStyle(FeedCircleButtonStyle.navigation)
                .accessibilityLabel(L10n.text("action.close"))
                .keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder private var content: some View {
        switch search.state {
        case .idle: EmptyView()
        case .loading: ProgressView().accessibilityLabel(L10n.text("search.loading")).padding()
        case .invalid: message(L10n.text("share.searchInvalid"))
        case .unavailable: message(L10n.text("search.unavailable"))
        case .failure:
            HStack {
                message(L10n.text("search.failed"))
                Button(L10n.text("action.retry")) { search.submit() }
            }
        case .results(let results):
            list(results)
        }
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.secondary).padding(12)
    }

    @ViewBuilder private func list(_ results: DiscoveryResults) -> some View {
        let people = (results.profiles ?? []).filter { store.blocks.canInteract($0.id) }
        let tags = results.hashtags ?? []
        let exact = results.missingExactTag(for: search.query)
        let count = people.count + tags.count + (exact == nil ? 0 : 1)
        let headings = (people.isEmpty ? 0 : 1) + (tags.isEmpty && exact == nil ? 0 : 1)
        if count == 0 {
            message(L10n.text("search.empty"))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !people.isEmpty {
                        heading(L10n.text("search.profiles")).id("profiles")
                        ForEach(people) { person in
                            result(.profile(person.id.lowercased())) {
                                PersonAvatarView(url: person.personAvatar, size: 38)
                                    .modifier(FeedCircleFrame(diameter: 38))
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(person.displayName).font(.subheadline.weight(.medium))
                                    Text(person.handle).font(.caption).foregroundStyle(.secondary)
                                }
                            }.id("person-" + person.id)
                        }
                    }
                    if !tags.isEmpty || exact != nil {
                        heading(L10n.text("search.tags")).id("tags")
                        if let exact {
                            tagRow(exact, title: L10n.text("search.open", exact.title), following: false)
                                .id("tag-" + exact.name)
                        }
                        ForEach(tags, id: \.tag) { item in
                            tagRow(item.tag, title: item.tag.title, following: item.following)
                                .id("tag-" + item.tag.name)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $anchor, anchor: .top)
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: listHeight(count: count, headings: headings, people: people.count))
            .padding(.vertical, 4)
        }
    }

    // Keep a full row adjacent to the field when the keyboard reduces the viewport.
    private func listHeight(count: Int, headings: Int, people: Int) -> CGFloat {
        let limit = min(360, maxHeight - 8)
        let rows = max(0, Int((limit - CGFloat(headings) * headingHeight) / rowHeight))
        let visible = min(count, rows)
        let sections = visible <= people ? 1 : headings
        let height = CGFloat(visible) * rowHeight + CGFloat(sections) * headingHeight
        return visible == 0 ? max(0, limit) : height
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 8).frame(minHeight: headingHeight).accessibilityAddTraits(.isHeader)
    }

    private func tagRow(_ tag: PostHashtag, title: String, following: Bool) -> some View {
        let state = store.hashtagFollows.states[tag]
        return result(.hashtag(tag)) {
            Text("#").font(.title3.weight(.medium)).modifier(FeedCircleFrame(diameter: 38))
                .accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.medium))
            if state == .following || (state == nil && following) {
                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.secondary)
                    .accessibilityLabel(L10n.text("search.following"))
            }
        }
    }

    private func result(_ route: ImagoRoute, @ViewBuilder label: () -> some View) -> some View {
        Button {
            session.anchor = anchor
            select(route)
        } label: {
            HStack(spacing: 10, content: label)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
