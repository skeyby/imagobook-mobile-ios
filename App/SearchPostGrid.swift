import AVFoundation
import Combine
import OpenBookCore
import SwiftUI

struct SearchPreviewLayout {
    let tags: Int
    let profiles: Int
    let lineHeight: CGFloat
    let wide: Bool

    // The first screen limits only the header. All available post rows remain scrollable.
    func headerCounts(height: CGFloat, postRows: Int, postHeight: CGFloat) -> (tags: Int, profiles: Int) {
        if wide {
            // Reserve a third for both lists together. Short grids give unused height back.
            let available = height - min(height * 2 / 3, CGFloat(postRows) * postHeight)
            let rows = max(1, Int(available / lineHeight))
            let capacity = tags == 0 || profiles == 0 ? 2 * rows : rows
            return (min(tags, capacity), min(profiles, capacity))
        }
        let limits = [tags, profiles, postRows]
        let heights = [lineHeight, lineHeight, postHeight]
        // Keep one of each even with a keyboard or large text. The list can scroll.
        var counts = limits.map { min(1, $0) }
        var remaining = height - limits.indices.reduce(0) { $0 + CGFloat(counts[$1]) * heights[$1] }
        // Compare the midpoint of each next row to round equal shares to whole rows.
        func midpoint(_ index: Int) -> CGFloat { (CGFloat(counts[index]) + 0.5) * heights[index] }
        while let next = limits.indices.filter({ counts[$0] < limits[$0] && heights[$0] <= remaining })
            .min(by: { midpoint($0) < midpoint($1) }) {
            counts[next] += 1
            remaining -= heights[next]
        }
        return (counts[0], counts[1])
    }
}

struct SearchPostGrid<Header: View, Footer: View>: View {
    @Environment(\.pixelLength) private var pixelLength
    @State private var landscapeIDs: Set<String> = []
    let posts: [Post]
    @Binding var anchor: String?
    let preview: SearchPreviewLayout?
    let open: (Post) -> Void
    @ViewBuilder let header: (Int, Int) -> Header
    @ViewBuilder let footer: () -> Footer

    private struct Tile: Identifiable {
        let post: Post
        let media: Media
        let span: Int
        var id: String { post.id }
    }

    private struct Row: Identifiable {
        let id: String
        var tiles: [Tile] = []
    }

    // Preserve server order. A landscape tile takes the last single space rather than leaving a gap.
    private func rows(columns: Int) -> [Row] {
        var result: [Row] = []
        var remaining = 0
        for post in posts {
            guard let media = post.firstVisualMedia else { continue }
            if remaining == 0 {
                result.append(Row(id: post.id))
                remaining = columns
            }
            let width = media.mediaWidth ?? 0
            let height = media.mediaHeight ?? 0
            let landscape = width > 0 && height > 0 ? width > height : landscapeIDs.contains(media.id)
            let span = remaining >= 2 && landscape ? 2 : 1
            result[result.count - 1].tiles.append(Tile(post: post, media: media, span: span))
            remaining -= span
        }
        return result
    }

    var body: some View {
        GeometryReader { viewport in
            let gap = 8 * pixelLength
            let count = min(4, max(3, Int((viewport.size.width + gap) / (135 + gap))))
            let side = max(0, (viewport.size.width + gap) / CGFloat(count) - gap)
            let grid = rows(columns: count)
            let allocation = preview?.headerCounts(height: viewport.size.height, postRows: grid.count, postHeight: side + gap)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: gap) {
                    if let allocation {
                        VStack(alignment: .leading, spacing: 0) {
                            header(allocation.tags, allocation.profiles)
                        }
                    }
                    ForEach(grid) { row in
                        HStack(spacing: gap) {
                            ForEach(row.tiles) { tile in
                                Button { open(tile.post) } label: {
                                    SearchPostTile(post: tile.post, media: tile.media) {
                                        if !landscapeIDs.contains(tile.media.id) {
                                            landscapeIDs.insert(tile.media.id)
                                        }
                                    }
                                    .frame(width: tile.span == 2 ? side * 2 + gap : side, height: side)
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint(L10n.text("post.open"))
                            }
                        }
                    }
                    footer()
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $anchor, anchor: .top)
            .scrollDismissesKeyboard(.interactively)
            .mediaFeedViewport()
        }
        .padding(.top, 4)
    }
}

private struct SearchPostTile: View {
    let post: Post
    let media: Media
    let reportLandscape: () -> Void

    private func measure(_ ratio: CGFloat) {
        guard (media.mediaWidth ?? 0) <= 0 || (media.mediaHeight ?? 0) <= 0 else { return }
        if ratio > 1 { reportLandscape() }
    }

