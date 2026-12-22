import SwiftUI
import AVKit
import PhotosUI
import UniformTypeIdentifiers
import CoreTransferable
import OpenBookCore

private struct PickedMedia: Transferable, Sendable {
    let file: DraftMediaFile
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { try Self(copying: $0.file) }
        FileRepresentation(importedContentType: .movie) { try Self(copying: $0.file) }
    }

    init(copying url: URL) throws {
        let imageType = CGImageSourceCreateWithURL(url as CFURL, nil)
            .flatMap { CGImageSourceGetType($0) }.flatMap { UTType($0 as String) }
        guard let type = imageType ?? UTType(filenameExtension: url.pathExtension),
              type.conforms(to: .image) || type.conforms(to: .movie), let mime = type.preferredMIMEType else {
            throw OpenBookError.message("Formato della foto o del video non riconosciuto.")
        }
        file = try DraftMediaFile(copying: url, mimeType: mime)
    }
}

private func jpegCopy(of file: DraftMediaFile) throws -> DraftMediaFile {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).jpg")
    defer { try? FileManager.default.removeItem(at: url) }
    guard let source = CGImageSourceCreateWithURL(file.url as CFURL, nil) else {
        throw OpenBookError.message("Impossibile leggere la foto selezionata.")
    }
    let index = CGImageSourceGetPrimaryImageIndex(source)
    guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
          let width = properties[kCGImagePropertyPixelWidth] as? Int,
          let height = properties[kCGImagePropertyPixelHeight] as? Int,
          width > 0, height > 0, width <= 64_000_000 / height,
          let image = CGImageSourceCreateThumbnailAtIndex(source, index, [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceThumbnailMaxPixelSize: max(width, height)
          ] as CFDictionary),
          let target = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
        throw OpenBookError.message("Impossibile creare una copia JPEG di questa foto.")
    }
    CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary)
    guard CGImageDestinationFinalize(target) else { throw OpenBookError.message("Conversione JPEG non riuscita.") }
    return try DraftMediaFile(copying: url, mimeType: "image/jpeg")
}

struct PhotoComposerView: View {
    let session: Int
    let published: () -> Void
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var draft: PostComposer?
    @State private var library = false
    @State private var selection: PhotosPickerItem?
    @State private var cameraBusy = false
    @State private var importError: String?
    @State private var confirmDiscard = false
    @State private var retry = false
    @State private var location = PostLocationRequest()
    @State private var submission: Task<Void, Never>?
    @State private var checkRevision = 0
    @State private var checkError: String?

