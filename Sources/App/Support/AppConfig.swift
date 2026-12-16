import Vapor

struct AppConfig: Sendable {
    enum DatabaseKind: Sendable, Equatable {
        case postgres(url: String)
        case sqlite(path: String)
        case sqliteInMemory
    }

    var database: DatabaseKind
    var storagePath: String
    var publicBaseURL: String?

    var jwtSecret: String
    var accessTokenTTL: Int
    var refreshTokenTTL: Int
    var bcryptCost: Int

    var seedDemoData: Bool
    var demoPassword: String
    var demoMediaPath: String

    var githubClientID: String?
    var githubClientSecret: String?
    var allowedRedirects: [String]
    var passwordResetURL: String?
    var appResetDeepLink: String

    var brevoAPIKey: String?
    var mailpitURL: String?
    var mailFrom: String?
    var mailFromName: String

    var githubEnabled: Bool {
        guard let id = githubClientID, let secret = githubClientSecret else { return false }
        return !id.isEmpty && !secret.isEmpty
    }

    static let developmentJWTSecret = "learnly-dev-secret-change-me-in-production-0123456789"

    static func load(for environment: Environment) -> AppConfig {
        func string(_ key: String) -> String? {
            guard let value = Environment.get(key)?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
            return value
        }
        func int(_ key: String, _ fallback: Int) -> Int { string(key).flatMap(Int.init) ?? fallback }
        func bool(_ key: String, _ fallback: Bool) -> Bool {
            guard let value = string(key)?.lowercased() else { return fallback }
            return ["1", "true", "yes", "on"].contains(value)
        }

        let database: DatabaseKind
        if environment == .testing {
            database = .sqliteInMemory
        } else if let url = string("DATABASE_URL") {
            database = .postgres(url: url)
        } else {
            database = .sqlite(path: string("SQLITE_PATH") ?? "learnly.sqlite")
        }

        return AppConfig(
            database: database,
            storagePath: string("STORAGE_PATH") ?? "Storage",
            publicBaseURL: string("PUBLIC_BASE_URL").map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 },
            jwtSecret: string("JWT_SECRET") ?? developmentJWTSecret,
            accessTokenTTL: int("ACCESS_TOKEN_TTL", 3600),
            refreshTokenTTL: int("REFRESH_TOKEN_TTL", 60 * 60 * 24 * 30),
            bcryptCost: environment == .testing ? 4 : int("BCRYPT_COST", 10),
            seedDemoData: bool("SEED_DEMO_DATA", true),
            demoPassword: string("DEMO_PASSWORD") ?? "learnly123",
            demoMediaPath: string("DEMO_MEDIA_PATH") ?? "Seed/media",
            githubClientID: string("GITHUB_CLIENT_ID"),
            githubClientSecret: string("GITHUB_CLIENT_SECRET"),
            allowedRedirects: (string("OAUTH_ALLOWED_REDIRECTS") ?? "learnly://auth-callback")
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) },
            passwordResetURL: string("PASSWORD_RESET_URL"),
            appResetDeepLink: string("APP_RESET_DEEP_LINK") ?? "learnly://reset-password",
            brevoAPIKey: string("BREVO_API_KEY"),
            mailpitURL: string("MAILPIT_URL"),
            mailFrom: string("MAIL_FROM"),
            mailFromName: string("MAIL_FROM_NAME") ?? "Learnly"
        )
    }
}

extension Application {
    private struct AppConfigKey: StorageKey {
        typealias Value = AppConfig
    }

    var appConfig: AppConfig {
        get {
            guard let config = storage[AppConfigKey.self] else {
                fatalError("AppConfig is not set. Call configure(_:) first.")
            }
            return config
        }
        set { storage[AppConfigKey.self] = newValue }
    }
}

extension Request {
    var appConfig: AppConfig { application.appConfig }
}
