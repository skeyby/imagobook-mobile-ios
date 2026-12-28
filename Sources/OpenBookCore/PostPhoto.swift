import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Prepare a temporary upload without touching the camera or library original.
public actor PostPhoto {
    // Image I/O may finish an in-flight encode after cancellation. Keep peak memory
    // bounded by letting the next conversion start only once it has returned.
    public static let shared = PostPhoto()
    private init() {}

    public func prepare(_ file: DraftMediaFile) throws -> DraftMediaFile {
        try Task.checkCancellation()
        guard file.mimeType == "image/heic" || file.mimeType == "image/heif" else { return file }
        let result = try Self.convert(file, availableTypes: CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])
        try Task.checkCancellation()
        return result
    }

    static func convert(_ file: DraftMediaFile, availableTypes: [String]) throws -> DraftMediaFile {
        guard let source = CGImageSourceCreateWithURL(file.url as CFURL, nil) else {
            throw OpenBookError.message(L10n.text("import.unreadable"))
        }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 64_000_000 / height else {
            throw OpenBookError.message(L10n.text("import.copyFailed"))
        }

        if availableTypes.contains("public.avif"),
           let avif = autoreleasepool(invoking: {
               avifCopy(file.url, source: source, index: index, properties: properties)
           }) {
            return avif
        }

        try Task.checkCancellation()
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height)
        ] as CFDictionary) else { throw OpenBookError.message(L10n.text("import.copyFailed")) }
        guard let jpeg = write(image, type: .jpeg, hdr: false) else {
            throw OpenBookError.message(L10n.text("import.jpegFailed"))
        }
        return jpeg
    }

    private static func avifCopy(_ url: URL, source: CGImageSource, index: Int,
                                 properties: [CFString: Any]) -> DraftMediaFile? {
        guard let type = UTType("public.avif"),
              var image = CIImage(contentsOf: url, options: [.expandToHDR: true]) else { return nil }

        var hdr = image.colorSpace.map(CGColorSpaceUsesITUR_2100TF) == true
        if #available(iOS 18, macOS 15, *) {
            hdr = hdr || image.contentHeadroom > 1
        }
        // Some runtimes expose the gain map but omit its metadata from CIImage.properties.
        // Restore the original tags before applying the map to the unrotated SDR base.
        if !hdr, let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, index, kCGImageAuxiliaryDataTypeHDRGainMap) as? [String: Any] {
            let key = kCGImageAuxiliaryDataInfoMetadata as String
            guard #available(iOS 18, macOS 15, *), let metadata = info[key],
                  let base = CIImage(contentsOf: url, options: [.expandToHDR: false]),
                  let map = CIImage(contentsOf: url, options: [.auxiliaryHDRGainMap: true]) else { return nil }
            var tags = map.properties
            tags[key] = metadata
            image = base.applyingGainMap(map.settingProperties(tags))
            guard image.contentHeadroom > 1 else { return nil }
            hdr = true
        }

        let orientation = properties[kCGImagePropertyOrientation] as? Int32 ?? 1
        image = image.oriented(forExifOrientation: orientation)
        let context = CIContext(options: [.cacheIntermediates: false])
        guard let space = CGColorSpace(name: hdr ? CGColorSpace.itur_2100_PQ : CGColorSpace.sRGB),
              let rendered = context.createCGImage(image, from: image.extent,
                                                   format: hdr ? .RGBA16 : .RGBA8, colorSpace: space) else { return nil }
        return write(rendered, type: type, hdr: hdr)
    }

    private static func write(_ image: CGImage, type: UTType, hdr: Bool) -> DraftMediaFile? {
        guard let ext = type.preferredFilenameExtension, let mime = type.preferredMIMEType else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
        defer { try? FileManager.default.removeItem(at: url) }
        guard let target = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { return nil }
        var options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.94]
        if #available(iOS 18, macOS 15, *), hdr {
            options[kCGImageDestinationEncodeRequest] = kCGImageDestinationEncodeToISOHDR
        }
        CGImageDestinationAddImage(target, image, options as CFDictionary)
        guard CGImageDestinationFinalize(target) else { return nil }
        if hdr {
            guard let result = CIImage(contentsOf: url), result.colorSpace.map(CGColorSpaceUsesITUR_2100TF) == true else { return nil }
        }
        return try? DraftMediaFile(copying: url, mimeType: mime)
    }
}
