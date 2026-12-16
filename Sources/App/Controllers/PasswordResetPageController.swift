import Vapor

struct PasswordResetPageController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.get("reset-password", use: page)
    }

    @Sendable
    func page(req: Request) async throws -> Response {
        let token = (try? req.query.get(String.self, at: "token")) ?? ""
        guard Self.isValidToken(token) else {
            return Self.html(status: .badRequest, body: """
            <h1>Ссылка неверная</h1>
            <p>Запроси сброс пароля в приложении ещё раз.</p>
            """)
        }
        let deepLink = "\(req.appConfig.appResetDeepLink)?token=\(token)"
        return Self.html(status: .ok, body: """
        <h1>Сброс пароля</h1>
        <p>Открой приложение Learnly, чтобы задать новый пароль.</p>
        <a class="button" href="\(deepLink)">Открыть в приложении</a>
        <p>Не открылось? Скопируй токен и вставь его в приложении на экране сброса пароля:</p>
        <code>\(token)</code>
        <p class="hint">Ссылка действует 1 час.</p>
        """)
    }

    static func isValidToken(_ token: String) -> Bool {
        (20...128).contains(token.count)
            && token.unicodeScalars.allSatisfy { ($0.isASCII && CharacterSet.alphanumerics.contains($0)) || $0 == "-" || $0 == "_" }
    }

    private static func html(status: HTTPStatus, body: String) -> Response {
        let page = """
        <!doctype html>
        <html lang="ru">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Learnly — сброс пароля</title>
        <style>
          body { margin: 0; font-family: -apple-system, Helvetica, Arial, sans-serif; background: #f2f2f7; color: #1c1c1e; }
          main { max-width: 440px; margin: 48px auto; padding: 28px 24px; background: #fff; border-radius: 16px; }
          h1 { font-size: 24px; margin: 0 0 12px; }
          p { line-height: 1.45; }
          .button { display: block; text-align: center; padding: 14px; margin: 20px 0; background: #007aff; color: #fff; border-radius: 12px; text-decoration: none; font-weight: 600; }
          code { display: block; padding: 12px; background: #f2f2f7; border-radius: 8px; font-size: 14px; word-break: break-all; user-select: all; }
          .hint { color: #6e6e73; font-size: 14px; }
          @media (prefers-color-scheme: dark) {
            body { background: #000; color: #f2f2f7; }
            main { background: #1c1c1e; }
            code { background: #2c2c2e; }
            .hint { color: #98989d; }
          }
        </style>
        </head>
        <body><main>
        \(body)
        </main></body>
        </html>
        """
        let response = Response(status: status, body: .init(string: page))
        response.headers.replaceOrAdd(name: .contentType, value: "text/html; charset=utf-8")
        return response
    }
}
