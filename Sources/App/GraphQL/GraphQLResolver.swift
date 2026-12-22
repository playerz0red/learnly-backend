import Fluent
import Graphiti
import Vapor

struct GraphQLResolver: Sendable {
    func courses(
        context: GraphQLContext, arguments: CoursesArguments
    ) async throws -> NodeConnection<CourseDetailDTO> {
        let req = try context.authorizedRequest()
        let page = try PageRequest(limit: arguments.first ?? 20, cursor: arguments.after, limitName: "first")
        let courses = try await CourseController.findCourses(
            page: page, category: arguments.category?.rawValue, search: arguments.search, on: req.db
        )
        return NodeConnection(
            nodes: try await CourseController.courseDetails(Array(courses.prefix(page.limit)), req: req),
            hasNextPage: courses.count > page.limit,
            id: \.id
        )
    }

    func course(context: GraphQLContext, arguments: IDArguments) async throws -> CourseDetailDTO? {
        try await CourseController.courseDetail(id: arguments.id, req: context.authorizedRequest())
    }

    func continueWatching(context: GraphQLContext, arguments _: NoArguments) async throws -> [ContinueWatchingNode] {
        let req = try context.authorizedRequest()
        let started = try await CourseController.startedLessons(req: req)
        let courses = try await Course.query(on: req.db)
            .filter(\.$id ~~ Set(started.map(\.courseId)))
            .with(\.$lessons)
            .all()
        let details = try await CourseController.courseDetails(courses, req: req)
        return started.compactMap { item in
            guard let course = details.first(where: { $0.id == item.courseId }),
                  let lesson = course.lessons.first(where: { $0.id == item.lessonId })
            else { return nil }
            return ContinueWatchingNode(course: course, lesson: lesson)
        }
    }

    func messages(
        context: GraphQLContext, arguments: MessagesArguments
    ) async throws -> NodeConnection<ChatMessageDTO> {
        let req = try context.authorizedRequest()
        let page = try PageRequest(limit: arguments.first ?? 30, cursor: arguments.after, limitName: "first")
        let messages = try await ChatController.history(lessonID: arguments.lessonId, page: page, req: req)
        return NodeConnection(nodes: messages.items, hasNextPage: messages.nextCursor != nil, id: \.id)
    }

    func shorts(context: GraphQLContext, arguments: PageArguments) async throws -> NodeConnection<ShortDTO> {
        let req = try context.authorizedRequest()
        let page = try PageRequest(limit: arguments.first ?? 10, cursor: arguments.after, limitName: "first")
        let shorts = try await ShortsController.feed(page: page, req: req)
        return NodeConnection(nodes: shorts.items, hasNextPage: shorts.nextCursor != nil, id: \.id)
    }

    func me(context: GraphQLContext, arguments _: NoArguments) async throws -> MeDTO {
        try await ProfileController.me(req: context.authorizedRequest())
    }

    func profile(context: GraphQLContext, arguments: IDArguments) async throws -> AuthorDTO? {
        try await ProfileController.publicProfile(id: arguments.id, req: context.authorizedRequest())
    }

    func saveProgress(context: GraphQLContext, arguments: SaveProgressArguments) async throws -> LessonDTO {
        let req = try context.authorizedRequest()
        let progress = try await CourseController.saveProgress(
            lessonID: arguments.lessonId,
            positionSec: arguments.positionSec,
            completed: arguments.completed ?? false,
            req: req
        )
        guard let lesson = try await Lesson.find(arguments.lessonId, on: req.db) else {
            throw Abort(.notFound, reason: "Lesson not found.")
        }
        return try CourseController.lessonDTO(lesson, progress: progress)
    }

    func sendMessage(context: GraphQLContext, arguments: SendMessageArguments) async throws -> ChatMessageDTO {
        let req = try context.authorizedRequest()
        return try await ChatController.createMessage(
            lessonID: arguments.lessonId, userID: req.currentUserID, text: arguments.text, req: req
        )
    }

    func toggleLike(context: GraphQLContext, arguments: ToggleLikeArguments) async throws -> ShortDTO {
        let req = try context.authorizedRequest()
        let result = try await ShortsController.toggleLike(shortID: arguments.shortId, req: req)
        let short = try await Short.query(on: req.db)
            .filter(\.$id == arguments.shortId)
            .with(\.$author)
            .first()
        guard let short else {
            throw Abort(.notFound, reason: "Short not found.")
        }
        return try req.shortDTO(short, likedByMe: result.liked)
    }

    func deleteShort(context: GraphQLContext, arguments: IDArguments) async throws -> UUID {
        try await ShortsController.delete(shortID: arguments.id, req: context.authorizedRequest())
        return arguments.id
    }

    func updateProfile(context: GraphQLContext, arguments: UpdateProfileArguments) async throws -> MeDTO {
        try await ProfileController.updateDisplayName(arguments.displayName, req: context.authorizedRequest())
    }

    func deleteAccount(context: GraphQLContext, arguments _: NoArguments) async throws -> Bool {
        try await AuthController.deleteCurrentUser(req: context.authorizedRequest())
        return true
    }
}

extension CourseDetailDTO {
    func categoryValue(context _: GraphQLContext, arguments _: NoArguments) throws -> CourseCategory {
        guard let value = CourseCategory(rawValue: category) else {
            throw Abort(.internalServerError, reason: "Unknown course category.")
        }
        return value
    }
}