    var body: some View {
        Rectangle().fill(.quaternary)
            .overlay {
                if post.postCW {
                    cover
                } else {
                    preview.allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if !post.postCW {
                    PhotoAuthorBadge(author: post.postAuthor, onOpen: nil).padding(6)
                }
            }
            .modifier(FeedMediaFrame())
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
    }

    private var warning: String? {
        mediaWarningText(post.postCWText)
    }

    private var label: String {
        if post.postCW {
            return warning.map { L10n.text("warning.description", $0) }
                ?? L10n.text("warning.title")
        }
        let kind = media.isVideo ? L10n.text("media.video") : L10n.text("media.photo")
        return [L10n.text("post.by", post.postAuthor.displayName), kind, media.mediaAltText]
            .compactMap { $0 }.joined(separator: ", ")
    }

    // Consent is requested in detail. Never create a player or load the original here.
    private var cover: some View {
        Group {
            if let url = media.imagePreviewURL {
                gridImage(url) { phase in SensitiveMediaBackdrop(image: phase.image) }
            } else {
                SensitiveMediaBackdrop(image: nil)
            }
        }
        .overlay {
            VStack(spacing: 4) {
                Image(systemName: "eye.slash")
                Text(L10n.text("warning.title")).font(.caption.weight(.medium))
                if let text = warning {
                    Text(text).font(.caption).lineLimit(2)
                }
            }
            .multilineTextAlignment(.center)
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .padding(8)
        }
    }

    @ViewBuilder private var preview: some View {
        if media.isVideo {
            GridVideoPreview(media: media, onAspectRatio: measure)
                .id(media.videoURL)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "video.fill").font(.caption)
                        .padding(7).background(.ultraThinMaterial, in: Circle()).padding(6)
                }
        } else if let url = media.imagePreviewURL ?? media.photoURL {
            gridImage(url) { phase in
                if phase.error != nil, let original = media.photoURL, original != url {
                    gridImage(original, content: display)
                } else {
                    display(phase)
                }
            }
        } else {
            Image(systemName: "photo")
        }
    }

    @ViewBuilder private func display(_ phase: AsyncImagePhase) -> some View {
        if let image = phase.image {
            image.resizable().allowedDynamicRange(FeedAppearance.mediaDynamicRange).scaledToFill()
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width / max(1, proxy.size.height)
                } action: { ratio in
                    measure(ratio)
                }
        } else if phase.error != nil {
            Image(systemName: "photo")
        } else {
            ProgressView()
        }
    }
}

@MainActor private func gridImage<Content: View>(_ url: URL, @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) -> some View {
    RemoteImage(url: url, pixelBudget: .thumbnail, content: content)
}


/// A grid tile owns only a muted player layer. The carousel keeps its shared AVKit controls.
private struct GridVideoPreview: View {
    let media: Media
    let onAspectRatio: (CGFloat) -> Void
    @Environment(\.videoFeedViewport) private var viewport
    @Environment(\.videoFeedIsActive) private var active
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false
    @State private var player: AVPlayer?

    var body: some View {
        let url = visible && active && scenePhase == .active ? media.videoURL : nil
        Color.black
            .overlay {
                if let poster = media.imagePreviewURL {
                    gridImage(poster) { phase in
                        phase.image?.resizable().scaledToFill()
                    }
                }
            }
            .overlay {
                if let player, let item = player.currentItem {
                    GridVideoLayer(player: player)
                        .onReceive(item.publisher(for: \.presentationSize).receive(on: DispatchQueue.main)) { size in
                            if size.width > 0, size.height > 0 { onAspectRatio(size.width / size.height) }
                        }
                        .onReceive(item.publisher(for: \.status).receive(on: DispatchQueue.main)) { status in
                            // Keep the poster visible. A new appearance can try again.
                            if status == .failed, self.player === player { stop() }
                        }
                }
            }
            .onGeometryChange(for: Bool.self) { [viewport] proxy in
                !proxy.frame(in: .global).intersection(viewport).isEmpty
            } action: { visible = $0 }
            .onAppear { start(url) }
            .onChange(of: url) { _, url in
                stop()
                start(url)
            }
            .onDisappear { stop() }
    }

    private func start(_ url: URL?) {
        guard let url, player == nil else { return }
        VideoAudioSession.prepare()
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 2
        let video = AVPlayer(playerItem: item)
        video.isMuted = true
        video.allowsExternalPlayback = false
        player = video
        video.play()
    }

    private func stop() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }
}

#if os(iOS)
private struct GridVideoLayer: UIViewRepresentable {
    let player: AVPlayer
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        (view.layer as? AVPlayerLayer)?.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {
        guard let layer = view.layer as? AVPlayerLayer, layer.player !== player else { return }
        layer.player = player
    }
}
#else
private struct GridVideoLayer: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVPlayerLayer()
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let layer = view.layer as? AVPlayerLayer, layer.player !== player else { return }
        layer.player = player
    }
}
#endif
