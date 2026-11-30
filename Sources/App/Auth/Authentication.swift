import Fluent
import JWT
import Vapor

struct AccessTokenPayload: JWTPayload {
    var sub: SubjectClaim
    var exp: ExpirationClaim
    var iat: IssuedAtClaim
    var email: String

    func verify(using algorithm: some JWTAlgorithm) async throws {
        try exp.verifyNotExpired()
    }
}

struct AuthenticatedUser: Authenticatable {
    let id: UUID
    let email: String
}

struct AccessTokenAuthenticator: AsyncRequestAuthenticator {
    func authenticate(request: Request) async throws {
        let token: String
        if let bearer = request.headers.bearerAuthorization {
            token = bearer.token
        } else if let queryToken = try? request.query.get(String.self, at: "access_token") {
            token = queryToken
        } else {
            return
        }

        let payload: AccessTokenPayload
        do {
            payload = try await request.jwt.verify(token, as: AccessTokenPayload.self)
        } catch {
            throw Abort(.unauthorized, reason: "Invalid or expired access token. Get a new one via POST /api/v1/auth/refresh.")
        }
        guard let userID = UUID(uuidString: payload.sub.value),
              let user = try await User.find(userID, on: request.db)
        else {
            throw Abort(.unauthorized, reason: "User from the access token no longer exists.")
        }
        request.auth.login(AuthenticatedUser(id: userID, email: user.email))
    }
}

extension AuthenticatedUser {
    static func guardMiddleware() -> any Middleware {
        guardMiddleware(throwing: Abort(
            .unauthorized,
            reason: "Authorization required. Send the header 'Authorization: Bearer <accessToken>'."
        ))
    }
}

extension Request {
    var currentUserID: UUID {
        get throws { try auth.require(AuthenticatedUser.self).id }
    }

    func issueSession(for user: User) async throws -> SessionDTO {
        let userID = try user.requireID()
        guard let profile = try await Profile.find(userID, on: db) else {
            throw Abort(.internalServerError, reason: "Profile is missing for user \(userID).")
        }
        let config = appConfig
        let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        let expiresAt = now.addingTimeInterval(TimeInterval(config.accessTokenTTL))
        let payload = AccessTokenPayload(
            sub: .init(value: userID.uuidString),
            exp: .init(value: expiresAt),
            iat: .init(value: now),
            email: user.email
        )
        let accessToken = try await jwt.sign(payload)

        let refreshToken = SecureToken.generate()
        try await RefreshToken(
            userID: userID,
            tokenHash: SecureToken.hash(refreshToken),
            expiresAt: now.addingTimeInterval(TimeInterval(config.refreshTokenTTL))
        ).create(on: db)

        return SessionDTO(
            accessToken: accessToken,
            tokenType: "bearer",
            expiresIn: config.accessTokenTTL,
            expiresAt: expiresAt,
            refreshToken: refreshToken,
            user: try meDTO(user: user, profile: profile)
        )
    }
}
