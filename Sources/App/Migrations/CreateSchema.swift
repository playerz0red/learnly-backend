import Fluent
import FluentSQL

struct CreateSchema: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(User.schema)
            .id()
            .field("email", .string, .required)
            .field("password_hash", .string)
            .field("github_id", .int64)
            .field("created_at", .datetime, .required)
            .unique(on: "email")
            .unique(on: "github_id")
            .create()

        try await database.schema(Profile.schema)
            .field(.id, .uuid, .identifier(auto: false), .references(User.schema, .id, onDelete: .cascade))
            .field("display_name", .string, .required, .sql(raw: "CHECK (length(display_name) BETWEEN 1 AND 50)"))
            .field("avatar_path", .string)
            .field("created_at", .datetime, .required)
            .create()

        try await database.schema(Course.schema)
            .id()
            .field("title", .string, .required)
            .field("description", .string, .required)
            .field("cover_path", .string, .required)
            .field("category", .string, .required, .sql(raw: "CHECK (category IN ('ios', 'design', 'backend'))"))
            .field("created_at", .datetime, .required)
            .create()

        try await database.schema(Lesson.schema)
            .id()
            .field("course_id", .uuid, .required, .references(Course.schema, .id, onDelete: .cascade))
            .field("title", .string, .required)
            .field("position", .int, .required)
            .field("duration_sec", .int, .required, .sql(raw: "CHECK (duration_sec >= 0)"))
            .field("hls_url", .string, .required)
            .unique(on: "course_id", "position")
            .create()

        try await database.schema(LessonProgress.schema)
            .id()
            .field("user_id", .uuid, .required, .references(Profile.schema, .id, onDelete: .cascade))
            .field("lesson_id", .uuid, .required, .references(Lesson.schema, .id, onDelete: .cascade))
            .field("position_sec", .int, .required, .sql(raw: "DEFAULT 0 CHECK (position_sec >= 0)"))
            .field("completed", .bool, .required, .sql(raw: "DEFAULT FALSE"))
            .field("updated_at", .datetime, .required)
            .unique(on: "user_id", "lesson_id")
            .create()

        try await database.schema(ChatMessage.schema)
            .id()
            .field("lesson_id", .uuid, .required, .references(Lesson.schema, .id, onDelete: .cascade))
            .field("user_id", .uuid, .required, .references(Profile.schema, .id, onDelete: .cascade))
            .field("text", .string, .required, .sql(raw: "CHECK (length(text) BETWEEN 1 AND 1000)"))
            .field("created_at", .datetime, .required)
            .create()

        try await database.schema(Short.schema)
            .id()
            .field("user_id", .uuid, .required, .references(Profile.schema, .id, onDelete: .cascade))
            .field("video_path", .string, .required)
            .field("caption", .string)
            .field("likes_count", .int, .required, .sql(raw: "DEFAULT 0 CHECK (likes_count >= 0)"))
            .field("created_at", .datetime, .required)
            .create()

        try await database.schema(ShortLike.schema)
            .id()
            .field("user_id", .uuid, .required, .references(Profile.schema, .id, onDelete: .cascade))
            .field("short_id", .uuid, .required, .references(Short.schema, .id, onDelete: .cascade))
            .field("created_at", .datetime, .required)
            .unique(on: "user_id", "short_id")
            .create()

        try await database.schema(RefreshToken.schema)
            .id()
            .field("user_id", .uuid, .required, .references(User.schema, .id, onDelete: .cascade))
            .field("token_hash", .string, .required)
            .field("expires_at", .datetime, .required)
            .field("created_at", .datetime, .required)
            .unique(on: "token_hash")
            .create()

        try await database.schema(PasswordReset.schema)
            .id()
            .field("user_id", .uuid, .required, .references(User.schema, .id, onDelete: .cascade))
            .field("token_hash", .string, .required)
            .field("expires_at", .datetime, .required)
            .unique(on: "token_hash")
            .create()

        try await database.schema(OAuthRequest.schema)
            .id()
            .field("state", .string, .required)
            .field("code_challenge", .string, .required)
            .field("redirect_to", .string, .required)
            .field("user_id", .uuid, .references(User.schema, .id, onDelete: .cascade))
            .field("code_hash", .string)
            .field("expires_at", .datetime, .required)
            .unique(on: "state")
            .unique(on: "code_hash")
            .create()

        guard let sql = database as? any SQLDatabase else { return }
        try await sql.create(index: "chat_messages_lesson_created_idx")
            .on(ChatMessage.schema).column("lesson_id").column("created_at").run()
        try await sql.create(index: "shorts_created_idx")
            .on(Short.schema).column("created_at").run()
        try await sql.create(index: "courses_created_idx")
            .on(Course.schema).column("created_at").run()
    }

    func revert(on database: any Database) async throws {
        for schema in [
            OAuthRequest.schema, PasswordReset.schema, RefreshToken.schema, ShortLike.schema, Short.schema,
            ChatMessage.schema, LessonProgress.schema, Lesson.schema, Course.schema, Profile.schema, User.schema,
        ] {
            try await database.schema(schema).delete()
        }
    }
}