    var body: some View {
        NavigationStack {
            Group {
                if let draft {
                    if let result = draft.publication {
                        receipt(result, draft: draft)
                    } else {
                        GeometryReader { area in
                            editor(draft, availableSize: area.size)
                        }
                    }
                } else if selection != nil {
                    ProgressView("Importazione…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if library {
                    Color.clear
                } else {
                    PostCamera(busy: $cameraBusy, onLibrary: { library = true }, onCapture: prepare)
                }
            }
            .background { FeedAppearance.background(for: scheme).ignoresSafeArea() }
            .navigationTitle(draft == nil ? "Fotocamera" : "Nuovo post")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    let label = draft == nil || draft?.publication != nil ? "Chiudi" : "Annulla"
                    Button {
                        if draft != nil && draft?.publication == nil { confirmDiscard = true }
                        else { dismiss() }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .semibold))
                    }
                    .buttonStyle(FeedCircleButtonStyle.navigation)
                    .accessibilityLabel(label)
                    .help(label)
                    .disabled(submission != nil || cameraBusy)
                }
                .flatBackground()
                if let draft, draft.publication == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        let enabled = draft.canSubmit && !location.isPending && submission == nil
                        Button { submit(draft) } label: {
                            Image(systemName: "paperplane").font(.system(size: 19, weight: .semibold))
                        }
                        .buttonStyle(FeedCircleButtonStyle.navigation)
                        .disabled(!enabled)
                        .opacity(enabled ? 1 : 0.45)
                        .accessibilityLabel("Pubblica")
                        .help("Pubblica")
                        .accessibilityIdentifier("compose-publish")
                    }
                    .flatBackground()
                }
            }
        }
        .onChange(of: draft?.publication) { _, result in
            guard result == .published, session == store.sessionRevision else { return }
            published()
            dismiss()
        }
        .interactiveDismissDisabled(cameraBusy || (draft != nil && draft?.publication == nil))
        .photosPicker(isPresented: $library, selection: $selection, matching: .any(of: [.images, .videos]),
                      preferredItemEncoding: .current)
        .task(id: selection) {
            guard let selection else { return }
            defer { self.selection = nil }
            do {
                guard let item = try await selection.loadTransferable(type: PickedMedia.self) else {
                    throw OpenBookError.message("Impossibile importare il file selezionato.")
                }
                try Task.checkCancellation()
                if ["image/heic", "image/heif"].contains(item.file.mimeType) {
                    let copy = try await Task.detached(priority: .userInitiated) {
                        try jpegCopy(of: item.file)
                    }.value
                    try Task.checkCancellation()
                    prepare(copy)
                } else {
                    prepare(item.file)
                }
            } catch { if !Task.isCancelled { importError = error.localizedDescription } }
        }
        .alert("Importazione non riuscita", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(importError ?? "") }
        .alert("Eliminare la bozza?", isPresented: $confirmDiscard) {
            Button("Elimina e torna alla fotocamera", role: .destructive) {
                location.cancel()
                draft = nil
            }
            Button("Elimina e chiudi", role: .destructive) { dismiss() }
            Button("Continua a modificare", role: .cancel) {}
        }
        .alert("Possibile duplicato", isPresented: $retry) {
            Button("Abilita un nuovo invio", role: .destructive) { draft?.allowAnotherAttempt() }
            Button("Annulla", role: .cancel) {}
        } message: { Text("Il server potrebbe aver già ricevuto il post. Se pubblichi di nuovo potresti creare un duplicato.") }
        .onDisappear {
            submission?.cancel()
            location.cancel()
        }
    }

    private func prepare(_ file: DraftMediaFile) {
        guard session == store.sessionRevision else { return }
        let platform: PostGenerator.Platform
        #if os(macOS)
        platform = .macOS
        #else
        platform = ProcessInfo.processInfo.isiOSAppOnMac ? .macOS :
            (UIDevice.current.userInterfaceIdiom == .pad ? .iPadOS : .iOS)
        #endif
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        draft = PostComposer(file: file, api: store.api, generator: .init(platform: platform, version: version))
    }

    private func editor(_ draft: PostComposer, availableSize: CGSize) -> some View {
        @Bindable var draft = draft
        return ScrollView {
            VStack(spacing: 0) {
                ComposerPreview(file: draft.file, availableSize: availableSize)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay { FeedOutline(shape: RoundedRectangle(cornerRadius: 4)) }
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Scrivi una descrizione…", text: $draft.content, axis: .vertical)
                        .lineLimit(2...8)
                        .font(.body)
                        .accessibilityIdentifier("compose-caption")
                    Divider()
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        rowIcon("accessibility")
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Testo alternativo").fontWeight(.medium)
                            TextField("Descrivi il contenuto per chi non può vederlo", text: $draft.altText, axis: .vertical)
                                .lineLimit(1...5)
                                .accessibilityIdentifier("compose-alt")
                            if draft.altText.unicodeScalars.count > 1000 {
                                Text("Il testo alternativo supera i 1000 caratteri.").foregroundStyle(.red)
                            }
                        }
                    }
                }
                .textFieldStyle(.plain)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background { CaptionAppendix().fill(FeedAppearance.caption(for: scheme)) }
                .overlay { FeedOutline(shape: CaptionAppendix()) }

                publicationOptions(draft)
                    .padding(.top, 14)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 20)
            }
            .font(.subheadline)
            .disabled(submission != nil || draft.uncertain)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if submission != nil {
                ProgressView("Invio in corso…").padding().frame(maxWidth: .infinity)
                    .background(FeedAppearance.caption(for: scheme))
            } else if let error = draft.errorMessage {
                VStack(spacing: 8) {
                    Text(error).font(.callout).foregroundStyle(.red)
                    if draft.uncertain { Button("Valuta un nuovo invio") { retry = true } }
                }
                .padding().frame(maxWidth: .infinity)
                .background(FeedAppearance.caption(for: scheme))
            }
        }
    }

    private func rowIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.body)
            .frame(width: 22)
            .accessibilityHidden(true)
    }

    private func publicationOptions(_ draft: PostComposer) -> some View {
        @Bindable var draft = draft
        let card = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Menu {
                    Picker("Visibilità", selection: $draft.visibility) {
                        ForEach(PostVisibility.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    HStack(spacing: 10) {
                        rowIcon("globe")
                        Text("Visibilità").fontWeight(.medium)
                        Spacer(minLength: 4)
                        Text(draft.visibility.title).foregroundStyle(.secondary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .accessibilityLabel("Visibilità")
                .accessibilityValue(draft.visibility.title)
                .accessibilityIdentifier("compose-visibility")
                Divider().padding(.leading, 32)
                Toggle(isOn: Binding(get: { location.isPending || draft.location != nil }, set: { enabled in
                    location.cancel()
                    draft.location = nil
                    if enabled { location.start { draft.location = $0 } }
                })) {
                    HStack(spacing: 10) {
                        rowIcon("mappin.and.ellipse")
                        Text("Posizione attuale").fontWeight(.medium)
                    }
                }
                .toggleStyle(.switch)
                .frame(minHeight: 52)
                .accessibilityIdentifier("compose-location")
                if location.isPending {
                    ProgressView("Cerco la posizione…").controlSize(.small)
                        .padding(.bottom, 12).padding(.leading, 32)
                }
                if let message = location.message {
                    Text(message).foregroundStyle(.secondary).font(.caption)
                        .padding(.bottom, 12).padding(.leading, 32)
                } else if draft.location != nil {
                    Text("Alla pubblicazione, l’istanza riceverà le coordinate per cercare la città più vicina.")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.bottom, 12).padding(.leading, 32)
                }
            }
            .padding(.horizontal, 14)
            .background { card.fill(FeedAppearance.caption(for: scheme)) }
            .overlay { FeedOutline(shape: card) }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "info.circle").accessibilityHidden(true)
                Text("Il file originale può contenere la posizione dello scatto anche se disattivi questa opzione.")
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 6)
        }
    }

    private func credentials() async throws -> Credentials {
        guard session == store.sessionRevision else { throw CancellationError() }
        let auth = try await store.authorizedCredentials()
        guard session == store.sessionRevision else { throw CancellationError() }
        return auth
    }

    private func submit(_ draft: PostComposer) {
        guard submission == nil, !location.isPending, draft.canSubmit else { return }
        submission = Task {
            defer { submission = nil }
            await draft.submit(credentials: credentials)
        }
    }

    @ViewBuilder private func receipt(_ result: PostCreation, draft: PostComposer) -> some View {
        if case .deferred(let id) = result {
            VStack(spacing: 16) {
                Image(systemName: "clock").font(.largeTitle)
                Text("Video ricevuto").font(.headline)
                Text("La pubblicazione non è ancora confermata. Puoi chiudere questa schermata e controllare il profilo più tardi.")
                if let checkError {
                    Text(checkError).foregroundStyle(.secondary)
                    Button("Ricontrolla") { checkRevision += 1 }
                } else if id != nil { ProgressView("Verifico la pubblicazione…") }
            }
            .multilineTextAlignment(.center).padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: checkRevision) {
                guard id != nil else { return }
                checkError = nil
                do {
                    while !Task.isCancelled {
                        try await Task.sleep(for: .seconds(5))
                        try await draft.checkPublication(credentials: credentials)
                        guard draft.publication == result else { return }
                    }
                } catch { if !Task.isCancelled { checkError = error.localizedDescription } }
            }
        }
    }
}

