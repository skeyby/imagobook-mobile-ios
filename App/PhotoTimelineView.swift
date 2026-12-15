import OpenBookCore
import SwiftUI

struct PhotoTimelineView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.pixelLength) private var pixelLength
    @State private var feed: PhotoFeed
    let instanceHost: String

    init(instanceHost: String, feed: PhotoFeed = PhotoFeed()) {
        self.instanceHost = instanceHost
        _feed = State(initialValue: feed)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 3 * pixelLength) {
                    ForEach(feed.posts) { post in
                        PhotoPostView(post: post)
                            .task(id: feed.timeline.nextPage) {
                                guard post.id == feed.posts.last?.id else { return }
                                await feed.load(reset: false, credentials: store.authorizedCredentials)
                            }
                    }
                    if let error = feed.errorMessage {
                        VStack(spacing: 12) {
                            Text(error).foregroundStyle(.secondary)
                            Button(feed.needsRestart ? "Ricarica dall’inizio" : "Riprova") {
                                Task { await feed.retry(credentials: store.authorizedCredentials) }
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(24)
                    } else if feed.timeline.hasLoaded && feed.posts.isEmpty && !feed.isLoading {
                        ContentUnavailableView("Nessuna foto nella tua timeline", systemImage: "photo", description: Text("I post con immagini appariranno qui."))
                            .padding(.vertical, 40)
                    }
                    if feed.isLoading {
                        ProgressView("Caricamento…").padding(24)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .background(colorScheme == .dark ? Color.black : Color.white)
            .refreshable { await feed.load(reset: true, credentials: store.authorizedCredentials) }
            .navigationTitle("ImagoBook")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Text(instanceHost)
                        Button("Aggiorna", systemImage: "arrow.clockwise") {
                            Task { await feed.load(reset: true, credentials: store.authorizedCredentials) }
                        }
                        .disabled(feed.isLoading)
                        Button("Scollega istanza", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                            store.disconnect()
                        }
                    } label: {
                        Label("Account", systemImage: "person.crop.circle")
                    }
                }
            }
            .task {
                if !feed.timeline.hasLoaded {
                    await feed.load(reset: true, credentials: store.authorizedCredentials)
                }
            }
        }
    }
}

private struct PhotoPostView: View {
    let post: Post
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.pixelLength) private var pixelLength
    @State private var isRevealed = false

    var body: some View {
        let frame = RoundedRectangle(cornerRadius: 4)
        VStack(alignment: .leading, spacing: 0) {
            if post.postCW && !isRevealed {
                VStack(spacing: 12) {
                    Label("Avviso sul contenuto", systemImage: "eye.slash")
                    if let warning = post.postCWText, !warning.isEmpty { Text(warning) }
                    Button("Mostra foto") { isRevealed = true }.buttonStyle(.bordered)
                }
                .padding(24).frame(maxWidth: .infinity)
                .background(.quaternary)
            } else {
                PhotoCarouselView(photos: post.photos)
            }
        }
        .background(.primary.opacity(colorScheme == .dark ? 0.055 : 0.032), in: frame)
        .clipShape(frame)
        .overlay {
            frame.strokeBorder(.primary.opacity(colorScheme == .dark ? 0.05 : 0.035), lineWidth: pixelLength)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Foto di \(post.postAuthor.personName)")
    }
}
