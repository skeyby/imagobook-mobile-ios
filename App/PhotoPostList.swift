import OpenBookCore
import SwiftUI

/// Neutral canvas and caption paper shared by Home, profiles and post detail.
enum FeedAppearance {
    static let mediaDynamicRange: Image.DynamicRange = .high
    static let portraitDiameter: CGFloat = 88
    static let captionFont: Font = .caption
    static let outlineOpacity: Double = 0.20
    static let outlineWidthPixels: CGFloat = 1

    static func background(for scheme: ColorScheme) -> Color {
        Color(white: scheme == .dark ? 0.08 : 0.94)
    }

    static func caption(for scheme: ColorScheme) -> Color {
        Color(white: scheme == .dark ? 0.12 : 0.995)
    }
}

struct FeedCircleButtonStyle: ButtonStyle {
    static let navigation = Self(diameter: 44)
    static let profile = Self(diameter: 52)

    let diameter: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .modifier(FeedCircleFrame(diameter: diameter))
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

/// Reserve the full stroke over the neutral background, including while avatars load.
struct FeedCircleFrame: ViewModifier {
    let diameter: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.pixelLength) private var pixelLength

    func body(content: Content) -> some View {
        content
            .frame(width: diameter, height: diameter)
            .clipShape(Circle().inset(by: FeedAppearance.outlineWidthPixels * pixelLength))
            .background {
                Circle()
                    .fill(LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color(white: 0.24), Color(white: 0.17)]
                            : [Color(white: 0.92), Color(white: 0.85)],
                        startPoint: .top, endPoint: .bottom
                    ))
            }
            .overlay { FeedOutline(shape: Circle()) }
            .contentShape(Circle())
    }
}

/// Shared inset border for media, captions and profile controls.
struct FeedOutline<Shape: InsettableShape>: View {
    let shape: Shape
    @Environment(\.pixelLength) private var pixelLength

    var body: some View {
        shape.strokeBorder(Color.primary.opacity(FeedAppearance.outlineOpacity),
                           lineWidth: FeedAppearance.outlineWidthPixels * pixelLength)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Home and profiles use the same scrolling container, rows and reaction state.
struct PhotoPostList<Header: View>: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.pixelLength) private var pixelLength
    let feed: PhotoFeed
    let emptyTitle: String
    let onOpenProfile: (PersonReference) -> Void
    let onOpenPost: ((Post, Int, PostContentConsent?) -> Void)?
    let refreshHeader: (() async -> Bool)?
    let onScrollOffsetChange: ((CGFloat) -> Void)?
    @Namespace private var scrollSpace
    @State private var viewportHeight: CGFloat = 0
    private let header: () -> Header

    init(feed: PhotoFeed, emptyTitle: String, onOpenProfile: @escaping (PersonReference) -> Void,
         onOpenPost: ((Post, Int, PostContentConsent?) -> Void)? = nil,
         refreshHeader: (() async -> Bool)? = nil, onScrollOffsetChange: ((CGFloat) -> Void)? = nil,
         @ViewBuilder header: @escaping () -> Header) {
        self.feed = feed
        self.emptyTitle = emptyTitle
        self.onOpenProfile = onOpenProfile
        self.onOpenPost = onOpenPost
        self.refreshHeader = refreshHeader
        self.onScrollOffsetChange = onScrollOffsetChange
        self.header = header
    }

