import OpenBookCore
import SwiftUI

struct PostDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var detail: PostDetail
    @State private var comments: CommentFeed
    @State private var consent: PostContentConsent?
    @State private var reports = ReportPresentation()
    @State private var reportSent = false
    @State private var confirmRetry = false
    @FocusState private var writing: Bool
    @Bindable var composer: CommentComposer
    let source: Post
    let selection: Int
    let account: AccountNavigation
    let openQuote: (Post) -> Void

    init(source: Post, selection: Int, consent: PostContentConsent?, api: APIClient,
         account: AccountNavigation, composer: CommentComposer, openQuote: @escaping (Post) -> Void) {
        self.openQuote = openQuote
        self.composer = composer
        self.source = source
        self.selection = selection
        self.account = account
        _detail = State(initialValue: PostDetail(postID: source.id, api: api))
        _comments = State(initialValue: CommentFeed(postID: source.id, api: api))
        _consent = State(initialValue: consent)
    }

    private var contentVisible: Bool {
        guard let post = detail.post, !store.blocks.restricted(post.postAuthor.id) else { return false }
        return !post.postCW || consent == PostContentConsent(post: post)
    }

    var body: some View {
        @Bindable var reports = reports
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let post = detail.post, store.blocks.restricted(post.postAuthor.id) {
                    ContentUnavailableView(L10n.text("post.unavailable"), systemImage: "lock")
                        .padding(.vertical, 40)
                } else if let post = detail.post {
                    if contentVisible && post.visualMedia.isEmpty {
                        HStack {
                            AuthorName(author: post.postAuthor, open: account.openAuthor)
                            Spacer()
                            ShareMenu(post: post, style: .navigation)
                        }
                        .padding(16)
                    }
                    PostContentView(post: post, onOpenProfile: account.openAuthor, presentation: .detail,
                                    initialSelection: selection, consent: consent, onConsentChange: { consent = $0 })
                    if let message = detail.errorMessage { readError(message, retry: refresh) }
                    if contentVisible {
                        if let error = store.boosts.errors[post.id] {
                            Text(error).font(.callout).foregroundStyle(.red).padding(.horizontal, 16)
                        }
                        if let original = post.quotedPost, !store.blocks.hides(original) {
                            Button { openQuote(original) } label: {
                                QuoteCard(preview: original.quotePreview)
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 16)
                            .accessibilityIdentifier("post-quote")
                        }
                        commentContent(post)
                    }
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
        .environment(reports)
        .sheet(item: $reports.request, onDismiss: {
            reportSent = reports.submitted
            reports.submitted = false
        }) { request in
            ReportView(request: request) {
                reports.submitted = true
                reports.request = nil
            }
        }
        .alert(L10n.text("report.success"), isPresented: $reportSent) {
            Button(L10n.text("action.ok"), role: .cancel) {}
        }
        .accessibilityIdentifier("post-detail")
        .accountRefresh(account, isLoading: detail.isLoading || comments.isLoading || composer.isSending, action: refresh)
        .task { if detail.post == nil { await refresh() } }
        .task(id: contentVisible) {
            if contentVisible && !comments.hasLoaded { await loadComments(reset: true) }
        }
        .onChange(of: contentVisible) { _, allowed in
            if !allowed { comments.reset() }
        }
    }

    private var canComment: Bool {
        contentVisible && store.blocks.canInteract(source.postAuthor.id) && comments.availability == .available && detail.post?.postVisibility != "direct"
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

    private func commentContent(_ post: Post) -> some View {
        let rows = CommentThread.rows(in: comments.comments)
        let parents = Dictionary(comments.comments.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        return LazyVStack(alignment: .leading, spacing: 0) {
            Text(L10n.text("comments.title")).font(.headline).padding(.bottom, 12)
                .accessibilityAddTraits(.isHeader)
            ForEach(rows) { row in
                CommentRowView(row: row,
                               reportTarget: ReportTarget(post: post, comment: row.comment, viewerID: store.account.person?.id),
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
        let boostRevision = store.boosts.revision
        let alreadyLoaded = detail.post != nil
        guard !detail.isLoading else { return }
        let result = await detail.load(credentials: store.authorizedCredentials)
        guard session == store.sessionRevision else { return }
        if result != nil || detail.isUnavailable { store.photoFeeds.reconcile(detail) }
        if let fresh = result {
            store.likes.ingest([fresh], ifRevision: revision)
            store.boosts.ingest([fresh], ifRevision: boostRevision)
            if alreadyLoaded && contentVisible { await loadComments(reset: true) }
        }
        if detail.post == nil { comments.reset() }
    }

    private func loadComments(reset: Bool, retry: Bool = false) async {
        guard contentVisible else { return }
        await comments.load(reset: reset, retry: retry, credentials: store.authorizedCredentials)
    }
}

struct PostMetadata: View {
    let post: Post
    let selectedIndex: Int

    private var exif: MediaExif? {
        let media = post.visualMedia
        guard !media.isEmpty else { return nil }
        let current = media[min(selectedIndex, media.count - 1)]
        return current.isImage ? current.mediaExif : nil
    }

    var body: some View {
        Group {
            if let exif, !exif.isEmpty {
                let lines = [exif.lens, exif.settings, exif.additional].compactMap { $0 }
                let besidePost = exif.camera == nil ? 2 : 1
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            if let camera = exif.camera {
                                HStack(spacing: 5) {
                                    Image(systemName: "camera").accessibilityHidden(true)
                                    Text(verbatim: camera).fontWeight(.semibold)
                                }
                            }
                            ForEach(lines.indices.prefix(besidePost), id: \.self) { index in
                                Text(verbatim: lines[index])
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        postInfo
                    }
                    // Longer settings below the two columns can use the full width.
                    ForEach(lines.indices.dropFirst(besidePost), id: \.self) { index in
                        Text(verbatim: lines[index])
                    }
                }
            } else {
                postInfo.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .font(.caption)
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityIdentifier("post-metadata")
    }

    private var postInfo: some View {
        VStack(alignment: .trailing, spacing: 5) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { publication }
                VStack(alignment: .trailing, spacing: 5) { publication }
            }
            if let location = post.postAttributes.postLocation?.label {
                metadataRow("mappin") { Text(location) }
            }
        }
        .multilineTextAlignment(.trailing)
    }

    @ViewBuilder private var publication: some View {
        if let app = post.postGenerator?.label {
            Text(L10n.text("post.via", app)).foregroundStyle(.secondary)
        }
        if let date = post.publishedDate {
            metadataRow("clock") {
                Text(date, format: .dateTime.day().month().year().hour().minute())
            }
        }
    }

    private func metadataRow(_ icon: String, @ViewBuilder text: () -> Text) -> some View {
        HStack(spacing: 6) {
            text()
            Image(systemName: icon).frame(width: 16).accessibilityHidden(true)
        }
    }
}

private struct AuthorName: View {
    let author: PersonReference
    var open: ((PersonReference) -> Void)? = nil

    var body: some View {
        if let open, !author.isDeleted {
            Button { open(author) } label: { badge }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.text("profile.openNamed", author.displayName))
        } else {
            badge
        }
    }

    private var badge: some View {
        HStack(spacing: 8) {
            PersonAvatarView(url: author.personAvatar, size: 24).accessibilityHidden(true)
            Text(author.displayName)
                .font(.caption.weight(.medium))
        }
    }
}

struct QuoteCard: View {
    let preview: Post.QuotePreview
    var title: String? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(title ?? L10n.text("post.quoted"), systemImage: "quote.opening")
                Spacer()
                if title == nil { Image(systemName: "chevron.right").accessibilityHidden(true) }
            }
            .foregroundStyle(.secondary)
            switch preview {
            case .warning(let warning):
                Label(warning, systemImage: "eye.slash")
            case let .content(author, excerpt, url, isVideo):
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        AuthorName(author: author)
                        if !excerpt.characters.isEmpty {
                            Text(excerpt).lineLimit(3)
                        }
                    }
                    Spacer(minLength: 0)
                    if let url {
                        RemoteImage(url: url, pixelBudget: .icon) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() }
                            else { Image(systemName: isVideo ? "video" : "photo") }
                        }
                        .id(url)
                        .frame(width: 60, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .accessibilityHidden(true)
                    }
                }
            }
        }
        .font(.caption)
        .multilineTextAlignment(.leading)
        .padding(12)
        .background(FeedAppearance.caption(for: colorScheme), in: shape)
        .overlay { FeedOutline(shape: shape) }
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }
}

