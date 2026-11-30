import Vapor

enum Bucket: String, CaseIterable, Sendable {
    case covers
    case avatars
    case shorts

    var maxFileSize: Int {
        switch self {
        case .covers, .avatars: return 2 * 1024 * 1024
        case .shorts: return 50 * 1024 * 1024
        }
    }

    var allowedTypes: [String: String] {
        switch self {
        case .covers, .avatars: return ["image/jpeg": "jpg", "image/png": "png"]
        case .shorts: return ["video/mp4": "mp4", "video/quicktime": "mov"]
        }
    }
}

struct FileStorage: Sendable {
    let root: String

    func prepareBuckets() throws {
        for bucket in Bucket.allCases {
            try FileManager.default.createDirectory(
                atPath: absolutePath(bucket.rawValue), withIntermediateDirectories: true
            )
        }
    }

    func absolutePath(_ relativePath: String) -> String {
        let base = root.hasPrefix("/") ? root : FileManager.default.currentDirectoryPath + "/" + root
        return base + "/" + relativePath
    }

    func exists(_ relativePath: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: absolutePath(relativePath), isDirectory: &isDirectory)
            && !isDirectory.boolValue
    }

    func save(_ data: ByteBuffer, to relativePath: String, on request: Request) async throws {
        let path = absolutePath(relativePath)
        try FileManager.default.createDirectory(atPath: Self.parentDirectory(of: path), withIntermediateDirectories: true)
        try await request.fileio.writeFile(data, at: path)
    }

    func copyFile(from sourcePath: String, to relativePath: String) throws {
        let destination = absolutePath(relativePath)
        let fileManager = FileManager.default
        try fileManager.createDirectory(atPath: Self.parentDirectory(of: destination), withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: destination) {
            try fileManager.removeItem(atPath: destination)
        }
        try fileManager.copyItem(atPath: sourcePath, toPath: destination)
    }

    static func parentDirectory(of path: String) -> String {
        URL(fileURLWithPath: path).deletingLastPathComponent().path
    }

    func delete(_ relativePath: String) {
        try? FileManager.default.removeItem(atPath: absolutePath(relativePath))
    }

    func deleteUserFiles(userID: UUID) {
        let folder = userID.uuidString.lowercased()
        delete("\(Bucket.avatars.rawValue)/\(folder)")
        delete("\(Bucket.shorts.rawValue)/\(folder)")
    }
}

func validateUpload(_ file: File, for bucket: Bucket) throws -> String {
    guard file.data.readableBytes > 0 else {
        throw Abort(.badRequest, reason: "File is empty.")
    }
    guard file.data.readableBytes <= bucket.maxFileSize else {
        throw Abort(.payloadTooLarge, reason: "File is too large. Max size for '\(bucket.rawValue)' is \(bucket.maxFileSize / 1024 / 1024) MB.")
    }
    var mime = file.contentType.map { "\($0.type)/\($0.subType)".lowercased() }
    if mime == nil || mime == "application/octet-stream" {
        mime = file.extension.flatMap { HTTPMediaType.fileExtension($0) }.map { "\($0.type)/\($0.subType)" }
    }
    guard let type = mime, let ext = bucket.allowedTypes[type] else {
        let allowed = bucket.allowedTypes.keys.sorted().joined(separator: ", ")
        throw Abort(.unsupportedMediaType, reason: "Unsupported file type. Allowed: \(allowed).")
    }
    return ext
}

extension Application {
    private struct FileStorageKey: StorageKey { typealias Value = FileStorage }

    var fileStorage: FileStorage {
        get { storage[FileStorageKey.self]! }
        set { storage[FileStorageKey.self] = newValue }
    }
}

extension Request {
    var fileStorage: FileStorage { application.fileStorage }

    var baseURL: String {
        if let configured = appConfig.publicBaseURL { return configured }
        let host = headers.first(name: .host) ?? "localhost:8080"
        let scheme = headers.first(name: "X-Forwarded-Proto") ?? "http"
        return "\(scheme)://\(host)"
    }

    func fileURL(_ relativePath: String?) -> String? {
        guard let relativePath, !relativePath.isEmpty else { return nil }
        if relativePath.hasPrefix("http://") || relativePath.hasPrefix("https://") { return relativePath }
        return "\(baseURL)/files/\(relativePath)"
    }
}
