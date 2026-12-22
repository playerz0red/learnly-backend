import Fluent
import Vapor

struct ChatController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let lesson = routes.grouped("lessons", ":lessonID")
        lesson.get("messages", use: history)
        lesson.post("messages", use: send)
        lesson.webSocket("chat", onUpgrade: connect)
    }

    @Sendable
    func history(req: Request) async throws -> CursorPage<ChatMessageDTO> {
        try await Self.history(
            lessonID: req.parameters.require("lessonID", as: UUID.self),
            page: PageRequest(req, defaultLimit: 30),
            req: req
        )
    }

    static func history(lessonID: UUID, page: PageRequest, req: Request) async throws -> CursorPage<ChatMessageDTO> {
        try await requireLesson(lessonID, on: req.db)
        let messages = try await ChatMessage.query(on: req.db)
            .filter(\.$lessonID == lessonID)
            .with(\.$author)
            .paginate(after: page.cursor, direction: .descending)
            .limit(page.limit + 1)
            .all()
        return try messages.page(limit: page.limit, id: \.id) { try req.chatMessageDTO($0) }
    }

    @Sendable
    func send(req: Request) async throws -> Response {
        let lessonID = try req.parameters.require("lessonID", as: UUID.self)
        let text = try req.content.decode(SendMessageRequest.self).text
        let message = try await Self.createMessage(lessonID: lessonID, userID: try req.currentUserID, text: text, req: req)
        return try await message.encodeResponse(status: .created, for: req)
    }

    @Sendable
    func connect(req: Request, socket: WebSocket) async {
        guard let userID = try? req.currentUserID,
              let lessonID = try? req.parameters.require("lessonID", as: UUID.self),
              (try? await Self.requireLesson(lessonID, on: req.db)) != nil
        else {
            try? await socket.send(ChatEvent.error("Lesson not found or not authorized.").json)
            try? await socket.close(code: .policyViolation)
            return
        }

        let hub = req.application.chatHub
        let connectionID = await hub.join(lessonID: lessonID, socket: socket)
        socket.pingInterval = .seconds(25)
        try? await socket.send(ChatEvent.connected(lessonID: lessonID).json)

        socket.onText { socket, text async in
            guard let data = text.data(using: .utf8),
                  let command = try? JSONDecoder().decode(ChatCommand.self, from: data),
                  command.type == "message.send", let body = command.text
            else {
                try? await socket.send(ChatEvent.error("Unknown command. Send {\"type\":\"message.send\",\"text\":\"...\"}.").json)
                return
            }
            do {
                _ = try await Self.createMessage(lessonID: lessonID, userID: userID, text: body, req: req)
            } catch {
                let reason: String
                if let abort = error as? any AbortError {
                    reason = abort.reason
                } else {
                    req.logger.report(error: error)
                    reason = req.application.environment.isRelease
                        ? "Failed to send message."
                        : "Failed to send message: \(String(reflecting: error))"
                }
                try? await socket.send(ChatEvent.error(reason).json)
            }
        }
        socket.onClose.whenComplete { _ in
            Task { await hub.leave(lessonID: lessonID, connectionID: connectionID) }
        }
    }

    static func createMessage(lessonID: UUID, userID: UUID, text rawText: String, req: Request) async throws -> ChatMessageDTO {
        let text = rawText.trimmed
        guard (1...1000).contains(text.count) else {
            throw Abort(.badRequest, reason: "text must be 1...1000 characters.")
        }
        try await requireLesson(lessonID, on: req.db)
        let message = ChatMessage(lessonID: lessonID, userID: userID, text: text)
        try await message.create(on: req.db)
        try await message.$author.load(on: req.db)
        let dto = try req.chatMessageDTO(message)
        await req.application.chatHub.broadcast(lessonID: lessonID, text: ChatEvent.messageCreated(dto).json)
        return dto
    }

    static func requireLesson(_ lessonID: UUID, on db: any Database) async throws {
        guard try await Lesson.find(lessonID, on: db) != nil else {
            throw Abort(.notFound, reason: "Lesson not found.")
        }
    }
}

struct ChatCommand: Codable {
    let type: String
    let text: String?
}

enum ChatEvent {
    case connected(lessonID: UUID)
    case messageCreated(ChatMessageDTO)
    case error(String)

    private struct Envelope: Encodable {
        let type: String
        var lessonId: UUID?
        var message: ChatMessageDTO?
        var reason: String?
    }

    var json: String {
        let envelope: Envelope
        switch self {
        case .connected(let lessonID):
            envelope = Envelope(type: "connected", lessonId: lessonID)
        case .messageCreated(let message):
            envelope = Envelope(type: "message.created", lessonId: message.lessonId, message: message)
        case .error(let reason):
            envelope = Envelope(type: "error", reason: reason)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(envelope)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}
