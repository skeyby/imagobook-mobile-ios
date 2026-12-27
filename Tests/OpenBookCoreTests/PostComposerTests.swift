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
            let slots = scenario == "mixed" ? 3 : 1
            let video = scenario == "mixed" ? "2000" : "null"
            let limit = scenario == "small" ? 30 : 10000
            body = scenario == "missing" ? "{}" : """
            {"instanceUploadLimits":{"maxAttachmentsPerPost":\(slots),"maxAttachmentBytes":1000,"maxVideoAttachmentBytes":\(video),"maxRequestBytes":\(limit)}}
            """
        case ("POST", "/rest/v1/posts"):
            if ["small", "missing", "no-video", "reduced"].contains(scenario) { Issue.record("Upload without valid limits") }
            if request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") != true {
                Issue.record("Missing multipart body")
            }
            code = Int(scenario) ?? 202
            if scenario == "timeout" || scenario == "cancelled" {
                client?.urlProtocol(self, didFailWithError: URLError(scenario == "timeout" ? .timedOut : .cancelled))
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

    @Test func warningIsOptionalAndSharedByTheEntireCarousel() throws {
        let (draft, _, _) = try setup("mixed")
        func fields() throws -> [String: Any] {
            let data = try JSONEncoder().encode(draft.makePost())
            return try JSONSerialization.jsonObject(with: data) as! [String: Any]
        }
        let plain = try fields()
        #expect(plain["postCW"] == nil && plain["postCWText"] == nil)
        draft.warning.enabled = true
        for reason in ["", "  \n "] {
            draft.warning.reason = reason
            let protected = try fields()
            #expect(protected["postCW"] as? Bool == true && protected["postCWText"] == nil)
        }
        draft.warning.reason = "  Spoiler \n"
        draft.append([try attachment("video", mime: "video/mp4").file])
        draft.moveSelected(by: -1)
        let carousel = try fields()
        #expect(carousel["postCW"] as? Bool == true && carousel["postCWText"] as? String == "Spoiler")
        draft.warning.enabled = false
        let disabled = try fields()
        #expect(disabled["postCW"] == nil && disabled["postCWText"] == nil)
    }

    @Test(arguments: ["", "  Spoiler 🌊\nSecond line  "])
    func multipartPreservesWarningAndExactUploadSize(reason: String) throws {
        let (draft, _, _) = try setup("mixed")
        draft.warning = PostWarning(enabled: true, reason: reason)
        draft.append([try attachment("video", mime: "video/mp4").file])
        let post = try draft.makePost()
        let body = try MultipartPost(draft: post, files: draft.attachments)
        defer { withExtendedLifetime(body) {} }
        let bytes = try Data(contentsOf: body.url)
        #expect(try MultipartPost.bodyByteCount(draft: post, files: draft.attachments) == Int64(bytes.count))
        let parts = String(decoding: bytes, as: UTF8.self).components(separatedBy: "\r\n\r\n")
        let json = try #require(parts.dropFirst().first?.components(separatedBy: "\r\n--").first)
        let fields = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(fields["postCW"] as? Bool == true)
        if reason.isEmpty {
            #expect(fields["postCWText"] == nil)
        } else {
            #expect(fields["postCWText"] as? String == "Spoiler 🌊\nSecond line")
        }
    }

    @Test func warningLimitCountsTrimmedUnicodeScalarsOnlyWhenEnabled() throws {
        let (draft, _, _) = try setup("mixed")
        draft.warning = PostWarning(enabled: true, reason: "  " + String(repeating: "🌊", count: 255))
        #expect(draft.canSubmit)
        #expect(try draft.makePost().postCWText?.unicodeScalars.count == 255)
        draft.warning.reason += "\u{301}"
        #expect(!draft.canSubmit)
        #expect(throws: OpenBookError.self) { try draft.makePost() }
        draft.warning.enabled = false
        #expect(draft.canSubmit)
        #expect(try draft.makePost().postCWText == nil)
    }

    @Test func editingPreservesAttachmentIdentityAndAltText() throws {
        let (draft, _, _) = try setup("mixed")
        let first = draft.selected.id
        let second = try attachment("middle").file
        let third = try attachment("last").file
        draft.setAltText("one", for: first)
        draft.append([second, third])
        draft.setAltText("two", for: second.id)
        draft.setAltText("three", for: third.id)
        draft.moveSelected(by: -1)
        #expect(draft.selected.id == second.id && draft.selectedIndex == 0)
        draft.select(1)
        draft.remove(id: draft.selected.id)
        draft.setAltText("late edit", for: first)
        #expect(draft.selected.id == third.id)
        draft.append([third])
        let metadata = try draft.makePost().postAttachments
        #expect(metadata.map(\.filePart) == ["attachment1", "attachment2"])
        #expect(metadata.map(\.mediaAltText) == ["two", "three"])
        #expect(draft.attachments.map(\.id) == [second.id, third.id])
        draft.setAltText(String(repeating: "x", count: 1001), for: second.id)
        #expect(!draft.canSubmit && draft.firstInvalidAltIndex == 0)
        draft.select(0)
        draft.remove(id: draft.selected.id)
        draft.remove(id: draft.selected.id)
        #expect(draft.canSubmit && draft.attachments.count == 1 && draft.selected.id == third.id)
    }

    @Test func confirmationRemovesTheRequestedItemEvenAfterSelectionChanges() throws {
        let (draft, _, _) = try setup("mixed")
        let requested = draft.selected.id
        let last = try attachment().file
        draft.append([try attachment().file, last])
        draft.select(2)
        draft.remove(id: requested)
        draft.remove(id: requested)
        #expect(draft.selected.id == last.id && draft.selectedIndex == 1 && draft.attachments.count == 2)
    }

    @Test func mixedCarouselIsDeferredAndFrozenWhileSending() async throws {
        let (draft, auth, api) = try setup("mixed")
        let limits = try await api.uploadLimits(credentials: auth)
        #expect(limits.maxAttachmentsPerPost == 3)
        let movie = try attachment(mime: "video/mp4").file
        try limits.validate(movie, position: 2)
        #expect(throws: OpenBookError.self) { try limits.validate(movie, position: 4) }
        draft.append([movie])
        await draft.submit {
            draft.remove(id: draft.selected.id)
            draft.moveSelected(by: -1)
            #expect(draft.selected.id == movie.id && draft.selectedIndex == 1)
            #expect(draft.uploadProgress != nil)
            return auth
        }
        #expect(draft.uploadProgress == nil && draft.attachments.count == 2)
        #expect(draft.publication == .deferred(monitorID: publicationID))
    }

    @Test func reducedCapacityRejectsWholeCarouselBeforeUpload() async throws {
        let (draft, auth, _) = try setup("reduced")
        draft.append([try attachment().file])
        await draft.submit { auth }
        #expect(draft.publication == nil && draft.canSubmit && draft.attachments.count == 2)
        #expect(draft.errorMessage == L10n.count("attachments.max", 1))
    }

    @Test func progressIsMonotonicAndOnlyCompleteAtExactByteCount() {
        let progress = PostUploadProgress()
        progress.record(sent: 1, total: 0)
        #expect(progress.percent == nil)
        progress.record(sent: 103, total: 200)
        progress.record(sent: 1, total: 200)
        #expect(progress.percent == 51)
        progress.record(sent: 199, total: 200)
        #expect(progress.percent == 99)
        progress.record(sent: 200, total: 200)
        #expect(progress.percent == 100)
    }

    @Test func cancellationBeforeUploadKeepsDraftAndAllowsRetry() async throws {
        let (draft, auth, _) = try setup("mixed")
        draft.append([try attachment().file])
        let task = Task {
            await draft.submit {
                withUnsafeCurrentTask { $0?.cancel() }
                return auth
            }
        }
        await task.value
        #expect(draft.attachments.count == 2 && draft.canSubmit && draft.errorMessage == nil)
        #expect(draft.uploadProgress == nil && !draft.uncertain)
    }

    @Test func confirmedEvenWithoutDecodablePost() async throws {
        let (draft, auth, _) = try setup("201")
        draft.setAltText(String(repeating: "a", count: 1001), for: draft.selected.id)
        #expect(!draft.canSubmit)
        draft.setAltText("Un tramonto", for: draft.selected.id)
        await draft.submit {
            await draft.submit { Issue.record("Concurrent submission"); return auth }
            return auth
        }
        #expect(draft.publication == .published)
        await draft.submit { Issue.record("Duplicate submission"); return auth }
    }

    @Test(arguments: ["timeout", "cancelled", "503", "200"])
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
        draft.setAltText("Descrizione", for: draft.selected.id)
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
            #expect(draft.content == "Testo" && draft.selected.altText == "Descrizione")
            #expect(draft.visibility == .followers && draft.location != nil)
            #expect(FileManager.default.fileExists(atPath: draft.selected.file.url.path))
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
        // DraftMediaFile removes its temporary copy on deinit, even in optimized builds.
        withExtendedLifetime(files) {
            #expect(FileManager.default.fileExists(atPath: files[0].file.url.path))
        }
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
