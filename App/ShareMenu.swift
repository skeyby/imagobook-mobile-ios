import SwiftUI
import OpenBookCore

enum ShareTarget {
    case person(Person)
    case hashtag(PostHashtag)
    case post(Post)

    var isPost: Bool {
        if case .post = self { return true }
        return false
    }

    @MainActor func canShare(using blocks: PersonBlocks) -> Bool {
        switch self {
        case .person(let person): blocks.canInteract(person.id)
        case .post(let post): blocks.canInteract(post.postAuthor.id)
        case .hashtag: true
        }
    }

    var reference: MessageShare? {
        switch self {
        case .person(let person): UUID(uuidString: person.id).map(MessageShare.person)
        case .hashtag(let tag): .hashtag(tag)
        case .post(let post): UUID(uuidString: post.id).map(MessageShare.post)
        }
    }

    var label: String {
        switch self {
        case .person(let person): person.handle
        case .hashtag(let tag): tag.title
        case .post: L10n.text("post.title")
        }
    }
}

struct ShareMenu: View {
    let target: ShareTarget
    let label: String
    let identifier: String
    var style = FeedCircleButtonStyle.profile
    @EnvironmentObject private var store: AppStore
    private struct Presentation: Identifiable {
        let id = UUID()
        let session: Int
        let target: ShareTarget
        let reference: MessageShare
    }
    @State private var presentation: Presentation?
    @State private var boostRequest: BoostRequest?

    private struct BoostRequest: Identifiable {
        let id = UUID()
        let post: Post
        let remove: Bool
        let session: Int
    }

    private var blockPerson: Person? {
        guard case .person(let person) = target, store.supportsBlock(person) else { return nil }
        return person
    }

    private var menuLabel: String { blockPerson == nil ? label : L10n.text("block.options") }

    @ViewBuilder private var sharingActions: some View {
        if case .post(let post) = target {
            boostAction(post)
        }
        Button(L10n.text("share.internal"), systemImage: "envelope") {
            if let reference = target.reference {
                presentation = Presentation(session: store.sessionRevision, target: target, reference: reference)
            }
        }
        .disabled(target.reference == nil)
        if case .post(let post) = target {
            if ["https", "http"].contains(post.postUri.scheme?.lowercased() ?? ""),
               MarkdownText.allows(post.postUri) {
                ShareLink(item: post.postUri) { externalLabel }
            }
        } else {
            ShareLink(item: target.label) { externalLabel }
        }
    }

    var body: some View {
        Menu {
            if target.canShare(using: store.blocks) {
                sharingActions
            }
            if let blockPerson {
                if !store.blocks.restricted(blockPerson.id) { Divider() }
                BlockButton(id: blockPerson.id, name: blockPerson.displayName)
            }
            if case .post(let post) = target,
               let report = ReportTarget(post: post, viewerID: store.account.person?.id) {
                Divider()
                ReportButton(target: report)
            }
        } label: {
            Image(systemName: (target.isPost || blockPerson != nil) ? "ellipsis" : "square.and.arrow.up")
                .font(.system(size: style.diameter * 0.4, weight: .medium))
        }
        .menuOrder(.fixed)
        .menuStyle(.button).menuIndicator(.hidden)
        .buttonStyle(style)
        .accessibilityLabel(menuLabel)
        .accessibilityIdentifier(identifier)
        .help((target.isPost || blockPerson != nil) ? menuLabel : L10n.text("share.item", target.label))
        .alert(item: $boostRequest) { request in
            let title = request.remove ? L10n.text("boost.undoPrompt") : L10n.text("boost.prompt")
            return Alert(title: Text(title), primaryButton: .default(Text(boostLabel(request.remove))) {
                Task {
                    guard store.sessionRevision == request.session,
                          store.blocks.canInteract(request.post.postAuthor.id),
                          store.boosts.state(for: request.post).active == request.remove else { return }
                    await store.boosts.toggle(post: request.post) {
                        try await store.interactionCredentials(authorID: request.post.postAuthor.id, session: request.session)
                    }
                }
            }, secondaryButton: .cancel())
        }
        .sheet(item: $presentation) { item in
            PrivateShareView(target: item.target, reference: item.reference, session: item.session)
        }
    }