private struct CommentRowView: View {
    @EnvironmentObject private var store: AppStore
    let row: CommentThread.Row
    let reportTarget: ReportTarget?
    let parent: Comment?
    let onOpenProfile: (PersonReference) -> Void
    @Environment(\.pixelLength) private var pixelLength
    @State private var selectedAttachment = 0

    private var comment: Comment { row.comment }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if row.parentUnavailable || row.depth > 3 {
                let author = parent.flatMap {
                    $0.commentHidden == true || store.blocks.restricted($0.commentAuthor.id) ? nil : $0.commentAuthor.personName
                }
                Text(author.map { L10n.text("comment.inReplyTo", $0) } ?? L10n.text("comment.noParent"))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if comment.commentHidden == true || store.blocks.restricted(comment.commentAuthor.id) {
                Label(L10n.text("comment.hidden"), systemImage: "eye.slash")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                visibleContent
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

    @ViewBuilder private var visibleContent: some View {
        HStack {
            AuthorName(author: comment.commentAuthor, open: onOpenProfile)
            Spacer(minLength: 4)
            if let reportTarget {
                Menu {
                    ReportButton(target: reportTarget)
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(L10n.text("comment.actions"))
                .menuIndicator(.hidden)
                #if os(macOS)
                .menuStyle(.borderlessButton)
                .fixedSize()
                #else
                .buttonStyle(.plain)
                #endif
            }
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
}
