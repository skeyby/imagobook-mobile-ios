import AVFoundation
import Observation

/// One media player for the app. Candidate geometry is not observable, so
/// scrolling does not redraw every video or create players for pager previews.
@MainActor @Observable
final class VideoPlaybackCoordinator {
    struct Candidate {
        let mediaID: String
        let url: URL?
        let score: CGFloat
        let autoplay: Bool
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
    @ObservationIgnored private var manualOwner: UUID?
    @ObservationIgnored private var fullscreenOwner: UUID?
    @ObservationIgnored private var sceneActive = true
    @ObservationIgnored private var monitor: Task<Void, Never>?

    var fullscreenMediaID: String? { fullscreenOwner == nil ? nil : mediaID }

    func update(_ id: UUID, candidate: Candidate?) {
        candidates[id] = candidate
        if candidate == nil && manualOwner == id { manualOwner = nil }
        choose()
    }

    func reveal(_ id: UUID) {
        guard candidates[id] != nil else { return }
        manualOwner = id
        choose()
        if owner == id && !failed { showsControls = true }
    }

    func hideControls() { showsControls = false }

    func toggleAudio(_ id: UUID) {
        guard owner == id, let player else { return }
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
        choose()
    }

    func reset() {
        candidates = [:]
        manualOwner = nil
        fullscreenOwner = nil
        stop()
    }

    @ObservationIgnored private var composers = 0

    func suspendForComposer() {
        composers += 1
        stop()
    }

    func resumeAfterComposer() {
        composers = max(0, composers - 1)
        choose()
    }

    private func choose() {
        guard sceneActive, composers == 0 else { return }
        if fullscreenOwner != nil { return }
        let best: UUID?
        if let manualOwner, candidates[manualOwner] != nil { best = manualOwner }
        else {
            let eligible = candidates.filter { $0.value.autoplay }
            let candidate = eligible.max { $0.value.score < $1.value.score }
            // Avoid switching players back and forth at a boundary.
            if let owner, let current = eligible[owner],
               current.score + 0.1 >= (candidate?.value.score ?? -.infinity) { best = owner }
            else { best = candidate?.key }
        }
        guard best != owner else { return }
        stop()
        guard let best, let candidate = candidates[best] else { return }
        owner = best
        mediaID = candidate.mediaID
        guard let url = candidate.url else { failed = true; return }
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
