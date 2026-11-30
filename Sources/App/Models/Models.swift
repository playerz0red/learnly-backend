import Fluent
import Vapor

final class User: Model, @unchecked Sendable {
    static let schema = "users"

    @ID(key: .id) var id: UUID?
    @Field(key: "email") var email: String
    @OptionalField(key: "password_hash") var passwordHash: String?
    @OptionalField(key: "github_id") var githubID: Int64?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(id: UUID? = nil, email: String, passwordHash: String?, githubID: Int64? = nil) {
        self.id = id
        self.email = email
        self.passwordHash = passwordHash
        self.githubID = githubID
    }
}

final class Profile: Model, @unchecked Sendable {
    static let schema = "profiles"

    @ID(custom: .id, generatedBy: .user) var id: UUID?
    @Field(key: "display_name") var displayName: String
    @OptionalField(key: "avatar_path") var avatarPath: String?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(id: UUID, displayName: String, avatarPath: String? = nil) {
        self.id = id
        self.displayName = displayName
        self.avatarPath = avatarPath
    }
}

enum CourseCategory: String, Codable, CaseIterable, Sendable {
    case ios, design, backend
}

final class Course: Model, @unchecked Sendable {
    static let schema = "courses"

    @ID(key: .id) var id: UUID?
    @Field(key: "title") var title: String
    @Field(key: "description") var description: String
    @Field(key: "cover_path") var coverPath: String
    @Field(key: "category") var category: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    @Children(for: \.$course) var lessons: [Lesson]

    init() {}

    init(id: UUID, title: String, description: String, coverPath: String, category: CourseCategory) {
        self.id = id
        self.title = title
        self.description = description
        self.coverPath = coverPath
        self.category = category.rawValue
    }
}

final class Lesson: Model, @unchecked Sendable {
    static let schema = "lessons"

    @ID(key: .id) var id: UUID?
    @Parent(key: "course_id") var course: Course
    @Field(key: "title") var title: String
    @Field(key: "position") var position: Int
    @Field(key: "duration_sec") var durationSec: Int
    @Field(key: "hls_url") var hlsURL: String

    init() {}

    init(id: UUID, courseID: UUID, title: String, position: Int, durationSec: Int, hlsURL: String) {
        self.id = id
        self.$course.id = courseID
        self.title = title
        self.position = position
        self.durationSec = durationSec
        self.hlsURL = hlsURL
    }
}

final class LessonProgress: Model, @unchecked Sendable {
    static let schema = "lesson_progress"

    @ID(key: .id) var id: UUID?
    @Field(key: "user_id") var userID: UUID
    @Parent(key: "lesson_id") var lesson: Lesson
    @Field(key: "position_sec") var positionSec: Int
    @Field(key: "completed") var completed: Bool
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}

    init(userID: UUID, lessonID: UUID, positionSec: Int, completed: Bool) {
        self.userID = userID
        self.$lesson.id = lessonID
        self.positionSec = positionSec
        self.completed = completed
    }
}

final class ChatMessage: Model, @unchecked Sendable {
    static let schema = "chat_messages"

    @ID(key: .id) var id: UUID?
    @Field(key: "lesson_id") var lessonID: UUID
    @Parent(key: "user_id") var author: Profile
    @Field(key: "text") var text: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(lessonID: UUID, userID: UUID, text: String) {
        self.lessonID = lessonID
        self.$author.id = userID
        self.text = text
    }
}

final class Short: Model, @unchecked Sendable {
    static let schema = "shorts"

    @ID(key: .id) var id: UUID?
    @Parent(key: "user_id") var author: Profile
    @Field(key: "video_path") var videoPath: String
    @OptionalField(key: "caption") var caption: String?
    @Field(key: "likes_count") var likesCount: Int
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(id: UUID? = nil, userID: UUID, videoPath: String, caption: String?) {
        self.id = id
        self.$author.id = userID
        self.videoPath = videoPath
        self.caption = caption
        self.likesCount = 0
    }
}

final class ShortLike: Model, @unchecked Sendable {
    static let schema = "short_likes"

    @ID(key: .id) var id: UUID?
    @Field(key: "user_id") var userID: UUID
    @Field(key: "short_id") var shortID: UUID
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(userID: UUID, shortID: UUID) {
        self.userID = userID
        self.shortID = shortID
    }
}

final class RefreshToken: Model, @unchecked Sendable {
    static let schema = "refresh_tokens"

    @ID(key: .id) var id: UUID?
    @Field(key: "user_id") var userID: UUID
    @Field(key: "token_hash") var tokenHash: String
    @Field(key: "expires_at") var expiresAt: Date
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(userID: UUID, tokenHash: String, expiresAt: Date) {
        self.userID = userID
        self.tokenHash = tokenHash
        self.expiresAt = expiresAt
    }
}

final class PasswordReset: Model, @unchecked Sendable {
    static let schema = "password_resets"

    @ID(key: .id) var id: UUID?
    @Field(key: "user_id") var userID: UUID
    @Field(key: "token_hash") var tokenHash: String
    @Field(key: "expires_at") var expiresAt: Date

    init() {}

    init(userID: UUID, tokenHash: String, expiresAt: Date) {
        self.userID = userID
        self.tokenHash = tokenHash
        self.expiresAt = expiresAt
    }
}

final class OAuthRequest: Model, @unchecked Sendable {
    static let schema = "oauth_requests"

    @ID(key: .id) var id: UUID?
    @Field(key: "state") var state: String
    @Field(key: "code_challenge") var codeChallenge: String
    @Field(key: "redirect_to") var redirectTo: String
    @OptionalField(key: "user_id") var userID: UUID?
    @OptionalField(key: "code_hash") var codeHash: String?
    @Field(key: "expires_at") var expiresAt: Date

    init() {}

    init(state: String, codeChallenge: String, redirectTo: String, expiresAt: Date) {
        self.state = state
        self.codeChallenge = codeChallenge
        self.redirectTo = redirectTo
        self.expiresAt = expiresAt
    }
}
