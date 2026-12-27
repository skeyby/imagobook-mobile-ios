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
            throw OpenBookError.message(L10n.text("import.unknownFormat"))
        }
        file = try DraftMediaFile(copying: url, mimeType: mime)
    }
}

private func jpegCopy(of file: DraftMediaFile) throws -> DraftMediaFile {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).jpg")
    defer { try? FileManager.default.removeItem(at: url) }
    guard let source = CGImageSourceCreateWithURL(file.url as CFURL, nil) else {
        throw OpenBookError.message(L10n.text("import.unreadable"))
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
        throw OpenBookError.message(L10n.text("import.copyFailed"))
    }
    CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary)
    guard CGImageDestinationFinalize(target) else { throw OpenBookError.message(L10n.text("import.jpegFailed")) }
    return try DraftMediaFile(copying: url, mimeType: "image/jpeg")
}

private extension PostVisibility {
    var icon: String {
        switch self {
        case .public: "globe"
        case .unlisted: "link"
        case .followers: "person.2"
        }
    }
}

struct PhotoComposerView: View {
    let session: Int
    let published: () -> Void
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var draft: PostComposer?
    @State private var library = false
    private enum Source { case camera, library }
    @State private var requestedSource: Source?
    @State private var addingCapture = false
    @State private var pickerLimits: InstanceUploadLimits?
    @State private var pickerLimit = 1
    @State private var selection: [PhotosPickerItem] = []
    @State private var removalID: UUID?
    @State private var confirmStop = false
    @State private var cameraBusy = false
    @State private var importError: String?
    @State private var confirmDiscard = false
    @State private var retry = false
    @State private var location = PostLocationRequest()
    @State private var submission: Task<Void, Never>?
    @State private var checkRevision = 0
    @State private var checkError: String?

    private var importing: Bool { requestedSource != nil || !selection.isEmpty }

    private var cancelLabel: String {
        if importing { return L10n.text("action.cancel") }
        if addingCapture { return L10n.text("action.back") }
        return draft == nil || draft?.publication != nil ? L10n.text("action.close") : L10n.text("action.cancel")
    }

