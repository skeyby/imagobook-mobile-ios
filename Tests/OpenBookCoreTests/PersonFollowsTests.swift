import Foundation
import Testing
@testable import OpenBookCore

private let target = "2f8c1653-5b14-4f82-a5b9-921e50fa4267"
private let account = "01900000-0000-7000-8000-000000000099"

private final class FollowProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let scenario = request.value(forHTTPHeaderField: "Scenario")!
        let put = request.httpMethod == "PUT"
        guard url.absoluteString == "https://example.org/rest/v1/persons/\(target)/follow",
              request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token",
              request.httpBody == nil, request.httpBodyStream == nil,
              put || request.httpMethod == "GET" else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let read = scenario.hasPrefix("get-") ? String(scenario.dropFirst(4)) : "none"
        let status = put ? (Int(scenario) ?? (scenario == "accepted" ? 200 : 201)) : (Int(read) ?? 200)
        let value = put ? scenario : (Int(read) == nil ? read : "none")
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{\"followStatus\":\"\(value)\"}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor @Suite struct PersonFollowsTests {
    private func setup(_ scenario: String) throws -> (PersonFollows, Credentials) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FollowProtocol.self]
        config.httpAdditionalHeaders = ["Scenario": scenario]
        let api = APIClient(session: URLSession(configuration: config))
        let token = try JSONDecoder().decode(TokenResponse.self, from: Data(#"{"access_token":"test-token","token_type":"Bearer","expires_in":3600}"#.utf8))
        return (PersonFollows(api: api), try Credentials(instance: Instance("https://example.org"), clientID: "test", token: token))
    }

    @Test(arguments: ["accepted", "pending", "unknown", "201", "404", "503"])
    func existingOrUnavailableRelationshipsNeverEnableFollow(_ result: String) async throws {
        let (follows, auth) = try setup("get-" + result)
        await follows.load(personID: target, accountID: account) { auth }
        let expected = FollowStatus(rawValue: result)
        #expect(follows.states[target] == expected)
        #expect((follows.errors[target] != nil) == (expected == nil))
        await follows.request(personID: target, accountID: account) { Issue.record("Unexpected write"); return auth }
    }

    @Test(arguments: ["accepted", "pending"])
    func onlyConfirmedNoneAllowsARequest(_ result: String) async throws {
        let (follows, auth) = try setup(result)
        await follows.load(personID: target.uppercased(), accountID: account) { auth }
        #expect(follows.states[target] == FollowStatus.none)
        await follows.request(personID: target, accountID: account) { auth }
        #expect(follows.states[target]?.rawValue == result)
        await follows.request(personID: target, accountID: account) { Issue.record("Repeated request"); return auth }
    }

    @Test(arguments: ["none", "unknown", "404", "422", "503"])
    func failedOrUnconfirmedWritesRequireARead(_ result: String) async throws {
        let (follows, auth) = try setup(result)
        await follows.load(personID: target, accountID: account) { auth }
        await follows.request(personID: target, accountID: account) { auth }
        #expect(follows.states[target] == nil && follows.errors[target] != nil)
        await follows.request(personID: target, accountID: account) { Issue.record("Replayed write"); return auth }
        await follows.load(personID: target, accountID: account) { auth }
        #expect(follows.states[target] == FollowStatus.none && follows.errors[target] == nil)
    }

    @Test func noSelfFollowOrConcurrentWritesAndResetInvalidatesWork() async throws {
        let (follows, auth) = try setup("pending")
        await follows.load(personID: target, accountID: account) { auth }
        for identity in [nil, target.uppercased()] {
            await follows.request(personID: target, accountID: identity) { Issue.record("Invalid actor"); return auth }
        }
        await follows.request(personID: target, accountID: account) {
            await follows.request(personID: target, accountID: account) { Issue.record("Concurrent write"); return auth }
            follows.reset()
            return auth
        }
        #expect(follows.states.isEmpty && follows.busy.isEmpty && follows.errors.isEmpty)
    }
}
