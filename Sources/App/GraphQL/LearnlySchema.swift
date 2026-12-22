import Foundation
import GraphQL
import Graphiti

struct LearnlySchema: API {
    let resolver = GraphQLResolver()
    let schema: Schema<GraphQLResolver, GraphQLContext>

    init() throws {
        schema = try Schema<GraphQLResolver, GraphQLContext> {
            Scalar(UUID.self, as: "ID", parseValue: Self.parseID, parseLiteral: { value, coders in
                try Self.parseID((value as? StringValue).map { .string($0.value) } ?? .null, coders)
            })

            Scalar(Date.self, as: "DateTime", serialize: { value, _ in
                guard let date = value as? Date else {
                    throw GraphQLError(message: "Expected a date.")
                }
                return .string(date.formatted(.iso8601))
            })
            .description("Дата в ISO 8601: 2026-12-22T10:15:00Z")

            Enum(CourseCategory.self) {
                Value(.ios)
                Value(.design)
                Value(.backend)
            }

            Type(ConnectionPageInfo.self, as: "PageInfo") {
                Field("hasNextPage", at: \.hasNextPage)
                Field("endCursor", at: \.endCursor)
                    .description("Передай в after, чтобы получить следующую страницу")
            }

            Type(LessonProgressDTO.self, as: "LessonProgress") {
                Field("positionSec", at: \.positionSec)
                Field("completed", at: \.completed)
                Field("updatedAt", at: \.updatedAt)
            }

            Type(LessonDTO.self, as: "Lesson") {
                Field("id", at: \.id)
                Field("courseId", at: \.courseId)
                Field("title", at: \.title)
                Field("position", at: \.position)
                Field("durationSec", at: \.durationSec)
                Field("hlsUrl", at: \.hlsUrl)
                Field("progress", at: \.progress)
                    .description("Мой прогресс, null — урок ещё не открывали")
            }

            Type(CourseDetailDTO.self, as: "Course") {
                Field("id", at: \.id)
                Field("title", at: \.title)
                Field("description", at: \.description)
                Field("category", at: CourseDetailDTO.categoryValue)
                Field("coverUrl", at: \.coverUrl)
                Field("createdAt", at: \.createdAt)
                Field("lessonsCount", at: \.lessonsCount)
                Field("totalDurationSec", at: \.totalDurationSec)
                Field("lessons", at: \.lessons)
                    .description("Уроки по порядку")
            }

            Type(NodeEdge<CourseDetailDTO>.self, as: "CourseEdge") {
                Field("cursor", at: \.cursor)
                Field("node", at: \.node)
            }

            Type(NodeConnection<CourseDetailDTO>.self, as: "CourseConnection") {
                Field("edges", at: \.edges)
                Field("pageInfo", at: \.pageInfo)
            }

            Type(ContinueWatchingNode.self, as: "ContinueWatching") {
                Field("course", at: \.course)
                Field("lesson", at: \.lesson)
            }

            Type(AuthorDTO.self, as: "Profile") {
                Field("id", at: \.id)
                Field("displayName", at: \.displayName)
                Field("avatarUrl", at: \.avatarUrl)
            }

            Type(MeDTO.self, as: "Me") {
                Field("id", at: \.id)
                Field("email", at: \.email)
                Field("displayName", at: \.displayName)
                Field("avatarUrl", at: \.avatarUrl)
                Field("hasPassword", at: \.hasPassword)
                Field("githubLinked", at: \.githubLinked)
                Field("createdAt", at: \.createdAt)
            }

            Type(ChatMessageDTO.self, as: "ChatMessage") {
                Field("id", at: \.id)
                Field("lessonId", at: \.lessonId)
                Field("text", at: \.text)
                Field("createdAt", at: \.createdAt)
                Field("author", at: \.author)
            }

            Type(NodeEdge<ChatMessageDTO>.self, as: "ChatMessageEdge") {
                Field("cursor", at: \.cursor)
                Field("node", at: \.node)
            }

            Type(NodeConnection<ChatMessageDTO>.self, as: "ChatMessageConnection") {
                Field("edges", at: \.edges)
                Field("pageInfo", at: \.pageInfo)
            }

            Type(ShortDTO.self, as: "Short") {
                Field("id", at: \.id)
                Field("videoUrl", at: \.videoUrl)
                Field("caption", at: \.caption)
                Field("likesCount", at: \.likesCount)
                Field("likedByMe", at: \.likedByMe)
                Field("createdAt", at: \.createdAt)
                Field("author", at: \.author)
            }

            Type(NodeEdge<ShortDTO>.self, as: "ShortEdge") {
                Field("cursor", at: \.cursor)
                Field("node", at: \.node)
            }

            Type(NodeConnection<ShortDTO>.self, as: "ShortConnection") {
                Field("edges", at: \.edges)
                Field("pageInfo", at: \.pageInfo)
            }

            Query {
                Field("courses", at: GraphQLResolver.courses) {
                    Argument("first", at: \.first).defaultValue(20).description("От 1 до 30")
                    Argument("after", at: \.after)
                    Argument("category", at: \.category)
                    Argument("search", at: \.search).description("Часть названия, регистр не важен")
                }
                .description("Каталог курсов")

                Field("course", at: GraphQLResolver.course) {
                    Argument("id", at: \.id)
                }
                .description("Курс с уроками и моим прогрессом, null — такого курса нет")

                Field("continueWatching", at: GraphQLResolver.continueWatching)
                    .description("Начатые уроки, свежие сверху")

                Field("messages", at: GraphQLResolver.messages) {
                    Argument("lessonId", at: \.lessonId)
                    Argument("first", at: \.first).defaultValue(30).description("От 1 до 30")
                    Argument("after", at: \.after)
                }
                .description("История чата урока, новые сверху")

                Field("shorts", at: GraphQLResolver.shorts) {
                    Argument("first", at: \.first).defaultValue(10).description("От 1 до 30")
                    Argument("after", at: \.after)
                }
                .description("Лента шортсов, новые сверху")

                Field("me", at: GraphQLResolver.me)
                    .description("Мой профиль")

                Field("profile", at: GraphQLResolver.profile) {
                    Argument("id", at: \.id)
                }
                .description("Публичный профиль, null — такого пользователя нет")
            }

            Mutation {
                Field("saveProgress", at: GraphQLResolver.saveProgress) {
                    Argument("lessonId", at: \.lessonId)
                    Argument("positionSec", at: \.positionSec)
                    Argument("completed", at: \.completed).defaultValue(false)
                }
                .description("Сохранить прогресс, возвращает обновлённый урок")

                Field("sendMessage", at: GraphQLResolver.sendMessage) {
                    Argument("lessonId", at: \.lessonId)
                    Argument("text", at: \.text).description("От 1 до 1000 символов")
                }
                .description("Отправить сообщение в чат, подписчики WebSocket получат его сразу")

                Field("toggleLike", at: GraphQLResolver.toggleLike) {
                    Argument("shortId", at: \.shortId)
                }
                .description("Поставить или снять лайк, возвращает обновлённый шортс")

                Field("deleteShort", at: GraphQLResolver.deleteShort) {
                    Argument("id", at: \.id)
                }
                .description("Удалить свой шортс, возвращает его id")

                Field("updateProfile", at: GraphQLResolver.updateProfile) {
                    Argument("displayName", at: \.displayName).description("От 1 до 50 символов")
                }
                .description("Изменить имя")

                Field("deleteAccount", at: GraphQLResolver.deleteAccount)
                    .description("Удалить свой аккаунт со всеми данными, необратимо")
            }
        }
    }

    var sdl: String { printSchema(schema: schema.schema) }

    @Sendable
    private static func parseID(_ map: Map, _: Coders) throws -> Map {
        guard case .string(let value) = map, let id = UUID(uuidString: value) else {
            throw GraphQLError(message: "ID must be a UUID string.")
        }
        return .string(id.uuidString)
    }
}
