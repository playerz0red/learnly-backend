import Vapor

struct FilesController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.get("files", "**", use: serve)
        routes.on(.HEAD, "files", "**", use: serve)
    }

    @Sendable
    func serve(req: Request) async throws -> Response {
        let components = req.parameters.getCatchall()
        guard components.count >= 2,
              Bucket(rawValue: components[0]) != nil,
              components.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("\\") })
        else {
            throw Abort(.notFound)
        }
        let relativePath = components.joined(separator: "/")
        guard req.fileStorage.exists(relativePath) else {
            throw Abort(.notFound, reason: "File not found.")
        }
        let response = try await req.fileio.asyncStreamFile(at: req.fileStorage.absolutePath(relativePath))
        response.headers.replaceOrAdd(name: .cacheControl, value: "public, max-age=3600")
        return response
    }
}