    private func boostLabel(_ active: Bool) -> String {
        active ? L10n.text("boost.undo") : L10n.text("boost.add")
    }

    @ViewBuilder private func boostAction(_ post: Post) -> some View {
        let boosts = store.boosts
        let session = store.sessionRevision
        if boosts.needsRefresh.contains(post.id) {
            Button(L10n.text("action.reloadStatus"), systemImage: "arrow.clockwise") {
                Task {
                    guard store.sessionRevision == session else { return }
                    await boosts.refresh(post: post, credentials: store.authorizedCredentials)
                }
            }
            .disabled(boosts.pending.contains(post.id))
        } else if boosts.canToggle(post) {
            let active = boosts.state(for: post).active
            Button(boostLabel(active), systemImage: "arrow.2.squarepath") {
                boostRequest = BoostRequest(post: post, remove: active, session: session)
            }
            .disabled(boosts.pending.contains(post.id))
        }
    }

    private var externalLabel: some View {
        Label(L10n.text("share.external"), systemImage: "square.and.arrow.up")
    }
}

extension ShareMenu {
    init(post: Post, style: FeedCircleButtonStyle) {
        self.init(target: .post(post), label: L10n.text("post.actions"), identifier: "post-actions", style: style)
    }
}

private struct PrivateShareView: View {
    let target: ShareTarget
    let reference: MessageShare
    let session: Int
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var draft = ShareDraft()
    @State private var recipient: ShareRecipient?
    @State private var query = ""
    @State private var matches: [ShareRecipient] = []
    @State private var searching = false
    @State private var searchError: (any Error)?
    @State private var retry = 0
    @State private var confirmRetry = false
    @State private var discard = false
    @State private var submission: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if target.canShare(using: store.blocks) {
                        preview
                        if let recipient {
                            compose(recipient)
                        } else {
                            search
                        }
                    } else {
                        Text(L10n.text("block.unavailable"))
                    }
                }
                .padding()
            }
            .background { FeedAppearance.background(for: scheme).ignoresSafeArea() }
            .navigationTitle(L10n.text("share.internal"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if draft.text.isEmpty { dismiss() } else { discard = true }
                    } label: { Image(systemName: "xmark") }
                    .buttonStyle(FeedCircleButtonStyle.navigation)
                    .accessibilityLabel(L10n.text("action.cancel"))
                    .disabled(submission != nil)
                }
                .flatBackground()
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 480, minHeight: 420, idealHeight: 520)
        #endif
        .interactiveDismissDisabled(submission != nil || !draft.text.isEmpty)
        .onDisappear { submission?.cancel() }
        .onChange(of: store.sessionRevision) { _, value in if value != session { dismiss() } }
        .alert(L10n.text("draft.discardPrompt"), isPresented: $discard) {
            Button(L10n.text("draft.discard"), role: .destructive) { dismiss() }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        }
        .alert(L10n.text("share.retry"), isPresented: $confirmRetry) {
            Button(L10n.text("action.resend"), role: .destructive) { send(confirmed: true) }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        } message: { Text(L10n.text("share.uncertain")) }
    }

    @ViewBuilder private var preview: some View {
        switch target {
        case .post(let post):
            QuoteCard(preview: post.quotePreview, title: L10n.text("post.title"))
        case .person(let person):
            contact(person.displayName, person.handle, person.personProfile.personAvatar)
        case .hashtag(let tag):
            Text(tag.title).font(.headline)
        }
    }

    private func contact(_ name: String, _ handle: String, _ avatar: URL?) -> some View {
        HStack(spacing: 10) {
            PersonAvatarView(url: avatar, size: 40).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.subheadline.weight(.medium))
                Text(handle).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var availableMatches: [ShareRecipient] {
        matches.filter { store.blocks.canInteract($0.profile.id) }
    }

    private var search: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(L10n.text("share.search"), text: Binding(get: { query }, set: {
                query = $0
                searching = ShareRecipient.searchTerm($0) != nil
                matches = []
                searchError = nil
                retry += 1
            }))
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            if searching {
                ProgressView()
            } else if let searchError {
                Text(searchError.localizedDescription).font(.callout).foregroundStyle(.secondary)
                if !(searchError is ProfileSearchHint) {
                    Button(L10n.text("action.retry")) { retry += 1 }
                }
            } else if availableMatches.isEmpty && ShareRecipient.searchTerm(query) != nil {
                Text(L10n.text("share.empty")).foregroundStyle(.secondary)
            }
            ForEach(availableMatches) { item in
                Button {
                    draft.clearError()
                    recipient = item
                } label: {
                    contact(item.profile.displayName, item.profile.handle, item.profile.personAvatar)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .task(id: retry) { await findRecipients(revision: retry) }
    }

    private func findRecipients(revision: Int) async {
        guard revision == retry else { return }
        matches = []
        searchError = nil
        guard let term = ShareRecipient.searchTerm(query) else {
            searching = false
            return
        }
        searching = true
        defer { if revision == retry { searching = false } }
        do {
            try await Task.sleep(for: .milliseconds(350))
            guard revision == retry, session == store.sessionRevision else { return }
            if store.account.person == nil { await store.account.load(credentials: credentials) }
            try Task.checkCancellation()
            guard let id = store.account.person?.id, let account = UUID(uuidString: id) else {
                throw OpenBookError.message(store.account.errorMessage ?? L10n.text("share.unavailable"))
            }
            let auth = try await credentials()
            let people = try await store.api.searchProfiles(query: term, credentials: auth)
            guard !Task.isCancelled, revision == retry, session == store.sessionRevision else { return }
            matches = ShareRecipient.candidates(people, excluding: account)
        } catch {
            if !Task.isCancelled, revision == retry, session == store.sessionRevision {
                searchError = error
            }
        }
    }

    private func compose(_ item: ShareRecipient) -> some View {
        @Bindable var draft = draft
        return VStack(alignment: .leading, spacing: 14) {
            Divider()
            Text(L10n.text("share.to")).font(.caption).foregroundStyle(.secondary)
            HStack {
                contact(item.profile.displayName, item.profile.handle, item.profile.personAvatar)
                Spacer()
                Button(L10n.text("share.change")) { matches = []; recipient = nil }
            }
            if !store.blocks.canInteract(item.profile.id) {
                Text(L10n.text("block.unavailable")).foregroundStyle(.secondary)
            }
            TextField(L10n.text("share.note"), text: $draft.text, axis: .vertical)
                .lineLimit(2...8).textFieldStyle(.roundedBorder)
            if draft.tooLong { Text(L10n.text("share.limit")).foregroundStyle(.red) }
            Text(L10n.text("share.hint")).font(.caption).foregroundStyle(.secondary)
            if let error = draft.errorMessage { Text(error).font(.callout).foregroundStyle(.red) }
            HStack {
                Spacer()
                if submission != nil { ProgressView() }
                Button {
                    if draft.needsConfirmation(for: item.id) { confirmRetry = true }
                    else { send(confirmed: false) }
                } label: { Image(systemName: "paperplane").font(.headline) }
                .buttonStyle(FeedCircleButtonStyle.profile)
                .disabled(draft.tooLong || draft.sent || !store.blocks.canInteract(item.profile.id))
                .accessibilityLabel(L10n.text("share.send"))
                .help(L10n.text("share.send"))
            }
        }
        .disabled(submission != nil)
    }

    private func credentials() async throws -> Credentials {
        guard session == store.sessionRevision else { throw CancellationError() }
        let auth = try await store.authorizedCredentials()
        try Task.checkCancellation()
        guard session == store.sessionRevision else { throw CancellationError() }
        return auth
    }

    private func send(confirmed: Bool) {
        guard let recipient, submission == nil, store.blocks.canInteract(recipient.profile.id), target.canShare(using: store.blocks) else { return }
        submission = Task {
            defer { submission = nil }
            await draft.send(reference, to: recipient.id, api: store.api, confirmRetry: confirmed) {
                let auth = try await credentials()
                guard store.blocks.canInteract(recipient.profile.id), target.canShare(using: store.blocks) else {
                    throw CancellationError()
                }
                return auth
            }
            if draft.sent, !Task.isCancelled, session == store.sessionRevision {
                draft.text = ""
                dismiss()
            }
        }
    }
}
