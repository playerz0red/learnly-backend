# Learnly Backend

Сервер для учебного iOS-приложения Learnly на Swift + Vapor. Умеет: курсы с видео, прогресс просмотра, чат урока, короткие видео (шортсы) с лайками, профиль с аватаром, вход по паролю и через GitHub.

## Запуск

Выбери любой способ.

**Docker** — сервер, PostgreSQL и почтовый ящик Mailpit одной командой. Первая сборка идёт 5–10 минут.

```bash
docker compose up --build
```

**Xcode** — без Docker, база хранится в файле SQLite.

```bash
open Package.swift
```

Дальше схема **App** → **My Mac** → ⌘R.

**Терминал**

```bash
swift run App serve
```

После запуска:

- сервер — http://localhost:8080
- Swagger, где можно потыкать все запросы, — http://localhost:8080/docs
- GraphiQL, то же самое для GraphQL, — http://localhost:8080/graphiql/
- все REST-эндпоинты с примерами — [docs/API.md](docs/API.md)
- GraphQL: запросы, флоу и настройка Apollo — [docs/GRAPHQL.md](docs/GRAPHQL.md)

## Демо-аккаунты

Пароль у всех `learnly123`.

- `alice@learnly.test` — у неё уже есть прогресс по урокам и лайки
- `bob@learnly.test` — второй аккаунт, чтобы переписываться в чате
- `studio@learnly.test` — автор демо-шортсов

В базе сразу есть 6 курсов, 12 шортсов и несколько сообщений в чате.

Начать с чистой базы: в Docker — `docker compose down -v`, иначе удали `learnly.sqlite` и папку `Storage/` и перезапусти сервер.

## Что настроить руками

### Вход через GitHub

Без ключей запросы `/api/v1/auth/github/*` отвечают ошибкой 501. Всё остальное работает.

1. Создай OAuth App: https://github.com/settings/applications/new
   - Homepage URL: `http://localhost:8080`
   - Authorization callback URL: `http://localhost:8080/api/v1/auth/github/callback`
2. Скопируй Client ID. Нажми «Generate a new client secret» и сразу скопируй секрет — второй раз GitHub его не покажет.
3. Создай `.env` и впиши туда оба ключа:
   ```bash
   cp .env.example .env
   ```
4. Перезапусти сервер. Если в логе пропала строка `GitHub OAuth is disabled`, всё готово.

Адрес с `localhost` работает только из симулятора. Для iPhone заведи второй OAuth App, где вместо `localhost` стоит IP твоего Mac.

Для сервера на Render нужен свой OAuth App: в обоих адресах вместо `http://localhost:8080` укажи адрес сервера, например `https://learnly-backend-ydxa.onrender.com`. Ключи добавь в Render: сервис → **Environment**.

### Письма

Без настройки настоящие письма никуда не уходят. Письмо для сброса пароля лежит:

- в Docker — в Mailpit: http://localhost:8025
- в Xcode, терминале и на Render — в логе сервера, ищи `✉️ Email to`

Чтобы письма приходили на настоящую почту, подключи Brevo. Это бесплатно (300 писем в день) и без карты:

1. Зарегистрируйся на https://www.brevo.com.
2. **Senders, domains & dedicated IPs → Senders → Add a sender**: укажи свою почту и подтверди её кодом из письма.
3. **SMTP & API → API keys → Generate a new API key**, скопируй ключ.
4. Задай переменные на сервере (на Render: сервис → **Environment**):
   ```
   BREVO_API_KEY=xkeysib-...
   MAIL_FROM=почта-из-шага-2@gmail.com
   ```
5. Перезапусти сервер. В логе при старте появится `Email: Brevo (from …)`.

Без своего домена Brevo отправит письмо со своего адреса, и Gmail покажет «via brevosend.com». Иногда такое письмо попадает в спам, проверь эту папку. Если Brevo откажет в отправке, письмо всё равно окажется в логе сервера.

SMTP (Gmail и т.п.) на бесплатном Render не работает: Render блокирует SMTP-порты. Поэтому здесь отправка идёт через HTTPS API Brevo.

### Ссылка из письма

В письме ссылка на страницу сервера: `https://<адрес сервера>/reset-password?token=…`. Почтовые приложения не открывают ссылки `learnly://`, а обычную https-ссылку открывают. На странице есть кнопка «Открыть в приложении» (она ведёт на `learnly://reset-password?token=…`) и сам токен, чтобы скопировать его вручную.

