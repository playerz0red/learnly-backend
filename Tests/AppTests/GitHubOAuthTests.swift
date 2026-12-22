@testable import App
import Fluent
import XCTVapor

extension AppTests {
    func testGitHubAuthorizeRedirectsWithPublicCallback() async throws {
        let challenge = SecureToken.pkceChallenge(for: "verifier-verifier-verifier-verifier-verifier")
        let path = "api/v1/auth/github/authorize?redirect_to=learnly://auth-callback&code_challenge=\(challenge)&code_challenge_method=S256"

        let notConfigured = try await send(.GET, path)
        XCTAssertEqual(notConfigured.status, .notImplemented)

        app.appConfig.githubClientID = "test-client"
        app.appConfig.githubClientSecret = "test-secret"
        let headers: HTTPHeaders = ["Host": "learnly.example.com", "X-Forwarded-Proto": "https"]
        let response = try await send(.GET, path, headers: headers)
        XCTAssertEqual(response.status, .seeOther)

        let location = try XCTUnwrap(response.headers.first(name: .location).flatMap(URLComponents.init(string:)))
        let items = Dictionary(uniqueKeysWithValues: (location.queryItems ?? []).map { ($0.name, $0.value) })
        XCTAssertEqual(location.host, "github.com")
        XCTAssertEqual(items["client_id"], "test-client")
        XCTAssertEqual(items["redirect_uri"], "https://learnly.example.com/api/v1/auth/github/callback")

        let stored = try await OAuthRequest.query(on: app.db).first()
        XCTAssertEqual(stored?.state, items["state"] ?? nil)
        XCTAssertEqual(stored?.codeChallenge, challenge)

        let cancelled = try await send(.GET, "api/v1/auth/github/callback?error=access_denied&state=\(stored?.state ?? "")")
        XCTAssertEqual(cancelled.headers.first(name: .location), "learnly://auth-callback?error=access_denied")

        let foreignRedirect = try await send(.GET, "api/v1/auth/github/authorize?redirect_to=evil://x&code_challenge=\(challenge)")
        XCTAssertEqual(foreignRedirect.status, .badRequest)
    }

    func testGitHubCodeExchangeChecksPKCEVerifier() async throws {
        let verifier = "correct-verifier-correct-verifier-correct-verifier"
        func storeCode(_ code: String) async throws {
            let oauth = OAuthRequest(
                state: SecureToken.generate(), codeChallenge: SecureToken.pkceChallenge(for: verifier),
                redirectTo: "learnly://auth-callback", expiresAt: Date().addingTimeInterval(60)
            )
            oauth.userID = SeedDemoData.IDs.bob
            oauth.codeHash = SecureToken.hash(code)
            try await oauth.create(on: app.db)
        }
        func exchange(_ code: String, _ verifier: String) async throws -> XCTHTTPResponse {
            try await send(.POST, "api/v1/auth/github/token", json: GitHubTokenRequest(code: code, codeVerifier: verifier))
        }

        try await storeCode("first")
        let session = try decode(SessionDTO.self, try await exchange("first", verifier))
        XCTAssertEqual(session.user.email, "bob@learnly.test")
        let reused = try await exchange("first", verifier)
        XCTAssertEqual(reused.status, .badRequest)

        try await storeCode("second")
        let wrong = try await exchange("second", "wrong-verifier")
        XCTAssertEqual(wrong.status, .badRequest)
        let burned = try await exchange("second", verifier)
        XCTAssertEqual(burned.status, .badRequest)
    }
}
