import ImageIO
import OpenBookCore
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum ImagePixelBudget: Int {
    case icon = 256_000
    case thumbnail = 1_000_000
    case videoPoster = 4_000_000
    #if os(tvOS)
    case television = 10_000_000
    #endif
    case photo = 64_000_000
}

/// Keep the loading task alive even when the placeholder has no visible content.
struct RemoteImage<Content: View>: View {
    let url: URL?
    var preview: URL? = nil
    var pixelBudget: ImagePixelBudget = .photo
    @ViewBuilder let content: (AsyncImagePhase) -> Content

    private struct Request: Equatable {
        let url: URL?
        let preview: URL?
        let pixelBudget: ImagePixelBudget
    }

    @State private var loaded: (request: Request, phase: AsyncImagePhase)?

    var body: some View {
        let request = Request(url: url, preview: preview, pixelBudget: pixelBudget)
        let phase = loaded.flatMap { $0.request == request ? $0.phase : nil }
        ZStack { content(phase ?? .empty) }
        .task(id: request) {
            guard loaded?.request != request else { return }
            loaded = nil
            guard let url else { return }
            let phase = await loadRemoteImage(url, preview: preview, pixelBudget: pixelBudget)
            if !Task.isCancelled { loaded = (request, phase) }
        }
        .onDisappear { loaded = nil }
    }
}

func loadRemoteImage(_ url: URL, preview: URL?, pixelBudget: ImagePixelBudget = .photo) async -> AsyncImagePhase {
    do {
        let data: Data
        do {
            data = try await PhotoTransfer.data(from: url)
        } catch let error as URLError where error.code == .dataLengthExceedsMaximum || error.code == .cannotDecodeContentData {
            guard let preview, preview != url else { throw error }
            return await loadRemoteImage(preview, preview: nil, pixelBudget: pixelBudget)
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? CGFloat, width > 0,
              let height = info[kCGImagePropertyPixelHeight] as? CGFloat, height > 0 else {
            throw URLError(.cannotDecodeContentData)
        }
        let scale = sqrt(CGFloat(pixelBudget.rawValue) / (width * height))
        #if os(iOS) || os(tvOS)
        var configuration = UIImageReader.Configuration()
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
        #else
        if scale < 1 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(1, Int(max(width, height) * scale))
            ]
            guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                throw URLError(.cannotDecodeContentData)
            }
            return .success(Image(decorative: thumbnail, scale: 1))
        }
        guard let image = NSImage(data: data) else { throw URLError(.cannotDecodeContentData) }
        return .success(Image(nsImage: image))
        #endif
    } catch {
        return .failure(error)
    }
}
