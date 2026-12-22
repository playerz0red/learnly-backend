import Vapor

struct GraphQLContext: Sendable {
    private let request: Request

    init(request: Request) {
        self.request = request
    }

    func authorizedRequest() throws -> Request {
        guard request.auth.has(AuthenticatedUser.self) else {
            throw Abort(.unauthorized, reason: "Authorization required. Send the header 'Authorization: Bearer <accessToken>'.")
        }
        return request
    }
}

struct NodeEdge<Node: Sendable>: Sendable {
    let cursor: String
    let node: Node
}

struct ConnectionPageInfo: Sendable {
    let hasNextPage: Bool
    let endCursor: String?
}

struct NodeConnection<Node: Sendable>: Sendable {
    let edges: [NodeEdge<Node>]
    let pageInfo: ConnectionPageInfo

    init(nodes: [Node], hasNextPage: Bool, id: (Node) -> UUID) {
        edges = nodes.map { NodeEdge(cursor: id($0).uuidString, node: $0) }
        pageInfo = ConnectionPageInfo(hasNextPage: hasNextPage, endCursor: edges.last?.cursor)
    }
}

struct ContinueWatchingNode: Sendable {
    let course: CourseDetailDTO
    let lesson: LessonDTO
}

struct CoursesArguments: Codable, Sendable {
    let first: Int?
    let after: String?
    let category: CourseCategory?
    let search: String?
}

struct PageArguments: Codable, Sendable {
    let first: Int?
    let after: String?
}

struct MessagesArguments: Codable, Sendable {
    let lessonId: UUID
    let first: Int?
    let after: String?
}

struct IDArguments: Codable, Sendable {
    let id: UUID
}

struct SaveProgressArguments: Codable, Sendable {
    let lessonId: UUID
    let positionSec: Int
    let completed: Bool?
}

struct SendMessageArguments: Codable, Sendable {
    let lessonId: UUID
    let text: String
}

struct ToggleLikeArguments: Codable, Sendable {
    let shortId: UUID
}

struct UpdateProfileArguments: Codable, Sendable {
    let displayName: String
}

extension CourseDetailDTO {
    var lessonsCount: Int { lessons.count }
    var totalDurationSec: Int { lessons.reduce(0) { $0 + $1.durationSec } }
}
