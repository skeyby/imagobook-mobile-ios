import OpenBookCore
import SwiftUI

struct PostDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var detail: PostDetail
    @State private var comments: CommentFeed
    @State private var consent: PostContentConsent?
    @State private var confirmRetry = false
    @FocusState private var writing: Bool
    @Bindable var composer: CommentComposer
    let source: Post
    let selection: Int
    let account: AccountNavigation

    init(source: Post, selection: Int, consent: PostContentConsent?, api: APIClient,
         account: AccountNavigation, composer: CommentComposer) {
        self.composer = composer
        self.source = source
        self.selection = selection
        self.account = account
        _detail = State(initialValue: PostDetail(postID: source.id, api: api))
        _comments = State(initialValue: CommentFeed(postID: source.id, api: api))
        _consent = State(initialValue: consent)
    }

    private var commentsAllowed: Bool {
        detail.post.map { !$0.postCW || consent == PostContentConsent(post: $0) } ?? false
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let post = detail.post {
                    PostContentView(post: post, onOpenProfile: account.openAuthor, presentation: .detail,
                                    initialSelection: selection, consent: consent, onConsentChange: { consent = $0 })
                    if let message = detail.errorMessage { readError(message, retry: refresh) }
                    if commentsAllowed { commentContent }
                } else if let message = detail.errorMessage {
                    ContentUnavailableView {
                        Label(L10n.text("post.unavailable"), systemImage: "photo")
                    } description: { Text(message) } actions: {
                        Button(L10n.text("post.retry")) { Task { await refresh() } }
                    }
                    .padding(.vertical, 40)
                }
                if detail.isLoading { ProgressView(L10n.text("posts.loading")).padding(24) }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if canComment { commentBar }
        }
        .mediaFeedViewport()
        .background { FeedAppearance.background(for: colorScheme).ignoresSafeArea() }
        .navigationTitle(L10n.text("post.title"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
        .accessibilityIdentifier("post-detail")
        .accountRefresh(account, isLoading: detail.isLoading || comments.isLoading || composer.isSending, action: refresh)
        .task { if detail.post == nil { await refresh() } }
        .task(id: commentsAllowed) {
            if commentsAllowed && !comments.hasLoaded { await loadComments(reset: true) }
        }
        .onChange(of: commentsAllowed) { _, allowed in
            if !allowed { comments.reset() }
        }
    }

    private var canComment: Bool {
        commentsAllowed && comments.availability == .available && detail.post?.postVisibility != "direct"
    }

    private var commentBar: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            if let message = composer.message {
                Text(message).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(L10n.text("comment.placeholder"), text: $composer.text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .lineLimit(1...4)
                    .focused($writing)
                    .disabled(composer.isSending)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(FeedAppearance.caption(for: colorScheme), in: shape)
                    .overlay { FeedOutline(shape: shape) }
                Button {
                    if composer.uncertain { confirmRetry = true }
                    else { sendComment() }
                } label: {
                    if composer.isSending { ProgressView().controlSize(.small) }
                    else { Image(systemName: "arrow.up").font(.headline) }
                }
                .buttonStyle(FeedCircleButtonStyle.navigation)
                .accessibilityLabel(L10n.text("comment.send"))
                .help(L10n.text("comment.send"))
                .disabled(!composer.hasDraft || composer.isSending || detail.isLoading)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(FeedAppearance.background(for: colorScheme))
        .alert(L10n.text("comment.resend"), isPresented: $confirmRetry) {
            Button(L10n.text("action.resend")) { sendComment(confirmRetry: true) }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text("comment.duplicateWarning"))
        }
    }

    private func sendComment(confirmRetry: Bool = false) {
        let session = store.sessionRevision
        Task {
            guard session == store.sessionRevision, canComment, !detail.isLoading else { return }
            var needsReload = false
            let sent = await composer.send(confirmRetry: confirmRetry, onCreated: { created in
                guard session == store.sessionRevision, canComment else { return }
                if let created { comments.appendCreated(created) }
                else { needsReload = !comments.hasNext }
            }) {
                let credentials = try await store.authorizedCredentials()
                guard session == store.sessionRevision, canComment else { throw CancellationError() }
                return credentials
            }
            guard sent, session == store.sessionRevision, canComment else { return }
            writing = false
            if needsReload { await loadComments(reset: true) }
        }
    }

    private var commentContent: some View {
        let rows = CommentThread.rows(in: comments.comments)
        let parents = Dictionary(comments.comments.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        return LazyVStack(alignment: .leading, spacing: 0) {
            Text(L10n.text("comments.title")).font(.headline).padding(.bottom, 12)
                .accessibilityAddTraits(.isHeader)
            ForEach(rows) { row in
                CommentRowView(row: row,
                               parent: row.comment.commentParentId.flatMap { parents[$0.lowercased()] },
                               onOpenProfile: account.openAuthor)
                    .task(id: comments.nextPage) {
                        if row.id == rows.last?.id { await loadComments(reset: false) }
                    }
            }
            if comments.isLoading { ProgressView(L10n.text("comments.loading")).padding(.vertical, 16) }
            if let error = comments.errorMessage {
                readError(error) { await loadComments(reset: comments.needsRestart || !comments.hasLoaded, retry: true) }
            } else if comments.availability == .unsupported {
                Text(L10n.text("comments.unsupported"))
                    .foregroundStyle(.secondary)
            } else if comments.hasLoaded && rows.isEmpty {
                Text(L10n.text("comments.empty")).foregroundStyle(.secondary)
            }
            if comments.hasLoaded && comments.availability == .available {
                Text(L10n.text("comments.remoteHint"))
                    .font(.caption2).foregroundStyle(.secondary).padding(.top, 16)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("post-comments")
    }

    private func readError(_ message: String, retry: @escaping () async -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message).foregroundStyle(.secondary)
            Button(L10n.text("action.retry")) { Task { await retry() } }.buttonStyle(.bordered)
        }.padding(16)
    }

    private func refresh() async {
        let session = store.sessionRevision
        let revision = store.likes.revision
        let alreadyLoaded = detail.post != nil
        if let fresh = await detail.load(credentials: store.authorizedCredentials), session == store.sessionRevision {
            store.likes.ingest([fresh], ifRevision: revision)
            if alreadyLoaded && commentsAllowed { await loadComments(reset: true) }
        }
        if detail.post == nil { comments.reset() }
    }

    private func loadComments(reset: Bool, retry: Bool = false) async {
        guard commentsAllowed else { return }
        await comments.load(reset: reset, retry: retry, credentials: store.authorizedCredentials)
    }
}

private struct CommentRowView: View {
    let row: CommentThread.Row
    let parent: Comment?
    let onOpenProfile: (PersonReference) -> Void
    @Environment(\.pixelLength) private var pixelLength
    @State private var selectedAttachment = 0

    private var comment: Comment { row.comment }
    private var authorName: String {
        comment.commentAuthor.personName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? comment.commentAuthor.personUsername : comment.commentAuthor.personName
    }

    private var authorBadge: some View {
        HStack(spacing: 8) {
            PersonAvatarView(url: comment.commentAuthor.personAvatar, size: 24).accessibilityHidden(true)
            Text(authorName).font(.caption.weight(.medium))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if row.parentUnavailable || row.depth > 3 {
                Text(parent.map { L10n.text("comment.inReplyTo", $0.commentAuthor.personName) } ?? L10n.text("comment.noParent"))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if comment.commentAuthor.isDeleted {
                authorBadge
            } else {
                Button { onOpenProfile(comment.commentAuthor) } label: { authorBadge }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.text("profile.openNamed", authorName))
            }
            SocialText(source: comment.commentContent, baseURL: comment.commentUri)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            if comment.commentEditedAt != nil { Text(L10n.text("post.edited")).font(.caption2).foregroundStyle(.secondary) }
            let attachments = comment.commentAttachments ?? []
            let visual = attachments.filter { $0.isImage || $0.isVideo }
            if !visual.isEmpty {
                PhotoCarouselView(photos: visual, selectedPageIndex: $selectedAttachment)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            ForEach(attachments.filter { !$0.isImage && !$0.isVideo }) { media in
                if let url = media.publicURL {
                    Link(destination: url) { Label(media.mediaAltText ?? L10n.text("attachment.open"), systemImage: "paperclip") }
                        .font(.caption)
                } else { Text(L10n.text("attachment.unavailable")).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .environment(\.openURL, OpenURLAction { url in MarkdownText.allows(url) ? .systemAction(url) : .discarded })
        .padding(.vertical, 12)
        .padding(.leading, CGFloat(min(row.depth, 3)) * 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) {
            if row.depth > 0 {
                Rectangle().fill(.primary.opacity(0.08)).frame(width: pixelLength)
                    .padding(.leading, CGFloat(min(row.depth, 3) - 1) * 12)
                    .padding(.vertical, 12).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.depth > 0 ? L10n.text("comment.depth", row.depth) : L10n.text("comment.label"))
        .accessibilityIdentifier("comment-\(comment.id)")
    }
}
