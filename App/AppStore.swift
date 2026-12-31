import AuthenticationServices
import Combine
import Foundation
import OpenBookCore

@MainActor
final class AppStore: ObservableObject {
    @Published private(set) var credentials: Credentials?
    @Published private(set) var isConnecting = false
    @Published private(set) var requiresReauthentication = false
    @Published var errorMessage: String?
    let deletion: AccountDeletion
    private static let cleanupPending = "deletedAccountKeychainCleanup"
    let api: APIClient
    let blocks: PersonBlocks
    let follows: PersonFollows
    let hashtagFollows: HashtagFollows
    let photoFeeds = PhotoFeeds()
    let likes: PostReactions
    let boosts: PostReactions
    let account: PersonProfile
    let videos = VideoPlaybackCoordinator()
    private var pendingReports: Set<UUID> = []
    private var sessionGeneration = 0
    var sessionRevision: Int { sessionGeneration }
    private let keychain = KeychainStore()
    private let browser = BrowserAuthentication()
    private let renewal = CredentialRenewal()

    init(api: APIClient = APIClient()) {
        self.api = api
        blocks = PersonBlocks(api: api)
        follows = PersonFollows(api: api)
        hashtagFollows = HashtagFollows(api: api)
        likes = PostReactions(.like, api: api)
        boosts = PostReactions(.boost, api: api)
        account = PersonProfile(source: .currentAccount, api: api)
        deletion = AccountDeletion(api: api)
        do {
            if UserDefaults.standard.bool(forKey: Self.cleanupPending) {
                try clearDeletedCredentials()
            } else {
                credentials = try keychain.load()
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func connect(to input: String) async {
        guard !isConnecting else { return }
        isConnecting = true
        errorMessage = nil
        defer { isConnecting = false }
        var registrationKey: String?
        do {
            if UserDefaults.standard.bool(forKey: Self.cleanupPending) { try clearDeletedCredentials() }
            let instance = try Instance(input)
            let key = "oauth.client.\(instance.origin.absoluteString)"
            registrationKey = key
            let clientID: String
            if let stored = UserDefaults.standard.string(forKey: key) { clientID = stored }
            else {
                clientID = try await api.register(instance: instance).client_id
                guard !clientID.isEmpty else { throw OpenBookError.message(L10n.text("auth.invalidClient")) }
                UserDefaults.standard.set(clientID, forKey: key)
            }
            let verifier = try OAuth.randomValue()
            let state = try OAuth.randomValue()
            let callback = try await browser.authenticate(url: OAuth.authorizationURL(instance: instance, clientID: clientID, verifier: verifier, state: state))
            let code = try OAuth.authorizationCode(from: callback, expectedState: state)
            let token = try await api.token(instance: instance, fields: [
                "grant_type": "authorization_code", "client_id": clientID, "redirect_uri": OAuth.redirectURI,
                "code": code, "code_verifier": verifier
            ])
            let credentials = try Credentials(instance: instance, clientID: clientID, token: token)
            try keychain.save(credentials)
            resetSession()
            self.credentials = credentials
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // Closing the browser is a normal cancellation.
        } catch OAuthTokenError.invalidClient {
            if let registrationKey { UserDefaults.standard.removeObject(forKey: registrationKey) }
            errorMessage = L10n.text("auth.registrationExpired")
        } catch { errorMessage = error.localizedDescription }
    }

    private func resetSession() {
        pendingReports.removeAll()
        deletion.reset()
        renewal.reset()
        blocks.reset()
        follows.reset()
        hashtagFollows.reset()
        photoFeeds.reset()
        likes.reset()
        boosts.reset()
        account.reset()
        videos.reset()
        requiresReauthentication = false
        sessionGeneration += 1
    }

    func disconnect() {
        guard !deletion.busy else { return }
        do {
            try keychain.clear()
            resetSession()
            credentials = nil
        } catch { errorMessage = error.localizedDescription }
    }

    func confirmDeletion(code: String, challengeID: UUID, session: Int) async {
        guard session == sessionGeneration, account.person != nil else { return }
        let deleted = await deletion.confirm(code: code, challengeID: challengeID) {
            try await self.authorizedCredentials()
        }
        guard deleted, session == sessionGeneration else { return }
        // The server has already deleted the account even if local cleanup fails.
        resetSession()
        credentials = nil
        UserDefaults.standard.set(true, forKey: Self.cleanupPending)
        URLCache.shared.removeAllCachedResponses()
        do {
            try clearDeletedCredentials()
            errorMessage = L10n.text("deletion.done")
        } catch {
            errorMessage = L10n.text("deletion.cleanup")
        }
    }

    private func clearDeletedCredentials() throws {
        try keychain.clear()
        UserDefaults.standard.removeObject(forKey: Self.cleanupPending)
    }

    func loadPhotos(_ feed: PhotoFeed, reset: Bool) async {
        photoFeeds.register(feed)
        let revision = likes.revision
        let boostRevision = boosts.revision
        if let posts = await feed.load(reset: reset, credentials: authorizedCredentials) {
            likes.ingest(posts, ifRevision: revision)
            boosts.ingest(posts, ifRevision: boostRevision)
        }
    }

    func retryPhotos(_ feed: PhotoFeed) async {
        let revision = likes.revision
        let boostRevision = boosts.revision
        if let posts = await feed.retry(credentials: authorizedCredentials) {
            likes.ingest(posts, ifRevision: revision)
            boosts.ingest(posts, ifRevision: boostRevision)
        }
    }

    func interactionCredentials(authorID: String, session: Int) async throws -> Credentials {
        guard session == sessionGeneration else { throw CancellationError() }
        let auth = try await authorizedCredentials()
        guard session == sessionGeneration, blocks.canInteract(authorID) else { throw CancellationError() }
        return auth
    }

    func supportsBlock(_ person: Person) -> Bool {
        guard !blocks.unsupported, let viewer = account.person,
              viewer.id.lowercased() != person.id.lowercased() else { return false }
        if blocks.blocking(person.id) { return true }
        return person.personStatus == "active" && (person.personType == "person" ||
            (person.personType == "application" && person.personDomain.lowercased() != viewer.personDomain.lowercased()))
    }

    func loadBlocks(reset: Bool) async {
        await blocks.load(reset: reset, credentials: authorizedCredentials)
    }

    #if !os(tvOS)
    func changeBlock(_ request: BlockRequest) async {
        guard request.session == sessionGeneration, !follows.busy.contains(request.id),
              blocks.blocking(request.id) != request.blocking else { return }
        do {
            try await blocks.set(request.blocking, id: request.id, viewerID: account.person?.id,
                                 credentials: authorizedCredentials)
            guard request.session == sessionGeneration else { return }
            follows.clearRelationship(request.id)
        } catch {
            guard request.session == sessionGeneration else { return }
            if case OpenBookError.http(let status, _) = error, [404, 405, 422, 501].contains(status) {
                errorMessage = L10n.text("block.unavailable")
            } else {
                errorMessage = L10n.text("block.unconfirmed")
            }
        }
    }
    #endif

    func submitReport(_ target: ReportTarget, draft: NewReport, session: Int) async throws {
        let id = target.commentID ?? target.postID
        func validateViewer() throws {
            guard session == sessionGeneration else { throw CancellationError() }
            guard let person = account.person, UUID(uuidString: person.id) == target.viewerID else {
                throw OpenBookError.message(L10n.text("report.unavailable"))
            }
        }
        try validateViewer()
        guard pendingReports.insert(id).inserted else { throw OpenBookError.message(L10n.text("report.pending")) }
        defer { if session == sessionGeneration { pendingReports.remove(id) } }
        let auth = try await authorizedCredentials()
        try Task.checkCancellation()
        try validateViewer()
        try await api.report(target, draft: draft, credentials: auth)
        guard session == sessionGeneration else { throw CancellationError() }
    }

    func authorizedCredentials() async throws -> Credentials {
        try await authorizedCredentials(minimumValidity: 0)
    }

    func authorizedCredentials(minimumValidity: TimeInterval) async throws -> Credentials {
        guard let current = credentials else { throw OpenBookError.message(L10n.text("auth.connectFirst")) }
        return try await renewal.authorized(current: current, minimumValidity: minimumValidity, refresh: { current in
            guard let refreshToken = current.refreshToken else { throw OAuthTokenError.reauthenticationRequired }
            let token = try await self.api.token(instance: current.instance, fields: [
                "grant_type": "refresh_token", "client_id": current.clientID, "refresh_token": refreshToken
            ])
            return try Credentials(instance: current.instance, clientID: current.clientID, token: token,
                                   previousRefreshToken: current.refreshToken)
        }, save: { renewed in
            try self.keychain.save(renewed)
            if current.accessToken != renewed.accessToken { self.deletion.credentialsChanged() }
            self.credentials = renewed
        }, invalidate: { reason in
            self.deletion.credentialsChanged()
            self.requiresReauthentication = true
            try self.keychain.clear()
            if case .invalidClient = reason {
                UserDefaults.standard.removeObject(forKey: "oauth.client.\(current.instance.origin.absoluteString)")
            }
        })
    }
}
