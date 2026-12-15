import Foundation

// Credential-bearing calls never follow redirects to another destination.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// OAuth and personal timeline transport, adapted from OpenBook Mobile.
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

    public func timeline(nextPage: URL? = nil, credentials: Credentials) async throws -> PostsPage {
        let url: URL
        if let nextPage {
            try validateTimelinePage(nextPage, instance: credentials.instance)
            url = nextPage
        } else {
            url = credentials.instance.url("/rest/v1/posts", query: [
                .init(name: "engine", value: "timeline"), .init(name: "limit", value: "20"),
                .init(name: "sort", value: "postTimelineAt"), .init(name: "direction", value: "desc")
            ])
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        let (posts, response): ([Post], HTTPURLResponse) = try await decode(request)
        let next = try posts.isEmpty ? nil : nextLink(response, relativeTo: url)
        if let next { try validateTimelinePage(next, instance: credentials.instance) }
        return PostsPage(posts: posts, nextPage: next)
    }

    private func nextLink(_ response: HTTPURLResponse, relativeTo base: URL) throws -> URL? {
        guard let header = response.value(forHTTPHeaderField: "Link") else { return nil }
        let expression = try NSRegularExpression(pattern: #"<([^>]+)>([^<]*)"#)
        let ns = header as NSString
        for match in expression.matches(in: header, range: NSRange(location: 0, length: ns.length)) {
            let parameters = ns.substring(with: match.range(at: 2))
            guard parameters.range(of: #"rel\s*=\s*(?:"next"|next)(?:\s|;|,|$)"#, options: .regularExpression) != nil else { continue }
            guard let url = URL(string: ns.substring(with: match.range(at: 1)), relativeTo: base)?.absoluteURL else {
                throw OpenBookError.message("Il link della pagina successiva non è valido.")
            }
            return url
        }
        return nil
    }

    private func validateTimelinePage(_ url: URL, instance: Instance) throws {
        let origin = instance.origin
        let defaultPort = origin.scheme == "https" ? 443 : 80
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = parts?.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        guard url.scheme == origin.scheme, url.host == origin.host,
              (url.port ?? defaultPort) == (origin.port ?? defaultPort),
              url.user == nil, url.password == nil, url.fragment == nil,
              parts?.percentEncodedPath == "/rest/v1/posts", Set(items.map(\.name)).count == items.count,
              Set(query.keys).isSubset(of: ["engine", "limit", "sort", "direction", "after", "afterAt"]),
              query["engine"] == "timeline", (query["sort"] ?? "postTimelineAt") == "postTimelineAt",
              (query["direction"] ?? "desc") == "desc", query["after"].flatMap(UUID.init(uuidString:)) != nil,
              !(query["afterAt"] ?? "").isEmpty,
              query["limit"].map({ Int($0).map { (1...100).contains($0) } ?? false }) ?? true else {
            throw OpenBookError.message("La pagina successiva non appartiene alla tua timeline. Ricarica dall’inizio.")
        }
    }

    private func decode<T: Decodable>(_ input: URLRequest, tokenExchange: Bool = false) async throws -> (T, HTTPURLResponse) {
        var request = input
        request.setValue("application/json, application/problem+json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, rawResponse) = try await session.data(for: request)
        guard let response = rawResponse as? HTTPURLResponse else { throw OpenBookError.message("Risposta del server non valida.") }
        guard (200..<300).contains(response.statusCode) else {
            let problem = try? JSONDecoder().decode(Problem.self, from: data)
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
            case 401: fallback = "Sessione scaduta o revocata. Scollega l’istanza e accedi nuovamente."
            case 403: fallback = "L’account non può accedere a questa risorsa."
            case 404: fallback = "Risorsa non trovata o non disponibile."
            case 422: fallback = "Il riferimento per continuare non è più disponibile. Ricarica dall’inizio."
            case 429: fallback = "Troppe richieste. Riprova più tardi."
            case 503: fallback = "API temporaneamente non disponibili."
            case 300..<400: fallback = "Il server richiede un reindirizzamento. Controlla l’indirizzo dell’istanza."
            default: fallback = "Impossibile completare la richiesta."
            }
            let message = (tokenExchange || response.statusCode == 401 || problem?.error != nil)
                ? fallback : (problem?.detail ?? problem?.title ?? fallback)
            throw OpenBookError.http(response.statusCode, message)
        }
        do { return (try JSONDecoder().decode(T.self, from: data), response) }
        catch { throw OpenBookError.message("La risposta non corrisponde al formato API atteso. La specifica potrebbe essere cambiata.") }
    }
}

private struct Problem: Decodable {
    let title: String?
    let detail: String?
    let error: String?
}
