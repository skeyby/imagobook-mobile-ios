import OpenBookCore
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
import ImageIO
#endif

struct PhotoCarouselView: View {
    @EnvironmentObject private var store: AppStore
    let photos: [Media]
    @Binding var selectedPageIndex: Int
    var author: PersonReference? = nil
    var isLiked = false
    var isLikePending = false
    var onToggleLike: (() -> Void)? = nil
    var onOpenPost: (() -> Void)? = nil
    var onOpenAuthor: (() -> Void)? = nil
    var onHideContent: (() -> Void)? = nil
    var sharePost: Post? = nil
    @Environment(PhotoZoom.self) private var zoom
    private struct ArrowRequest: Equatable {
        let index: Int
        let url: URL
    }

    @State private var pendingPage: ArrowRequest?
    @State private var showLoading = false
    @State private var preparedPage: (url: URL, phase: AsyncImagePhase)?
    @State private var loadedAspectRatios: [String: CGFloat] = [:]
    #if os(macOS)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #endif
    @Environment(\.videoFeedViewport) private var videoViewport
    @Environment(\.videoFeedIsActive) private var videoFeedActive
    @Environment(\.scenePhase) private var scenePhase

    private var selectedIndex: Int { min(selectedPageIndex, max(0, photos.count - 1)) }
    private var selection: Binding<Int> {
        Binding(get: { selectedIndex }, set: { index in
            guard photos.indices.contains(index) else { return }
            pendingPage = nil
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
                    let videoFrame = photos[selectedIndex].isVideo ? geometry.frame(in: .global) : nil
                    #if os(iOS)
                    IOSPhotoPager(count: photos.count, selection: selection, onSwipeStart: { pendingPage = nil }) { index in
                        hostedPage(index, geometry: geometry, videoFrame: videoFrame)
                    }
                    .id(photos.map(\.id))
                    #else
                    MacPhotoPager(count: photos.count, selection: selection) { index in
                        hostedPage(index, geometry: geometry, videoFrame: videoFrame)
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
            .overlay(alignment: .topTrailing) {
                if let sharePost, !videoControlsVisible {
                    ShareMenu(post: sharePost, style: .media)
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
        #if os(iOS)
        .task(id: pendingPage) {
            showLoading = false
            guard pendingPage != nil else { return }
            do {
                try await Task.sleep(for: .milliseconds(200))
                showLoading = true
            } catch { return }
        }
        .task(id: pendingPage) {
            guard let request = pendingPage else { return }
            guard photos.indices.contains(request.index) else { return }
            let phase = await loadPostImage(request.url, preview: photos[request.index].imagePreviewURL)
            guard !Task.isCancelled, pendingPage == request else { return }
            preparedPage = (request.url, phase)
            selectedPageIndex = request.index
            pendingPage = nil
        }
        .onChange(of: photos) { _, _ in
            pendingPage = nil
            preparedPage = nil
        }
        .onChange(of: selectedIndex) { _, index in
            if photos.indices.contains(index), photos[index].photoURL != preparedPage?.url {
                preparedPage = nil
            }
        }
        .onDisappear {
            pendingPage = nil
            preparedPage = nil
        }
        #endif
        .onChange(of: photos.map(\.id)) { previous, current in
            let selectedID = previous.indices.contains(selectedPageIndex) ? previous[selectedPageIndex] : nil
            selectedPageIndex = selectedID.flatMap { current.firstIndex(of: $0) } ?? 0
            loadedAspectRatios = loadedAspectRatios.filter { current.contains($0.key) }
        }
    }

    // Each native page is a separate SwiftUI root. Measure video visibility
    // in the feed's coordinate space, before crossing the hosting boundary.
    private func hostedPage(_ index: Int, geometry: GeometryProxy, videoFrame: CGRect?) -> some View {
        page(photos[index], geometry: geometry, videoFrame: videoFrame)
            .environmentObject(store)
            .environment(zoom)
            .environment(\.videoFeedViewport, videoViewport)
            .environment(\.videoFeedIsActive, videoFeedActive)
            .environment(\.scenePhase, scenePhase)
    }

    private func page(_ photo: Media, geometry: GeometryProxy, videoFrame: CGRect? = nil) -> some View {
        let size = geometry.size
        return Group {
            if photo.isVideo {
                PostVideoView(media: photo, isSelected: photos.indices.contains(selectedIndex) && photos[selectedIndex].id == photo.id,
                              isLiked: isLiked, isLikePending: isLikePending, onToggleLike: onToggleLike,
                              onHideContent: onHideContent, carouselFrame: videoFrame) { ratio in
                    recordAspectRatio(ratio, for: photo)
                }
                .id(photo.id + photo.mediaUrl.absoluteString)
            } else {
                RemotePhotoView(photo: photo, width: size.width,
                                prepared: preparedPage?.url == photo.photoURL ? preparedPage?.phase : nil,
                                isLiked: isLiked,
                                isLikePending: isLikePending, onToggleLike: onToggleLike,
                                onOpenPost: onOpenPost, frameInWindow: { geometry.frame(in: .global) }) { ratio in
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
        let current = selectedIndex
        return HStack(spacing: 16) {
            Button { selectPage(current - 1) } label: { Image(systemName: "chevron.left") }
                .disabled(selectedIndex == 0)
                .accessibilityLabel(photos.contains(where: \.isVideo) ? L10n.text("carousel.previousMedia") : L10n.text("carousel.previousPhoto"))
            Text(verbatim: "\(selectedIndex + 1) / \(photos.count)")
                .monospacedDigit()
                .accessibilityLabel(photos.contains(where: \.isVideo)
                    ? L10n.text("carousel.attachmentPosition", selectedIndex + 1, photos.count)
                    : L10n.text("carousel.photoPosition", selectedIndex + 1, photos.count))
            Button { selectPage(current + 1) } label: { Image(systemName: "chevron.right") }
                .disabled(selectedIndex == photos.count - 1)
                .accessibilityLabel(photos.contains(where: \.isVideo) ? L10n.text("carousel.nextMedia") : L10n.text("carousel.nextPhoto"))
        }
        .font(.subheadline.bold())
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(alignment: .top) {
            if showLoading, pendingPage != nil {
                ProgressView().controlSize(.small).padding(5)
                    .background(.regularMaterial, in: Circle()).offset(y: -30)
            }
        }
    }

    private func selectPage(_ index: Int) {
        guard photos.indices.contains(index) else { return }
        #if os(iOS)
        // Keep the visible page until the destination can draw its first frame.
        if let url = photos[index].photoURL {
            pendingPage = ArrowRequest(index: index, url: url)
        } else {
            pendingPage = nil
            selectedPageIndex = index
        }
        #else
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            selectedPageIndex = index
        }
        #endif
    }
}

struct PhotoAuthorBadge: View {
    let author: PersonReference
    let onOpen: (() -> Void)?
    @ScaledMetric(relativeTo: .caption) private var avatarSize = 24

    private var name: String {
        author.displayName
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

#if os(iOS)
/// Only a completed interactive transition changes the binding. While UIKit
/// is settling a swipe, defer arrow requests until it releases the pages.
private struct IOSPhotoPager<Page: View>: UIViewControllerRepresentable {
    let count: Int
    @Binding var selection: Int
    let onSwipeStart: () -> Void
    let page: (Int) -> Page

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let controller = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        context.coordinator.showSelection(in: controller)
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.hosts = coordinator.hosts.filter { $0.value.host != nil }
        for (index, entry) in coordinator.hosts where index < count {
            entry.host?.rootView = page(index)
        }
        coordinator.showSelection(in: controller)
    }

    @MainActor final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        struct Entry {
            weak var host: UIHostingController<Page>?
        }
        var parent: IOSPhotoPager
        var hosts: [Int: Entry] = [:]
        private var swipeOrigin: Int?

        init(_ parent: IOSPhotoPager) { self.parent = parent }

        private func host(at index: Int) -> UIViewController? {
            guard (0..<parent.count).contains(index) else { return nil }
            if let cached = hosts[index]?.host { return cached }
            let host = UIHostingController(rootView: parent.page(index))
            host.safeAreaRegions = []
            host.view.backgroundColor = .clear
            hosts[index] = Entry(host: host)
            return host
        }

        private func index(of controller: UIViewController) -> Int? {
            hosts.first { $0.value.host === controller }?.key
        }

        func showSelection(in controller: UIPageViewController) {
            guard swipeOrigin == nil, let target = host(at: parent.selection),
                  controller.viewControllers?.first !== target else { return }
            controller.setViewControllers([target], direction: .forward, animated: false)
        }

        func pageViewController(_ controller: UIPageViewController,
                                viewControllerBefore current: UIViewController) -> UIViewController? {
            index(of: current).flatMap { host(at: $0 - 1) }
        }

        func pageViewController(_ controller: UIPageViewController,
                                viewControllerAfter current: UIViewController) -> UIViewController? {
            index(of: current).flatMap { host(at: $0 + 1) }
        }

        func pageViewController(_ controller: UIPageViewController,
                                willTransitionTo pendingViewControllers: [UIViewController]) {
            swipeOrigin = parent.selection
            parent.onSwipeStart()
        }

        func pageViewController(_ controller: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            let origin = swipeOrigin
            swipeOrigin = nil
            if completed, parent.selection == origin,
               let current = controller.viewControllers?.first, let index = index(of: current) {
                parent.selection = index
            } else {
                showSelection(in: controller)
            }
        }
    }
}
#endif

#if os(macOS)
/// Native paging owns trackpad transitions and reports the committed page back
/// to the same selection used by the arrows and counter.
struct MacPhotoPager<Page: View>: NSViewControllerRepresentable {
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
struct PostImage<Content: View>: View {
    let url: URL
    var preview: URL? = nil
    var pixelBudget: CGFloat = 64_000_000
    @ViewBuilder let content: (AsyncImagePhase) -> Content
    @State private var phase: AsyncImagePhase = .empty

    var body: some View {
        content(phase)
            .task {
                guard case .empty = phase else { return }
                let result = await loadPostImage(url, preview: preview, pixelBudget: pixelBudget)
                if !Task.isCancelled { phase = result }
            }
            .onDisappear {
                if case .success = phase { phase = .empty }
            }
    }
}

private func loadPostImage(_ url: URL, preview: URL?, pixelBudget: CGFloat = 64_000_000) async -> AsyncImagePhase {
    do {
        // Spool to disk so even responses without Content-Length cannot exhaust RAM.
        let (file, response) = try await photoSession.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        guard let bytes = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              bytes > 0, bytes <= 64 * 1024 * 1024 else {
            if let preview, preview != url { return await loadPostImage(preview, preview: nil, pixelBudget: pixelBudget) }
            throw URLError(.dataLengthExceedsMaximum)
        }
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? CGFloat, width > 0,
              let height = info[kCGImagePropertyPixelHeight] as? CGFloat, height > 0 else {
            throw URLError(.cannotDecodeContentData)
        }
        var configuration = UIImageReader.Configuration()
        let scale = sqrt(pixelBudget / (width * height))
        if scale < 1 {
            configuration.preferredThumbnailSize = CGSize(width: max(1, floor(width * scale)),
                                                          height: max(1, floor(height * scale)))
        }
        configuration.prefersHighDynamicRange = true
        let reader = UIImageReader(configuration: configuration)
        guard let image = await reader.image(data: data) else {
            throw URLError(.cannotDecodeContentData)
        }
        try Task.checkCancellation()
        return .success(Image(uiImage: image))
    } catch {
        return .failure(error)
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
typealias PostImage = AsyncImage
#endif

private struct RemotePhotoView: View {
    let photo: Media
    let width: CGFloat
    let prepared: AsyncImagePhase?
    let isLiked: Bool
    let isLikePending: Bool
    let onToggleLike: (() -> Void)?
    let onOpenPost: (() -> Void)?
    let frameInWindow: () -> CGRect
    let onAspectRatio: (CGFloat) -> Void
    @State private var retry = 0

    var body: some View {
        Group {
            if let url = photo.photoURL {
                Group {
                    if let prepared, retry == 0 {
                        display(prepared)
                    } else {
                        #if os(iOS)
                        PostImage(url: url, preview: photo.imagePreviewURL) { phase in display(phase) }
                        #else
                        PostImage(url: url) { phase in display(phase) }
                        #endif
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

    @ViewBuilder private func display(_ phase: AsyncImagePhase) -> some View {
        switch phase {
        case .success(let image):
            FullWidthPhoto(image: image, width: width, onAspectRatio: onAspectRatio)
                .photoZoom(image: image, frame: frameInWindow)
                .contentShape(Rectangle())
                .photoTaps(open: onOpenPost, like: onToggleLike, pending: isLikePending)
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
}

private extension View {
    @ViewBuilder func photoTaps(open: (() -> Void)?, like: (() -> Void)?, pending: Bool) -> some View {
        if let open {
            // Reserve double taps even while a like is pending. Only taps compete with each other.
            simultaneousGesture(TapGesture(count: 2).exclusively(before: TapGesture()).onEnded { tap in
                switch tap {
                case .first: if !pending { like?() }
                case .second: open()
                }
            })
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(L10n.text("post.open"))
            .accessibilityAction(.default, open)
        } else if let like {
            simultaneousGesture(TapGesture(count: 2).onEnded { if !pending { like() } })
        } else {
            self
        }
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
