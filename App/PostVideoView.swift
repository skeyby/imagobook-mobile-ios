import AVKit
import OpenBookCore
import SwiftUI

private struct VideoViewportKey: EnvironmentKey { static let defaultValue = CGRect.zero }
private struct VideoFeedActiveKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var videoFeedViewport: CGRect {
        get { self[VideoViewportKey.self] }
        set { self[VideoViewportKey.self] = newValue }
    }
    var videoFeedIsActive: Bool {
        get { self[VideoFeedActiveKey.self] }
        set { self[VideoFeedActiveKey.self] = newValue }
    }
}

/// Shared by scrolling feeds and post detail; only its viewport is measured.
private struct MediaFeedViewport: ViewModifier {
    @State private var viewport = CGRect.zero
    @State private var active = false
    func body(content: Content) -> some View {
        content
            .environment(\.videoFeedViewport, viewport)
            .environment(\.videoFeedIsActive, active)
            // The laid-out frame already excludes the navigation/status bars.
            // Adding safeAreaInsets again can hide half a loading video.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { viewport = $0 }
            .onAppear { active = true }
            .onDisappear { active = false }
    }
}

extension View {
    func mediaFeedViewport() -> some View { modifier(MediaFeedViewport()) }
}

/// Adapts the sibling client's muted, visibility-driven AVKit playback to the
/// full-width carousel. A single tap reveals controls; hidden pages cannot play.
struct PostVideoView: View {
    let media: Media
    let isSelected: Bool
    let isLiked: Bool
    let isLikePending: Bool
    let onToggleLike: (() -> Void)?
    var onHideContent: (() -> Void)? = nil
    var carouselFrame: CGRect? = nil
    let onAspectRatio: (CGFloat) -> Void
    @EnvironmentObject private var store: AppStore
    @Environment(\.videoFeedViewport) private var viewport
    @Environment(\.videoFeedIsActive) private var feedActive
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.pixelLength) private var pixelLength
    @State private var id = UUID()
    @State private var frame = CGRect.zero

    private var playback: VideoPlaybackCoordinator { store.videos }
    private var ownsPlayer: Bool { playback.owner == id }
    private var description: String {
        media.mediaAltText.flatMap { $0.isEmpty ? nil : $0 } ?? L10n.text("media.video")
    }

    var body: some View {
        ZStack {
            Color.black
            if ownsPlayer, let player = playback.player {
                InlineVideoSurface(player: player, showsControls: playback.showsControls) { active in
                    playback.fullscreen(id, active: active)
                }
                .accessibilityLabel(description)
            }
            if !ownsPlayer || !playback.ready {
                if isSelected, let preview = media.imagePreviewURL {
                    RemoteImage(url: preview, pixelBudget: .videoPoster) { phase in
                        if let image = phase.image {
                            image.resizable().allowedDynamicRange(FeedAppearance.mediaDynamicRange).scaledToFit()
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            if ownsPlayer && playback.failed {
                VStack(spacing: 12) {
                    Label(L10n.text("video.unavailable"), systemImage: "video.slash")
                    if media.videoURL != nil {
                        Button(L10n.text("action.retry")) { playback.retry(id) }.buttonStyle(.bordered)
                    }
                    if let onHideContent {
                        Button(L10n.text("warning.hide"), systemImage: "eye.slash", action: onHideContent)
                            .accessibilityIdentifier("content-warning-hide")
                    }
                }
                .padding().background(.black.opacity(0.75))
            } else if !ownsPlayer || !playback.showsControls {
                Button { playback.reveal(id) } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .highPriorityGesture(TapGesture(count: 2).exclusively(before: TapGesture(count: 1)).onEnded { value in
                    switch value {
                    case .first: if !isLikePending { onToggleLike?() }
                    case .second: playback.reveal(id)
                    }
                })
                .accessibilityLabel(L10n.text("video.showControls", description))
                .accessibilityValue(ownsPlayer ? (playback.playing ? (playback.muted ? L10n.text("video.muted") : L10n.text("video.soundOn")) : L10n.text("video.paused")) : L10n.text("video.waiting"))
                .postLikeAction(liked: isLiked, pending: isLikePending, action: onToggleLike)
                .accessibilityIdentifier("post-video-\(media.id)")
            }
            if ownsPlayer && !playback.ready && !playback.failed {
                ProgressView(L10n.text("video.loading")).tint(.white)
                    .padding().background(.black.opacity(0.7))
                    .allowsHitTesting(false)
            }
            if ownsPlayer && playback.showsControls && !playback.failed {
                VStack {
                    // AVKit uses the top corners for fullscreen and volume.
                    // Keep our first-tap controls in the unused center instead.
                    HStack(spacing: onHideContent == nil ? 8 : 0) {
                        videoButton(playback.muted ? L10n.text("video.unmute") : L10n.text("video.mute"),
                                    icon: playback.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                            playback.toggleAudio(id)
                        }
                        videoButton(L10n.text("video.hideControls"), icon: "xmark") { playback.hideControls() }
                        if let onHideContent {
                            videoButton(L10n.text("warning.hide"), icon: "eye.slash", action: onHideContent)
                                .accessibilityIdentifier("content-warning-hide")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    Spacer()
                }
                .padding(12)
            }
        }
        .foregroundStyle(.white)
        .onGeometryChange(for: CGRect.self) { carouselFrame ?? $0.frame(in: .global) } action: {
            frame = $0
            updateCandidate()
        }
        .onChange(of: viewport) { _, _ in updateCandidate() }
        .onChange(of: pixelLength) { _, _ in updateCandidate() }
        .onChange(of: isSelected) { _, _ in updateCandidate() }
        .onChange(of: feedActive) { _, _ in updateCandidate() }
        .onChange(of: scenePhase) { _, _ in updateCandidate() }
        .onChange(of: playback.aspectRatio, initial: true) { _, ratio in
            if ownsPlayer, let ratio { onAspectRatio(ratio) }
        }
        .onChange(of: playback.owner) { _, _ in
            if ownsPlayer, let ratio = playback.aspectRatio { onAspectRatio(ratio) }
        }
        .onAppear { updateCandidate() }
        .onDisappear { playback.update(id, candidate: nil) }
    }

    private func updateCandidate() {
        guard isSelected, feedActive, scenePhase == .active else {
            playback.update(id, candidate: nil)
            return
        }
        playback.update(id, candidate: .init(mediaID: media.id, url: media.videoURL,
                                             frame: frame, viewport: viewport, pixelLength: pixelLength))
    }

    private func videoButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(width: 44, height: 44)
                .background(.black.opacity(0.7), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

#if os(iOS)
private struct InlineVideoSurface: UIViewControllerRepresentable {
    let player: AVPlayer
    let showsControls: Bool
    let fullscreen: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(fullscreen: fullscreen) }
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let view = AVPlayerViewController()
        view.player = player
        view.videoGravity = .resizeAspect
        view.showsPlaybackControls = showsControls
        view.allowsPictureInPicturePlayback = false
        view.delegate = context.coordinator
        return view
    }
    func updateUIViewController(_ view: AVPlayerViewController, context: Context) {
        if view.player !== player { view.player = player }
        view.showsPlaybackControls = showsControls
    }
    // AVKit's UI delegate is delivered on the main thread; its Objective-C
    // protocol does not express that isolation in the SDK annotations.
    @MainActor final class Coordinator: NSObject, @preconcurrency AVPlayerViewControllerDelegate {
        let fullscreen: (Bool) -> Void
        init(fullscreen: @escaping (Bool) -> Void) { self.fullscreen = fullscreen }
        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  willBeginFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
            fullscreen(true)
            coordinator.animate(alongsideTransition: nil) { context in
                if context.isCancelled { self.fullscreen(false) }
            }
        }
        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
            coordinator.animate(alongsideTransition: nil) { context in
                if !context.isCancelled { self.fullscreen(false) }
            }
        }
    }
}
#else
private struct InlineVideoSurface: NSViewRepresentable {
    let player: AVPlayer
    let showsControls: Bool
    let fullscreen: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(fullscreen: fullscreen) }
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.videoGravity = .resizeAspect
        view.allowsPictureInPicturePlayback = false
        view.controlsStyle = showsControls ? .inline : .none
        view.delegate = context.coordinator
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
        view.controlsStyle = showsControls ? .inline : .none
    }
    @MainActor final class Coordinator: NSObject, @preconcurrency AVPlayerViewDelegate {
        let fullscreen: (Bool) -> Void
        init(fullscreen: @escaping (Bool) -> Void) { self.fullscreen = fullscreen }
        func playerViewWillEnterFullScreen(_ playerView: AVPlayerView) { fullscreen(true) }
        func playerViewDidExitFullScreen(_ playerView: AVPlayerView) { fullscreen(false) }
    }
}
#endif
