import Fluent
import FluentSQL
import Vapor

struct SeedDemoData: AsyncMigration {
    let demoPassword: String
    let bcryptCost: Int
    let mediaPath: String
    let storage: FileStorage

    enum IDs {
        static let alice = seedUUID(1)
        static let bob = seedUUID(2)
        static let studio = seedUUID(3)
        static func course(_ number: Int) -> UUID { seedUUID(100 + number) }
        static func lesson(course: Int, position: Int) -> UUID { seedUUID(1000 * course + position) }
        static func short(_ number: Int) -> UUID { seedUUID(5000 + number) }
    }

    static let accounts: [(id: UUID, email: String, name: String)] = [
        (IDs.alice, "alice@learnly.test", "Алиса"),
        (IDs.bob, "bob@learnly.test", "Борис"),
        (IDs.studio, "studio@learnly.test", "Learnly Studio"),
    ]

    static let hlsStreams = [
        "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_adv_example_hevc/master.m3u8",
        "https://devstreaming-cdn.apple.com/videos/streaming/examples/adv_dv_atmos/main.m3u8",
    ]

    static let courses: [(title: String, description: String, category: CourseCategory, lessons: [String])] = [
        ("SwiftUI с нуля",
         "Строим интерфейсы декларативно: View, модификаторы, состояние, списки и навигация.",
         .ios,
         ["Знакомство со SwiftUI", "View и модификаторы", "@State и @Binding", "Списки и навигация", "Анимации", "Архитектура экрана"]),
        ("Конкурентность в Swift",
         "async/await, задачи, акторы и Sendable — пишем быстрый и безопасный асинхронный код.",
         .ios,
         ["async/await", "Task и отмена", "Акторы", "Sendable и изоляция", "AsyncSequence"]),
        ("Основы UI-дизайна",
         "Сетка, типографика, цвет и доступность: базовые правила, которые делают интерфейс понятным.",
         .design,
         ["Сетка и отступы", "Типографика", "Цвет и контраст", "Иконки", "Доступность", "Дизайн-ревью"]),
        ("Figma для разработчиков",
         "Как читать макеты, работать с Auto Layout и компонентами и забирать ресурсы через Dev Mode.",
         .design,
         ["Интерфейс Figma", "Auto Layout", "Компоненты и варианты", "Dev Mode"]),
        ("Vapor и серверный Swift",
         "Пишем REST API на Swift: маршруты, Fluent, авторизация, WebSocket и запуск в Docker.",
         .backend,
         ["Первый сервер", "Маршруты и контроллеры", "Fluent и миграции", "Аутентификация", "WebSocket", "Деплой в Docker", "Тестирование"]),
        ("PostgreSQL на практике",
         "Таблицы, запросы, индексы и транзакции — всё, что нужно мобильному разработчику о базе данных.",
         .backend,
         ["Таблицы и типы", "SELECT и JOIN", "Индексы", "Транзакции", "Row Level Security", "Миграции", "Бэкапы", "Оптимизация запросов"]),
    ]

    static let shortCaptions: [String?] = [
        "Как я учу SwiftUI за 15 минут в день",
        "3 модификатора, которые я использую везде",
        nil,
        "Акторы за 60 секунд",
        "Figma → код: мой рабочий процесс",
        "Тёмная тема без боли",
        "Почему async/await лучше колбэков",
        nil,
        "Индексы в Postgres на пальцах",
        "Vapor: первый эндпоинт",
        "Сетка 8pt — зачем она нужна",
        "Как я готовлюсь к код-ревью",
    ]

