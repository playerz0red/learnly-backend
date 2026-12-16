@testable import App
import Fluent
import XCTVapor

final class AppTests: XCTestCase {
    var app: Application!
    var storagePath: String!

    override func setUp() async throws {
        app = try await Application.make(.testing)
        var config = AppConfig.load(for: .testing)
        storagePath = NSTemporaryDirectory() + "learnly-tests-" + UUID().uuidString
        config.storagePath = storagePath
        config.demoMediaPath = Self.packageRoot + "/Seed/media"
        try await configure(app, config: config)
    }

    override func tearDown() async throws {
        try await app.asyncShutdown()
        app = nil
        try? FileManager.default.removeItem(atPath: storagePath)
    }

    static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path

    func send(
        _ method: HTTPMethod, _ path: String, headers: HTTPHeaders = [:], body: ByteBuffer? = nil, json: (any Encodable)? = nil
    ) async throws -> XCTHTTPResponse {
        var headers = headers
        var body = body
        if let json {
            body = ByteBuffer(data: try JSONEncoder().encode(json))
            headers.contentType = .json
        }
        return try await app.sendRequest(method, path, headers: headers, body: body, beforeRequest: { (_: inout XCTHTTPRequest) async throws in })
    }

    func decode<T: Decodable>(_ type: T.Type, _ response: XCTHTTPResponse) throws -> T {
        XCTAssertLessThan(response.status.code, 300, response.body.string)
        return try response.content.decode(type)
    }

    func login(_ email: String, password: String = "learnly123") async throws -> SessionDTO {
        let response = try await send(.POST, "api/v1/auth/login", json: LoginRequest(email: email, password: password))
        XCTAssertEqual(response.status, .ok, response.body.string)
        return try response.content.decode(SessionDTO.self)
    }

    func auth(_ token: String) -> HTTPHeaders {
        var headers = HTTPHeaders()
        headers.bearerAuthorization = .init(token: token)
        return headers
    }

    func testLoginAndRefresh() async throws {
        let session = try await login("alice@learnly.test")
        XCTAssertFalse(session.accessToken.isEmpty)
        XCTAssertEqual(session.user.displayName, "Алиса")

        let refreshed = try await send(.POST, "api/v1/auth/refresh", json: RefreshRequest(refreshToken: session.refreshToken))
        XCTAssertEqual(refreshed.status, .ok)
        XCTAssertNotEqual(try refreshed.content.decode(SessionDTO.self).refreshToken, session.refreshToken)

        let reused = try await send(.POST, "api/v1/auth/refresh", json: RefreshRequest(refreshToken: session.refreshToken))
        XCTAssertEqual(reused.status, .unauthorized)
    }

    func testDemoMediaIsRestoredWhenStorageIsWiped() async throws {
        try FileManager.default.removeItem(atPath: storagePath)
        let seed = SeedDemoData(
            demoPassword: "unused", bcryptCost: 4,
            mediaPath: Self.packageRoot + "/Seed/media", storage: app.fileStorage
        )
        seed.restoreMissingMedia(logger: app.logger)
        for file in SeedDemoData.mediaFiles {
            XCTAssertTrue(app.fileStorage.exists(file.destination), file.destination)
        }
        XCTAssertEqual(SeedDemoData.mediaFiles.count, 18)
    }

    func testOpenAPISpecIsServedAsUTF8Text() async throws {
        let response = try await send(.GET, "openapi.yaml")
        XCTAssertEqual(response.status, .ok)
        XCTAssertEqual(response.headers.first(name: .contentType), "text/plain; charset=utf-8")
        XCTAssertTrue(response.body.string.contains("Learnly API"))
    }

    func testWrongPassword() async throws {
        let response = try await send(.POST, "api/v1/auth/login", json: LoginRequest(email: "alice@learnly.test", password: "wrong-password"))
        XCTAssertEqual(response.status, .unauthorized)
    }

    func testSignUpCreatesProfileAndRejectsDuplicates() async throws {
        let response = try await send(.POST, "api/v1/auth/signup", json: ["email": "New.User@Example.com", "password": "password123"])
        XCTAssertEqual(response.status, .created, response.body.string)
        let session = try response.content.decode(SessionDTO.self)
        XCTAssertEqual(session.user.email, "new.user@example.com")
        XCTAssertEqual(session.user.displayName, "new.user")

        let duplicate = try await send(.POST, "api/v1/auth/signup", json: ["email": "new.user@example.com", "password": "password123"])
        XCTAssertEqual(duplicate.status, .conflict)
    }