private struct ComposerPreview: View {
    let file: DraftMediaFile
    let availableSize: CGSize
    @State private var image: CGImage?
    @State private var player: AVPlayer?
    @State private var videoAspect: CGFloat = 16.0 / 9.0
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                let height = availableSize.width * CGFloat(image.height) / CGFloat(image.width)
                Image(decorative: image, scale: 1)
                    .resizable().scaledToFit()
                    .frame(height: min(height, availableSize.height * 0.75))
            } else if let player {
                Color.black.aspectRatio(videoAspect, contentMode: .fit)
                    .overlay { VideoPlayer(player: player) }
            }
            else if failed { Text("Anteprima non disponibile").padding() }
            else { ProgressView().frame(height: 220) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Anteprima allegato")
        .task(id: file.id) {
            if file.mimeType.hasPrefix("video/") {
                let asset = AVURLAsset(url: file.url)
                if let track = try? await asset.loadTracks(withMediaType: .video).first,
                   let size = try? await track.load(.naturalSize),
                   let transform = try? await track.load(.preferredTransform) {
                    let display = size.applying(transform)
                    let ratio = abs(display.width / display.height)
                    if ratio.isFinite && ratio > 0 { videoAspect = ratio }
                }
                guard !Task.isCancelled else { return }
                VideoAudioSession.prepare()
                player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            } else {
                let url = file.url
                image = await Task.detached {
                    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil as CGImage? }
                    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 2048
                    ] as CFDictionary)
                }.value
                failed = image == nil
            }
        }
        .onDisappear { player?.pause() }
    }
}
