import Fluent
import Vapor

struct GitHubAuthController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let github = routes.grouped("auth", "github")
        github.get("authorize", use: authorize)
        github.get("callback", use: callback)
        github.post("token", use: exchangeToken)
    }

    private func callbackURL(_ req: Request) -> String {
        "\(req.baseURL)/api/v1/auth/github/callback"
    }

    private func requireGitHubConfig(_ req: Request) throws -> (id: String, secret: String) {
        let config = req.appConfig
        guard config.githubEnabled, let id = config.githubClientID, let secret = config.githubClientSecret else {
            throw Abort(.notImplemented, reason: "GitHub OAuth is not configured. Set GITHUB_CLIENT_ID and GITHUB_CLIENT_SECRET (see README).")
        }
        return (id, secret)
    }

    @Sendable
    func authorize(req: Request) async throws -> Response {
        let github = try requireGitHubConfig(req)
        let redirectTo = try req.query.get(String?.self, at: "redirect_to") ?? req.appConfig.allowedRedirects.first ?? ""
        guard req.appConfig.allowedRedirects.contains(redirectTo) else {
            throw Abort(.badRequest, reason: "redirect_to is not allowed. Allowed: \(req.appConfig.allowedRedirects.joined(separator: ", ")).")
        }
        guard let challenge = try req.query.get(String?.self, at: "code_challenge"), challenge.count >= 43 else {
            throw Abort(.badRequest, reason: "code_challenge is required (BASE64URL(SHA256(code_verifier)), 43+ chars).")
        }
        let method = (try req.query.get(String?.self, at: "code_challenge_method") ?? "S256").uppercased()
        guard method == "S256" else {
            throw Abort(.badRequest, reason: "Only code_challenge_method=S256 is supported.")
        }

        let state = SecureToken.generate(bytes: 16)
        try await OAuthRequest(
            state: state,
            codeChallenge: challenge,
            redirectTo: redirectTo,
            expiresAt: Date().addingTimeInterval(10 * 60)
        ).create(on: req.db)

        var components = URLComponents(string: "https://github.com/login/oauth/authorize")!
        components.queryItems = [
            .init(name: "client_id", value: github.id),
            .init(name: "redirect_uri", value: callbackURL(req)),
            .init(name: "scope", value: "read:user user:email"),
            .init(name: "state", value: state),
        ]
        return req.redirect(to: components.url!.absoluteString)
    }

    @Sendable
    func callback(req: Request) async throws -> Response {
        let github = try requireGitHubConfig(req)
        guard let state = try req.query.get(String?.self, at: "state"),
              let oauth = try await OAuthRequest.query(on: req.db).filter(\.$state == state).first(),
              oauth.expiresAt > Date()
        else {
            throw Abort(.badRequest, reason: "OAuth state is invalid or expired. Start the sign-in again.")
        }

        if let error = try req.query.get(String?.self, at: "error") {
            try await oauth.delete(on: req.db)
            return req.redirect(to: Self.appendQuery(to: oauth.redirectTo, [("error", error)]))
        }
        guard let code = try req.query.get(String?.self, at: "code") else {
            throw Abort(.badRequest, reason: "Missing code from GitHub.")
        }

        let githubUser = try await fetchGitHubUser(code: code, github: github, req: req)
        let user = try await findOrCreateUser(githubUser, on: req.db)

        let appCode = SecureToken.generate()
        oauth.userID = try user.requireID()
        oauth.codeHash = SecureToken.hash(appCode)
        oauth.expiresAt = Date().addingTimeInterval(5 * 60)
        try await oauth.save(on: req.db)

        return req.redirect(to: Self.appendQuery(to: oauth.redirectTo, [("code", appCode)]))
    }

    @Sendable
    func exchangeToken(req: Request) async throws -> SessionDTO {
        let body = try req.content.decode(GitHubTokenRequest.self)
        let hash = SecureToken.hash(body.code)
        guard let oauth = try await OAuthRequest.query(on: req.db).filter(\.$codeHash == hash).first() else {
            throw Abort(.badRequest, reason: "Invalid or already used code.")
        }
        try await oauth.delete(on: req.db)
        guard oauth.expiresAt > Date(), let userID = oauth.userID else {
            throw Abort(.badRequest, reason: "Code expired. Start the sign-in again.")
        }
        guard SecureToken.pkceChallenge(for: body.codeVerifier) == oauth.codeChallenge else {
            throw Abort(.badRequest, reason: "code_verifier does not match code_challenge.")
        }
        guard let user = try await User.find(userID, on: req.db) else {
            throw Abort(.badRequest, reason: "User no longer exists.")
        }
        return try await req.issueSession(for: user)
    }

    struct GitHubUser {
        let id: Int64
        let login: String
        let name: String?
        let email: String?
    }

    private func fetchGitHubUser(code: String, github: (id: String, secret: String), req: Request) async throws -> GitHubUser {
        struct TokenResponse: Content {
            let access_token: String?
            let error_description: String?
        }
        struct UserResponse: Content {
            let id: Int64
            let login: String
            let name: String?
            let email: String?
        }
        struct EmailResponse: Content {
            let email: String
            let primary: Bool
            let verified: Bool
        }

        let tokenResponse = try await req.client.post("https://github.com/login/oauth/access_token") { request in
            request.headers.add(name: .accept, value: "application/json")
            try request.content.encode([
                "client_id": github.id,
                "client_secret": github.secret,
                "code": code,
                "redirect_uri": callbackURL(req),
            ], as: .json)
        }
        let token = try tokenResponse.content.decode(TokenResponse.self)
        guard let accessToken = token.access_token else {
            throw Abort(.badGateway, reason: "GitHub token exchange failed: \(token.error_description ?? "unknown error").")
        }

        var headers = HTTPHeaders()
        headers.bearerAuthorization = .init(token: accessToken)
        headers.add(name: .userAgent, value: "Learnly-Backend")
        headers.add(name: .accept, value: "application/vnd.github+json")

        let profile = try await req.client.get("https://api.github.com/user", headers: headers)
            .content.decode(UserResponse.self)
        var email = profile.email
        if email == nil {
            let emails = try? await req.client.get("https://api.github.com/user/emails", headers: headers)
                .content.decode([EmailResponse].self)
            email = emails?.first(where: { $0.primary && $0.verified })?.email
        }
        return GitHubUser(id: profile.id, login: profile.login, name: profile.name, email: email?.lowercased())
    }

    private func findOrCreateUser(_ githubUser: GitHubUser, on db: any Database) async throws -> User {
        if let user = try await User.query(on: db).filter(\.$githubID == githubUser.id).first() {
            return user
        }
        if let email = githubUser.email, let user = try await User.query(on: db).filter(\.$email == email).first() {
            user.githubID = githubUser.id
            try await user.save(on: db)
            return user
        }
        let email = githubUser.email ?? "\(githubUser.id)+\(githubUser.login)@users.noreply.github.com"
        let user = User(email: email.lowercased(), passwordHash: nil, githubID: githubUser.id)
        let displayName = String((githubUser.name?.trimmed.nonEmpty ?? githubUser.login).prefix(50))
        try await db.transaction { db in
            try await user.create(on: db)
            try await Profile(id: try user.requireID(), displayName: displayName).create(on: db)
        }
        return user
    }

    static func appendQuery(to url: String, _ items: [(String, String)]) -> String {
        var components = URLComponents(string: url) ?? URLComponents()
        components.queryItems = (components.queryItems ?? []) + items.map { URLQueryItem(name: $0.0, value: $0.1) }
        return components.string ?? url
    }
}