    func testAnonymousRequestsAreRejected() async throws {
        for path in ["api/v1/courses", "api/v1/shorts", "api/v1/me", "api/v1/me/progress"] {
            let response = try await send(.GET, path)
            XCTAssertEqual(response.status, .unauthorized, path)
        }
    }

    func testPasswordReset() async throws {
        let mailer = CapturingMailer()
        app.mailer = mailer
        let forgot = try await send(.POST, "api/v1/auth/password/forgot", json: ["email": "bob@learnly.test"])
        XCTAssertEqual(forgot.status, .accepted)
        let mail = try XCTUnwrap(mailer.sent.first)
        XCTAssertTrue(mail.text.contains("http://localhost:8080/reset-password?token="), mail.text)
        XCTAssertNotNil(mail.html)
        let token = try XCTUnwrap(mail.text.components(separatedBy: "?token=").last?.components(separatedBy: "\n").first)

        let page = try await send(.GET, "reset-password?token=\(token)")
        XCTAssertEqual(page.status, .ok)
        XCTAssertEqual(page.headers.first(name: .contentType), "text/html; charset=utf-8")
        XCTAssertTrue(page.body.string.contains("learnly://reset-password?token=\(token)"))

        let reset = try await send(.POST, "api/v1/auth/password/reset", json: ["token": token, "newPassword": "brand-new-pass"])
        XCTAssertEqual(reset.status, .ok, reset.body.string)
        _ = try await login("bob@learnly.test", password: "brand-new-pass")
    }

    func testResetPageRejectsBadToken() async throws {
        let page = try await send(.GET, "reset-password?token=%3Cscript%3Ealert(1)%3C%2Fscript%3E")
        XCTAssertEqual(page.status, .badRequest)
        XCTAssertFalse(page.body.string.contains("<script>"))
        let missing = try await send(.GET, "reset-password")
        XCTAssertEqual(missing.status, .badRequest)
    }

    func testCatalogPaginationFilterAndSearch() async throws {
        let token = try await login("alice@learnly.test").accessToken
        let first = try decode(CursorPage<CourseSummaryDTO>.self, try await send(.GET, "api/v1/courses?limit=4", headers: auth(token)))
        XCTAssertEqual(first.items.count, 4)
        let cursor = try XCTUnwrap(first.nextCursor)
        let second = try decode(CursorPage<CourseSummaryDTO>.self, try await send(.GET, "api/v1/courses?limit=4&cursor=\(cursor)", headers: auth(token)))
        XCTAssertEqual(second.items.count, 2)
        XCTAssertNil(second.nextCursor)
        XCTAssertTrue(Set(first.items.map(\.id)).isDisjoint(with: second.items.map(\.id)))

        let ios = try decode(CursorPage<CourseSummaryDTO>.self, try await send(.GET, "api/v1/courses?category=ios", headers: auth(token)))
        XCTAssertEqual(ios.items.map(\.category), ["ios", "ios"])

        let search = try decode(CursorPage<CourseSummaryDTO>.self, try await send(.GET, "api/v1/courses?search=VAPOR", headers: auth(token)))
        XCTAssertEqual(search.items.map(\.title), ["Vapor и серверный Swift"])

        let tooBig = try await send(.GET, "api/v1/courses?limit=31", headers: auth(token))
        XCTAssertEqual(tooBig.status, .badRequest)
    }

    func testSaveProgressUpdatesSameRowAndIsPrivate() async throws {
        let alice = try await login("alice@learnly.test").accessToken
        let bob = try await login("bob@learnly.test").accessToken
        let lessonID = SeedDemoData.IDs.lesson(course: 2, position: 1)

        for position in [10, 42] {
            let response = try await send(.PUT, "api/v1/lessons/\(lessonID)/progress", headers: auth(alice), json: SaveProgressRequest(positionSec: position, completed: false))
            XCTAssertEqual(response.status, .ok)
        }
        let rows = try await LessonProgress.query(on: app.db).filter(\.$lesson.$id == lessonID).all()
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.positionSec, 42)

