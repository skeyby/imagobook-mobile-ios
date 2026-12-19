import Foundation
import Testing
import os
@testable import OpenBookCore

private let target = "2f8c1653-5b14-4f82-a5b9-921e50fa4267"
private let account = "01900000-0000-7000-8000-000000000099"

private final class FollowProtocol: URLProtocol, @unchecked Sendable {
    // Separate histories keep parallel URLSession tests independent.
    static let history = OSAllocatedUnfairLock(initialState: [String: [String]]())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let scenario = request.value(forHTTPHeaderField: "Scenario")!
        let method = request.httpMethod ?? ""
        guard url.absoluteString == "https://example.org/rest/v1/persons/\(target)/follow",
              request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token",
              request.httpBody == nil, request.httpBodyStream == nil,
              ["PUT", "GET", "DELETE"].contains(method) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let key = request.value(forHTTPHeaderField: "Test-ID")!
        let count = Self.history.withLock { calls in
            calls[key, default: []].append(method)
            return calls[key]!.count
        }
        let status: Int
        let value: String
        switch method {
        case "DELETE":
            status = scenario.hasPrefix("delete-") ? Int(scenario.dropFirst(7))! : 204
            value = ""
        case "PUT":
            status = Int(scenario) ?? (scenario == "accepted" ? 200 : 201)
            value = scenario
        default:
            let reads = scenario.hasPrefix("get-") ? scenario.dropFirst(4).split(separator: "-") : ["none"]
            let read = String(count == 1 ? reads[0] : reads.last!)
            status = Int(read) ?? 200
            value = scenario.hasPrefix("delete-") ? "accepted" : (Int(read) == nil ? read : "none")
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if status != 204 {
            client?.urlProtocol(self, didLoad: Data("{\"followStatus\":\"\(value)\"}".utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor @Suite struct PersonFollowsTests {
    private func setup(_ scenario: String, key: String = UUID().uuidString) throws -> (PersonFollows, Credentials) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FollowProtocol.self]
        config.httpAdditionalHeaders = ["Scenario": scenario, "Test-ID": key]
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

    @Test(arguments: ["accepted", "pending"])
    func removalRequiresMatchingConfirmationAndAcceptsEmpty204(_ status: String) async throws {
        let (follows, auth) = try setup("get-" + status)
        let action: FollowAction = status == "pending" ? .withdraw : .unfollow
        let other: FollowAction = status == "pending" ? .unfollow : .withdraw
        await follows.load(personID: target, accountID: account) { auth }
        await follows.perform(other, personID: target, accountID: account) { Issue.record("Wrong confirmation"); return auth }
        await follows.perform(action, personID: target, accountID: target) { Issue.record("Self removal"); return auth }
        await follows.perform(action, personID: target.uppercased(), accountID: account) {
            await follows.perform(action, personID: target, accountID: account) { Issue.record("Duplicate removal"); return auth }
            return auth
        }
        #expect(follows.states[target] == FollowStatus.none && follows.errors[target] == nil)
        await follows.perform(action, personID: target, accountID: account) { Issue.record("Repeated removal"); return auth }
    }

    @Test(arguments: [200, 201, 403, 404, 422, 503])
    func unexpectedRemovalResponseBlocksAnotherWrite(_ status: Int) async throws {
        let (follows, auth) = try setup("delete-\(status)")
        await follows.load(personID: target, accountID: account) { auth }
        await follows.perform(.unfollow, personID: target, accountID: account) { auth }
        #expect(follows.states[target] == nil && follows.errors[target] != nil)
        await follows.perform(.unfollow, personID: target, accountID: account) { Issue.record("Repeated removal"); return auth }
        await follows.request(personID: target, accountID: account) { Issue.record("Unverified follow"); return auth }
    }

    @Test(arguments: [
        ("none", "pending"), ("none", "accepted"), ("pending", "accepted"),
        ("accepted", "pending"), ("pending", "none"), ("accepted", "none"),
        ("none", "503"), ("pending", "404"), ("accepted", "unknown")
    ])
    func changedOrUnavailableRelationshipStopsWrite(initial: String, current: String) async throws {
        let key = UUID().uuidString
        let (follows, auth) = try setup("get-\(initial)-\(current)", key: key)
        let action: FollowAction = switch initial {
        case "none": .request
        case "pending": .withdraw
        default: .unfollow
        }
        await follows.load(personID: target, accountID: account) { auth }
        #expect(follows.states[target]?.rawValue == initial)
        await follows.perform(action, personID: target, accountID: account) { auth }
        let calls = FollowProtocol.history.withLock { $0[key] }
        #expect(calls == ["GET", "GET"])
        #expect(follows.states[target] == FollowStatus(rawValue: current))
        #expect(follows.errors[target] != nil && !follows.busy.contains(target))
    }
}
