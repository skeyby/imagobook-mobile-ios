import Foundation
import Testing
@testable import OpenBookCore

@Suite struct ContractTests {
    @Test func instanceDefaultsToHTTPS() throws {
        #expect(try Instance("punk.kitchen") == Instance("https://punk.kitchen"))
        #expect(try Instance(" PUNK.KITCHEN:8443/ ").origin.absoluteString == "https://punk.kitchen:8443")
        #expect(try Instance("localhost:8000").origin.absoluteString == "https://localhost:8000")
        #expect(try Instance("[::1]:8443").origin.absoluteString == "https://[::1]:8443")
        #expect(try Instance("http://[::1]:8000").origin.absoluteString == "http://[::1]:8000")
        #expect(try Instance("HTTPS://PUNK.KITCHEN") == Instance("punk.kitchen"))
    }

    @Test func rejectsInvalidInstanceAddresses() {
        for invalid in [
            " ", "http:", "https:/", "ftp://example.org", "user@example.org",
            "example.org/path", "example.org?x=1", "example.org#fragment",
            "example.org:", "example.org:/", "example.org:0", "example.org:65536",
            "example.org:999999999999999999999999", "example.org:abc"
        ] {
            #expect(throws: (any Error).self) { try Instance(invalid) }
        }
    }

    @Test func instanceValidation() throws {
        #expect(try Instance(" https://SOCIAL.example.org/ ").origin.absoluteString == "https://social.example.org")
        #expect(throws: (any Error).self) { try Instance("http://social.example.org") }
        #expect(throws: (any Error).self) { try Instance("https://user:secret@example.org") }
        #expect(throws: (any Error).self) { try Instance("https://example.org/rest/v1") }
        #expect(throws: (any Error).self) { try Instance("https://example.org?token=secret") }
        #expect(try Instance("http://localhost:8000").url("/oauth/token").absoluteString == "http://localhost:8000/oauth/token")
    }

    @Test func pkceRFC7636Vector() throws {
        #expect(OAuth.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        let random = try OAuth.randomValue()
        #expect(random.count == 43)
        #expect(random != (try OAuth.randomValue()))
        #expect(!random.contains("="))
    }

    @Test func callbackValidation() throws {
        let callback = URL(string: "it.brancatelli.imagobook.mobile://oauth/callback?code=abc&state=expected")!
        #expect(try OAuth.authorizationCode(from: callback, expectedState: "expected") == "abc")
        #expect(throws: (any Error).self) { try OAuth.authorizationCode(from: callback, expectedState: "wrong") }
        for invalid in [
            "org.openbook.mobile://oauth/callback?code=abc&state=expected",
            "it.brancatelli.imagobook.mobile://other/callback?code=abc&state=expected",
            "it.brancatelli.imagobook.mobile://oauth/callback?code=abc&state=expected&state=other",
            "it.brancatelli.imagobook.mobile://oauth/callback?code=abc&code=def&state=expected",
            "it.brancatelli.imagobook.mobile://oauth/callback?error=access_denied&state=expected"
        ] {
            #expect(throws: (any Error).self) { try OAuth.authorizationCode(from: URL(string: invalid)!, expectedState: "expected") }
        }
    }

    @Test func authorizationParametersAndFormEncoding() throws {
        let url = OAuth.authorizationURL(instance: try Instance("https://example.org"), clientID: "client+id", verifier: "verifier", state: "state")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(url.path == "/oauth/authorize")
        #expect(items.first { $0.name == "code_challenge_method" }?.value == "S256")
        #expect(items.first { $0.name == "client_id" }?.value == "client+id")
        #expect(String(data: OAuth.form(["code": "a+b&c =/?"]), encoding: .utf8) == "code=a%2Bb%26c%20%3D%2F%3F")
    }

    @Test func invalidClientCallbackCanResetRegistrationOnlyAfterStateValidation() throws {
        let callback = URL(string: "\(OAuth.redirectURI)?error=invalid_client&state=expected&error_description=private-value")!
        do {
            _ = try OAuth.authorizationCode(from: callback, expectedState: "expected")
            Issue.record("Expected invalid client")
        } catch OAuthTokenError.invalidClient {
            // The caller can discard this instance's rejected public client ID.
        } catch { Issue.record("Unexpected callback error: \(error)") }

        for value in [callback.absoluteString.replacingOccurrences(of: "state=expected", with: "state=wrong"),
                      callback.absoluteString + "&error=access_denied"] {
            do {
                _ = try OAuth.authorizationCode(from: URL(string: value)!, expectedState: "expected")
                Issue.record("Expected invalid callback")
            } catch {
                #expect(!(error is OAuthTokenError))
                #expect(!error.localizedDescription.contains("private-value"))
            }
        }
    }

    @Test func officialProfileExampleAndOptionalFields() throws {
        let fixture = Bundle.module.url(forResource: "person", withExtension: "json", subdirectory: "Fixtures")!
        let data = try Data(contentsOf: fixture)
        let person = try JSONDecoder().decode(Person.self, from: data)
        #expect(person.personFollowersCount == nil)
        #expect(person.personFollowingCount == 12)
        #expect(person.personProfile.personName == "Alex Example")
        #expect(person.displayName == "Alex Example")
        var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        object["personType"] = "futureType"
        object["personFollowersCount"] = 0
        object["personFollowingCount"] = nil
        object["personProfile"] = ["personName": "Minimal"]
        let minimal = try JSONDecoder().decode(Person.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(minimal.personProfile.personSummary == nil)
        #expect(minimal.personFollowersCount == 0)
        #expect(minimal.personFollowingCount == nil)
        #expect(minimal.personType == "futureType")
        object["personProfile"] = ["personName": " \n "]
        let unnamed = try JSONDecoder().decode(Person.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(unnamed.displayName == unnamed.personUsername)
    }

    @Test func tokenRotationKeepsPreviousRefreshToken() throws {
        let token = try JSONDecoder().decode(TokenResponse.self, from: Data(#"{"access_token":"new","token_type":"Bearer","expires_in":3600}"#.utf8))
        let credentials = try Credentials(instance: Instance("https://example.org"), clientID: "client", token: token, previousRefreshToken: "old-refresh")
        #expect(credentials.refreshToken == "old-refresh")
        #expect(credentials.expiresAt > Date().addingTimeInterval(3500))
        let saved = try JSONDecoder().decode(Credentials.self, from: JSONEncoder().encode(credentials))
        #expect(saved.accessToken == "new")
    }
}
