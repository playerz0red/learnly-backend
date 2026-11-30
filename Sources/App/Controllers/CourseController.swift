import Fluent
import FluentSQL
import Vapor

struct CourseController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.get("courses", use: listCourses)
        routes.get("courses", ":courseID", use: getCourse)
        routes.put("lessons", ":lessonID", "progress", use: saveProgress)
        routes.get("me", "progress", use: continueWatching)
    }

    @Sendable
    func listCourses(req: Request) async throws -> CursorPage<CourseSummaryDTO> {
        let page = try PageRequest(req, defaultLimit: 20)
        let query = Course.query(on: req.db).with(\.$lessons)

        if let category = try req.query.get(String?.self, at: "category"), !category.isEmpty {
            guard CourseCategory(rawValue: category) != nil else {
                let allowed = CourseCategory.allCases.map(\.rawValue).joined(separator: ", ")
                throw Abort(.badRequest, reason: "Unknown category '\(category)'. Allowed: \(allowed).")
            }
            query.filter(\.$category == category)
        }
        if let search = try req.query.get(String?.self, at: "search")?.trimmed, !search.isEmpty {
            let pattern = "%" + search.lowercased()
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%")
                .replacingOccurrences(of: "_", with: "\\_") + "%"
            query.filter(.sql(embed: "lower(\(ident: Course.schema).\(ident: "title")) LIKE \(bind: pattern) ESCAPE '\\'"))
        }

        let courses = try await query
            .paginate(after: page.cursor, direction: .ascending)
            .limit(page.limit + 1)
            .all()

        return try courses.page(limit: page.limit, id: \.id) { course in
            CourseSummaryDTO(
                id: try course.requireID(),
                title: course.title,
                description: course.description,
                category: course.category,
                coverUrl: req.fileURL(course.coverPath),
                lessonsCount: course.lessons.count,
                totalDurationSec: course.lessons.reduce(0) { $0 + $1.durationSec },
                createdAt: course.createdAt
            )
        }
    }

    @Sendable
    func getCourse(req: Request) async throws -> CourseDetailDTO {
        let userID = try req.currentUserID
        let courseID = try req.parameters.require("courseID", as: UUID.self)
        guard let course = try await Course.find(courseID, on: req.db) else {
            throw Abort(.notFound, reason: "Course not found.")
        }
        let lessons = try await Lesson.query(on: req.db)
            .filter(\.$course.$id == courseID)
            .sort(\.$position, .ascending)
            .all()
        let lessonIDs = try lessons.map { try $0.requireID() }
        let progress = try await LessonProgress.query(on: req.db)
            .filter(\.$userID == userID)
            .filter(\.$lesson.$id ~~ lessonIDs)
            .all()
        let progressByLesson = Dictionary(progress.map { ($0.$lesson.id, $0) }, uniquingKeysWith: { first, _ in first })

        return CourseDetailDTO(
            id: courseID,
            title: course.title,
            description: course.description,
            category: course.category,
            coverUrl: req.fileURL(course.coverPath),
            createdAt: course.createdAt,
            lessons: try lessons.map { lesson in
                let lessonID = try lesson.requireID()
                return LessonDTO(
                    id: lessonID,
                    courseId: courseID,
                    title: lesson.title,
                    position: lesson.position,
                    durationSec: lesson.durationSec,
                    hlsUrl: lesson.hlsURL,
                    progress: progressByLesson[lessonID].map(Self.progressDTO)
                )
            }
        )
    }

    @Sendable
    func saveProgress(req: Request) async throws -> LessonProgressDTO {
        let userID = try req.currentUserID
        let lessonID = try req.parameters.require("lessonID", as: UUID.self)
        let body = try req.content.decode(SaveProgressRequest.self)
        guard body.positionSec >= 0 else {
            throw Abort(.badRequest, reason: "positionSec must be >= 0.")
        }
        guard try await Lesson.find(lessonID, on: req.db) != nil else {
            throw Abort(.notFound, reason: "Lesson not found.")
        }

        let progress = try await LessonProgress.query(on: req.db)
            .filter(\.$userID == userID)
            .filter(\.$lesson.$id == lessonID)
            .first()
            ?? LessonProgress(userID: userID, lessonID: lessonID, positionSec: 0, completed: false)
        progress.positionSec = body.positionSec
        progress.completed = body.completed
        try await progress.save(on: req.db)
        return Self.progressDTO(progress)
    }

    @Sendable
    func continueWatching(req: Request) async throws -> [ContinueWatchingDTO] {
        let userID = try req.currentUserID
        let items = try await LessonProgress.query(on: req.db)
            .filter(\.$userID == userID)
            .with(\.$lesson) { $0.with(\.$course) }
            .sort(\.$updatedAt, .descending)
            .limit(PageRequest.maxLimit)
            .all()
        return try items.map { item in
            let lesson = item.lesson
            return ContinueWatchingDTO(
                lessonId: try lesson.requireID(),
                lessonTitle: lesson.title,
                lessonPosition: lesson.position,
                durationSec: lesson.durationSec,
                hlsUrl: lesson.hlsURL,
                courseId: try lesson.course.requireID(),
                courseTitle: lesson.course.title,
                coverUrl: req.fileURL(lesson.course.coverPath),
                positionSec: item.positionSec,
                completed: item.completed,
                updatedAt: item.updatedAt
            )
        }
    }

    static func progressDTO(_ progress: LessonProgress) -> LessonProgressDTO {
        LessonProgressDTO(
            lessonId: progress.$lesson.id,
            positionSec: progress.positionSec,
            completed: progress.completed,
            updatedAt: progress.updatedAt
        )
    }
}
