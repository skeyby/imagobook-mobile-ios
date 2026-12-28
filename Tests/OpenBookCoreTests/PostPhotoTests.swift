import CoreImage
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import OpenBookCore

@Suite struct PostPhotoTests {
    private func photo(hdr: Bool = false) throws -> DraftMediaFile {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).heic")
        defer { try? FileManager.default.removeItem(at: url) }
        let space = try #require(CGColorSpace(name: hdr ? CGColorSpace.itur_2100_PQ : CGColorSpace.sRGB))
        let white = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 256, height: 128))
        let image = hdr ? white.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: 2]) : white
        let rendered = try #require(CIContext().createCGImage(image, from: image.extent,
                                                             format: hdr ? .RGBA16 : .RGBA8, colorSpace: space))
        let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, rendered, [kCGImagePropertyOrientation: 6] as CFDictionary)
        try #require(CGImageDestinationFinalize(dest))
        return try DraftMediaFile(copying: url, mimeType: "image/heic")
    }

    @Test func fallbackAndPassthrough() async throws {
        let original = try photo()
        let bytes = try Data(contentsOf: original.url)
        let jpeg = try PostPhoto.convert(original, availableTypes: [UTType.jpeg.identifier])
        #expect(jpeg.mimeType == "image/jpeg")
        let source = try #require(CGImageSourceCreateWithURL(jpeg.url as CFURL, nil))
        #expect(CGImageSourceGetType(source) == UTType.jpeg.identifier as CFString)
        let unchanged = try await PostPhoto.shared.prepare(jpeg)
        #expect(unchanged === jpeg)
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(decoded.width == 128 && decoded.height == 256)
        #expect(try Data(contentsOf: original.url) == bytes)
    }

    @Test func cancelledImportDoesNotReturnAnAttachment() async throws {
        let file = try photo()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await PostPhoto.shared.prepare(file)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test(arguments: [false, true])
    func preservesRangeAndOrientation(hdr: Bool) async throws {
        guard (CGImageDestinationCopyTypeIdentifiers() as? [String])?.contains("public.avif") == true else { return }
        let original = try photo(hdr: hdr)
        let result = try await PostPhoto.shared.prepare(original)
        #expect(result.mimeType == "image/avif")
        #expect(result.filename.hasSuffix(".avif"))
        let decoded = try #require(CIImage(contentsOf: result.url))
        #expect(decoded.extent.size == CGSize(width: 128, height: 256))
        let space = try #require(CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
        var pixel = [Float](repeating: 0, count: 4)
        CIContext().render(decoded, toBitmap: &pixel, rowBytes: 16,
                           bounds: CGRect(x: 64, y: 128, width: 1, height: 1), format: .RGBAf, colorSpace: space)
        #expect(hdr ? pixel[0] > 3 : (0.95...1.05).contains(pixel[0]))
    }
}
