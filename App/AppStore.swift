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
    let api: APIClient
    let follows: PersonFollows
    let hashtagFollows: HashtagFollows
    let likes: PostReactions
    let boosts: PostReactions
    let account: PersonProfile
    let videos = VideoPlaybackCoordinator()
    private var sessionGeneration = 0
    var sessionRevision: Int { sessionGeneration }
    private let keychain = KeychainStore()
    private let browser = BrowserAuthentication()
    private let renewal = CredentialRenewal()

    init(api: APIClient = APIClient()) {
        self.api = api
        follows = PersonFollows(api: api)
        hashtagFollows = HashtagFollows(api: api)
        likes = PostReactions(.like, api: api)
        boosts = PostReactions(.boost, api: api)
        account = PersonProfile(source: .currentAccount, api: api)
        do { credentials = try keychain.load() }
        catch { errorMessage = error.localizedDescription }
    }

    func connect(to input: String) async {
        guard !isConnecting else { return }
        isConnecting = true
        errorMessage = nil
        defer { isConnecting = false }
        var registrationKey: String?
        do {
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
            renewal.reset()
            follows.reset()
            hashtagFollows.reset()
            likes.reset()
            boosts.reset()
            account.reset()
            videos.reset()
            requiresReauthentication = false
            sessionGeneration += 1
            self.credentials = credentials
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // Closing the browser is a normal cancellation.
        } catch OAuthTokenError.invalidClient {
            if let registrationKey { UserDefaults.standard.removeObject(forKey: registrationKey) }
            errorMessage = L10n.text("auth.registrationExpired")
        } catch { errorMessage = error.localizedDescription }
    }

    func disconnect() {
        do {
            try keychain.clear()
            renewal.reset()
            follows.reset()
            hashtagFollows.reset()
            likes.reset()
            boosts.reset()
            account.reset()
            videos.reset()
            requiresReauthentication = false
            sessionGeneration += 1
            credentials = nil
        } catch { errorMessage = error.localizedDescription }
    }

    func loadPhotos(_ feed: PhotoFeed, reset: Bool) async {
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

    func authorizedCredentials() async throws -> Credentials {
        guard let current = credentials else { throw OpenBookError.message(L10n.text("auth.connectFirst")) }
        return try await renewal.authorized(current: current, refresh: { current in
            guard let refreshToken = current.refreshToken else { throw OAuthTokenError.reauthenticationRequired }
            let token = try await self.api.token(instance: current.instance, fields: [
                "grant_type": "refresh_token", "client_id": current.clientID, "refresh_token": refreshToken
            ])
            return try Credentials(instance: current.instance, clientID: current.clientID, token: token,
                                   previousRefreshToken: current.refreshToken)
        }, save: { renewed in
            try self.keychain.save(renewed)
            self.credentials = renewed
        }, invalidate: { reason in
            self.requiresReauthentication = true
            try self.keychain.clear()
            if case .invalidClient = reason {
                UserDefaults.standard.removeObject(forKey: "oauth.client.\(current.instance.origin.absoluteString)")
            }
        })
    }
}
