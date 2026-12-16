import Vapor

struct Mail: Sendable {
    var to: String
    var subject: String
    var text: String
    var html: String?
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
        let HTML: String?
    }

    func send(_ mail: Mail, client: any Client, logger: Logger) async throws {
        let payload = Payload(
            From: Address(Email: from), To: [Address(Email: mail.to)],
            Subject: mail.subject, Text: mail.text, HTML: mail.html
        )
        let response = try await client.post(URI(string: "\(baseURL)/api/v1/send")) { request in
            try request.content.encode(payload, as: .json)
        }
        guard response.status == .ok else {
            logger.error("Mailpit responded with \(response.status). Email to \(mail.to) was not delivered.")
            try await LogMailer().send(mail, client: client, logger: logger)
            return
        }
        logger.info("Email '\(mail.subject)' sent to \(mail.to) via Mailpit")
    }
}

struct BrevoMailer: Mailer {
    let apiKey: String
    let fromEmail: String
    let fromName: String

    private struct Contact: Content {
        let email: String
        var name: String?
    }

    private struct Payload: Content {
        let sender: Contact
        let to: [Contact]
        let subject: String
        let textContent: String
        let htmlContent: String?
    }

    func send(_ mail: Mail, client: any Client, logger: Logger) async throws {
        let payload = Payload(
            sender: Contact(email: fromEmail, name: fromName),
            to: [Contact(email: mail.to)],
            subject: mail.subject,
            textContent: mail.text,
            htmlContent: mail.html
        )
        let response = try await client.post("https://api.brevo.com/v3/smtp/email") { request in
            request.headers.add(name: "api-key", value: apiKey)
            request.headers.add(name: .accept, value: "application/json")
            try request.content.encode(payload, as: .json)
        }
        guard (200..<300).contains(response.status.code) else {
            let body = response.body.map { String(buffer: $0) } ?? ""
            logger.error("Brevo responded with \(response.status): \(body). Email to \(mail.to) was not delivered.")
            try await LogMailer().send(mail, client: client, logger: logger)
            return
        }
        logger.info("Email '\(mail.subject)' sent to \(mail.to) via Brevo")
    }
}

extension Application {
    private struct MailerKey: StorageKey { typealias Value = any Mailer }

    var mailer: any Mailer {
        get { storage[MailerKey.self] ?? LogMailer() }
        set { storage[MailerKey.self] = newValue }
    }
}
