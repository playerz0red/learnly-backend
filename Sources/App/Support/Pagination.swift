import Fluent
import FluentSQL
import Vapor

struct CursorPage<Item: Content>: Content {
    let items: [Item]
    let nextCursor: String?
}

struct PageRequest {
    let limit: Int
    let cursor: UUID?

    static let maxLimit = 30

    init(_ request: Request, defaultLimit: Int) throws {
        try self.init(
            limit: request.query.get(Int?.self, at: "limit") ?? defaultLimit,
            cursor: request.query.get(String?.self, at: "cursor")
        )
    }

    init(limit rawLimit: Int, cursor rawCursor: String?, limitName: String = "limit") throws {
        guard (1...Self.maxLimit).contains(rawLimit) else {
            throw Abort(.badRequest, reason: "\(limitName) must be between 1 and \(Self.maxLimit).")
        }
        limit = rawLimit
        if let rawCursor, !rawCursor.isEmpty {
            guard let id = UUID(uuidString: rawCursor) else {
                throw Abort(.badRequest, reason: "Invalid cursor.")
            }
            cursor = id
        } else {
            cursor = nil
        }
    }
}

enum SortDirection {
    case ascending
    case descending
}

extension QueryBuilder {
    func paginate(after cursor: UUID?, direction: SortDirection) -> Self {
        let table = Model.schema
        switch direction {
        case .ascending:
            sort(.sql(unsafeRaw: "\"\(table)\".\"created_at\" ASC"))
            sort(.sql(unsafeRaw: "\"\(table)\".\"id\" ASC"))
        case .descending:
            sort(.sql(unsafeRaw: "\"\(table)\".\"created_at\" DESC"))
            sort(.sql(unsafeRaw: "\"\(table)\".\"id\" DESC"))
        }
        guard let cursor else { return self }
        let comparison = direction == .ascending ? ">" : "<"
        return filter(.sql(embed: """
            ("\(unsafeRaw: table)"."created_at", "\(unsafeRaw: table)"."id") \(unsafeRaw: comparison) \
            (SELECT "c"."created_at", "c"."id" FROM "\(unsafeRaw: table)" AS "c" WHERE "c"."id" = \(bind: cursor))
            """))
    }
}

extension Array {
    func page<Out: Content>(limit: Int, id: (Element) -> UUID?, map: (Element) throws -> Out) rethrows -> CursorPage<Out> {
        let hasMore = count > limit
        let slice = Array(prefix(limit))
        let next = hasMore ? slice.last.flatMap(id)?.uuidString : nil
        return CursorPage(items: try slice.map(map), nextCursor: next)
    }
}
