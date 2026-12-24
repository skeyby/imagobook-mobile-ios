import OpenBookCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

struct PhotoCarouselView: View {
    @EnvironmentObject private var store: AppStore
    let photos: [Media]
    @Binding var selectedPageIndex: Int
    var author: PersonReference? = nil
    var isLiked = false
    var isLikePending = false
    var onToggleLike: (() -> Void)? = nil
    var onOpenAuthor: (() -> Void)? = nil
    var onHideContent: (() -> Void)? = nil
    @Environment(PhotoZoom.self) private var zoom
    @State private var loadedAspectRatios: [String: CGFloat] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(macOS)
    @Environment(\.videoFeedViewport) private var videoViewport
    @Environment(\.videoFeedIsActive) private var videoFeedActive
    @Environment(\.scenePhase) private var scenePhase
    #endif

    private var selectedIndex: Int { min(selectedPageIndex, max(0, photos.count - 1)) }
    private var selection: Binding<Int> {
        Binding(get: { selectedIndex }, set: { index in
            guard photos.indices.contains(index) else { return }
            selectedPageIndex = index
        })
    }

    private var aspectRatio: CGFloat {
        guard !photos.isEmpty else { return 1 }
        let photo = photos[selectedIndex]
        if let ratio = loadedAspectRatios[photo.id] { return ratio }
        guard let width = photo.mediaWidth, let height = photo.mediaHeight, width > 0, height > 0 else { return photo.isVideo ? 16 / 9 : 1 }
        return CGFloat(width) / CGFloat(height)
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                if photos.count == 1, let photo = photos.first {
                    page(photo, geometry: geometry)
                } else if photos.count > 1 {
                    #if os(iOS)
                    TabView(selection: selection) {
                        ForEach(photos.indices, id: \.self) { index in
                            page(photos[index], geometry: geometry)
                                .tag(index)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    #else
                    MacPhotoPager(count: photos.count, selection: selection) { index in
                        page(photos[index], geometry: geometry)
                            // Each NSHostingController is a separate SwiftUI root.
                            .environmentObject(store)
                            .environment(zoom)
                            .environment(\.videoFeedViewport, videoViewport)
                            .environment(\.videoFeedIsActive, videoFeedActive)
                            .environment(\.scenePhase, scenePhase)
                    }
                    #endif
                }

                if !videoControlsVisible {
                    HStack(spacing: 8) {
                        Group {
                            if let author { PhotoAuthorBadge(author: author, onOpen: onOpenAuthor) }
                            else { Color.clear.frame(width: 0, height: 1) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .allowsHitTesting(onOpenAuthor != nil && author?.isDeleted != true)

                        if photos.count > 1 { pageControls.fixedSize() }

                        Color.clear.frame(height: 34)
                            .overlay(alignment: .trailing) {
                                if isLiked {
                                    Image(systemName: "heart.fill")
                                        .font(.system(size: 20, weight: .regular))
                                        .foregroundStyle(.red)
                                        .frame(width: 34, height: 34)
                                        .background(.ultraThinMaterial, in: Circle())
                                        .accessibilityLabel(L10n.text("like.confirmed"))
                                        .accessibilityIdentifier("post-like-indicator")
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .allowsHitTesting(false)
                    }
                    .padding(12)
                }
            }
            .overlay(alignment: .topLeading) {
                if photos.indices.contains(selectedIndex), !photos[selectedIndex].isVideo, let onHideContent {
                    Button(action: onHideContent) {
                        Image(systemName: "eye.slash")
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.text("warning.hide"))
                    .accessibilityIdentifier("content-warning-hide")
                    .padding(12)
                }
            }
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .onChange(of: photos.map(\.id)) { previous, current in
            let selectedID = previous.indices.contains(selectedPageIndex) ? previous[selectedPageIndex] : nil
            selectedPageIndex = selectedID.flatMap { current.firstIndex(of: $0) } ?? 0
            loadedAspectRatios = loadedAspectRatios.filter { current.contains($0.key) }
        }
    }

    private func page(_ photo: Media, geometry: GeometryProxy) -> some View {
        let size = geometry.size
        return Group {
            if photo.isVideo {
                PostVideoView(media: photo, isSelected: photos.indices.contains(selectedIndex) && photos[selectedIndex].id == photo.id,
                              isLiked: isLiked, isLikePending: isLikePending, onToggleLike: onToggleLike,
                              onHideContent: onHideContent) { ratio in
                    recordAspectRatio(ratio, for: photo)
                }
                .id(photo.id + photo.mediaUrl.absoluteString)
            } else {
                RemotePhotoView(photo: photo, width: size.width, isLiked: isLiked,
                                isLikePending: isLikePending, onToggleLike: onToggleLike,
                                frameInWindow: { geometry.frame(in: .global) }) { ratio in
                    recordAspectRatio(ratio, for: photo)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
    }

    private func recordAspectRatio(_ ratio: CGFloat, for media: Media) {
        guard ratio.isFinite, ratio > 0,
              abs((loadedAspectRatios[media.id] ?? 0) - ratio) > 0.00001 else { return }
        loadedAspectRatios[media.id] = ratio
    }

    private var videoControlsVisible: Bool {
        photos.indices.contains(selectedIndex) && photos[selectedIndex].isVideo &&
            store.videos.mediaID == photos[selectedIndex].id && store.videos.showsControls && !store.videos.failed
    }

    private var pageControls: some View {
        HStack(spacing: 16) {
            Button { move(-1) } label: { Image(systemName: "chevron.left") }
                .disabled(selectedIndex == 0)
                .accessibilityLabel(photos.contains(where: \.isVideo) ? L10n.text("carousel.previousMedia") : L10n.text("carousel.previousPhoto"))
            Text(verbatim: "\(selectedIndex + 1) / \(photos.count)")
                .monospacedDigit()
                .accessibilityLabel(photos.contains(where: \.isVideo)
                    ? L10n.text("carousel.attachmentPosition", selectedIndex + 1, photos.count)
                    : L10n.text("carousel.photoPosition", selectedIndex + 1, photos.count))
            Button { move(1) } label: { Image(systemName: "chevron.right") }
                .disabled(selectedIndex == photos.count - 1)
                .accessibilityLabel(photos.contains(where: \.isVideo) ? L10n.text("carousel.nextMedia") : L10n.text("carousel.nextPhoto"))
        }
        .font(.subheadline.bold())
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
    }

    private func move(_ offset: Int) {
        let index = selectedIndex + offset
        guard photos.indices.contains(index) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            selectedPageIndex = index
        }
    }
}

private struct PhotoAuthorBadge: View {
    let author: PersonReference
    let onOpen: (() -> Void)?
    @ScaledMetric(relativeTo: .caption) private var avatarSize = 24

    private var name: String {
        author.personName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? author.personUsername : author.personName
    }

    var body: some View {
        Group {
            if let onOpen, !author.isDeleted {
                Button(action: onOpen) { badge }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L10n.text("profile.openWithHandle", name, author.handle))
            } else {
                badge
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(author.isDeleted ? L10n.text("post.authorDeleted", name) : L10n.text("post.author", name, author.handle))
            }
        }
        .accessibilityIdentifier("photo-author")
    }

    private var badge: some View {
        HStack(spacing: 6) {
            PersonAvatarView(url: author.personAvatar, size: avatarSize)
            .accessibilityHidden(true)
            Text(name)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.leading, 5).padding(.trailing, 9).padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

#if os(macOS)
/// Native paging owns trackpad transitions and reports the committed page back
/// to the same selection used by the arrows and counter.
private struct MacPhotoPager<Page: View>: NSViewControllerRepresentable {
    let count: Int
    @Binding var selection: Int
    let page: (Int) -> Page

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSViewController(context: Context) -> NSPageController {
        let controller = NSPageController()
        controller.view = NSView()
        controller.delegate = context.coordinator
        controller.transitionStyle = .horizontalStrip
        controller.arrangedObjects = Array(0..<count)
        controller.selectedIndex = selection
        return controller
    }

    func updateNSViewController(_ controller: NSPageController, context: Context) {
        context.coordinator.parent = self
        if controller.arrangedObjects.count != count {
            controller.arrangedObjects = Array(0..<count)
        }
        context.coordinator.hosts.removeAll { $0.host == nil }
        for entry in context.coordinator.hosts where entry.index < count {
            entry.host?.rootView = page(entry.index)
        }
        if controller.selectedIndex != selection { controller.selectedIndex = selection }
    }

    @MainActor final class Coordinator: NSObject, NSPageControllerDelegate {
        var parent: MacPhotoPager
        // Let NSPageController release full-resolution images as it evicts pages.
        struct Entry {
            let index: Int
            weak var host: NSHostingController<Page>?
        }
        var hosts: [Entry] = []

        init(parent: MacPhotoPager) { self.parent = parent }

        func pageController(_ pageController: NSPageController, identifierFor object: Any) -> NSPageController.ObjectIdentifier {
            String(object as! Int)
        }

        func pageController(_ pageController: NSPageController, viewControllerForIdentifier identifier: NSPageController.ObjectIdentifier) -> NSViewController {
            let index = Int(identifier)!
            let host = NSHostingController(rootView: parent.page(index))
            hosts.append(Entry(index: index, host: host))
            return host
        }

        func pageController(_ pageController: NSPageController, didTransitionTo object: Any) {
            let index = object as! Int
            if parent.selection != index { parent.selection = index }
        }

        func pageControllerDidEndLiveTransition(_ pageController: NSPageController) {
            pageController.completeTransition()
        }
    }
}
#endif

#if os(iOS)
private struct PostImage<Content: View>: View {
    let url: URL
    @ViewBuilder let content: (AsyncImagePhase) -> Content
    @State private var phase: AsyncImagePhase = .empty

    var body: some View {
        content(phase)
            .task {
                guard case .empty = phase else { return }
                do {
                    let (data, response) = try await photoSession.data(from: url)
                    try Task.checkCancellation()
                    guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                        throw URLError(.badServerResponse)
                    }
                    var configuration = UIImageReader.Configuration()
                    configuration.prefersHighDynamicRange = true
                    let reader = UIImageReader(configuration: configuration)
                    guard let image = await reader.image(data: data) else {
                        throw URLError(.cannotDecodeContentData)
                    }
                    try Task.checkCancellation()
                    phase = .success(Image(uiImage: image))
                } catch {
                    if !Task.isCancelled { phase = .failure(error) }
                }
            }
            .onDisappear {
                if case .success = phase { phase = .empty }
            }
    }
}

private let photoSession: URLSession = {
    let configuration = URLSessionConfiguration.default
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    configuration.httpMaximumConnectionsPerHost = 4
    return URLSession(configuration: configuration)
}()
#else
private typealias PostImage = AsyncImage
#endif

private struct RemotePhotoView: View {
    let photo: Media
    let width: CGFloat
    let isLiked: Bool
    let isLikePending: Bool
    let onToggleLike: (() -> Void)?
    let frameInWindow: () -> CGRect
    let onAspectRatio: (CGFloat) -> Void
    @State private var retry = 0

    var body: some View {
        Group {
            if let url = photo.photoURL {
                PostImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        FullWidthPhoto(image: image, width: width, onAspectRatio: onAspectRatio)
                            .photoZoom(image: image, frame: frameInWindow)
                            .contentShape(Rectangle())
                            .simultaneousGesture(TapGesture(count: 2).onEnded {
                                if !isLikePending { onToggleLike?() }
                            })
                            .accessibilityLabel(photo.mediaAltText.flatMap { $0.isEmpty ? nil : $0 } ?? L10n.text("photo.label"))
                            .accessibilityIdentifier("post-photo-\(photo.id)")
                            .accessibilityValue(onToggleLike == nil ? "" : (isLikePending ? L10n.text("like.updating") : (isLiked ? L10n.text("like.active") : L10n.text("like.none"))))
                            .postLikeAction(liked: isLiked, pending: isLikePending, action: onToggleLike)
                    case .failure:
                        VStack(spacing: 12) {
                            Label(L10n.text("photo.unavailable"), systemImage: "photo")
                            Button(L10n.text("action.retry")) { retry += 1 }.buttonStyle(.bordered)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    default:
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .id(url)
            } else {
                Label(L10n.text("photo.unavailable"), systemImage: "photo")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .id(retry)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.quaternary)
    }
}

extension View {
    @ViewBuilder func postLikeAction(liked: Bool, pending: Bool, action: (() -> Void)?) -> some View {
        if let action {
            accessibilityAction(named: Text(liked ? L10n.text("post.unlike") : L10n.text("post.like"))) {
                if !pending { action() }
            }
        } else { self }
    }
}

/// Measure the displayed image at the available width, without constraining its
/// natural height to the carousel's provisional frame or optional API dimensions.
struct FullWidthPhoto: View {
    let image: Image
    let width: CGFloat
    let onAspectRatio: (CGFloat) -> Void

    var body: some View {
        image.resizable().allowedDynamicRange(FeedAppearance.mediaDynamicRange).scaledToFit()
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.height
            } action: { height in
                guard width > 0, height > 0 else { return }
                onAspectRatio(width / height)
            }
    }
}
