import Fluent
import Vapor

struct ProfileController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let me = routes.grouped("me")
        me.get(use: getMe)
        me.patch(use: updateMe)
        me.on(.PUT, "avatar", body: .collect(maxSize: "3mb"), use: uploadAvatar)
        me.delete("avatar", use: deleteAvatar)
        routes.get("profiles", ":profileID", use: getProfile)
    }

    @Sendable
    func getMe(req: Request) async throws -> MeDTO {
        try await Self.me(req: req)
    }

    static func me(req: Request) async throws -> MeDTO {
        let (user, profile) = try await loadMe(req)
        return try req.meDTO(user: user, profile: profile)
    }

    @Sendable
    func updateMe(req: Request) async throws -> MeDTO {
        try await Self.updateDisplayName(req.content.decode(UpdateProfileRequest.self).displayName, req: req)
    }

    static func updateDisplayName(_ displayName: String, req: Request) async throws -> MeDTO {
        let name = displayName.trimmed
        guard (1...50).contains(name.count) else {
            throw Abort(.badRequest, reason: "displayName must be 1...50 characters.")
        }
        let (user, profile) = try await loadMe(req)
        profile.displayName = name
        try await profile.save(on: req.db)
        return try req.meDTO(user: user, profile: profile)
    }

    @Sendable
    func uploadAvatar(req: Request) async throws -> MeDTO {
        let file = try req.content.decode(AvatarUploadRequest.self).file
        let ext = try validateUpload(file, for: .avatars)
        let (user, profile) = try await Self.loadMe(req)
        let folder = try profile.requireID().uuidString.lowercased()
        let path = "\(Bucket.avatars.rawValue)/\(folder)/avatar-\(SecureToken.generate(bytes: 4)).\(ext)"
        try await req.fileStorage.save(file.data, to: path, on: req)
        if let old = profile.avatarPath { req.fileStorage.delete(old) }
        profile.avatarPath = path
        try await profile.save(on: req.db)
        return try req.meDTO(user: user, profile: profile)
    }

    @Sendable
    func deleteAvatar(req: Request) async throws -> MeDTO {
        let (user, profile) = try await Self.loadMe(req)
        if let old = profile.avatarPath { req.fileStorage.delete(old) }
        profile.avatarPath = nil
        try await profile.save(on: req.db)
        return try req.meDTO(user: user, profile: profile)
    }

    @Sendable
    func getProfile(req: Request) async throws -> AuthorDTO {
        let id = try req.parameters.require("profileID", as: UUID.self)
        guard let profile = try await Self.publicProfile(id: id, req: req) else {
            throw Abort(.notFound, reason: "Profile not found.")
        }
        return profile
    }

    static func publicProfile(id: UUID, req: Request) async throws -> AuthorDTO? {
        try await Profile.find(id, on: req.db).map(req.authorDTO)
    }

    private static func loadMe(_ req: Request) async throws -> (User, Profile) {
        let userID = try req.currentUserID
        guard let user = try await User.find(userID, on: req.db),
              let profile = try await Profile.find(userID, on: req.db)
        else {
            throw Abort(.notFound, reason: "Profile not found.")
        }
        return (user, profile)
    }
}
