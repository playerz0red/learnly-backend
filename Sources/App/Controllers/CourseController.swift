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
        let courses = try await Self.findCourses(
            page: page,
            category: req.query.get(String?.self, at: "category"),
            search: req.query.get(String?.self, at: "search"),
            on: req.db
        )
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

    static func findCourses(
        page: PageRequest, category: String?, search: String?, on db: any Database
    ) async throws -> [Course] {
        let query = Course.query(on: db).with(\.$lessons)

        if let category, !category.isEmpty {
            guard CourseCategory(rawValue: category) != nil else {
                let allowed = CourseCategory.allCases.map(\.rawValue).joined(separator: ", ")
                throw Abort(.badRequest, reason: "Unknown category '\(category)'. Allowed: \(allowed).")
            }
            query.filter(\.$category == category)
        }
        if let search = search?.trimmed, !search.isEmpty {
            let pattern = "%" + search.lowercased()
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%")
                .replacingOccurrences(of: "_", with: "\\_") + "%"
            query.filter(.sql(embed: "lower(\(ident: Course.schema).\(ident: "title")) LIKE \(bind: pattern) ESCAPE '\\'"))
        }

        return try await query
            .paginate(after: page.cursor, direction: .ascending)
            .limit(page.limit + 1)
            .all()
    }

    @Sendable
    func getCourse(req: Request) async throws -> CourseDetailDTO {
        let courseID = try req.parameters.require("courseID", as: UUID.self)
        guard let course = try await Self.courseDetail(id: courseID, req: req) else {
            throw Abort(.notFound, reason: "Course not found.")
        }
        return course
    }

    static func courseDetail(id: UUID, req: Request) async throws -> CourseDetailDTO? {
        let course = try await Course.query(on: req.db).filter(\.$id == id).with(\.$lessons).first()
        guard let course else { return nil }
        return try await courseDetails([course], req: req).first
    }

    static func courseDetails(_ courses: [Course], req: Request) async throws -> [CourseDetailDTO] {
        let userID = try req.currentUserID
        let lessonIDs = try courses.flatMap(\.lessons).map { try $0.requireID() }
        let progress = try await LessonProgress.query(on: req.db)
            .filter(\.$userID == userID)
            .filter(\.$lesson.$id ~~ lessonIDs)
            .all()
        let progressByLesson = Dictionary(progress.map { ($0.$lesson.id, $0) }, uniquingKeysWith: { first, _ in first })

        return try courses.map { course in
            let courseID = try course.requireID()
            return CourseDetailDTO(
                id: courseID,
                title: course.title,
                description: course.description,
                category: course.category,
                coverUrl: req.fileURL(course.coverPath),
                createdAt: course.createdAt,
                lessons: try course.lessons.sorted { $0.position < $1.position }.map { lesson in
                    try lessonDTO(lesson, progress: progressByLesson[lesson.requireID()].map(progressDTO))
                }
            )
        }
    }

    static func lessonDTO(_ lesson: Lesson, progress: LessonProgressDTO?) throws -> LessonDTO {
        LessonDTO(
            id: try lesson.requireID(),
            courseId: lesson.$course.id,
            title: lesson.title,
            position: lesson.position,
            durationSec: lesson.durationSec,
            hlsUrl: lesson.hlsURL,
            progress: progress
        )
    }

    @Sendable
    func saveProgress(req: Request) async throws -> LessonProgressDTO {
        let lessonID = try req.parameters.require("lessonID", as: UUID.self)
        let body = try req.content.decode(SaveProgressRequest.self)
        return try await Self.saveProgress(
            lessonID: lessonID, positionSec: body.positionSec, completed: body.completed, req: req
        )
    }

    static func saveProgress(
        lessonID: UUID, positionSec: Int, completed: Bool, req: Request
    ) async throws -> LessonProgressDTO {
        let userID = try req.currentUserID
        guard (0...Int(Int32.max)).contains(positionSec) else {
            throw Abort(.badRequest, reason: "positionSec must be between 0 and \(Int32.max).")
        }
        guard try await Lesson.find(lessonID, on: req.db) != nil else {
            throw Abort(.notFound, reason: "Lesson not found.")
        }

        let progress = try await LessonProgress.query(on: req.db)
            .filter(\.$userID == userID)
            .filter(\.$lesson.$id == lessonID)
            .first()
            ?? LessonProgress(userID: userID, lessonID: lessonID, positionSec: 0, completed: false)
        progress.positionSec = positionSec
        progress.completed = completed
        try await progress.save(on: req.db)
        return progressDTO(progress)
    }

    @Sendable
    func continueWatching(req: Request) async throws -> [ContinueWatchingDTO] {
        try await Self.startedLessons(req: req)
    }

    static func startedLessons(req: Request) async throws -> [ContinueWatchingDTO] {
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