Проверить в симуляторе без почты:

```bash
xcrun simctl openurl booted "learnly://reset-password?token=ТОКЕН"
```

## Бесплатный хостинг: Render + Neon

Карта не нужна. Сервер засыпает после 15 минут без запросов (первый запрос потом ждёт около минуты), а загруженные пользователями файлы пропадают при засыпании. Демо-обложки и видео восстанавливаются сами.

1. **База.** Зарегистрируйся на https://neon.tech, создай проект в регионе Frankfurt и скопируй строку подключения (Connection string).
2. **Сервер.** На https://render.com нажми **New → Blueprint** и выбери этот репозиторий. Render прочитает `render.yaml`, попросит `DATABASE_URL` — вставь туда строку из Neon. `JWT_SECRET` он сгенерирует сам.
3. Подожди сборку (15–25 минут в первый раз). Адрес будет вида `https://learnly-backend-xxxx.onrender.com`, Swagger — на `/docs`.

## Как подключить приложение

- **Адрес.** Для симулятора — `http://localhost:8080`. Для iPhone — IP Mac (`http://192.168.x.x:8080`), а на сервере задай `PUBLIC_BASE_URL` с тем же адресом, иначе не загрузятся картинки и видео.
- **http.** Сервер работает без https, поэтому в Info.plist приложения нужно разрешение: `NSAppTransportSecurity` → `NSAllowsLocalNetworking = YES`. Для iPhone по IP понадобится `NSAllowsArbitraryLoads = YES`.
- **Токен.** После входа отправляй заголовок `Authorization: Bearer <accessToken>`. Пришёл 401 — обнови токен через `POST /api/v1/auth/refresh` и повтори запрос.
- **Ссылка из письма.** Добавь в приложение URL-схему `learnly`. Для входа через GitHub она не нужна.
- **Картинки и видео.** Ссылки `coverUrl`, `avatarUrl` и `videoUrl` открываются без токена, их можно сразу отдавать в `AsyncImage` и `AVPlayer`.

## Настройки

Задаются в `.env` или в переменных окружения схемы Xcode. Всё необязательно.

| Переменная | Зачем |
| --- | --- |
| `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET` | Вход через GitHub |
| `ACCESS_TOKEN_TTL` | Сколько секунд живёт токен, по умолчанию 3600. Поставь 60, чтобы быстро проверить обновление токена |
| `PUBLIC_BASE_URL` | Адрес сервера в ссылках на файлы. Нужен для iPhone |
| `DATABASE_URL` | Postgres вместо SQLite, например `postgres://learnly:learnly@localhost:5432/learnly` (база из `docker compose up -d db`) |
| `BREVO_API_KEY`, `MAIL_FROM` | Отправлять настоящие письма через Brevo. `MAIL_FROM` — отправитель, подтверждённый в Brevo |
| `MAILPIT_URL` | Отправлять письма в Mailpit, например `http://localhost:8025` |
| `JWT_SECRET` | Ключ для подписи токенов. Обязательно задай, если сервером пользуются другие люди |
| `DEMO_PASSWORD` | Пароль демо-аккаунтов |

Ещё есть `PORT` (8080), `SEED_DEMO_DATA` (`false` — не создавать демо-данные), `STORAGE_PATH`, `SQLITE_PATH` и `REFRESH_TOKEN_TTL`.

## Проверка

```bash
./scripts/smoke-test.sh   # прогоняет основные сценарии на запущенном сервере
swift test                # тесты, сервер запускать не нужно
```

## Если что-то не работает

- **501 при входе через GitHub** — не заданы ключи, см. «Вход через GitHub».
- **Safari пишет «address is invalid»** — ссылку `learnly://` открыли на Mac, а не в симуляторе.
- **401** — токен истёк, обнови его через `/api/v1/auth/refresh`.
- **Address already in use** — порт 8080 занят: останови другой сервер или запусти этот с `PORT=8081`.
- **На iPhone не грузятся видео** — проверь `PUBLIC_BASE_URL`.

## Где что лежит

```
Sources/App/Controllers   эндпоинты
Sources/App/GraphQL       схема GraphQL
Sources/App/Models        таблицы
Sources/App/Migrations    схема базы и демо-данные
Public/                   Swagger, GraphiQL и openapi.yaml
Seed/media/               обложки и видео для демо-данных
scripts/                  smoke-test.sh и генератор демо-видео
```
