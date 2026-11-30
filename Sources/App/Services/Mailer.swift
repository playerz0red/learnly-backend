import Vapor

struct Mail: Sendable {
    var to: String
    var subject: String
    var text: String
}

protocol Mailer: Sendable {
    func send(_ mail: Mail, client: any Client, logger: Logger) async throws
}

struct LogMailer: Mailer {
    func send(_ mail: Mail, client: any Client, logger: Logger) async throws {
        logger.notice("""

        ✉️  Email to \(mail.to)
        Subject: \(mail.subject)
        \(mail.text)
        """)
    }
}

struct MailpitMailer: Mailer {
    let baseURL: String
    let from: String

    private struct Address: Content {
        let Email: String
    }

    private struct Payload: Content {
        let From: Address
        let To: [Address]
        let Subject: String
        let Text: String
    }

    func send(_ mail: Mail, client: any Client, logger: Logger) async throws {
        let payload = Payload(From: Address(Email: from), To: [Address(Email: mail.to)], Subject: mail.subject, Text: mail.text)
        let response = try await client.post(URI(string: "\(baseURL)/api/v1/send")) { request in
            try request.content.encode(payload, as: .json)
        }
        guard response.status == .ok else {
            logger.error("Mailpit responded with \(response.status). Email to \(mail.to) was not delivered.")
            return
        }
        logger.info("Email '\(mail.subject)' sent to \(mail.to) via Mailpit")
    }
}

extension Application {
    private struct MailerKey: StorageKey { typealias Value = any Mailer }

    var mailer: any Mailer {
        get { storage[MailerKey.self] ?? LogMailer() }
        set { storage[MailerKey.self] = newValue }
    }
}
