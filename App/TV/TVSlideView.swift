import AVFoundation
import OpenBookCore
import SwiftUI

struct TVSlideView: View {
    let slide: Slideshow.Slide
    let playing: Bool
    let paused: Bool
    let liked: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let advance: () -> Void
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black
            if let url = slide.media.videoURL {
                video(url)
            } else {
                RemoteImage(url: slide.media.photoURL, preview: slide.media.imagePreviewURL, pixelBudget: .television) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit().allowedDynamicRange(.high)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background {
                                image.resizable().scaledToFill().blur(radius: 55).opacity(0.32)
                            }
                            .clipped()
                            .task(id: playing) { await wait(seconds: 12) }
                    case .failure: unavailable
                    default: ProgressView()
                    }
                }
            }
            overlay
        }
        .allowsHitTesting(false)
    }

    private var overlay: some View {
        VStack {
            Spacer()
            HStack(spacing: 20) {
                RemoteImage(url: slide.post.postAuthor.personAvatar, pixelBudget: .icon) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "person.crop.circle.fill").resizable()
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                Text(slide.post.postAuthor.displayName).font(.headline).lineLimit(1)
                Spacer()
                if liked {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(.red)
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
                if paused { Image(systemName: "pause.fill") }
                if slide.count > 1 {
                    Text(verbatim: "\(slide.position) / \(slide.count)").font(.body.monospacedDigit())
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.32), value: liked)
        .foregroundStyle(.white)
        .padding(.horizontal, 92)
        .padding(.bottom, 66)
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .top, endPoint: .bottom)
                .frame(height: 285)
        }
    }

    private var unavailable: some View {
        Label(slide.media.isVideo ? L10n.text("video.unavailable") : L10n.text("photo.unavailable"),
              systemImage: "exclamationmark.triangle")
            .task(id: playing) { await wait(seconds: 4) }
    }

    private func wait(seconds: Int) async {
        guard playing else { return }
        do {
            try await Task.sleep(for: .seconds(seconds))
            advance()
        } catch { }
    }

    private func video(_ url: URL) -> some View {
        ZStack {
            if failed {
                unavailable
            } else if let player {
                TVVideoLayer(player: player)
                    .task(id: playing) { await play(player) }
                    .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification,
                                                                      object: player.currentItem)) { _ in
                        if playing { advance() }
                    }
            } else {
                ProgressView()
            }
        }
        .onAppear {
            let video = AVPlayer(url: url)
            video.isMuted = true
            player = video
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }

    private func play(_ player: AVPlayer) async {
        guard playing else { player.pause(); return }
        player.play()
        // Don't leave a failed or stalled stream on screen indefinitely.
        var stalled = 0
        while !Task.isCancelled {
            guard let item = player.currentItem, item.status != .failed, stalled < 60 else {
                player.pause()
                failed = true
                return
            }
            if item.duration.isNumeric && item.currentTime() >= item.duration {
                advance()
                return
            }
            stalled = player.timeControlStatus == .playing ? 0 : stalled + 1
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        }
    }
}

private struct TVVideoLayer: UIViewRepresentable {
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = player
    }
    let player: AVPlayer
}
