import Fluent
import Vapor

func routes(_ app: Application) throws {
    app.get { req in req.redirect(to: "/docs/") }
    app.get("health") { req async throws -> [String: String] in
        ["status": "ok"]
    }

    try app.register(collection: FilesController())
    try app.register(collection: PasswordResetPageController())
    try app.register(collection: GraphQLController())

    let api = app.grouped("api", "v1")

    try api.register(collection: AuthController())
    try api.register(collection: GitHubAuthController())

    let protected = api.grouped(AccessTokenAuthenticator(), AuthenticatedUser.guardMiddleware())
    try protected.register(collection: ProfileController())
    try protected.register(collection: CourseController())
    try protected.register(collection: ChatController())
    try protected.register(collection: ShortsController())
}