    var body: some View {
        NavigationStack {
            Group {
                if importing {
                    ProgressView(L10n.text("import.busy")).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let draft, !addingCapture {
                    if let result = draft.publication {
                        receipt(result, draft: draft)
                    } else {
                        GeometryReader { area in
                            ScrollViewReader { proxy in
                                editor(draft, availableSize: area.size)
                                    .onChange(of: draft.warning.enabled) { _, enabled in
                                        if enabled { proxy.scrollTo("compose-options", anchor: .bottom) }
                                    }
                            }
                        }
                    }
                } else if library {
                    Color.clear
                } else {
                    PostCamera(busy: $cameraBusy, onLibrary: { requestedSource = .library }, onCapture: { prepare([$0]) })
                }
            }
            .background { FeedAppearance.background(for: scheme).ignoresSafeArea() }
            .navigationTitle(draft == nil || addingCapture ? L10n.text("camera.title") : L10n.text("composer.new"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if importing {
                            requestedSource = nil
                            selection = []
                            pickerLimits = nil
                        } else if addingCapture { addingCapture = false }
                        else if draft != nil && draft?.publication == nil { confirmDiscard = true }
                        else { dismiss() }
                    } label: {
                        Image(systemName: addingCapture && !importing ? "chevron.left" : "xmark").font(.system(size: 17, weight: .semibold))
                    }
                    .buttonStyle(FeedCircleButtonStyle.navigation)
                    .accessibilityLabel(cancelLabel)
                    .help(cancelLabel)
                    .disabled(submission != nil || cameraBusy)
                }
                .flatBackground()
                if let draft, draft.publication == nil, !addingCapture, !importing {
                    ToolbarItem(placement: .confirmationAction) {
                        let enabled = draft.canSubmit && !location.isPending && submission == nil
                        Button { submit(draft) } label: {
                            Image(systemName: "paperplane").font(.system(size: 19, weight: .semibold))
                        }
                        .buttonStyle(FeedCircleButtonStyle.navigation)
                        .disabled(!enabled)
                        .opacity(enabled ? 1 : 0.45)
                        .accessibilityLabel(L10n.text("composer.publish"))
                        .help(L10n.text("composer.publish"))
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
        .interactiveDismissDisabled(cameraBusy || !selection.isEmpty || (draft != nil && draft?.publication == nil))
        .task(id: requestedSource) {
            guard let source = requestedSource else { return }
            defer { if !Task.isCancelled { requestedSource = nil } }
            do {
                let auth = try await credentials()
                let limits = try await store.api.uploadLimits(credentials: auth)
                let capacity = limits.maxAttachmentsPerPost
                guard !Task.isCancelled, requestedSource == source, session == store.sessionRevision else { return }
                let remaining = capacity - (draft?.attachments.count ?? 0)
                guard remaining > 0 else {
                    throw OpenBookError.message(L10n.count("attachments.max", capacity))
                }
                if source == .camera { addingCapture = true }
                else {
                    pickerLimits = limits
                    pickerLimit = remaining
                    library = true
                }
            } catch { if !Task.isCancelled { importError = error.localizedDescription } }
        }
        .photosPicker(isPresented: $library, selection: $selection, maxSelectionCount: pickerLimit,
                      selectionBehavior: .ordered, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
        .task(id: selection) {
            guard !selection.isEmpty else { return }
            let batch = selection
            defer {
                if !Task.isCancelled && batch == selection {
                    selection = []
                    pickerLimits = nil
                }
            }
            do {
                // Commit the ordered batch only when every file is ready.
                guard let pickerLimits else { throw OpenBookError.message(L10n.text("attachments.noLimits")) }
                var files: [DraftMediaFile] = []
                let existing = draft?.attachments.count ?? 0
                for item in batch {
                    try Task.checkCancellation()
                    guard let media = try await item.loadTransferable(type: PickedMedia.self) else {
                        throw OpenBookError.message(L10n.text("import.fileFailed"))
                    }
                    try Task.checkCancellation()
                    let file: DraftMediaFile
                    if ["image/heic", "image/heif"].contains(media.file.mimeType) {
                        file = try await Task.detached(priority: .userInitiated) {
                            try jpegCopy(of: media.file)
                        }.value
                    } else { file = media.file }
                    try pickerLimits.validate(file, position: existing + files.count + 1)
                    files.append(file)
                }
                try Task.checkCancellation()
                if batch == selection { prepare(files) }
            } catch { if !Task.isCancelled { importError = error.localizedDescription } }
        }
        .alert(L10n.text("composer.removePrompt"), isPresented: Binding(
            get: { removalID != nil }, set: { if !$0 { removalID = nil } }
        ), presenting: removalID) { id in
            Button(L10n.text("composer.remove"), role: .destructive) { draft?.remove(id: id) }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        }
        .alert(L10n.text("composer.stopPrompt"), isPresented: $confirmStop) {
            Button(L10n.text("composer.stop"), role: .destructive) { submission?.cancel() }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        }
        .alert(L10n.text("import.failed"), isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button(L10n.text("action.ok"), role: .cancel) {}
        } message: { Text(importError ?? "") }
        .alert(L10n.text("draft.discardPrompt"), isPresented: $confirmDiscard) {
            Button(L10n.text("draft.discardToCamera"), role: .destructive) {
                location.cancel()
                draft = nil
            }
            Button(L10n.text("draft.discardAndClose"), role: .destructive) { dismiss() }
            Button(L10n.text("draft.keepEditing"), role: .cancel) {}
        }
        .alert(L10n.text("composer.duplicate"), isPresented: $retry) {
            Button(L10n.text("composer.allowRetry"), role: .destructive) { draft?.allowAnotherAttempt() }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        } message: { Text(L10n.text("composer.duplicateWarning")) }
        .onDisappear {
            submission?.cancel()
            location.cancel()
        }
    }

    private func prepare(_ files: [DraftMediaFile]) {
        guard session == store.sessionRevision, let file = files.first else { return }
        addingCapture = false
        if let draft {
            draft.append(files)
            return
        }
        let platform: PostGenerator.Platform
        #if os(macOS)
        platform = .macOS
        #else
        platform = ProcessInfo.processInfo.isiOSAppOnMac ? .macOS :
            (UIDevice.current.userInterfaceIdiom == .pad ? .iPadOS : .iOS)
        #endif
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let composer = PostComposer(file: file, api: store.api, generator: .init(platform: platform, version: version))
        composer.append(Array(files.dropFirst()))
        composer.select(0)
        draft = composer
    }

    private func editor(_ draft: PostComposer, availableSize: CGSize) -> some View {
        let currentID = draft.selected.id
        let alt = Binding(get: { draft.attachments.first { $0.id == currentID }?.altText ?? "" },
                          set: { draft.setAltText($0, for: currentID) })
        return ScrollView {
            VStack(spacing: 0) {
                carousel(draft, availableSize: availableSize)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay { FeedOutline(shape: RoundedRectangle(cornerRadius: 4)) }
                VStack(alignment: .leading, spacing: 12) {
                    attachmentControls(draft)
                    Divider()
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        rowIcon("accessibility")
                        VStack(alignment: .leading, spacing: 5) {
                            Text(L10n.text("composer.alt")).fontWeight(.medium)
                            TextField(L10n.text("composer.altHint"), text: alt, axis: .vertical)
                                .id(currentID)
                                .lineLimit(1...5)
                                .accessibilityIdentifier("compose-alt")
                            if let invalid = draft.firstInvalidAltIndex {
                                if invalid == draft.selectedIndex {
                                    Text(L10n.text("composer.altLimit")).foregroundStyle(.red)
                                } else {
                                    Button {
                                        draft.select(invalid)
                                    } label: {
                                        VStack(alignment: .leading) {
                                            Text(L10n.text("carousel.attachmentPosition", invalid + 1, draft.attachments.count))
                                            Text(L10n.text("composer.altLimit"))
                                        }
                                    }
                                    .foregroundStyle(.red)
                                }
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
                    .id("compose-options")
            }
            .font(.subheadline)
            .disabled(submission != nil || draft.uncertain)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if submission != nil {
                VStack(spacing: 8) {
                    if let percent = draft.uploadProgress?.percent {
                        HStack {
                            Text(percent == 100 ? L10n.text("composer.waiting") : L10n.text("composer.sending"))
                            Spacer()
                            Text(Double(percent) / 100, format: .percent).monospacedDigit()
                        }
                        ProgressView(value: Double(percent), total: 100).accessibilityHidden(true)
                    } else { ProgressView(L10n.text("composer.preparing")) }
                    Button(L10n.text("composer.stop"), role: .destructive) { confirmStop = true }
                }
                .padding().frame(maxWidth: .infinity)
                .background(FeedAppearance.caption(for: scheme))
            } else if let error = draft.errorMessage {
                VStack(spacing: 8) {
                    Text(error).font(.callout).foregroundStyle(.red)
                    if draft.uncertain { Button(L10n.text("composer.reviewRetry")) { retry = true } }
                }
                .padding().frame(maxWidth: .infinity)
                .background(FeedAppearance.caption(for: scheme))
            }
        }
    }

    @ViewBuilder private func carousel(_ draft: PostComposer, availableSize: CGSize) -> some View {
        let items = draft.attachments
        if items.count == 1 {
            ComposerPreview(file: draft.selected.file, availableSize: availableSize)
                .id(draft.selected.id)
        } else {
            let page = Binding(get: { draft.selectedIndex }, set: { draft.select($0) })
            Group {
                #if os(iOS)
                TabView(selection: page) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        ComposerPreview(file: item.file, availableSize: availableSize, active: index == draft.selectedIndex)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                #else
                MacPhotoPager(count: items.count, selection: page) { index in
                    ComposerPreview(file: items[index].file, availableSize: availableSize, active: index == draft.selectedIndex)
                        .id(items[index].id)
                }
                #endif
            }
            .id(items.map(\.id))
            .frame(height: min(availableSize.width, availableSize.height * 0.62))
            .clipped()
        }
    }

    private func attachmentControls(_ draft: PostComposer) -> some View {
        let index = draft.selectedIndex
        let count = draft.attachments.count
        return HStack(spacing: 8) {
            Menu {
                Button(L10n.text("camera.library"), systemImage: "photo.on.rectangle") { requestedSource = .library }
                Button(L10n.text("camera.title"), systemImage: "camera") { requestedSource = .camera }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "plus").modifier(FeedCircleFrame(diameter: 44))
                    if count == 1 { Text(L10n.text("composer.add")).font(.subheadline) }
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
            .accessibilityLabel(L10n.text("composer.add"))
            .help(L10n.text("composer.add"))
            Spacer(minLength: 0)
            if count > 1 {
                Button { draft.select(index - 1) } label: { Image(systemName: "chevron.left") }
                    .disabled(index == 0).opacity(index == 0 ? 0.4 : 1)
                    .accessibilityLabel(L10n.text("carousel.previousMedia"))
                Text(verbatim: "\(index + 1) / \(count)").monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityLabel(L10n.text("carousel.attachmentPosition", index + 1, count))
                Button { draft.select(index + 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(index == count - 1).opacity(index == count - 1 ? 0.4 : 1)
                    .accessibilityLabel(L10n.text("carousel.nextMedia"))
                Spacer(minLength: 0)
                Menu {
                    Button(L10n.text("composer.earlier"), systemImage: "arrow.left") { draft.moveSelected(by: -1) }
                        .disabled(index == 0)
                    Button(L10n.text("composer.later"), systemImage: "arrow.right") { draft.moveSelected(by: 1) }
                        .disabled(index == count - 1)
                    Button(L10n.text("composer.remove"), systemImage: "trash", role: .destructive) { removalID = draft.selected.id }
                } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).menuIndicator(.hidden)
                .accessibilityLabel(L10n.text("composer.manage"))
                .help(L10n.text("composer.manage"))
            }
        }
        .buttonStyle(FeedCircleButtonStyle.navigation)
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
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    rowIcon("text.alignleft")
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L10n.text("post.title")).fontWeight(.medium)
                        TextField(L10n.text("composer.caption"), text: $draft.content, axis: .vertical)
                            .textFieldStyle(.plain)
                            .lineLimit(2...8)
                            .accessibilityLabel(L10n.text("post.title"))
                            .accessibilityIdentifier("compose-caption")
                    }
                }
                .padding(.vertical, 14)
                Divider().padding(.leading, 32)
                Menu {
                    Picker(L10n.text("field.visibility"), selection: $draft.visibility) {
                        ForEach(PostVisibility.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    HStack(spacing: 10) {
                        rowIcon(draft.visibility.icon)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 4) {
                                Text(L10n.text("field.visibility")).fontWeight(.medium)
                                Spacer(minLength: 0)
                                Text(draft.visibility.title).foregroundStyle(.secondary)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(L10n.text("field.visibility")).fontWeight(.medium)
                                Text(draft.visibility.title).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 10)
                        }
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .accessibilityLabel(L10n.text("field.visibility"))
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
                        Text(L10n.text("location.current")).fontWeight(.medium)
                    }
                }
                .toggleStyle(.switch)
                .frame(minHeight: 52)
                .accessibilityIdentifier("compose-location")
                if location.isPending {
                    ProgressView(L10n.text("location.locating")).controlSize(.small)
                        .padding(.bottom, 12).padding(.leading, 32)
                }
                if let message = location.message {
                    Text(message).foregroundStyle(.secondary).font(.caption)
                        .padding(.bottom, 12).padding(.leading, 32)
                } else if draft.location != nil {
                    Text(L10n.text("location.explain"))
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.bottom, 12).padding(.leading, 32)
                }
                Divider().padding(.leading, 32)
                warningOptions($draft.warning)
            }
            .padding(.horizontal, 14)
            .background { card.fill(FeedAppearance.caption(for: scheme)) }
            .overlay { FeedOutline(shape: card) }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "info.circle").accessibilityHidden(true)
                Text(L10n.text("location.metadata"))
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 6)
        }
    }

    @ViewBuilder private func warningOptions(_ warning: Binding<PostWarning>) -> some View {
        Toggle(isOn: warning.enabled) {
            HStack(spacing: 10) {
                rowIcon("eye.slash")
                Text(L10n.text("warning.sensitive")).fontWeight(.medium)
            }
        }
        .toggleStyle(.switch)
        .frame(minHeight: 52)
        .accessibilityIdentifier("compose-warning")
        if warning.wrappedValue.enabled {
            let value = warning.wrappedValue
            VStack(alignment: .leading, spacing: 8) {
                TextField(L10n.text("warning.reason"), text: warning.reason, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...5)
                    .accessibilityLabel(L10n.text("warning.reason"))
                    .accessibilityIdentifier("compose-warning-reason")
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if value.isValid {
                        Text(L10n.text("warning.explanation"))
                    } else {
                        Text(L10n.text("warning.tooLong")).foregroundStyle(.red)
                    }
                    Spacer(minLength: 0)
                    Text(verbatim: "\(value.length) / \(PostWarning.limit)")
                        .monospacedDigit()
                        .fixedSize()
                        .foregroundStyle(value.isValid ? Color.secondary : Color.red)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.leading, 32)
            .padding(.bottom, 14)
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
            defer { submission = nil; confirmStop = false }
            await draft.submit(credentials: credentials)
        }
    }

    @ViewBuilder private func receipt(_ result: PostCreation, draft: PostComposer) -> some View {
        if case .deferred(let id) = result {
            VStack(spacing: 16) {
                Image(systemName: "clock").font(.largeTitle)
                Text(L10n.text("video.received")).font(.headline)
                Text(L10n.text("video.pending"))
                if let checkError {
                    Text(checkError).foregroundStyle(.secondary)
                    Button(L10n.text("video.recheck")) { checkRevision += 1 }
                } else if id != nil { ProgressView(L10n.text("video.checking")) }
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
    var active = true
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
                    .frame(maxHeight: min(height, availableSize.height * 0.75))
            } else if let player {
                Color.black.aspectRatio(videoAspect, contentMode: .fit)
                    .frame(maxHeight: availableSize.height * 0.75)
                    .overlay { VideoPlayer(player: player) }
            }
            else if failed { Text(L10n.text("preview.unavailable")).padding() }
            else { ProgressView().frame(height: 220) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel(L10n.text("attachment.preview"))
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
        .onChange(of: active) { _, visible in if !visible { player?.pause() } }
        .onDisappear { player?.pause() }
    }
}
