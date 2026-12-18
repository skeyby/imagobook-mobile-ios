import Foundation
import Testing
@testable import OpenBookCore

private final class PersonProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let fixture = Bundle.module.url(forResource: "person", withExtension: "json", subdirectory: "Fixtures")!
            var value = try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as! [String: Any]
            if request.value(forHTTPHeaderField: "X-Wrong-Person") == "yes" { value["personId"] = "01900000-0000-7000-8000-000000000999" }
            if request.value(forHTTPHeaderField: "X-Invalid-Person") == "yes" { value["personId"] = "../another-profile" }
            let status = Int(request.value(forHTTPHeaderField: "X-Status") ?? "200")!
            let current = request.url?.path == "/rest/v1/me"
            let expected = current ? "/rest/v1/me" : "/rest/v1/persons/2f8c1653-5b14-4f82-a5b9-921e50fa4267"
            guard request.url?.path == expected, request.httpMethod == "GET",
                  request.url?.query == nil, request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token" else {
                throw OpenBookError.message("Unexpected profile request")
            }
            let payload: [String: Any] = status == 200 ? (current ? ["myPerson": value] : value) : ["detail": "Profilo non disponibile"]
            let data = try JSONSerialization.data(withJSONObject: payload)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: [:])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() { }
}

@MainActor @Suite struct PersonProfileTests {
    private let id = "2f8c1653-5b14-4f82-a5b9-921e50fa4267"
    private func api(status: Int = 200, wrongPerson: Bool = false, invalidPerson: Bool = false) -> APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PersonProtocol.self]
        configuration.httpAdditionalHeaders = ["X-Status": String(status), "X-Wrong-Person": wrongPerson ? "yes" : "no",
                                                "X-Invalid-Person": invalidPerson ? "yes" : "no"]
        return APIClient(session: URLSession(configuration: configuration))
    }
    private func credentials() throws -> Credentials {
        let token = try JSONDecoder().decode(TokenResponse.self, from: Data(#"{"access_token":"test-token","token_type":"Bearer","expires_in":3600}"#.utf8))
        return try Credentials(instance: Instance("https://example.org"), clientID: "test", token: token)
    }

    @Test func readsMetadataAndValidatesIdentity() async throws {
        let auth = try credentials()
        let profile = PersonProfile(source: .person(id.uppercased()), api: api())
        await profile.load { auth }
        #expect(profile.person?.id == id)
        #expect(profile.person?.personProfile.personName == "Alex Example")
        #expect(profile.errorMessage == nil)
        await #expect(throws: (any Error).self) { try await api(wrongPerson: true).person(id: id, credentials: auth) }
    }

    @Test(arguments: [403, 404, 503]) func unavailableMetadataIsAnErrorRatherThanAnEmptyProfile(status: Int) async throws {
        let auth = try credentials()
        let profile = PersonProfile(source: .person(id), api: api(status: status))
        await profile.load { auth }
        #expect(profile.person == nil)
        #expect(profile.errorMessage != nil)
        #expect(!profile.isLoading)
    }

    @Test func duplicateAndCancelledMetadataLoadsDoNotPublishResults() async throws {
        let auth = try credentials()
        let profile = PersonProfile(source: .person(id), api: api())
        var release: CheckedContinuation<Credentials, Never>?
        let task = Task { await profile.load { await withCheckedContinuation { release = $0 } } }
        while release == nil { await Task.yield() }
        await profile.load { Issue.record("Duplicate credential request"); return auth }
        task.cancel()
        release?.resume(returning: auth)
        await task.value
        #expect(profile.person == nil)
        #expect(profile.errorMessage == nil)
        #expect(!profile.isLoading)
    }

    @Test func currentAccountUsesMeEnvelopeAndRejectsAnInvalidIdentifier() async throws {
        let auth = try credentials()
        let account = PersonProfile(source: .currentAccount, api: api())
        await account.load { auth }
        #expect(account.person?.id == id)
        #expect(account.person?.personProfile.personAvatar != nil)
        #expect(account.errorMessage == nil)
        await #expect(throws: (any Error).self) { try await api(invalidPerson: true).me(credentials: auth) }
    }

    @Test(arguments: [401, 403, 404, 503]) func currentAccountErrorsDoNotCreateAFakeProfile(status: Int) async throws {
        let auth = try credentials()
        let account = PersonProfile(source: .currentAccount, api: api(status: status))
        await account.load { auth }
        #expect(account.person == nil)
        #expect(account.errorMessage != nil)
        #expect(!account.isLoading)
    }

    @Test(arguments: [false, true]) func resetRejectsOldResultsWithoutEndingANewerLoad(fail: Bool) async throws {
        let auth = try credentials()
        let account = PersonProfile(source: .currentAccount, api: api())
        await account.load { auth }
        var oldRelease: CheckedContinuation<Credentials, any Error>?
        let old = Task { await account.load { try await withCheckedThrowingContinuation { oldRelease = $0 } } }
        while oldRelease == nil { await Task.yield() }
        account.reset()
        #expect(account.person == nil)
        #expect(account.errorMessage == nil)
        var newRelease: CheckedContinuation<Credentials, Never>?
        let newer = Task { await account.load { await withCheckedContinuation { newRelease = $0 } } }
        while newRelease == nil { await Task.yield() }
        if fail { oldRelease?.resume(throwing: OpenBookError.message("Vecchia sessione")) }
        else { oldRelease?.resume(returning: auth) }
        await old.value
        #expect(account.isLoading)
        #expect(account.person == nil)
        #expect(account.errorMessage == nil)
        newRelease?.resume(returning: auth)
        await newer.value
        #expect(account.person?.id == id)
        #expect(!account.isLoading)
    }
}
