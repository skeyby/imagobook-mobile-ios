import Foundation
import Testing
@testable import OpenBookCore

private let publicationID = "5146b1f5-0e95-4be9-a194-25cb5d1d8081"
private func attachment(_ contents: String = "file-bytes", mime: String = "image/jpeg", alt: String = "",
                        fileExtension: String = "jpg") throws -> DraftAttachment {
    let source = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(UUID()).\(fileExtension)")
    try Data(contents.utf8).write(to: source)
    defer { try? FileManager.default.removeItem(at: source) }
    return DraftAttachment(file: try DraftMediaFile(copying: source, mimeType: mime), altText: alt)
}
private final class MediaProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        #expect(request.value(forHTTPHeaderField: "Accept-Language") == L10n.bundle.preferredLocalizations.first)
        let scenario = request.value(forHTTPHeaderField: "Scenario")!
        let url = request.url!
        guard url.host == "example.org", request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token" else {
            Issue.record("Unexpected destination or authentication")
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        var code = 200
        var headers = [String: String]()
        var body = ""
        switch (request.httpMethod, url.path) {
        case ("GET", "/rest/v1/instance"):
            let limit = scenario == "small" ? 30 : 10000
            body = scenario == "missing" ? "{}" : """
            {"instanceUploadLimits":{"maxAttachmentsPerPost":1,"maxAttachmentBytes":1000,"maxVideoAttachmentBytes":null,"maxRequestBytes":\(limit)}}
            """
        case ("POST", "/rest/v1/posts"):
            if ["small", "missing", "no-video"].contains(scenario) { Issue.record("Upload without valid limits") }
            if request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") != true {
                Issue.record("Missing multipart body")
            }
            code = Int(scenario) ?? 202
            if scenario == "timeout" {
                client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
                return
            }
            if code == 202 {
                headers["Location"] = "https://\(scenario == "unsafe" ? "other" : "example").org/rest/v1/postPublication/\(publicationID)"
                body = #"{"postPublicationId":"\#(publicationID)","postPublicationStatus":"pending","postId":null}"#
            }
            if code == 422 { body = #"{"errors":{"postAttributes.postLocation":["unsupported"]}}"# }
        case ("GET", "/rest/v1/postPublication/" + publicationID):
            if ["failed", "pending", "processing", "other-job"].contains(scenario) {
                let id = scenario == "other-job" ? UUID().uuidString : publicationID
                let status = scenario == "other-job" ? "failed" : scenario
                body = """
                {"postPublicationId":"\(id)","postPublicationStatus":"\(status)","postId":null}
                """
            } else {
                body = #"{"postPublicationId":"\#(publicationID)","postPublicationStatus":"published","postId":"01900000-0000-7000-8000-000000000002"}"#
            }
        default: Issue.record("Unexpected request"); code = 404
        }
        let reply = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor @Suite struct PostComposerTests {
    private func setup(_ mode: String) throws -> (PostComposer, Credentials, APIClient) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MediaProtocol.self]
        config.httpAdditionalHeaders = ["Scenario": mode]
        let api = APIClient(session: URLSession(configuration: config))
        let token = try JSONDecoder().decode(TokenResponse.self, from: Data(#"{"access_token":"test-token","token_type":"Bearer","expires_in":3600}"#.utf8))
        let auth = try Credentials(instance: Instance("https://example.org"), clientID: "test", token: token)
        let file = try attachment(mime: mode == "no-video" ? "video/mp4" : "image/jpeg").file
        return (PostComposer(file: file, api: api, generator: .init(platform: .iOS, version: "0.1.0")), auth, api)
    }

    @Test func confirmedEvenWithoutDecodablePost() async throws {
        let (draft, auth, _) = try setup("201")
        draft.altText = String(repeating: "a", count: 1001)
        #expect(!draft.canSubmit)
        draft.altText = "Un tramonto"
        await draft.submit {
            await draft.submit { Issue.record("Concurrent submission"); return auth }
            return auth
        }
        #expect(draft.publication == .published)
        await draft.submit { Issue.record("Duplicate submission"); return auth }
    }

    @Test(arguments: ["timeout", "503", "200"])
    func uncertainOutcomeRequiresExplicitConfirmation(_ mode: String) async throws {
        let (draft, auth, _) = try setup(mode)
        draft.content = "Testo"
        await draft.submit { auth }
        #expect(draft.uncertain && !draft.canSubmit && draft.content == "Testo")
        await draft.submit { Issue.record("Replayed write"); return auth }
        draft.allowAnotherAttempt()
        #expect(draft.canSubmit)
    }

    @Test(arguments: ["small", "missing", "no-video", "422"])
    func rejectionKeepsDraft(_ mode: String) async throws {
        let (draft, auth, _) = try setup(mode)
        draft.location = PostCoordinates(latitude: 45, longitude: 10)
        await draft.submit { auth }
        #expect(draft.canSubmit && draft.publication == nil && draft.errorMessage != nil && draft.location != nil)
        if mode == "422" { #expect(draft.errorMessage == OpenBookError.http(422, L10n.text("location.rejected")).localizedDescription) }
    }

    @Test(arguments: ["safe", "unsafe"])
    func deferredIsNotPublished(_ mode: String) async throws {
        let (draft, auth, _) = try setup(mode)
        await draft.submit { auth }
        #expect(draft.publication == .deferred(monitorID: mode == "safe" ? publicationID : nil))
        #expect(!draft.canSubmit)
        if mode == "safe" {
            try await draft.checkPublication { auth }
            #expect(draft.publication == .published)
        } else {
            try await draft.checkPublication { Issue.record("Unsafe monitor"); return auth }
        }
    }

    @Test(arguments: ["failed", "pending", "processing", "other-job"])
    func onlyConfirmedFailureRestoresDraft(_ mode: String) async throws {
        let (draft, auth, _) = try setup(mode)
        draft.content = "Testo"
        draft.altText = "Descrizione"
        draft.visibility = .followers
        draft.location = PostCoordinates(latitude: 45, longitude: 10)
        await draft.submit { auth }
        #expect(!draft.canSubmit)
        if mode == "other-job" {
            await #expect(throws: OpenBookError.self) { try await draft.checkPublication { auth } }
        } else {
            try await draft.checkPublication { auth }
        }
        if mode == "failed" {
            #expect(draft.canSubmit && draft.publication == nil && draft.errorMessage != nil)
            #expect(draft.content == "Testo" && draft.altText == "Descrizione")
            #expect(draft.visibility == .followers && draft.location != nil)
            #expect(FileManager.default.fileExists(atPath: draft.file.url.path))
        } else {
            #expect(!draft.canSubmit && draft.publication == .deferred(monitorID: publicationID))
        }
    }

    private func draft(_ files: [DraftAttachment], content: String = "") throws -> NewPost {
        try NewPost(content: content, visibility: .followers, attachments: files.enumerated().map {
            try NewPostAttachment(filePart: "attachment\($0.offset + 1)", altText: $0.element.altText)
        }, generator: .init(platform: .iPadOS, version: "0.1.0"))
    }

    @Test func photoGeneratorAcceptsVersionAtLimitAfterTrimming() throws {
        let version = String(repeating: "1", count: 32)
        let photo = try attachment()
        let draft = try NewPost(content: "", visibility: .public,
                                attachments: [NewPostAttachment(filePart: "attachment1")],
                                generator: .init(platform: .iOS, version: " \(version)\n"))
        let body = try MultipartPost(draft: draft, files: [photo])
        let bytes = try Data(contentsOf: body.url)
        #expect(try MultipartPost.bodyByteCount(draft: draft, files: [photo]) == Int64(bytes.count))
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(draft)) as? [String: Any])
        #expect(object["postGenerator"] as? [String: String] == ["name": "ImagoBook", "platform": "iOS", "version": version])
    }

    @Test func generatorOmitsUnavailableOrInvalidVersions() throws {
        for version in [nil, "   ", String(repeating: "1", count: 33)] {
            let generator = PostGenerator(platform: .iOS, version: version)
            let fields = try JSONDecoder().decode([String: String].self, from: JSONEncoder().encode(generator))
            #expect(fields == ["name": "ImagoBook", "platform": "iOS"])
        }
    }

    @Test func multipartMapsFilesInOrderAndPostPartHasNoFilename() throws {
        let files = [try attachment("first-file", alt: "Foto 👋\nSeconda riga"), try attachment("second-file", mime: "video/mp4")]
        var body: MultipartPost? = try MultipartPost(draft: draft(files, content: "  Testo\n"), files: files)
        let url = body!.url
        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        #expect(text.contains("name=\"post\"\r\nContent-Type: application/json\r\n\r\n"))
        #expect(!text.contains("name=\"post\"; filename="))
        #expect(text.contains("name=\"attachment1\"; filename=\"media.jpg\""))
        #expect(text.contains("Content-Type: video/mp4\r\n"))
        #expect(text.range(of: "first-file")!.lowerBound < text.range(of: "second-file")!.lowerBound)
        #expect(text.hasSuffix("--\(body!.boundary)--\r\n"))
        let jsonText = text.components(separatedBy: "\r\n\r\n")[1].components(separatedBy: "\r\n--")[0]
        let json = try JSONSerialization.jsonObject(with: Data(jsonText.utf8)) as! [String: Any]
        #expect(json["postContent"] as? String == "  Testo\n")
        #expect(json["postVisibility"] as? String == "followers")
        #expect(json["postGenerator"] as? [String: String] == ["name": "ImagoBook", "platform": "iPadOS", "version": "0.1.0"])
        let metadata = json["postAttachments"] as! [[String: Any]]
        #expect(metadata.map { $0["filePart"] as! String } == ["attachment1", "attachment2"])
        #expect(metadata[0]["mediaAltText"] as? String == "Foto 👋\nSeconda riga")
        body = nil
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(FileManager.default.fileExists(atPath: files[0].file.url.path))
    }

    @Test func videoMultipartIncludesCoordinatesInPostMetadataAndSize() throws {
        let video = try attachment("video bytes", mime: "video/mp4", fileExtension: "mp4")
        let location = try #require(PostCoordinates(latitude: 60.1708, longitude: 24.9375))
        let draft = try NewPost(content: "Video", visibility: .public,
                                attachments: [NewPostAttachment(filePart: "attachment1")],
                                generator: .init(platform: .macOS, version: "1.2.3"), location: location)
        let body = try MultipartPost(draft: draft, files: [video])
        let bytes = try Data(contentsOf: body.url)
        #expect(try MultipartPost.bodyByteCount(draft: draft, files: [video]) == Int64(bytes.count))
        let text = String(decoding: bytes, as: UTF8.self)
        let json = text.components(separatedBy: "\r\n\r\n")[1].components(separatedBy: "\r\n--")[0]
        let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(object["postGenerator"] as? [String: String] == ["name": "ImagoBook", "platform": "macOS", "version": "1.2.3"])
        let attributes = try #require(object["postAttributes"] as? [String: Any])
        let encoded = try #require(attributes["postLocation"] as? [String: Double])
        #expect(encoded == ["locationLatitude": 60.1708, "locationLongitude": 24.9375])
    }

}
