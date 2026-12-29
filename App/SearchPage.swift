import OpenBookCore
import SwiftUI

struct SearchPage: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var search = DiscoverySearch()
    @State private var autofocus = true
    @State private var anchor: String?
    @ScaledMetric private var rowHeight: CGFloat = 56
    let select: (ImagoRoute) -> Void

    private var tab: SearchTab { search.tab }

    var body: some View {
        let request = search.request
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                BackButton { dismiss() }
                field
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            if !search.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                tabs
            }
            content
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(FeedAppearance.background(for: scheme).ignoresSafeArea())
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .onAppear {
            store.videos.suspendForOverlay()
            search.resumeIfNeeded()
        }
        .onDisappear {
            store.videos.resumeAfterOverlay()
            search.cancelPending()
        }
        .task {
            if autofocus {
                focused = true
                autofocus = false
            }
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
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            tabButton(.all, title: L10n.text("search.all"))
            tabButton(.profiles, title: L10n.text("search.profiles"))
            tabButton(.hashtags, title: L10n.text("search.tags"))
        }
        .background(alignment: .bottom) { Divider() }
        .padding(.horizontal, 6)
    }

    private func tabButton(_ value: SearchTab, title: String) -> some View {
        Button {
            guard tab != value else { return }
            anchor = nil
            search.selectTab(value)
        } label: {
            Text(title)
                .font(.subheadline.weight(tab == value ? .semibold : .regular))
                .foregroundStyle(tab == value ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity, minHeight: 34)
                .overlay(alignment: .bottom) {
                    if tab == value {
                        Capsule().fill(.primary).frame(height: 2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == value ? .isSelected : [])
    }

    private func update(_ text: String) {
        anchor = nil
        search.updateQuery(text)
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(L10n.text("search.placeholder"), text: Binding(get: { search.query }, set: update))
                .textFieldStyle(.plain)
                .focused($focused)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .submitLabel(.search)
                .onSubmit { search.submit(); focused = false }
                .accessibilityIdentifier("search-field")
            if !search.query.isEmpty {
                Button { update(""); focused = true } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.text("search.clear"))
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(FeedAppearance.caption(for: scheme), in: Capsule())
        .overlay { FeedOutline(shape: Capsule()) }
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
        let exact = results.missingExactTag(for: search.query)
        let allTags = results.hashtags ?? []
        if tab == .all && !people.isEmpty && !allTags.isEmpty {
            GeometryReader { viewport in
                // The field and tabs are outside this viewport. Reserve a full row
                // for each profile and count “Open #…” as one of the hashtag rows.
                let capacity = Int(viewport.size.height / rowHeight)
                let tagSlots = max(3, capacity - people.count)
                let limit = tagSlots - (exact == nil ? 0 : 1)
                resultList(people: people, tags: allTags.prefix(limit), exact: exact, next: nil)
            }
            .padding(.vertical, 4)
        } else {
            resultList(people: people, tags: allTags[...], exact: exact, next: results.next)
                .padding(.vertical, 4)
        }
    }

    @ViewBuilder private func resultList(people: [PersonReference], tags: ArraySlice<DiscoveryResults.Tag>,
                                         exact: PostHashtag?, next: URL?) -> some View {
        if people.isEmpty && tags.isEmpty && exact == nil && next == nil {
            message(L10n.text("search.empty"))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    tagRows(tags, exact: exact)
                    profileRows(people)
                    if let next {
                        switch search.pageError {
                        case .expired:
                            Button(L10n.text("action.restart")) { anchor = nil; search.restart() }
                                .frame(maxWidth: .infinity, minHeight: 44)
                        case .failed:
                            Button(L10n.text("action.retry")) { search.loadMore(next, retry: true) }
                                .frame(maxWidth: .infinity, minHeight: 44)
                        case nil:
                            ProgressView()
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .accessibilityLabel(L10n.text("search.loading"))
                                .task(id: next) { search.loadMore(next) }
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .id(tab)
            .scrollPosition(id: $anchor, anchor: .top)
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func profileRows(_ people: [PersonReference]) -> some View {
        ForEach(people) { person in
            result(.profile(person.id.lowercased())) {
                PersonAvatarView(url: person.personAvatar, size: 38)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.displayName).font(.subheadline.weight(.medium))
                    Text(person.handle).font(.caption).foregroundStyle(.secondary)
                }
            }.id("person-" + person.id)
        }
    }

    @ViewBuilder private func tagRows(_ tags: ArraySlice<DiscoveryResults.Tag>, exact: PostHashtag?) -> some View {
        if let exact {
            tagRow(exact, title: L10n.text("search.open", exact.title), following: false)
                .id("tag-" + exact.name)
        }
        ForEach(tags, id: \.tag) { item in
            tagRow(item.tag, title: item.tag.title, following: item.following)
                .id("tag-" + item.tag.name)
        }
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
            focused = false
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
