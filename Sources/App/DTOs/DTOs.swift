import Vapor

struct AuthorDTO: Content {
    let id: UUID
    let displayName: String
    let avatarUrl: String?
}

struct MeDTO: Content {
    let id: UUID
    let email: String
    let displayName: String
    let avatarUrl: String?
    let hasPassword: Bool
    let githubLinked: Bool
    let createdAt: Date?
}

struct SessionDTO: Content {
    let accessToken: String
    let tokenType: String
    let expiresIn: Int
    let expiresAt: Date
    let refreshToken: String
    let user: MeDTO
}

struct CourseSummaryDTO: Content {
    let id: UUID
    let title: String
    let description: String
    let category: String
    let coverUrl: String?
    let lessonsCount: Int
    let totalDurationSec: Int
    let createdAt: Date?
}

struct LessonProgressDTO: Content {
    let lessonId: UUID
    let positionSec: Int
    let completed: Bool
    let updatedAt: Date?
}

struct LessonDTO: Content {
    let id: UUID
    let courseId: UUID
    let title: String
    let position: Int
    let durationSec: Int
    let hlsUrl: String
    let progress: LessonProgressDTO?
}

struct CourseDetailDTO: Content {
    let id: UUID
    let title: String
    let description: String
    let category: String
    let coverUrl: String?
    let createdAt: Date?
    let lessons: [LessonDTO]
}

struct ContinueWatchingDTO: Content {
    let lessonId: UUID
    let lessonTitle: String
    let lessonPosition: Int
    let durationSec: Int
    let hlsUrl: String
    let courseId: UUID
    let courseTitle: String
    let coverUrl: String?
    let positionSec: Int
    let completed: Bool
    let updatedAt: Date?
}

struct ChatMessageDTO: Content {
    let id: UUID
    let lessonId: UUID
    let text: String
    let createdAt: Date?
    let author: AuthorDTO
}

struct ShortDTO: Content {
    let id: UUID
    let videoUrl: String
    let caption: String?
    let likesCount: Int
    let likedByMe: Bool
    let createdAt: Date?
    let author: AuthorDTO
}

struct LikeResultDTO: Content {
    let shortId: UUID
    let liked: Bool
    let likesCount: Int
}

struct SignUpRequest: Content, Validatable {
    let email: String
    let password: String
    let displayName: String?

    static func validations(_ validations: inout Validations) {
        validations.add("email", as: String.self, is: .email)
        validations.add("password", as: String.self, is: .count(8...72))
        validations.add("displayName", as: String?.self, is: .nil || .count(1...50), required: false)
    }
}

struct LoginRequest: Content {
    let email: String
    let password: String
}

struct RefreshRequest: Content {
    let refreshToken: String
}

struct ForgotPasswordRequest: Content, Validatable {
    let email: String

    static func validations(_ validations: inout Validations) {
        validations.add("email", as: String.self, is: .email)
    }
}

struct ResetPasswordRequest: Content, Validatable {
    let token: String
    let newPassword: String

    static func validations(_ validations: inout Validations) {
        validations.add("newPassword", as: String.self, is: .count(8...72))
    }
}

struct GitHubTokenRequest: Content {
    let code: String
    let codeVerifier: String
}

struct UpdateProfileRequest: Content {
    let displayName: String
}

struct SaveProgressRequest: Content {
    let positionSec: Int
    let completed: Bool
}

struct SendMessageRequest: Content {
    let text: String
}

struct ShortUploadRequest: Content {
    var video: File
    var caption: String?
}

struct AvatarUploadRequest: Content {
    var file: File
}

extension Request {
    func authorDTO(_ profile: Profile) throws -> AuthorDTO {
        AuthorDTO(id: try profile.requireID(), displayName: profile.displayName, avatarUrl: fileURL(profile.avatarPath))
    }

    func meDTO(user: User, profile: Profile) throws -> MeDTO {
        MeDTO(
            id: try user.requireID(),
            email: user.email,
            displayName: profile.displayName,
            avatarUrl: fileURL(profile.avatarPath),
            hasPassword: user.passwordHash != nil,
            githubLinked: user.githubID != nil,
            createdAt: user.createdAt
        )
    }

    func chatMessageDTO(_ message: ChatMessage) throws -> ChatMessageDTO {
        ChatMessageDTO(
            id: try message.requireID(),
            lessonId: message.lessonID,
            text: message.text,
            createdAt: message.createdAt,
            author: try authorDTO(message.author)
        )
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
