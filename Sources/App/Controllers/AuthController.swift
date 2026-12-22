import Fluent
import Vapor

struct AuthController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let auth = routes.grouped("auth")
        auth.post("signup", use: signUp)
        auth.post("login", use: login)
        auth.post("refresh", use: refresh)
        auth.post("password", "forgot", use: forgotPassword)
        auth.post("password", "reset", use: resetPassword)

        let protected = auth.grouped(AccessTokenAuthenticator(), AuthenticatedUser.guardMiddleware())
        protected.post("logout", use: logout)
        protected.delete("account", use: deleteAccount)
    }

    @Sendable
    func signUp(req: Request) async throws -> Response {
        try SignUpRequest.validate(content: req)
        let body = try req.content.decode(SignUpRequest.self)
        let email = body.email.trimmed.lowercased()

        if try await User.query(on: req.db).filter(\.$email == email).first() != nil {
            throw Abort(.conflict, reason: "User with this email already exists.")
        }
        let passwordHash = try await req.password.async.hash(body.password)
        let displayName = body.displayName?.trimmed.nonEmpty ?? Self.defaultDisplayName(email: email)

        let user = User(email: email, passwordHash: passwordHash)
        try await req.db.transaction { db in
            try await user.create(on: db)
            try await Profile(id: try user.requireID(), displayName: displayName).create(on: db)
        }
        let session = try await req.issueSession(for: user)
        return try await session.encodeResponse(status: .created, for: req)
    }

    @Sendable
    func login(req: Request) async throws -> SessionDTO {
        let body = try req.content.decode(LoginRequest.self)
        let email = body.email.trimmed.lowercased()
        guard let user = try await User.query(on: req.db).filter(\.$email == email).first(),
              let hash = user.passwordHash,
              try await req.password.async.verify(body.password, created: hash)
        else {
            throw Abort(.unauthorized, reason: "Invalid email or password.")
        }
        return try await req.issueSession(for: user)
    }

    @Sendable
    func refresh(req: Request) async throws -> SessionDTO {
        let body = try req.content.decode(RefreshRequest.self)
        let hash = SecureToken.hash(body.refreshToken)
        guard let stored = try await RefreshToken.query(on: req.db).filter(\.$tokenHash == hash).first() else {
            throw Abort(.unauthorized, reason: "Invalid refresh token.")
        }
        try await stored.delete(on: req.db)
        guard stored.expiresAt > Date() else {
            throw Abort(.unauthorized, reason: "Refresh token expired. Sign in again.")
        }
        guard let user = try await User.find(stored.userID, on: req.db) else {
            throw Abort(.unauthorized, reason: "User no longer exists.")
        }
        try await RefreshToken.query(on: req.db)
            .filter(\.$userID == stored.userID)
            .filter(\.$expiresAt < Date())
            .delete()
        return try await req.issueSession(for: user)
    }

    @Sendable
    func logout(req: Request) async throws -> HTTPStatus {
        let userID = try req.currentUserID
        try await RefreshToken.query(on: req.db).filter(\.$userID == userID).delete()
        return .noContent
    }

    @Sendable
    func forgotPassword(req: Request) async throws -> HTTPStatus {
        try ForgotPasswordRequest.validate(content: req)
        let email = try req.content.decode(ForgotPasswordRequest.self).email.trimmed.lowercased()
        guard let user = try await User.query(on: req.db).filter(\.$email == email).first() else {
            req.logger.info("Password reset requested for unknown email \(email)")
            return .accepted
        }
        let userID = try user.requireID()
        let token = SecureToken.generate()
        try await PasswordReset.query(on: req.db).filter(\.$userID == userID).delete()
        try await PasswordReset(
            userID: userID,
            tokenHash: SecureToken.hash(token),
            expiresAt: Date().addingTimeInterval(60 * 60)
        ).create(on: req.db)

        let base = req.appConfig.passwordResetURL ?? "\(req.baseURL)/reset-password"
        let link = "\(base)?token=\(token)"
        let mail = Mail(
            to: user.email,
            subject: "Learnly: сброс пароля",
            text: """
            Привет!

            Чтобы задать новый пароль, открой ссылку на телефоне с приложением Learnly:
            \(link)

            Или вставь токен в приложении вручную: \(token)

            Ссылка действует 1 час. Если ты не просил сброс, просто проигнорируй письмо.
            """,
            html: """
            <div style="font-family: -apple-system, Helvetica, Arial, sans-serif; font-size: 16px; color: #1c1c1e; max-width: 480px;">
              <p>Привет!</p>
              <p>Чтобы задать новый пароль, открой ссылку на телефоне с приложением Learnly:</p>
              <p><a href="\(link)" style="display: inline-block; padding: 12px 20px; background: #007aff; color: #ffffff; border-radius: 10px; text-decoration: none;">Сбросить пароль</a></p>
              <p>Или вставь токен в приложении вручную:<br><code style="font-size: 14px;">\(token)</code></p>
              <p style="color: #6e6e73; font-size: 14px;">Ссылка действует 1 час. Если ты не просил сброс, просто проигнорируй письмо.</p>
            </div>
            """
        )
        try await req.application.mailer.send(mail, client: req.client, logger: req.logger)
        return .accepted
    }

    @Sendable
    func resetPassword(req: Request) async throws -> SessionDTO {
        try ResetPasswordRequest.validate(content: req)
        let body = try req.content.decode(ResetPasswordRequest.self)
        let hash = SecureToken.hash(body.token.trimmed)
        guard let reset = try await PasswordReset.query(on: req.db).filter(\.$tokenHash == hash).first(),
              reset.expiresAt > Date(),
              let user = try await User.find(reset.userID, on: req.db)
        else {
            throw Abort(.badRequest, reason: "Reset token is invalid or expired.")
        }
        user.passwordHash = try await req.password.async.hash(body.newPassword)
        try await req.db.transaction { db in
            try await user.save(on: db)
            try await PasswordReset.query(on: db).filter(\.$userID == reset.userID).delete()
            try await RefreshToken.query(on: db).filter(\.$userID == reset.userID).delete()
        }
        return try await req.issueSession(for: user)
    }

    @Sendable
    func deleteAccount(req: Request) async throws -> HTTPStatus {
        try await Self.deleteCurrentUser(req: req)
        return .noContent
    }

    static func deleteCurrentUser(req: Request) async throws {
        let userID = try req.currentUserID
        guard let user = try await User.find(userID, on: req.db) else {
            throw Abort(.notFound)
        }
        let likedShortIDs = try await ShortLike.query(on: req.db).filter(\.$userID == userID).all(\.$shortID)

        try await req.db.transaction { db in
            try await user.delete(on: db)
            for shortID in Set(likedShortIDs) {
                try await LikeCounter.recount(shortID: shortID, on: db)
            }
        }
        req.fileStorage.deleteUserFiles(userID: userID)
    }

    static func defaultDisplayName(email: String) -> String {
        let prefix = email.split(separator: "@").first.map(String.init) ?? "user"
        return String(prefix.prefix(50)).nonEmpty ?? "user"
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
