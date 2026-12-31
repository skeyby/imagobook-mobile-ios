import Foundation

// Credential-bearing calls never follow redirects to another destination.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    private let sent: (@Sendable (Int64) -> Void)?

    init(sent: (@Sendable (Int64) -> Void)? = nil) {
        self.sent = sent
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        sent?(totalBytesSent)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// Authenticated REST and OAuth transport, adapted from OpenBook Mobile.
public struct APIClient: Sendable {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        self.session = session ?? URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    public func register(instance: Instance) async throws -> Registration {
        var request = URLRequest(url: instance.url("/oauth/register"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "client_name": "ImagoBook", "redirect_uris": [OAuth.redirectURI],
            "token_endpoint_auth_method": "none", "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"], "scope": "api"
        ])
        return try await decode(request).0
    }

    public func token(instance: Instance, fields: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: instance.url("/oauth/token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = OAuth.form(fields)
        return try await decode(request, tokenExchange: true).0
    }

    public func posts(source: PhotoFeedSource, nextPage: URL? = nil, credentials: Credentials) async throws -> PostsPage {
        try source.validate()
        let url: URL
        if let nextPage {
            try validatePostPage(nextPage, source: source, instance: credentials.instance)
            url = nextPage
        } else {
            url = credentials.instance.url(source.path, query: source.query)
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        let (posts, response): ([Post], HTTPURLResponse) = try await decode(request)
        guard response.statusCode == 200 else { throw OpenBookError.message(L10n.text("feed.unexpected")) }
        let next = try posts.isEmpty ? nil : nextLink(response, relativeTo: url)
        if let next { try validatePostPage(next, source: source, instance: credentials.instance) }
        return PostsPage(posts: posts, nextPage: next)
    }

    public func person(id: String, credentials: Credentials) async throws -> Person {
        try PhotoFeedSource.person(id).validate()
        var request = URLRequest(url: credentials.instance.url("/rest/v1/persons/\(id.lowercased())"))
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        let (person, reply): (Person, HTTPURLResponse) = try await decode(request)
        guard reply.statusCode == 200, person.id.lowercased() == id.lowercased() else {
            throw OpenBookError.message(L10n.text("profile.mismatch"))
        }
        return person
    }

    public func search(_ query: DiscoveryQuery, credentials: Credentials) async throws -> DiscoveryResults {
        var parameters = [URLQueryItem(name: "q", value: query.term)]
        if let scope = query.scope { parameters.append(.init(name: "type", value: scope.rawValue)) }
        if query.resolve { parameters.append(.init(name: "resolve", value: "true")) }
        let url = query.continuation ?? credentials.instance.url("/rest/v1/search", query: parameters)
        if query.continuation != nil {
            try validateSearchPage(url, query: query, instance: credentials.instance)
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        let (result, response): (DiscoveryResults, HTTPURLResponse) = try await decode(request)
        guard response.statusCode == 200 else { throw OpenBookError.message(L10n.text("profile.searchUnexpected")) }
        var page = try result.scoped(to: query)
        if !query.resolve, let scope = query.scope, let cursor = page.cursor(for: scope),
           let link = try nextLink(response, relativeTo: url) {
            try validateSearchPage(link, query: query, instance: credentials.instance, cursor: cursor)
            page.next = link
        }
        return page
    }

    private func validateSearchPage(_ url: URL, query: DiscoveryQuery, instance: Instance,
                                    cursor: String? = nil) throws {
        let origin = instance.origin
        let port = origin.scheme == "https" ? 443 : 80
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        // The server encodes spaces as + in continuation links.
        let encoded = parts?.percentEncodedQuery
        parts?.percentEncodedQuery = encoded?.replacingOccurrences(of: "+", with: "%20")
        let items = parts?.queryItems ?? []
        let values = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        guard !query.resolve, let scope = query.scope, url.scheme == origin.scheme, url.host == origin.host,
              (url.port ?? port) == (origin.port ?? port), url.user == nil, url.password == nil,
              url.fragment == nil, parts?.percentEncodedPath == "/rest/v1/search",
              items.count == values.count, Set(values.keys).isSubset(of: ["q", "type", "after", "limit"]),
              values["q"] == query.term, values["type"] == scope.rawValue,
              values["limit"].map({ Int($0).map { (1...100).contains($0) } ?? false }) ?? true,
              let after = values["after"],
              scope == .hashtag ? PostHashtag(after)?.name == after : UUID(uuidString: after) != nil else {
            throw OpenBookError.message(L10n.text("page.wrongList"))
        }
        if let cursor, cursor != after { throw OpenBookError.message(L10n.text("page.wrongCursor")) }
    }

    public func searchProfiles(query: String, credentials: Credentials) async throws -> [PersonReference] {
        struct Search: Decodable { let profiles: [PersonReference] }
        var request = URLRequest(url: credentials.instance.url("/rest/v1/search", query: [
            .init(name: "q", value: query), .init(name: "type", value: "profile")
        ]))
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        let (result, response): (Search, HTTPURLResponse) = try await decode(request)
        guard response.statusCode == 200 else { throw OpenBookError.message(L10n.text("profile.searchUnexpected")) }
        return result.profiles
    }

    func sendShare(_ payload: SharePayload, to recipient: UUID, credentials: Credentials) async throws {
        let path = "/rest/v1/persons/\(recipient.uuidString.lowercased())/messages"
        var request = URLRequest(url: credentials.instance.url(path))
        request.httpMethod = "POST"
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        try Task.checkCancellation()
        do {
            let (_, reply) = try await response(request)
            guard reply.statusCode == 201 else { throw UnconfirmedShare() }
        } catch OpenBookError.http(let status, let reason) where (400..<500).contains(status) && status != 408 {
            switch status {
            case 404, 405: throw OpenBookError.message(L10n.text("share.unavailable"))
            case 403: throw OpenBookError.message(reason)
            case 422: throw OpenBookError.message(L10n.text("share.rejected"))
            default: throw OpenBookError.http(status, reason)
            }
        } catch { throw UnconfirmedShare() }
    }

    public func person(mention: PostMention, credentials: Credentials) async throws -> Person {
        let matches = try await searchProfiles(query: mention.handle, credentials: credentials).filter(mention.matches)
        try Task.checkCancellation()
        guard let profile = matches.first else {
            throw OpenBookError.message(L10n.text("profile.notFound", mention.handle))
        }
        guard matches.allSatisfy({ $0.id.lowercased() == profile.id.lowercased() }) else {
            throw OpenBookError.message(L10n.text("profile.ambiguous", mention.handle))
        }
        let person = try await person(id: profile.id, credentials: credentials)
        guard person.personUsername.lowercased() == mention.username.lowercased(),
              person.personDomain.lowercased() == mention.domain.lowercased() else {
            throw OpenBookError.message(L10n.text("profile.wrongHandle", mention.handle))
        }
        return person
    }

    public func blockStatus(id: String, credentials: Credentials) async throws -> PersonBlock {
        let request = try blockRequest(id: id, credentials: credentials)
        return try await readBlock(request)
    }

    public func setBlock(id: String, blocking: Bool, credentials: Credentials) async throws -> PersonBlock {
        var request = try blockRequest(id: id, credentials: credentials)
        request.httpMethod = blocking ? "PUT" : "DELETE"
        let state = try await readBlock(request)
        guard state.blocking == blocking else { throw OpenBookError.message(L10n.text("block.unconfirmed")) }
        return state
    }

    private func readBlock(_ request: URLRequest) async throws -> PersonBlock {
        let (state, response): (PersonBlock, HTTPURLResponse) = try await decode(request)
        guard response.statusCode == 200 else { throw OpenBookError.message(L10n.text("block.unconfirmed")) }
        return state
    }

    private func blockRequest(id: String, credentials: Credentials) throws -> URLRequest {
        guard UUID(uuidString: id) != nil else { throw OpenBookError.message(L10n.text("profile.invalidID")) }
        var request = URLRequest(url: credentials.instance.url("/rest/v1/persons/\(id.lowercased())/block"))
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    func blockedPeople(next: URL?, credentials: Credentials) async throws -> CollectionPage<PersonReference> {
        let path = "/rest/v1/me/blocks"
        if let next { try validateCollectionPage(next, path: path, instance: credentials.instance) }
        let url = next ?? credentials.instance.url(path, query: [.init(name: "limit", value: "20")])
        var request = URLRequest(url: url)
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        let (items, reply): ([PersonReference], HTTPURLResponse) = try await decode(request)
        guard reply.statusCode == 200, items.allSatisfy({ UUID(uuidString: $0.id) != nil }) else {
            throw OpenBookError.message(L10n.text("page.wrongList"))
        }
        let link = try items.isEmpty ? nil : nextLink(reply, relativeTo: url)
        if let link { try validateCollectionPage(link, path: path, instance: credentials.instance, lastID: items.last?.id) }
        return CollectionPage(items: items, next: link)
    }

    public func followedHashtags(next: URL?, credentials: Credentials) async throws -> CollectionPage<DiscoveryResults.Tag> {
        let path = "/rest/v1/me/hashtags"
        let instance = credentials.instance
        if let next { try validateCollectionPage(next, path: path, instance: instance) }
        let url = next ?? instance.url(path, query: [.init(name: "limit", value: "100")])
        var request = URLRequest(url: url)
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        let (items, response): ([DiscoveryResults.Tag], HTTPURLResponse) = try await decode(request)
        guard response.statusCode == 200 else { throw OpenBookError.message(L10n.text("page.wrongList")) }
        let link = try items.isEmpty ? nil : nextLink(response, relativeTo: url)
        if let link { try validateCollectionPage(link, path: path, instance: instance, lastID: items.last?.id) }
        return CollectionPage(items: items, next: link)
    }

    private func validateCollectionPage(_ link: URL, path: String, instance: Instance, lastID: String? = nil) throws {
        let origin = instance.origin
        let port = origin.scheme == "https" ? 443 : 80
        let parts = URLComponents(url: link, resolvingAgainstBaseURL: false)
        let query = parts?.queryItems ?? []
        let keys = Set(query.map(\.name))
        let hashtags = path == "/rest/v1/me/hashtags"
        let allowed: Set<String> = hashtags ? ["after", "limit", "sort", "direction"] : ["after", "limit"]
        let anchor = query.first { $0.name == "after" }?.value
        let limit = query.first { $0.name == "limit" }
        guard link.scheme == origin.scheme, link.host == origin.host,
              (link.port ?? port) == (origin.port ?? port),
              link.user == nil, link.password == nil, link.fragment == nil, parts?.percentEncodedPath == path,
              keys.count == query.count, keys.isSubset(of: allowed),
              let anchor, hashtags ? PostHashtag(anchor)?.name == anchor : UUID(uuidString: anchor) != nil,
              query.allSatisfy({ $0.name != "sort" || $0.value == "hashtagName" }),
              query.allSatisfy({ $0.name != "direction" || $0.value == "asc" }),
              limit.map({ $0.value.flatMap(Int.init).map { (1...100).contains($0) } ?? false }) ?? true else {
            throw OpenBookError.message(L10n.text("page.wrongList"))
        }
        if let lastID, anchor.lowercased() != lastID.lowercased() {
            throw OpenBookError.message(L10n.text("page.wrongCursor"))
        }
    }

    func followStatus(id: String, action: FollowAction, credentials: Credentials) async throws -> FollowStatus {
        guard UUID(uuidString: id) != nil else { throw OpenBookError.message(L10n.text("profile.invalidID")) }
        return try await followStatus(path: "/rest/v1/persons/\(id.lowercased())/follow", action: action, credentials: credentials)
    }

    func followStatus(tag: PostHashtag, action: FollowAction, credentials: Credentials) async throws -> FollowStatus {
        guard action != .withdraw else { throw OpenBookError.message(L10n.text("tags.noRequests")) }
        let status = try await followStatus(path: "/rest/v1/hashtags/\(tag.name)/follow", action: action, credentials: credentials)
        guard status != .pending else { throw OpenBookError.message(L10n.text("tags.invalidFollow")) }
        return status
    }

    private func followStatus(path: String, action: FollowAction, credentials: Credentials) async throws -> FollowStatus {
        struct Follow: Decodable { let followStatus: FollowStatus }
        var request = URLRequest(url: credentials.instance.url(path))
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        switch action {
        case .load: request.httpMethod = "GET"
        case .request: request.httpMethod = "PUT"
        case .withdraw, .unfollow:
            request.httpMethod = "DELETE"
            let (_, reply) = try await response(request)
            guard reply.statusCode == 204 else {
                throw OpenBookError.message(L10n.text("server.unconfirmed"))
            }
            return .none
        }
        let (follow, response): (Follow, HTTPURLResponse) = try await decode(request)
        guard response.statusCode == 200 || (action == .request && response.statusCode == 201),
              action != .request || follow.followStatus != .none else {
            throw OpenBookError.message(L10n.text("follow.notConfirmed"))
        }
        return follow.followStatus
    }

    func requestDeletionCode(credentials: Credentials) async throws {
        var request = URLRequest(url: credentials.instance.url("/rest/v1/me/delete/code"))
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.httpMethod = "POST"
        try await deletionResponse(request)
    }

    func deleteAccount(code: String, credentials: Credentials) async throws {
        guard AccountDeletion.valid(code) else { throw DeletionFailure.invalidCode }
        var request = URLRequest(url: credentials.instance.url("/rest/v1/me/delete"))
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["confirmationCode": code])
        try await deletionResponse(request)
    }

    private func deletionResponse(_ request: URLRequest) async throws {
        let (_, reply) = try await response(request, accountDeletion: true)
        guard reply.statusCode == 204 else { throw DeletionFailure.unconfirmed }
    }

    public func instanceMetadata(credentials: Credentials) async throws -> InstanceMetadata {
        try await readInstance(credentials: credentials)
    }

    private func readInstance<T: Decodable>(credentials: Credentials) async throws -> T {
        var request = URLRequest(url: credentials.instance.url("/rest/v1/instance"))
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        let (metadata, reply): (T, HTTPURLResponse) = try await decode(request)
        guard reply.statusCode == 200 else { throw OpenBookError.message(L10n.text("server.invalid")) }
        return metadata
    }

    public func uploadLimits(credentials: Credentials) async throws -> InstanceUploadLimits {
        struct Metadata: Decodable { let instanceUploadLimits: InstanceUploadLimits? }
        // A legacy instance may supply upload limits without any branding.
        let metadata: Metadata = try await readInstance(credentials: credentials)
        guard let limits = metadata.instanceUploadLimits else {
            throw OpenBookError.message(L10n.text("attachments.noLimits"))
        }
        return limits
    }

    func createPost(_ draft: NewPost, files: [DraftAttachment], credentials: Credentials,
                    progress: PostUploadProgress) async throws -> PostCreation {
        let limits = try await uploadLimits(credentials: credentials)
        try limits.validate(files: files)
        let bytes = try MultipartPost.bodyByteCount(draft: draft, files: files)
        try limits.validate(requestBytes: bytes)
        try Task.checkCancellation()
        let task = Task.detached(priority: .userInitiated) { try MultipartPost(draft: draft, files: files) }
        let body = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        defer { withExtendedLifetime(body) {} }
        guard let actual = try body.url.resourceValues(forKeys: [.fileSizeKey]).fileSize, Int64(actual) == bytes else {
            throw OpenBookError.message(L10n.text("upload.changed"))
        }
        await progress.record(sent: 0, total: bytes)
        let delegate = NoRedirects { sent in
            Task { @MainActor in progress.record(sent: sent, total: bytes) }
        }
        var request = URLRequest(url: credentials.instance.url("/rest/v1/posts"))
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue(body.contentType, forHTTPHeaderField: "Content-Type")
        try Task.checkCancellation()
        do {
            let (data, reply) = try await response(request, uploadFile: body.url, uploadDelegate: delegate, publishingLocation: draft.postAttributes != nil)
            switch reply.statusCode {
            case 201: return .published
            case 202:
                struct Job: Decodable { let postPublicationId: UUID }
                let id = (try? JSONDecoder().decode(Job.self, from: data))?.postPublicationId.uuidString.lowercased()
                guard let location = reply.value(forHTTPHeaderField: "Location") else { return .deferred(monitorID: id) }
                let monitor = publicationID(from: location, instance: credentials.instance)
                return .deferred(monitorID: id == nil || id == monitor ? monitor : nil)
            default: throw UnconfirmedPublication()
            }
        } catch let error as OpenBookError {
            if case .http(let code, _) = error, (400..<500).contains(code), code != 408 { throw error }
            throw UnconfirmedPublication()
        } catch { throw UnconfirmedPublication() }
    }

    private func publicationID(from location: String, instance: Instance) -> String? {
        guard let url = URL(string: location), let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let origin = instance.origin
        let port = origin.scheme == "https" ? 443 : 80
        let segments = url.path.split(separator: "/")
        guard url.scheme == origin.scheme, url.host == origin.host, (url.port ?? port) == (origin.port ?? port),
              url.user == nil, url.password == nil, parts.query == nil, url.fragment == nil,
              segments.count == 4, segments[0] == "rest", segments[1] == "v1", segments[2] == "postPublication",
              let id = UUID(uuidString: String(segments[3])),
              url.path == "/rest/v1/postPublication/\(segments[3])" else { return nil }
        return id.uuidString.lowercased()
    }

    func publicationStatus(id: String, credentials: Credentials) async throws -> PublicationStatus {
        struct Job: Decodable {
            let postPublicationId: UUID
            let postPublicationStatus: PublicationStatus
        }
        guard let uuid = UUID(uuidString: id) else { throw OpenBookError.message(L10n.text("resource.invalidID")) }
        var request = URLRequest(url: credentials.instance.url("/rest/v1/postPublication/\(uuid.uuidString.lowercased())"))
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        let (job, reply): (Job, HTTPURLResponse) = try await decode(request)
        guard reply.statusCode == 200, job.postPublicationId == uuid else { throw OpenBookError.message(L10n.text("server.invalidStatus")) }
        return job.postPublicationStatus
    }

    public func me(credentials: Credentials) async throws -> Person {
        struct Me: Decodable { let myPerson: Person }
        var request = URLRequest(url: credentials.instance.url("/rest/v1/me"))
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        let (me, reply): (Me, HTTPURLResponse) = try await decode(request)
        guard reply.statusCode == 200, UUID(uuidString: me.myPerson.id) != nil else {
            throw OpenBookError.message(L10n.text("account.invalid"))
        }
        return me.myPerson
    }

    public func post(id: String, credentials: Credentials) async throws -> Post {
        let (post, reply): (Post, HTTPURLResponse) = try await decode(postRequest(id: id, credentials: credentials))
        guard reply.statusCode == 200, post.id.lowercased() == id.lowercased() else {
            throw OpenBookError.message(L10n.text("post.mismatch"))
        }
        return post
    }

    public func setLike(postID: String, liked: Bool, credentials: Credentials) async throws {
        var request = try postRequest(id: postID, suffix: "/like", credentials: credentials)
        request.httpMethod = liked ? "PUT" : "DELETE"
        let (_, reply) = try await response(request)
        guard liked ? [201, 204].contains(reply.statusCode) : reply.statusCode == 204 else {
            throw OpenBookError.message(L10n.text("like.unexpected"))
        }
    }

    public func setAnnounce(postID: String, announced: Bool, credentials: Credentials) async throws {
        var request = try postRequest(id: postID, suffix: "/announce", credentials: credentials)
        request.httpMethod = announced ? "PUT" : "DELETE"
        let (_, reply) = try await response(request)
        guard reply.statusCode == 204 || (announced && reply.statusCode == 201) else {
            throw OpenBookError.message(L10n.text("boost.unexpected"))
        }
    }

    func createComment(postID: String, content: String, credentials: Credentials) async throws -> Comment? {
        var request = try postRequest(id: postID, suffix: "/comments", credentials: credentials)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["commentContent": content])
        do {
            // A 201 confirms creation even if the representation cannot be decoded.
            let (data, reply) = try await response(request)
            guard reply.statusCode == 201 else { throw UnconfirmedPublication() }
            guard let comment = try? JSONDecoder().decode(Comment.self, from: data),
                  UUID(uuidString: comment.id) != nil, comment.commentParentId == nil,
                  comment.commentPostId.lowercased() == postID.lowercased() else { return nil }
            return comment
        } catch OpenBookError.http(let code, let message) where (400..<500).contains(code) && code != 408 || code == 501 {
            if [405, 501].contains(code) {
                throw OpenBookError.message(L10n.text("comment.unsupported"))
            }
            throw OpenBookError.http(code, message)
        } catch { throw UnconfirmedPublication() }
    }

    public func report(_ target: ReportTarget, draft: NewReport, credentials: Credentials) async throws {
        var request = try postRequest(id: target.postID.uuidString.lowercased(), suffix: target.suffix, credentials: credentials)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(draft)
        do {
            let (_, reply) = try await response(request)
            guard reply.statusCode == 204 else { throw OpenBookError.message(L10n.text("report.uncertain")) }
        } catch OpenBookError.http(let status, _) {
            // A 404 can mean an old server or a single unavailable target.
            switch status {
            case 401: throw OpenBookError.message(L10n.text("auth.revoked"))
            case 403: throw OpenBookError.message(L10n.text("server.forbidden"))
            case 404, 405, 410, 501: throw OpenBookError.message(L10n.text("report.unavailable"))
            case 400, 415, 422: throw OpenBookError.message(L10n.text("report.invalid"))
            case 429: throw OpenBookError.message(L10n.text("server.rateLimit"))
            default: throw OpenBookError.message(L10n.text("report.uncertain"))
            }
        } catch {
            throw OpenBookError.message(L10n.text("report.uncertain"))
        }
    }

    public func comments(postID: String, nextPage: URL? = nil, credentials: Credentials) async throws -> CommentsPage {
        var request = try postRequest(id: postID, suffix: "/comments", credentials: credentials)
        request.url = credentials.instance.url("/rest/v1/posts/\(postID.lowercased())/comments", query: [
            .init(name: "limit", value: "20"), .init(name: "sort", value: "commentPublishedAt"), .init(name: "direction", value: "asc")
        ])
        if let nextPage {
            try validateCommentPage(nextPage, postID: postID, instance: credentials.instance)
            request.url = nextPage
        }
        let (comments, reply): ([Comment], HTTPURLResponse) = try await decode(request)
        guard reply.statusCode == 200,
              comments.allSatisfy({ UUID(uuidString: $0.id) != nil && $0.commentPostId.lowercased() == postID.lowercased() }) else {
            throw OpenBookError.message(L10n.text("comments.wrongPost"))
        }
        let next = try comments.isEmpty ? nil : nextLink(reply, relativeTo: request.url!)
        if let next { try validateCommentPage(next, postID: postID, instance: credentials.instance) }
        return CommentsPage(comments: comments, nextPage: next)
    }

    private func validateCommentPage(_ url: URL, postID: String, instance: Instance) throws {
        let origin = instance.origin
        let port = origin.scheme == "https" ? 443 : 80
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = parts?.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        guard url.scheme == origin.scheme, url.host == origin.host,
              (url.port ?? port) == (origin.port ?? port), url.user == nil, url.password == nil, url.fragment == nil,
              parts?.percentEncodedPath == "/rest/v1/posts/\(postID.lowercased())/comments",
              Set(items.map(\.name)).count == items.count,
              Set(query.keys).isSubset(of: ["after", "limit", "sort", "direction"]),
              query["after"].flatMap(UUID.init(uuidString:)) != nil,
              (query["sort"] ?? "commentPublishedAt") == "commentPublishedAt", (query["direction"] ?? "asc") == "asc",
              query["limit"].map({ Int($0).map { (1...100).contains($0) } ?? false }) ?? true else {
            throw OpenBookError.message(L10n.text("comments.wrongPage"))
        }
    }

    private func postRequest(id: String, suffix: String = "", credentials: Credentials) throws -> URLRequest {
        guard UUID(uuidString: id) != nil else { throw OpenBookError.message(L10n.text("post.invalidID")) }
        var request = URLRequest(url: credentials.instance.url("/rest/v1/posts/\(id.lowercased())\(suffix)"))
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func nextLink(_ response: HTTPURLResponse, relativeTo base: URL) throws -> URL? {
        guard let header = response.value(forHTTPHeaderField: "Link") else { return nil }
        let expression = try NSRegularExpression(pattern: #"<([^>]+)>([^<]*)"#)
        let ns = header as NSString
        for match in expression.matches(in: header, range: NSRange(location: 0, length: ns.length)) {
            let parameters = ns.substring(with: match.range(at: 2))
            guard parameters.range(of: #"rel\s*=\s*(?:"next"|next)(?:\s|;|,|$)"#, options: .regularExpression) != nil else { continue }
            guard let url = URL(string: ns.substring(with: match.range(at: 1)), relativeTo: base)?.absoluteURL else {
                throw OpenBookError.message(L10n.text("page.badLink"))
            }
            return url
        }
        return nil
    }

    private func validatePostPage(_ url: URL, source: PhotoFeedSource, instance: Instance) throws {
        let origin = instance.origin
        let defaultPort = origin.scheme == "https" ? 443 : 80
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = parts?.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        var allowed = Set(source.query.map(\.name)).union(["after"])
        let requiresTimestamp = source.sort == "postTimelineAt"
        if requiresTimestamp { allowed.insert("afterAt") }
        guard url.scheme == origin.scheme, url.host == origin.host,
              (url.port ?? defaultPort) == (origin.port ?? defaultPort),
              url.user == nil, url.password == nil, url.fragment == nil,
              parts?.path == source.path,
              parts?.percentEncodedPath == URLComponents(url: instance.url(source.path), resolvingAgainstBaseURL: false)?.percentEncodedPath, Set(items.map(\.name)).count == items.count,
              Set(query.keys).isSubset(of: allowed),
              query["engine"] == source.engine, (query["sort"] ?? source.sort) == source.sort,
              (query["direction"] ?? "desc") == "desc", query["after"].flatMap(UUID.init(uuidString:)) != nil,
              (!requiresTimestamp || !(query["afterAt"] ?? "").isEmpty),
              query["limit"].map({ Int($0).map { (1...100).contains($0) } ?? false }) ?? true else {
            throw OpenBookError.message(L10n.text("feed.wrongPage"))
        }
    }

    private func decode<T: Decodable>(_ input: URLRequest, tokenExchange: Bool = false) async throws -> (T, HTTPURLResponse) {
        let (data, reply) = try await response(input, tokenExchange: tokenExchange)
        do { return (try JSONDecoder().decode(T.self, from: data), reply) }
        catch { throw OpenBookError.message(L10n.text("server.schema")) }
    }

    private func response(_ input: URLRequest, tokenExchange: Bool = false, uploadFile: URL? = nil,
                          uploadDelegate: NoRedirects? = nil, publishingLocation: Bool = false,
                          accountDeletion: Bool = false) async throws -> (Data, HTTPURLResponse) {
        var request = input
        request.setValue(L10n.language, forHTTPHeaderField: "Accept-Language")
        request.setValue("application/json, application/problem+json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let data: Data
        let rawResponse: URLResponse
        if let uploadFile { (data, rawResponse) = try await session.upload(for: request, fromFile: uploadFile, delegate: uploadDelegate) }
        else { (data, rawResponse) = try await session.data(for: request) }
        guard let response = rawResponse as? HTTPURLResponse else { throw OpenBookError.message(L10n.text("server.invalid")) }
        guard (200..<300).contains(response.statusCode) else {
            let problem = try? JSONDecoder().decode(Problem.self, from: data)
            struct Validation: Decodable { let errors: [String: [String]] }
            struct Failure: Decodable { let code: String }
            if accountDeletion {
                // Never display a response that might echo the submitted code.
                switch response.statusCode {
                case 401: throw DeletionFailure.unauthorized
                case 403: throw DeletionFailure.forbidden
                case 404, 405, 501: throw DeletionFailure.unavailable
                case 409: throw DeletionFailure.conflict
                case 422 where (try? JSONDecoder().decode(Validation.self, from: data))?.errors["account"] != nil: throw DeletionFailure.administrator
                case 422: throw DeletionFailure.invalidCode
                case 429: throw DeletionFailure.limited
                default: throw DeletionFailure.unconfirmed
                }
            }
            if publishingLocation, response.statusCode == 422,
               let fields = (try? JSONDecoder().decode(Validation.self, from: data))?.errors.keys, !fields.isEmpty,
               fields.allSatisfy({ $0 == "postAttributes" || $0 == "postAttributes.postLocation" || $0.hasPrefix("postAttributes.postLocation.") }) {
                throw OpenBookError.http(422, L10n.text("location.rejected"))
            }
            if request.httpMethod == "POST", response.statusCode == 403 {
                let verifyEmail = (try? JSONDecoder().decode(Failure.self, from: data))?.code == "emailVerificationRequired"
                if request.url?.lastPathComponent == "messages" {
                    throw OpenBookError.http(403, verifyEmail ? L10n.text("share.verifyEmail") : L10n.text("share.rejected"))
                }
                if verifyEmail { throw OpenBookError.http(403, L10n.text("composer.verifyEmail")) }
            }
            if tokenExchange, [400, 401].contains(response.statusCode) {
                switch problem?.error {
                case "invalid_grant": throw OAuthTokenError.invalidGrant
                case "invalid_client": throw OAuthTokenError.invalidClient
                case "unauthorized_client": throw OAuthTokenError.unauthorizedClient
                default:
                    if response.statusCode == 401 { throw OAuthTokenError.authenticationRejected }
                }
            }
            let fallback: String
            switch response.statusCode {
            case 401: fallback = L10n.text("auth.revoked")
            case 403: fallback = L10n.text("server.forbidden")
            case 404: fallback = L10n.text("server.missing")
            case 422 where request.url?.path == "/rest/v1/search":
                if let url = request.url,
                   URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains(where: { $0.name == "type" && ["hashtag", "post"].contains($0.value ?? "") }) == true,
                   let fields = (try? JSONDecoder().decode(Validation.self, from: data))?.errors.keys,
                   Set(fields) == ["type"] { throw SearchCapabilityError.unsupported }
                throw ProfileSearchHint()
            case 422 where request.httpMethod == "POST" && request.url?.lastPathComponent == "comments":
                fallback = L10n.text("comment.invalid")
            case 422 where uploadFile != nil: fallback = L10n.text("upload.invalid")
            case 422: fallback = L10n.text("feed.expired")
            case 429: fallback = L10n.text("server.rateLimit")
            case 503: fallback = L10n.text("server.unavailable")
            case 300..<400: fallback = L10n.text("server.redirect")
            default: fallback = L10n.text("server.failed")
            }
            let message = (tokenExchange || response.statusCode == 401 || problem?.error != nil)
                ? fallback : (problem?.detail ?? problem?.title ?? fallback)
            throw OpenBookError.http(response.statusCode, message)
        }
        return (data, response)
    }
}

private struct Problem: Decodable {
    let title: String?
    let detail: String?
    let error: String?
}
