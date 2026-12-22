import Fluent
import FluentSQL
import Vapor

struct ShortsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let shorts = routes.grouped("shorts")
        shorts.get(use: feed)
        shorts.on(.POST, body: .collect(maxSize: "55mb"), use: upload)
        shorts.delete(":shortID", use: delete)
        shorts.post(":shortID", "like", use: toggleLike)
    }

    @Sendable
    func feed(req: Request) async throws -> CursorPage<ShortDTO> {
        try await Self.feed(page: PageRequest(req, defaultLimit: 10), req: req)
    }

    static func feed(page: PageRequest, req: Request) async throws -> CursorPage<ShortDTO> {
        let userID = try req.currentUserID
        let shorts = try await Short.query(on: req.db)
            .with(\.$author)
            .paginate(after: page.cursor, direction: .descending)
            .limit(page.limit + 1)
            .all()
        let ids = shorts.compactMap(\.id)
        let liked = Set(try await ShortLike.query(on: req.db)
            .filter(\.$userID == userID)
            .filter(\.$shortID ~~ ids)
            .all(\.$shortID))
        return try shorts.page(limit: page.limit, id: \.id) { short in
            try req.shortDTO(short, likedByMe: liked.contains(try short.requireID()))
        }
    }

    @Sendable
    func upload(req: Request) async throws -> Response {
        let userID = try req.currentUserID
        let body = try req.content.decode(ShortUploadRequest.self)
        let ext = try validateUpload(body.video, for: .shorts)
        let caption = body.caption?.trimmed.nonEmpty
        if let caption, caption.count > 300 {
            throw Abort(.badRequest, reason: "caption must be at most 300 characters.")
        }

        let shortID = UUID()
        let path = "\(Bucket.shorts.rawValue)/\(userID.uuidString.lowercased())/\(shortID.uuidString.lowercased()).\(ext)"
        try await req.fileStorage.save(body.video.data, to: path, on: req)

        let short = Short(id: shortID, userID: userID, videoPath: path, caption: caption)
        do {
            try await short.create(on: req.db)
        } catch {
            req.fileStorage.delete(path)
            throw error
        }
        try await short.$author.load(on: req.db)
        return try await req.shortDTO(short, likedByMe: false).encodeResponse(status: .created, for: req)
    }

    @Sendable
    func delete(req: Request) async throws -> HTTPStatus {
        try await Self.delete(shortID: req.parameters.require("shortID", as: UUID.self), req: req)
        return .noContent
    }

    static func delete(shortID: UUID, req: Request) async throws {
        let userID = try req.currentUserID
        guard let short = try await Short.find(shortID, on: req.db) else {
            throw Abort(.notFound, reason: "Short not found.")
        }
        guard short.$author.id == userID else {
            throw Abort(.forbidden, reason: "You can delete only your own shorts.")
        }
        try await short.delete(on: req.db)
        req.fileStorage.delete(short.videoPath)
    }

    @Sendable
    func toggleLike(req: Request) async throws -> LikeResultDTO {
        try await Self.toggleLike(shortID: req.parameters.require("shortID", as: UUID.self), req: req)
    }

    static func toggleLike(shortID: UUID, req: Request) async throws -> LikeResultDTO {
        let userID = try req.currentUserID
        guard try await Short.find(shortID, on: req.db) != nil else {
            throw Abort(.notFound, reason: "Short not found.")
        }
        return try await req.db.transaction { db in
            let liked: Bool
            if let existing = try await ShortLike.query(on: db)
                .filter(\.$userID == userID)
                .filter(\.$shortID == shortID)
                .first() {
                try await existing.delete(on: db)
                liked = false
            } else {
                try await ShortLike(userID: userID, shortID: shortID).create(on: db)
                liked = true
            }
            let count = try await LikeCounter.recount(shortID: shortID, on: db)
            return LikeResultDTO(shortId: shortID, liked: liked, likesCount: count)
        }
    }
}

enum LikeCounter {
    @discardableResult
    static func recount(shortID: UUID, on db: any Database) async throws -> Int {
        let count = try await ShortLike.query(on: db).filter(\.$shortID == shortID).count()
        try await Short.query(on: db)
            .filter(\.$id == shortID)
            .set(\.$likesCount, to: count)
            .update()
        return count
    }
}

extension Request {
    func shortDTO(_ short: Short, likedByMe: Bool) throws -> ShortDTO {
        ShortDTO(
            id: try short.requireID(),
            videoUrl: fileURL(short.videoPath) ?? "",
            caption: short.caption,
            likesCount: short.likesCount,
            likedByMe: likedByMe,
            createdAt: short.createdAt,
            author: try authorDTO(short.author)
        )
    }
}
