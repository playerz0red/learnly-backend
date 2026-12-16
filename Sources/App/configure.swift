import Fluent
import FluentPostgresDriver
import FluentSQLiteDriver
import JWT
import Vapor

public func configure(_ app: Application) async throws {
    try await configure(app, config: AppConfig.load(for: app.environment))
}

func configure(_ app: Application, config: AppConfig) async throws {
    app.appConfig = config

    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    ContentConfiguration.global.use(encoder: encoder, for: .json)
    ContentConfiguration.global.use(decoder: decoder, for: .json)

    app.http.server.configuration.hostname = Environment.get("HOST") ?? "0.0.0.0"
    app.http.server.configuration.port = Environment.get("PORT").flatMap(Int.init) ?? 8080
    app.routes.defaultMaxBodySize = "1mb"

    switch config.database {
    case .postgres(let url):
        app.databases.use(.postgres(configuration: try SQLPostgresConfiguration(url: url)), as: .psql)
        app.logger.notice("Database: PostgreSQL")
    case .sqlite(let path):
        app.databases.use(.sqlite(.file(path)), as: .sqlite)
        app.logger.notice("Database: SQLite (\(path))")
    case .sqliteInMemory:
        app.databases.use(.sqlite(.memory), as: .sqlite)
    }

    app.passwords.use(.bcrypt(cost: config.bcryptCost))
    if config.jwtSecret == AppConfig.developmentJWTSecret, app.environment == .production {
        app.logger.warning("JWT_SECRET is not set — using the development secret.")
    }
    await app.jwt.keys.add(hmac: HMACKey(from: config.jwtSecret), digestAlgorithm: .sha256)

    app.fileStorage = FileStorage(root: config.storagePath)
    try app.fileStorage.prepareBuckets()
    app.chatHub = ChatHub()
    if let brevoKey = config.brevoAPIKey {
        if let from = config.mailFrom {
            app.mailer = BrevoMailer(apiKey: brevoKey, fromEmail: from, fromName: config.mailFromName)
            app.logger.notice("Email: Brevo (from \(from))")
        } else {
            app.mailer = LogMailer()
            app.logger.warning("BREVO_API_KEY is set but MAIL_FROM is not. Set MAIL_FROM to the sender verified in Brevo. Emails go to the log for now.")
        }
    } else if let mailpit = config.mailpitURL {
        app.mailer = MailpitMailer(baseURL: mailpit, from: config.mailFrom ?? "no-reply@learnly.test")
    } else {
        app.mailer = LogMailer()
    }

    let cors = CORSMiddleware(configuration: .init(
        allowedOrigin: .all,
        allowedMethods: [.GET, .POST, .PUT, .PATCH, .DELETE, .OPTIONS],
        allowedHeaders: [.accept, .authorization, .contentType, .origin, .xRequestedWith]
    ))
    app.middleware.use(cors, at: .beginning)
    app.middleware.use(YAMLContentTypeMiddleware())
    app.middleware.use(FileMiddleware(publicDirectory: app.directory.publicDirectory, defaultFile: "index.html", directoryAction: .redirect))

    app.migrations.add(CreateSchema())
    let seed = SeedDemoData(
        demoPassword: config.demoPassword,
        bcryptCost: config.bcryptCost,
        mediaPath: config.demoMediaPath,
        storage: app.fileStorage
    )
    if config.seedDemoData {
        app.migrations.add(seed)
    }
    try await app.autoMigrate()
    if config.seedDemoData {
        seed.restoreMissingMedia(logger: app.logger)
    }

    try routes(app)

    if app.environment != .testing {
        let port = app.http.server.configuration.port
        app.logger.notice("Swagger UI: http://localhost:\(port)/docs")
        if config.githubEnabled == false {
            app.logger.notice("GitHub OAuth is disabled: set GITHUB_CLIENT_ID and GITHUB_CLIENT_SECRET to enable it.")
        }
    }
}
