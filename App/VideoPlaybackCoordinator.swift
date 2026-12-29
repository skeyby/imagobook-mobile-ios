import AVFoundation
import Observation
#if os(iOS)
import OSLog
#endif

@MainActor
enum VideoAudioSession {
    /// Capture can reconfigure the shared session. Restore playback before
    /// handing a player to AVKit, including its native fullscreen controls.
    static func prepare() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        guard session.category != .playback || !session.categoryOptions.contains(.mixWithOthers) else { return }
        do {
            // Let AVPlayer manage activation. Muted autoplay must not interrupt music.
            try session.setCategory(.playback, mode: .default, options: .mixWithOthers)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "ImagoBook", category: "Video")
                .error("Audio session configuration failed: \(error.localizedDescription)")
        }
        #endif
    }
}

/// One shared media player for carousels. Candidate geometry is not observable, so
/// scrolling does not redraw every video or create players for pager previews.
@MainActor @Observable
final class VideoPlaybackCoordinator {
    struct Candidate {
        let mediaID: String
        let url: URL?
        let score: CGFloat
        let autoplay: Bool

        init?(mediaID: String, url: URL?, frame: CGRect, viewport: CGRect, pixelLength: CGFloat) {
            guard !frame.isEmpty, !viewport.isEmpty else { return nil }
            let retained = frame.intersection(viewport.insetBy(dx: 0, dy: -30 * pixelLength))
            guard !retained.isEmpty, retained.width >= frame.width / 2 else { return nil }

            // Only the real viewport counts towards starting a new video.
            let visible = frame.intersection(viewport)
            let fraction = visible.isEmpty ? 0 : visible.height / min(frame.height, viewport.height)
            self.mediaID = mediaID
            self.url = url
            score = fraction - abs(frame.midY - viewport.midY) / viewport.height * 0.25
            autoplay = fraction >= 0.5
        }
    }

    private(set) var owner: UUID?
    private(set) var mediaID: String?
    private(set) var player: AVPlayer?
    private(set) var ready = false
    private(set) var failed = false
    private(set) var muted = true
    private(set) var playing = false
    private(set) var showsControls = false
    private(set) var aspectRatio: CGFloat?
    @ObservationIgnored private var candidates: [UUID: Candidate] = [:]
    @ObservationIgnored private var fullscreenOwner: UUID?
    @ObservationIgnored private var sceneActive = true
    @ObservationIgnored private var monitor: Task<Void, Never>?

    var fullscreenMediaID: String? { fullscreenOwner == nil ? nil : mediaID }

    func update(_ id: UUID, candidate: Candidate?) {
        candidates[id] = candidate
        choose()
    }

    func reveal(_ id: UUID) {
        guard candidates[id] != nil else { return }
        choose(preferred: id)
        if owner == id && !failed { showsControls = true }
    }

    func hideControls() { showsControls = false }

    func toggleAudio(_ id: UUID) {
        guard owner == id, let player else { return }
        if player.isMuted { VideoAudioSession.prepare() }
        player.isMuted.toggle()
        muted = player.isMuted
    }

    func fullscreen(_ id: UUID, active: Bool) {
        if active, owner == id { fullscreenOwner = id }
        if !active, fullscreenOwner == id { fullscreenOwner = nil; choose() }
    }

    /// Observe the app, not an inline view: AVKit can remove that view from
    /// the visible SwiftUI hierarchy while its fullscreen player is presented.
    func setSceneActive(_ active: Bool) {
        guard sceneActive != active else { return }
        sceneActive = active
        if !active {
            player?.pause()
            player?.isMuted = true
            muted = true
            playing = false
            if fullscreenOwner == nil { stop() }
        } else if fullscreenOwner != nil {
            player?.play()
        } else {
            choose()
        }
    }

    func retry(_ id: UUID) {
        guard owner == id else { return }
        stop()
        choose(preferred: id)
    }

    func reset() {
        candidates = [:]
        fullscreenOwner = nil
        stop()
    }

    @ObservationIgnored private var overlays = 0

    func suspendForOverlay() {
        overlays += 1
        stop()
    }

    func resumeAfterOverlay() {
        overlays = max(0, overlays - 1)
        choose()
    }

    private func choose(preferred: UUID? = nil) {
        guard sceneActive, overlays == 0 else { return }
        if fullscreenOwner != nil { return }
        let best: UUID?
        // An explicit selection overrides autoplay only for this decision.
        if let preferred, candidates[preferred] != nil { best = preferred }
        // Keep the same player until it leaves the extended viewport.
        else if let owner, candidates[owner] != nil, !failed { best = owner }
        else {
            best = candidates.filter { $0.value.autoplay }.max { $0.value.score < $1.value.score }?.key
        }
        guard best != owner else { return }
        stop()
        guard let best, let candidate = candidates[best] else { return }
        owner = best
        mediaID = candidate.mediaID
        guard let url = candidate.url else { failed = true; return }
        VideoAudioSession.prepare()
        let video = AVPlayer(url: url)
        video.isMuted = true
        player = video
        video.play()
        monitor = Task { [weak self, weak video] in
            while !Task.isCancelled {
                guard let self, let video, self.player === video else { return }
                let failed = video.status == .failed || video.currentItem?.status == .failed
                let ready = !failed && video.currentItem?.status == .readyToPlay
                let playing = video.timeControlStatus == .playing
                if self.failed != failed { self.failed = failed }
                if self.ready != ready { self.ready = ready }
                if self.playing != playing { self.playing = playing }
                if self.muted != video.isMuted { self.muted = video.isMuted }
                if let size = video.currentItem?.presentationSize, size.width > 0, size.height > 0 {
                    let ratio = size.width / size.height
                    if ratio.isFinite, self.aspectRatio != ratio { self.aspectRatio = ratio }
                }
                do { try await Task.sleep(for: .milliseconds(250)) }
                catch { return }
            }
        }
    }

    private func stop() {
        monitor?.cancel()
        monitor = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        owner = nil
        mediaID = nil
        ready = false
        failed = false
        muted = true
        playing = false
        showsControls = false
        aspectRatio = nil
    }
}
