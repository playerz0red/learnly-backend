@testable import App
import Fluent
import GraphQL
import XCTVapor

extension AppTests {
    func graphQL(
        _ query: String, variables: [String: Map] = [:], token: String? = nil
    ) async throws -> (status: HTTPStatus, data: Map, errors: [GraphQLError]) {
        let response = try await send(
            .POST, "graphql", headers: token.map(auth) ?? [:],
            json: GraphQLRequest(query: query, variables: variables)
        )
        let result = try JSONDecoder().decode(GraphQLResult.self, from: Data(buffer: response.body))
        return (response.status, result.data ?? .null, result.errors)
    }

    func testGraphQLCourseFlow() async throws {
        let alice = try await login("alice@learnly.test").accessToken
        let bob = try await login("bob@learnly.test").accessToken
        let lessonID = SeedDemoData.IDs.lesson(course: 1, position: 3).uuidString

        let catalog = try await graphQL("""
            query($category: CourseCategory, $first: Int, $after: String) {
              courses(category: $category, first: $first, after: $after) {
                edges { node { id title category lessonsCount } }
                pageInfo { hasNextPage endCursor }
              }
            }
            """, variables: ["category": "ios", "first": 1], token: alice)
        XCTAssertTrue(catalog.errors.isEmpty, "\(catalog.errors)")
        let courseNode = catalog.data["courses"]["edges"][0]["node"]
        XCTAssertEqual(courseNode["title"], "SwiftUI с нуля")
        XCTAssertEqual(courseNode["category"], "ios")
        XCTAssertEqual(courseNode["lessonsCount"], 6)
        XCTAssertEqual(catalog.data["courses"]["pageInfo"]["hasNextPage"], true)

        let nextPage = try await graphQL("""
            query($after: String) {
              courses(category: ios, first: 1, after: $after) { edges { node { title } } pageInfo { hasNextPage } }
            }
            """, variables: ["after": catalog.data["courses"]["pageInfo"]["endCursor"]], token: alice)
        XCTAssertEqual(nextPage.data["courses"]["edges"][0]["node"]["title"], "Конкурентность в Swift")
        XCTAssertEqual(nextPage.data["courses"]["pageInfo"]["hasNextPage"], false)

        for position in [10, 42] {
            let saved = try await graphQL("""
                mutation($id: ID!, $position: Int!) {
                  saveProgress(lessonId: $id, positionSec: $position) { id progress { positionSec completed } }
                }
                """, variables: ["id": .string(lessonID), "position": .int(position)], token: alice)
            XCTAssertEqual(saved.data["saveProgress"]["id"], .string(lessonID))
            XCTAssertEqual(saved.data["saveProgress"]["progress"]["positionSec"], .int(position))
        }
        let rows = try await LessonProgress.query(on: app.db)
            .filter(\.$lesson.$id == SeedDemoData.IDs.lesson(course: 1, position: 3)).count()
        XCTAssertEqual(rows, 1)

        let courseQuery = "query($id: ID!) { course(id: $id) { lessons { position progress { positionSec } } } }"
        let courseID: [String: Map] = ["id": courseNode["id"]]
        let mine = try await graphQL(courseQuery, variables: courseID, token: alice)
        XCTAssertEqual(mine.data["course"]["lessons"].array?.map { $0["position"] }, [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(mine.data["course"]["lessons"][2]["progress"]["positionSec"], 42)
        let others = try await graphQL(courseQuery, variables: courseID, token: bob)
        XCTAssertEqual(others.data["course"]["lessons"].array?.allSatisfy { $0["progress"] == .null }, true)

        let started = try await graphQL(
            "{ continueWatching { course { title } lesson { id progress { positionSec } } } }", token: alice
        )
        XCTAssertEqual(started.data["continueWatching"].array?.count, 4)
        XCTAssertEqual(started.data["continueWatching"][0]["lesson"]["id"], .string(lessonID))
    }

    func testGraphQLChatAndShorts() async throws {
        let bob = try await login("bob@learnly.test").accessToken
        let lessonID: [String: Map] = ["id": .string(SeedDemoData.IDs.lesson(course: 1, position: 1).uuidString)]
        let sent = try await graphQL(
            "mutation($id: ID!) { sendMessage(lessonId: $id, text: \"Привет\") { id author { displayName } } }",
            variables: lessonID, token: bob
        )
        XCTAssertEqual(sent.data["sendMessage"]["author"]["displayName"], "Борис")
        let history = try await graphQL(
            "query($id: ID!) { messages(lessonId: $id, first: 2) { edges { node { id text } } pageInfo { hasNextPage } } }",
            variables: lessonID, token: bob
        )
        XCTAssertEqual(history.data["messages"]["edges"][0]["node"]["id"], sent.data["sendMessage"]["id"])
        XCTAssertEqual(history.data["messages"]["edges"].array?.count, 2)
        XCTAssertEqual(history.data["messages"]["pageInfo"]["hasNextPage"], true)

        let shortID: [String: Map] = ["id": .string(SeedDemoData.IDs.short(3).uuidString)]
        for (liked, count) in [(true, 1), (false, 0)] {
            let toggled = try await graphQL(
                "mutation($id: ID!) { toggleLike(shortId: $id) { likedByMe likesCount } }", variables: shortID, token: bob
            )
            XCTAssertEqual(toggled.data["toggleLike"]["likedByMe"], .bool(liked))
            XCTAssertEqual(toggled.data["toggleLike"]["likesCount"], .int(count))
        }
        let feed = try await graphQL("{ shorts { edges { node { id } } pageInfo { hasNextPage } } }", token: bob)
        XCTAssertEqual(feed.data["shorts"]["edges"].array?.count, 10)

        let foreign = try await graphQL("mutation($id: ID!) { deleteShort(id: $id) }", variables: shortID, token: bob)
        XCTAssertEqual(foreign.errors.first?.extensions["code"], "FORBIDDEN")
        let stillThere = try await Short.find(SeedDemoData.IDs.short(3), on: app.db)
        XCTAssertNotNil(stillThere)
    }

    func testGraphQLProfileAndDeleteAccount() async throws {
        let session = try await login("bob@learnly.test")
        let renamed = try await graphQL(
            "mutation { updateProfile(displayName: \"Боря\") { displayName email avatarUrl } }", token: session.accessToken
        )
        XCTAssertEqual(renamed.data["updateProfile"]["displayName"], "Боря")
        XCTAssertEqual(renamed.data["updateProfile"]["avatarUrl"], .null)
        let profile = try await graphQL(
            "query($id: ID!) { profile(id: $id) { displayName } }",
            variables: ["id": .string(session.user.id.uuidString)], token: session.accessToken
        )
        XCTAssertEqual(profile.data["profile"]["displayName"], "Боря")

        let deleted = try await graphQL("mutation { deleteAccount }", token: session.accessToken)
        XCTAssertEqual(deleted.data["deleteAccount"], true)
        let after = try await graphQL("{ me { id } }", token: session.accessToken)
        XCTAssertEqual(after.status, .unauthorized)
    }

    func testGraphQLEveryRootFieldRequiresToken() async throws {
        let id = "\"\(SeedDemoData.IDs.short(1).uuidString)\""
        let queries = [
            "{ courses { pageInfo { hasNextPage } } }",
            "{ course(id: \(id)) { id } }",
            "{ continueWatching { lesson { id } } }",
            "{ messages(lessonId: \(id)) { pageInfo { hasNextPage } } }",
            "{ shorts { pageInfo { hasNextPage } } }",
            "{ me { id } }",
            "{ profile(id: \(id)) { id } }",
            "mutation { saveProgress(lessonId: \(id), positionSec: 1) { id } }",
            "mutation { sendMessage(lessonId: \(id), text: \"x\") { id } }",
            "mutation { toggleLike(shortId: \(id)) { id } }",
            "mutation { deleteShort(id: \(id)) }",
            "mutation { updateProfile(displayName: \"x\") { id } }",
            "mutation { deleteAccount }",
        ]
        for query in queries {
            let result = try await graphQL(query)
            XCTAssertEqual(result.status, .unauthorized, query)
            XCTAssertEqual(result.errors.first?.extensions["code"], "UNAUTHENTICATED", query)
        }

        let schema = try await graphQL("{ __schema { queryType { fields { name } } mutationType { fields { name } } } }")
        XCTAssertEqual(schema.status, .ok)
        let fields = ["queryType", "mutationType"].compactMap { schema.data["__schema"][$0]["fields"].array?.count }
        XCTAssertEqual(fields.reduce(0, +), queries.count)

        let badToken = try await graphQL("{ me { id } }", token: "nope")
        XCTAssertEqual(badToken.status, .unauthorized)
        XCTAssertEqual(badToken.errors.first?.extensions["code"], "UNAUTHENTICATED")
    }

    func testGraphQLErrorsAndSchemaFile() async throws {
        let token = try await login("alice@learnly.test").accessToken
        let missing = seedUUID(999_999).uuidString
        let cases: [(String, String)] = [
            ("{ courses(first: 31) { pageInfo { hasNextPage } } }", "BAD_REQUEST"),
            ("{ courses(after: \"nope\") { pageInfo { hasNextPage } } }", "BAD_REQUEST"),
            ("{ course(id: \"nope\") { id } }", "BAD_REQUEST"),
            ("{ me { nope } }", "BAD_REQUEST"),
            ("{ me {", "BAD_REQUEST"),
            ("mutation { updateProfile(displayName: \"  \") { id } }", "BAD_REQUEST"),
            ("mutation { saveProgress(lessonId: \"\(missing)\", positionSec: 1) { id } }", "NOT_FOUND"),
            ("mutation { sendMessage(lessonId: \"\(missing)\", text: \"x\") { id } }", "NOT_FOUND"),
        ]
        for (query, code) in cases {
            let result = try await graphQL(query, token: token)
            XCTAssertEqual(result.status, .ok, query)
            XCTAssertEqual(result.errors.first?.extensions["code"], .string(code), query)
        }
        let unknown = try await graphQL("{ course(id: \"\(missing)\") { id } }", token: token)
        XCTAssertEqual(unknown.data["course"], .null)
        XCTAssertTrue(unknown.errors.isEmpty)

        let garbage = try await send(.POST, "graphql", json: ["foo": "bar"])
        XCTAssertEqual(garbage.status, .badRequest)

        let sdl = try await send(.GET, "schema.graphql")
        XCTAssertEqual(sdl.status, .ok)
        XCTAssertNoThrow(try buildSchema(source: sdl.body.string))
    }
}