    var body: some View {
        let posts = feed.posts
        let space = scrollSpace
        let viewport = viewportHeight
        ScrollView {
            LazyVStack(spacing: 5 * pixelLength) {
                header()
                ForEach(posts) { post in
                    PostContentView(post: post, onOpenProfile: onOpenProfile, onOpenPost: onOpenPost)
                        .task(id: feed.timeline.nextPage) {
                            guard post.id == posts.last?.id else { return }
                            await store.loadPhotos(feed, reset: false)
                        }
                }
                if let error = feed.errorMessage {
                    VStack(spacing: 12) {
                        Text(error).foregroundStyle(.secondary)
                        Button(feed.needsRestart ? "Ricarica dall’inizio" : "Riprova") {
                            Task { await store.retryPhotos(feed) }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(24)
                } else if feed.timeline.hasLoaded && posts.isEmpty && !feed.isLoading {
                    ContentUnavailableView(emptyTitle, systemImage: "photo", description: Text("I post con immagini o video appariranno qui."))
                        .padding(.vertical, 40)
                }
                if feed.isLoading { ProgressView("Caricamento…").padding(24) }
                if feed.source == .timeline {
                    Color.clear.frame(height: FeedAppearance.portraitDiameter + 24).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { geometry in
                // Clamp rubber banding at both ends so a bounce does not look
                // like a deliberate change of scrolling direction.
                min(max(0, -geometry.frame(in: .named(space)).minY),
                    max(0, geometry.size.height - viewport))
            } action: { onScrollOffsetChange?($0) }
        }
        .coordinateSpace(name: scrollSpace)
        .mediaFeedViewport()
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.height
        } action: { viewportHeight = $0 }
        .background { FeedAppearance.background(for: colorScheme).ignoresSafeArea() }
        .refreshable {
            if let refreshHeader, !(await refreshHeader()) { return }
            await store.loadPhotos(feed, reset: true)
        }
        .task {
            if !feed.timeline.hasLoaded { await store.loadPhotos(feed, reset: true) }
        }
    }
}

/// Shared media, content-warning and reaction presentation for feeds and details.
struct PostContentView: View {
    enum Presentation { case feed, detail }

    /// Geometry changes on each scroll step without invalidating the row body.
    private final class Layout { var frame = CGRect.zero }

    let post: Post
    let onOpenProfile: (PersonReference) -> Void
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.videoFeedViewport) private var viewport
    @Environment(\.videoFeedIsActive) private var feedActive
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openPostText) private var openPostText
    let onOpenPost: ((Post, Int, PostContentConsent?) -> Void)?
    let onConsentChange: ((PostContentConsent?) -> Void)?
    let presentation: Presentation
    @State private var selectedPageIndex: Int
    @State private var revealedContent: PostContentConsent?
    @State private var coverHeight: CGFloat?
    @State private var layout = Layout()
    @State private var likeError: String?

    init(post: Post, onOpenProfile: @escaping (PersonReference) -> Void,
         onOpenPost: ((Post, Int, PostContentConsent?) -> Void)? = nil,
         presentation: Presentation = .feed, initialSelection: Int = 0,
         consent: PostContentConsent? = nil, onConsentChange: ((PostContentConsent?) -> Void)? = nil) {
        self.post = post
        self.onOpenProfile = onOpenProfile
        self.onOpenPost = onOpenPost
        self.presentation = presentation
        self.onConsentChange = onConsentChange
        _selectedPageIndex = State(initialValue: initialSelection)
        _revealedContent = State(initialValue: consent)
    }

    private var content: PostContentConsent { PostContentConsent(post: post) }
    private var currentConsent: PostContentConsent? { post.postCW && !covered ? content : nil }
    private var covered: Bool { post.postCW && revealedContent != content }
    private var hideAction: (() -> Void)? {
        guard post.postCW else { return nil }
        return { hideContent() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if covered || !post.visualMedia.isEmpty {
                media
            } else if let hideAction {
                // A refreshed post can lose all its visual attachments.
                Button("Nascondi contenuto", systemImage: "eye.slash", action: hideAction)
                    .accessibilityIdentifier("content-warning-hide")
                    .padding(12)
            }
            if !covered {
                if presentation == .feed {
                    caption(preview: true)
                        .accessibilityIdentifier("post-caption-\(post.id)")
                } else if !post.postContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    caption(preview: false)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("post-full-text")
                }
                if presentation == .detail {
                    ForEach((post.postAttachments ?? []).filter { !$0.isImage && !$0.isVideo }) { media in
                        if let url = media.publicURL {
                            Link(destination: url) { Label(media.mediaAltText ?? "Apri allegato", systemImage: "paperclip") }
                                .font(.caption).padding(.horizontal, 16).padding(.vertical, 8)
                        } else { Text("Allegato non disponibile").font(.caption).padding(16) }
                    }
                }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { current in
            let previous = layout.frame
            layout.frame = current
            // A change in carousel height alone is not vertical scrolling.
            if previous.height > 0, previous.minY != current.minY,
               viewport.width > 0, viewport.height > 0,
               current.intersection(viewport).isEmpty { hideIfInactive() }
        }
        .onDisappear { hideIfInactive() }
        .onChange(of: content, initial: true) { _, snapshot in
            if revealedContent != snapshot { revealedContent = nil }
        }
        .onChange(of: currentConsent, initial: true) { _, value in onConsentChange?(value) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Post di \(post.postAuthor.personName)")
        .alert("Mi piace", isPresented: Binding(get: { likeError != nil }, set: { if !$0 { likeError = nil } })) {
            Button("Ricarica stato") { updateLike(refreshOnly: true) }
            Button("Chiudi", role: .cancel) { likeError = nil }
        } message: { Text(likeError ?? "") }
    }

    private var media: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        return Group {
            if covered {
                PhotoContentWarningView(photo: post.visualMedia.first, warning: post.postCWText, preferredHeight: coverHeight) {
                    coverHeight = nil
                    selectedPageIndex = 0
                    revealedContent = content
                }
                .id(post.visualMedia.first?.mediaPreviewUrl)
            } else {
                PhotoCarouselView(photos: post.visualMedia, selectedPageIndex: $selectedPageIndex, author: post.postAuthor,
                                  isLiked: store.likes.state(for: post).liked,
                                  isLikePending: store.likes.pending.contains(post.id),
                                  onToggleLike: toggleLike,
                                  onOpenAuthor: { onOpenProfile(post.postAuthor) },
                                  onHideContent: hideAction, usesOriginalImages: presentation == .detail)
            }
        }
        .background { shape.fill(Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.032)) }
        .clipShape(shape)
        .overlay { FeedOutline(shape: shape) }
    }

    @ViewBuilder
    private func caption(preview: Bool) -> some View {
        let document = PostText(post.postContent, baseURL: post.postUri)
        let empty = String(document.text.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if preview, document.destinations.isEmpty, let onOpenPost {
            Button { onOpenPost(post, selectedPageIndex, currentConsent) } label: {
                captionLabel(empty ? AttributedString("Apri post") : previewText(document), preview: true, empty: empty)
            }
            .buttonStyle(.plain)
        } else {
            linkedCaption(document, preview: preview, empty: empty)
        }
    }

    // The entire preview opens the post. A nested Markdown link would intercept the tap.
    private func previewText(_ document: PostText) -> AttributedString {
        var text = document.text
        text.link = nil
        return text
    }

    private func linkedCaption(_ document: PostText, preview: Bool, empty: Bool) -> some View {
        var text = document.text
        var postLinks: Set<URL> = []
        if preview {
            // Give each plain-text line its own native link. Keeping line breaks
            // outside the link also gives accessibility an accurate tap target.
            let plain = String(text.characters)
            let lines = plain.ranges(of: /[^\n\r]+/).compactMap { Range($0, in: text) }
            var lineIndex = 0
            for run in Array(text.runs) where run.link.flatMap({ document.destinations[$0] }) == nil {
                // Runs and lines are ordered. Skip earlier lines once, even for long posts.
                while lineIndex < lines.count && lines[lineIndex].upperBound <= run.range.lowerBound {
                    lineIndex += 1
                }
                for range in lines[lineIndex...] {
                    if range.lowerBound >= run.range.upperBound { break }
                    let lower = max(range.lowerBound, run.range.lowerBound)
                    let upper = min(range.upperBound, run.range.upperBound)
                    guard lower < upper,
                          !String(text[lower..<upper].characters).trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                    let url = URL(string: "imago-caption:\(postLinks.count)")!
                    postLinks.insert(url)
                    text[lower..<upper].link = url
                    text[lower..<upper].foregroundColor = Color.primary
                }
            }
        }
        return captionLabel(text, preview: preview, empty: empty)
            .overlay {
                if preview, onOpenPost != nil {
                    VStack(spacing: 0) {
                        captionPaddingAction.frame(height: 6)
                        HStack(spacing: 0) {
                            captionPaddingAction.frame(width: 16)
                            Spacer(minLength: 0).allowsHitTesting(false)
                            captionPaddingAction.frame(width: 16)
                        }
                        captionPaddingAction.frame(height: 6)
                    }
                    .accessibilityHidden(true)
                }
            }
            .accessibilityActions {
                if preview, let onOpenPost {
                    Button("Apri post") { onOpenPost(post, selectedPageIndex, currentConsent) }
                }
            }
            .environment(\.openURL, OpenURLAction { url in
                if preview && postLinks.contains(url) {
                    onOpenPost?(post, selectedPageIndex, currentConsent)
                    return .handled
                }
                return document.openLink(url, allowExternal: !preview, navigate: openPostText)
            })
    }

    private var captionPaddingAction: some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture { onOpenPost?(post, selectedPageIndex, currentConsent) }
    }

    private func captionLabel(_ text: AttributedString, preview: Bool, empty: Bool) -> some View {
        let shape = CaptionAppendix()
        return Text(text)
            .font(FeedAppearance.captionFont)
            .foregroundStyle(empty ? .secondary : .primary)
            .lineLimit(preview ? 3 : nil)
            .truncationMode(.tail)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 6)
            .frame(minHeight: 44)
            .background { shape.fill(FeedAppearance.caption(for: colorScheme)).allowsHitTesting(false) }
            .overlay { FeedOutline(shape: shape) }
            .contentShape(Rectangle())
            .padding(.bottom, 6)
    }