    func prepare(on database: any Database) async throws {
        let logger = database.logger
        let passwordHash = try Bcrypt.hash(demoPassword, cost: bcryptCost)

        for account in Self.accounts {
            try await User(id: account.id, email: account.email, passwordHash: passwordHash).create(on: database)
            try await Profile(id: account.id, displayName: account.name).create(on: database)
        }

        var streamIndex = 0
        for (courseIndex, course) in Self.courses.enumerated() {
            let number = courseIndex + 1
            let courseID = IDs.course(number)
            let coverPath = "\(Bucket.covers.rawValue)/\(courseID.uuidString.lowercased()).jpg"
            copyMedia("covers/course-\(number).jpg", to: coverPath, logger: logger)
            try await Course(
                id: courseID, title: course.title, description: course.description,
                coverPath: coverPath, category: course.category
            ).create(on: database)

            for (lessonIndex, title) in course.lessons.enumerated() {
                let position = lessonIndex + 1
                try await Lesson(
                    id: IDs.lesson(course: number, position: position),
                    courseID: courseID,
                    title: title,
                    position: position,
                    durationSec: 240 + (number * 37 + position * 53) % 480,
                    hlsURL: Self.hlsStreams[streamIndex % Self.hlsStreams.count]
                ).create(on: database)
                streamIndex += 1
            }
        }

        try await LessonProgress(userID: IDs.alice, lessonID: IDs.lesson(course: 1, position: 1), positionSec: 0, completed: true)
            .create(on: database)
        try await LessonProgress(userID: IDs.alice, lessonID: IDs.lesson(course: 1, position: 2), positionSec: 95, completed: false)
            .create(on: database)
        try await LessonProgress(userID: IDs.alice, lessonID: IDs.lesson(course: 5, position: 1), positionSec: 30, completed: false)
            .create(on: database)

        let chats: [(lesson: UUID, author: UUID, text: String)] = [
            (IDs.lesson(course: 1, position: 1), IDs.alice, "Всем привет! Начинаю курс по SwiftUI 🙌"),
            (IDs.lesson(course: 1, position: 1), IDs.bob, "Привет! Я тоже, давай вместе"),
            (IDs.lesson(course: 1, position: 1), IDs.alice, "А превью в Xcode у всех тормозит?"),
            (IDs.lesson(course: 1, position: 1), IDs.bob, "Попробуй закрыть лишние вкладки и перезапустить превью"),
            (IDs.lesson(course: 1, position: 2), IDs.bob, "Порядок модификаторов реально важен, проверил на padding и background"),
            (IDs.lesson(course: 1, position: 2), IDs.alice, "Да, это самое неочевидное в начале"),
            (IDs.lesson(course: 1, position: 2), IDs.studio, "Отличное наблюдение! В следующем уроке разберём это подробнее"),
            (IDs.lesson(course: 5, position: 1), IDs.alice, "Сервер на Swift — звучит круто"),
            (IDs.lesson(course: 5, position: 1), IDs.bob, "Запустил через docker compose с первого раза 🚀"),
        ]
        for chat in chats {
            try await ChatMessage(lessonID: chat.lesson, userID: chat.author, text: chat.text).create(on: database)
        }

        let studioFolder = IDs.studio.uuidString.lowercased()
        for (index, caption) in Self.shortCaptions.enumerated() {
            let number = String(format: "%02d", index + 1)
            let videoPath = "\(Bucket.shorts.rawValue)/\(studioFolder)/short-\(number).mp4"
            copyMedia("shorts/short-\(number).mp4", to: videoPath, logger: logger)
            try await Short(id: IDs.short(index + 1), userID: IDs.studio, videoPath: videoPath, caption: caption)
                .create(on: database)
        }

        let likes: [(UUID, Int)] = [(IDs.alice, 1), (IDs.bob, 1), (IDs.alice, 2), (IDs.bob, 4)]
        for (user, short) in likes {
            try await ShortLike(userID: user, shortID: IDs.short(short)).create(on: database)
        }
        for short in Set(likes.map(\.1)) {
            try await LikeCounter.recount(shortID: IDs.short(short), on: database)
        }

        logger.notice("Demo data seeded. Accounts: alice@learnly.test, bob@learnly.test, studio@learnly.test (password from DEMO_PASSWORD).")
    }

    func revert(on database: any Database) async throws {
        try await Course.query(on: database).filter(\.$id ~~ (1...Self.courses.count).map(IDs.course)).delete()
        try await User.query(on: database).filter(\.$id ~~ Self.accounts.map(\.id)).delete()
    }

    static var mediaFiles: [(source: String, destination: String)] {
        let covers = (1...courses.count).map { number in
            ("covers/course-\(number).jpg", "\(Bucket.covers.rawValue)/\(IDs.course(number).uuidString.lowercased()).jpg")
        }
        let studioFolder = IDs.studio.uuidString.lowercased()
        let shorts = (1...shortCaptions.count).map { index in
            let number = String(format: "%02d", index)
            return ("shorts/short-\(number).mp4", "\(Bucket.shorts.rawValue)/\(studioFolder)/short-\(number).mp4")
        }
        return covers + shorts
    }

    func restoreMissingMedia(logger: Logger) {
        let missing = Self.mediaFiles.filter { !storage.exists($0.destination) }
        guard !missing.isEmpty else { return }
        for file in missing {
            copyMedia(file.source, to: file.destination, logger: logger)
        }
        logger.notice("Restored \(missing.count) demo media files")
    }

    private func copyMedia(_ source: String, to relativePath: String, logger: Logger) {
        let base = mediaPath.hasPrefix("/") ? mediaPath : FileManager.default.currentDirectoryPath + "/" + mediaPath
        let sourcePath = base + "/" + source
        guard FileManager.default.fileExists(atPath: sourcePath) else {
            logger.warning("Demo media not found: \(sourcePath)")
            return
        }
        do {
            try storage.copyFile(from: sourcePath, to: relativePath)
        } catch {
            logger.warning("Failed to copy demo media \(source): \(error)")
        }
    }
}

func seedUUID(_ number: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", number))!
}
