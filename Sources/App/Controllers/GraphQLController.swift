import GraphQL
import Vapor

struct GraphQLController: RouteCollection {
    private let api: LearnlySchema
    private let sdl: String

    init() throws {
        api = try LearnlySchema()
        sdl = api.sdl
    }

    func boot(routes: any RoutesBuilder) throws {
        routes.post("graphql", use: execute)
        routes.get("graphql") { req in req.redirect(to: "/graphiql/") }
        routes.get("schema.graphql", use: schemaFile)
    }

    @Sendable
    func execute(req: Request) async throws -> Response {
        do {
            try await AccessTokenAuthenticator().authenticate(request: req)
        } catch let error as any AbortError where error.status == .unauthorized {
            return try respond([GraphQLError(error, reason: error.reason)], status: .unauthorized)
        }

        let body: GraphQLRequest
        do {
            body = try req.content.decode(GraphQLRequest.self)
        } catch {
            let reason = "Send JSON: {\"query\": \"...\", \"variables\": {...}}."
            return try respond([GraphQLError(Abort(.badRequest), reason: reason)], status: .badRequest)
        }

        var result: GraphQLResult
        do {
            result = try await api.execute(request: body, context: GraphQLContext(request: req))
        } catch let error as GraphQLError {
            result = GraphQLResult(errors: [error])
        }
        result.errors = result.errors.map { publicError($0, req: req) }
        let unauthenticated = result.errors.contains { $0.extensions["code"] == "UNAUTHENTICATED" }
        return try respond(result, status: unauthenticated ? .unauthorized : .ok)
    }

    @Sendable
    func schemaFile(req _: Request) -> Response {
        Response(headers: ["Content-Type": "text/plain; charset=utf-8"], body: .init(string: sdl))
    }

    private func publicError(_ error: GraphQLError, req: Request) -> GraphQLError {
        guard let original = error.originalError else {
            return error.extensions.isEmpty ? error.replacing(message: error.message, code: "BAD_REQUEST") : error
        }
        if let abort = original as? any AbortError {
            return error.replacing(message: abort.reason, code: GraphQLError.code(for: abort.status))
        }
        req.logger.report(error: original)
        let message = req.application.environment.isRelease ? "Internal server error." : String(reflecting: original)
        return error.replacing(message: message, code: "INTERNAL_SERVER_ERROR")
    }

    private func respond(_ errors: [GraphQLError], status: HTTPStatus) throws -> Response {
        try respond(GraphQLResult(errors: errors), status: status)
    }

    private func respond(_ result: GraphQLResult, status: HTTPStatus) throws -> Response {
        let encoder = GraphQLJSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return Response(
            status: status,
            headers: ["Content-Type": "application/json; charset=utf-8"],
            body: .init(data: try encoder.encode(result))
        )
    }
}

extension GraphQLError {
    init(_ abort: any AbortError, reason: String) {
        self.init(message: reason, extensions: ["code": .string(Self.code(for: abort.status))])
    }

    func replacing(message: String, code: String) -> GraphQLError {
        GraphQLError(
            message: message, nodes: nodes, source: source, positions: positions, path: path,
            originalError: originalError, extensions: ["code": .string(code)]
        )
    }

    static func code(for status: HTTPStatus) -> String {
        switch status {
        case .badRequest: return "BAD_REQUEST"
        case .unauthorized: return "UNAUTHENTICATED"
        case .forbidden: return "FORBIDDEN"
        case .notFound: return "NOT_FOUND"
        default: return "INTERNAL_SERVER_ERROR"
        }
    }
}