    private func hideContent() {
        // Keep the entire row's height, including the caption, while covered.
        // Re-covering a post above the viewport must not move the visible feed.
        coverHeight = layout.frame.height > 0 ? layout.frame.height : nil
        revealedContent = nil
    }

    private func hideIfInactive() {
        guard presentation == .feed, post.postCW, revealedContent != nil, feedActive, scenePhase == .active,
              !post.visualMedia.contains(where: { $0.id == store.videos.fullscreenMediaID }) else { return }
        hideContent()
    }

    private func toggleLike() {
        updateLike(refreshOnly: store.likes.needsRefresh.contains(post.id))
    }

    private func updateLike(refreshOnly: Bool) {
        let session = store.sessionRevision
        Task {
            guard session == store.sessionRevision else { return }
            if refreshOnly {
                await store.likes.refresh(post: post, credentials: store.authorizedCredentials)
            } else {
                await store.likes.toggle(post: post, credentials: store.authorizedCredentials)
            }
            guard session == store.sessionRevision else { return }
            likeError = store.likes.errors[post.id]
        }
    }
}

/// A paper-like tab tucked under the photo, with a visible open-top outline.
struct CaptionAppendix: InsettableShape {
    var insetAmount: CGFloat = 0
    func inset(by amount: CGFloat) -> Self {
        var copy = self; copy.insetAmount += amount; return copy
    }
    func path(in rect: CGRect) -> Path {
        let left = rect.minX + 4 + insetAmount
        let right = max(left, rect.maxX - 4 - insetAmount)
        let bottom = rect.maxY - insetAmount
        let radius = max(0, min(6 - insetAmount, (right - left) / 2))
        var path = Path()
        path.move(to: CGPoint(x: left, y: rect.minY - insetAmount))
        path.addLine(to: CGPoint(x: left, y: bottom - radius))
        path.addQuadCurve(to: CGPoint(x: left + radius, y: bottom), control: CGPoint(x: left, y: bottom))
        path.addLine(to: CGPoint(x: right - radius, y: bottom))
        path.addQuadCurve(to: CGPoint(x: right, y: bottom - radius), control: CGPoint(x: right, y: bottom))
        path.addLine(to: CGPoint(x: right, y: rect.minY - insetAmount))
        return path
    }
}