        let course = try decode(CourseDetailDTO.self, try await send(.GET, "api/v1/courses/\(SeedDemoData.IDs.course(2))", headers: auth(bob)))
        XCTAssertTrue(course.lessons.allSatisfy { $0.progress == nil })
    }

    func testChatMessageIsSentAsCurrentUser() async throws {
        let bob = try await login("bob@learnly.test")
        let lessonID = SeedDemoData.IDs.lesson(course: 1, position: 1)
        let response = try await send(.POST, "api/v1/lessons/\(lessonID)/messages", headers: auth(bob.accessToken), json: SendMessageRequest(text: "Привет"))
        XCTAssertEqual(response.status, .created)
        XCTAssertEqual(try response.content.decode(ChatMessageDTO.self).author.id, bob.user.id)

        let tooLong = try await send(.POST, "api/v1/lessons/\(lessonID)/messages", headers: auth(bob.accessToken), json: SendMessageRequest(text: String(repeating: "a", count: 1001)))
        XCTAssertEqual(tooLong.status, .badRequest)

        let history = try decode(CursorPage<ChatMessageDTO>.self, try await send(.GET, "api/v1/lessons/\(lessonID)/messages?limit=2", headers: auth(bob.accessToken)))
        XCTAssertEqual(history.items.first?.text, "Привет")
        XCTAssertNotNil(history.nextCursor)
    }

    func testRealtimeDeliversOnlyToSubscribersOfTheLesson() async throws {
        let port = 18_000 + Int.random(in: 0..<1000)
        app.http.server.configuration.port = port
        try await app.server.start(address: .hostname("127.0.0.1", port: port))
        do {
            try await realtimeScenario(port: port)
        } catch {
            await app.server.shutdown()
            throw error
        }
        await app.server.shutdown()
    }

    private func realtimeScenario(port: Int) async throws {
        let token = try await login("alice@learnly.test").accessToken
        let lessonA = SeedDemoData.IDs.lesson(course: 1, position: 1)
        let lessonB = SeedDemoData.IDs.lesson(course: 1, position: 2)
        let inboxA = Inbox()
        let inboxB = Inbox()

        func subscribe(_ lesson: UUID, _ inbox: Inbox) async throws -> WebSocket {
            let socketBox = Inbox.SocketBox()
            try await WebSocket.connect(
                to: "ws://127.0.0.1:\(port)/api/v1/lessons/\(lesson)/chat?access_token=\(token)",
                on: app.eventLoopGroup
            ) { socket in
                socketBox.socket = socket
                socket.onText { _, text in inbox.append(text) }
            }.get()
            try await waitUntil { socketBox.socket != nil }
            return try XCTUnwrap(socketBox.socket)
        }
        let socketA = try await subscribe(lessonA, inboxA)
        let socketB = try await subscribe(lessonB, inboxB)
        try await waitUntil { inboxA.count >= 1 && inboxB.count >= 1 }

        let response = try await send(.POST, "api/v1/lessons/\(lessonA)/messages", headers: auth(token), json: SendMessageRequest(text: "Только для урока A"))
        XCTAssertEqual(response.status, .created)
        try await socketA.send(#"{"type":"message.send","text":"Из сокета"}"#)

        try await waitUntil { inboxA.count >= 3 }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(inboxA.messages.contains { $0.contains("Только для урока A") })
        XCTAssertTrue(inboxA.messages.contains { $0.contains("Из сокета") })
        XCTAssertFalse(inboxB.messages.contains { $0.contains("message.created") })

        try await socketA.close()
        try await socketB.close()
    }

    func testToggleLike() async throws {
        let bob = try await login("bob@learnly.test").accessToken
        let shortID = SeedDemoData.IDs.short(3)
        let liked = try decode(LikeResultDTO.self, try await send(.POST, "api/v1/shorts/\(shortID)/like", headers: auth(bob)))
        XCTAssertEqual(liked.liked, true)
        XCTAssertEqual(liked.likesCount, 1)
        let unliked = try decode(LikeResultDTO.self, try await send(.POST, "api/v1/shorts/\(shortID)/like", headers: auth(bob)))
        XCTAssertEqual(unliked.liked, false)
        XCTAssertEqual(unliked.likesCount, 0)
    }

    func testFeedShowsOnlyOwnLike() async throws {
        let alice = try await login("alice@learnly.test").accessToken
        let feed = try decode(CursorPage<ShortDTO>.self, try await send(.GET, "api/v1/shorts?limit=30", headers: auth(alice)))
        XCTAssertEqual(feed.items.count, 12)
        let liked = Set(feed.items.filter(\.likedByMe).map(\.id))
        XCTAssertEqual(liked, [SeedDemoData.IDs.short(1), SeedDemoData.IDs.short(2)])
        XCTAssertEqual(feed.items.first { $0.id == SeedDemoData.IDs.short(1) }?.likesCount, 2)
    }

    func testUploadShortValidatesTypeAndOwnership() async throws {
        let bob = try await login("bob@learnly.test").accessToken
        let alice = try await login("alice@learnly.test").accessToken
        let video = try Data(contentsOf: URL(fileURLWithPath: Self.packageRoot + "/Seed/media/shorts/short-01.mp4"))

        let created = try await upload(token: bob, fileName: "clip.mp4", contentType: "video/mp4", data: video)
        XCTAssertEqual(created.status, .created, created.body.string)
        let short = try created.content.decode(ShortDTO.self)
        XCTAssertTrue(short.videoUrl.contains("/files/shorts/\(short.author.id.uuidString.lowercased())/"))

        let wrongType = try await upload(token: bob, fileName: "note.txt", contentType: "text/plain", data: Data("hi".utf8))
        XCTAssertEqual(wrongType.status, .unsupportedMediaType)

        let foreignDelete = try await send(.DELETE, "api/v1/shorts/\(short.id)", headers: auth(alice))
        XCTAssertEqual(foreignDelete.status, .forbidden)
        let ownDelete = try await send(.DELETE, "api/v1/shorts/\(short.id)", headers: auth(bob))
        XCTAssertEqual(ownDelete.status, .noContent)
    }

    func testVideoIsServedWithRangeSupport() async throws {
        let response = try await send(
            .GET,
            "files/shorts/\(SeedDemoData.IDs.studio.uuidString.lowercased())/short-01.mp4",
            headers: ["Range": "bytes=0-99"]
        )
        XCTAssertEqual(response.status, .partialContent)
        XCTAssertEqual(response.body.readableBytes, 100)
        XCTAssertEqual(response.headers.contentType?.subType, "mp4")

        let traversal = try await send(.GET, "files/shorts/../../Package.swift")
        XCTAssertTrue([.forbidden, .notFound].contains(traversal.status), "\(traversal.status)")
    }

    func testDeleteAccountRemovesEverything() async throws {
        let session = try await login("alice@learnly.test")
        let userID = session.user.id
        let video = try Data(contentsOf: URL(fileURLWithPath: Self.packageRoot + "/Seed/media/shorts/short-02.mp4"))
        let uploaded = try await upload(token: session.accessToken, fileName: "a.mp4", contentType: "video/mp4", data: video)
        XCTAssertEqual(uploaded.status, .created)

        let response = try await send(.DELETE, "api/v1/auth/account", headers: auth(session.accessToken))
        XCTAssertEqual(response.status, .noContent)

        let db = app.db
        let userCount = try await User.query(on: db).filter(\.$id == userID).count()
        let profileCount = try await Profile.query(on: db).filter(\.$id == userID).count()
        let progressCount = try await LessonProgress.query(on: db).filter(\.$userID == userID).count()
        let messageCount = try await ChatMessage.query(on: db).filter(\.$author.$id == userID).count()
        let shortCount = try await Short.query(on: db).filter(\.$author.$id == userID).count()
        let likeCount = try await ShortLike.query(on: db).filter(\.$userID == userID).count()
        XCTAssertEqual([userCount, profileCount, progressCount, messageCount, shortCount, likeCount], [0, 0, 0, 0, 0, 0])

        let short1 = try await Short.find(SeedDemoData.IDs.short(1), on: db)
        XCTAssertEqual(short1?.likesCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: storagePath + "/shorts/" + userID.uuidString.lowercased()))

        let afterDelete = try await send(.GET, "api/v1/me", headers: auth(session.accessToken))
        XCTAssertEqual(afterDelete.status, .unauthorized)
    }

    func upload(token: String, fileName: String, contentType: String, data: Data) async throws -> XCTHTTPResponse {
        let boundary = "LearnlyBoundary\(UUID().uuidString)"
        var body = ByteBuffer()
        body.writeString("--\(boundary)\r\nContent-Disposition: form-data; name=\"video\"; filename=\"\(fileName)\"\r\nContent-Type: \(contentType)\r\n\r\n")
        body.writeBytes(data)
        body.writeString("\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"caption\"\r\n\r\nТест\r\n--\(boundary)--\r\n")
        var headers = auth(token)
        headers.replaceOrAdd(name: .contentType, value: "multipart/form-data; boundary=\(boundary)")
        return try await send(.POST, "api/v1/shorts", headers: headers, body: body)
    }

    func waitUntil(timeout: Duration = .seconds(5), _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            if ContinuousClock.now > deadline {
                XCTFail("Timed out waiting for condition")
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}

final class CapturingMailer: Mailer, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Mail] = []
    var sent: [Mail] { lock.withLock { storage } }

    func send(_ mail: Mail, client: any Client, logger: Logger) async throws {
        lock.withLock { storage.append(mail) }
    }
}

final class Inbox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []
    var messages: [String] { lock.withLock { storage } }
    var count: Int { lock.withLock { storage.count } }
    func append(_ text: String) { lock.withLock { storage.append(text) } }

    final class SocketBox: @unchecked Sendable {
        var socket: WebSocket?
    }
}
