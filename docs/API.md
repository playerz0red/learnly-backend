# Learnly API — справочник

Базовый адрес: `https://learnly-backend-ydxa.onrender.com`. Попробовать запросы в браузере — [Swagger](https://learnly-backend-ydxa.onrender.com/docs/).

Курсы, чат, шортсы и профиль доступны и через GraphQL, см. [GRAPHQL.md](GRAPHQL.md). Если сервер запущен у тебя, вместо адреса выше подставь `http://localhost:8080`.

- [Общие правила](#общие-правила)
- [Авторизация](#авторизация) — signup, login, refresh, logout, сброс пароля, удаление аккаунта
- [Вход через GitHub (PKCE)](#вход-через-github-pkce)
- [Профиль](#профиль)
- [Курсы и прогресс](#курсы-и-прогресс)
- [Чат урока](#чат-урока) — история, отправка, [WebSocket](#websocket-чата)
- [Шортсы](#шортсы)
- [Файлы](#файлы)
- [Служебное](#служебное)

🔒 — нужен токен.

---

## Общие правила

| | |
| --- | --- |
| Формат | JSON (`Content-Type: application/json`), загрузка файлов — `multipart/form-data` |
| Ключи | camelCase: `coverUrl`, `likesCount`, `positionSec` |
| Даты | ISO 8601 без долей секунды: `"2026-11-27T12:50:50Z"` → `JSONDecoder.dateDecodingStrategy = .iso8601` |
| id | UUID-строки. Демо-данные: `00000000-0000-4000-8000-…`, новые — обычные UUID (верхний регистр). Сравнивай как `UUID`, а не как строки |
| `null` | Поля без значения **не передаются** (`avatarUrl`, `caption`, `progress`, `nextCursor`). Объявляй их опциональными |
| Авторизация | `Authorization: Bearer <accessToken>` — на всех `/api/v1/*`, кроме методов входа и регистрации |
| Ошибки | HTTP-статус + `{"error": true, "reason": "Понятное описание"}` |

### Коды ответов

| Код | Когда |
| --- | --- |
| `200` / `201` / `202` / `204` | Успех (201 — создан объект, 202 — принято, 204 — без тела) |
| `400` | Неверные данные: валидация, неизвестная категория, `limit` вне 1…30 |
| `401` | Нет токена, токен неверный или истёк → обнови через `/auth/refresh` |
| `403` | Нельзя трогать чужое (например, удалить чужой шортс) |
| `404` | Нет такого курса/урока/шортса/файла |
| `409` | Email уже зарегистрирован |
| `413` | Файл больше лимита |
| `415` | Неподдерживаемый тип файла |
| `501` | GitHub OAuth не настроен на сервере |

### Пагинация

Списки курсов, сообщений и шортсов — курсорные:

```
GET /api/v1/courses?limit=20
→ { "items": [...], "nextCursor": "00000000-0000-4000-8000-000000000120" }

GET /api/v1/courses?limit=20&cursor=00000000-0000-4000-8000-000000000120
→ { "items": [...] }          ← поля nextCursor нет: это последняя страница
```

`limit` — от 1 до 30. Курсор непрозрачный: просто передавай то, что пришло. Новые записи, появившиеся
между запросами, не ломают пагинацию (в отличие от `offset`).

| Список | Порядок | `limit` по умолчанию |
| --- | --- | --- |
| Курсы | от старых к новым | 20 |
| Сообщения чата | новые сверху | 30 |
| Шортсы | новые сверху | 10 |

---

## Авторизация

### Сессия

Методы входа возвращают одинаковый объект:

```json
{
  "accessToken": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
  "tokenType": "bearer",
  "expiresIn": 3600,
  "expiresAt": "2026-11-27T13:59:33Z",
  "refreshToken": "ChsQpkWOzOk-fl7EdrQncZwlpLA7awoG7ALcyTYmG4Q",
  "user": {
    "id": "00000000-0000-4000-8000-000000000001",
    "email": "alice@learnly.test",
    "displayName": "Алиса",
    "hasPassword": true,
    "githubLinked": false,
    "createdAt": "2026-11-27T12:50:50Z"
  }
}
```

- **accessToken** — JWT на 1 час (`ACCESS_TOKEN_TTL`). Храни в памяти/Keychain, шли в `Authorization`.
- **refreshToken** — 30 дней, **одноразовый**: каждый `/auth/refresh` выдаёт новую пару, старый refresh перестаёт работать. Храни в Keychain.

### `POST /api/v1/auth/signup` — регистрация

```json
{ "email": "new.user@example.com", "password": "password123", "displayName": "Новый студент" }
```

| Поле | Правила |
| --- | --- |
| `email` | валидный email, приводится к нижнему регистру |
| `password` | 8–72 символа |
| `displayName` | необязательно, 1–50 символов; по умолчанию — часть email до `@` |

Ответ `201` — сессия (подтверждение email не нужно). Ошибки: `400` (валидация), `409` (email занят).

```bash
curl -X POST https://learnly-backend-ydxa.onrender.com/api/v1/auth/signup \
  -H 'Content-Type: application/json' \
  -d '{"email":"new.user@example.com","password":"password123"}'
```

### `POST /api/v1/auth/login` — вход

```json
{ "email": "alice@learnly.test", "password": "learnly123" }
```

Ответ `200` — сессия. Неверная пара → `401 Invalid email or password.`

### `POST /api/v1/auth/refresh` — обновить токены

```json
{ "refreshToken": "ChsQpkWOzOk-fl7EdrQncZwlpLA7awoG7ALcyTYmG4Q" }
```

Ответ `200` — новая сессия. `401` — refresh неверный, уже использован или истёк: отправь пользователя на экран входа.

> Проверить обновление без ожидания: испорти в приложении сохранённый `accessToken`, и сервер ответит `401`. Или запусти свой сервер с `ACCESS_TOKEN_TTL=60`.

### `POST /api/v1/auth/logout` — выход 🔒

Отзывает все refresh-токены пользователя (выход на всех устройствах). Ответ `204`.
Access-токен формально живёт до истечения срока — просто удали его на клиенте.

### `POST /api/v1/auth/password/forgot` — письмо для сброса пароля

```json
{ "email": "bob@learnly.test" }
```

Всегда `202` (чтобы нельзя было узнать, зарегистрирован ли email). Если пользователь есть, уходит письмо
со ссылкой `https://<сервер>/reset-password?token=<token>` и самим токеном (живёт 1 час). Страница по ссылке
открывает приложение через `learnly://reset-password?token=<token>` и показывает токен для ручного ввода.

- Проверяй на аккаунте со своей почтой: адреса демо-аккаунтов ненастоящие. Письмо может попасть в спам.
- Открыть ссылку в симуляторе: `xcrun simctl openurl booted "learnly://reset-password?token=..."`.
- Если сервер запущен у тебя, письмо лежит в Mailpit или в логе, см. [SERVER.md](SERVER.md#письма).

### `POST /api/v1/auth/password/reset` — новый пароль

```json
{ "token": "<token из ссылки>", "newPassword": "brand-new-pass" }
```

Ответ `200` — новая сессия (пользователь сразу вошёл). Все старые refresh-токены отзываются.
`400` — токен неверный/истёк или пароль короче 8 символов.

### `DELETE /api/v1/auth/account` — удалить аккаунт 🔒

Удаляет пользователя и каскадом: профиль, прогресс, сообщения чата, шортсы (с файлами), лайки
(счётчики `likesCount` у шортсов пересчитываются), аватар. Ответ `204`. Необратимо — спроси подтверждение в UI.

**Не проверяй на демо-аккаунтах**, они общие. Зарегистрируй свой.

---

## Вход через GitHub (PKCE)

На общем сервере включён. PKCE нужен, чтобы перехваченный код никто не смог обменять на токены: обменять его может только тот, кто знает `code_verifier`.

```
Приложение                        Сервер Learnly                      GitHub
 1 │ придумать code_verifier         │                                  │
   │ посчитать code_challenge        │                                  │
 2 ├─ открыть /auth/github/authorize ▶                                  │
   │  с code_challenge               ├─ редирект на вход ──────────────▶│
   │                                 │◀─ возврат на /auth/github/callback
 3 │◀─ learnly://auth-callback?code=…┤                                  │
 4 ├─ POST /auth/github/token ──────▶│                                  │
   │  с code и code_verifier         │                                  │
   │◀─ сессия с токенами ────────────┤                                  │
```

Что делает приложение:

1. Генерирует `code_verifier` — случайную строку от 43 до 128 символов (например, 32 случайных байта в BASE64URL). Хранит её у себя до шага 4.
2. Считает `code_challenge = BASE64URL(SHA256(code_verifier))`. BASE64URL — это обычный Base64, где `+` заменён на `-`, `/` на `_`, а `=` в конце убраны.
3. Открывает `authorize` в `ASWebAuthenticationSession` с `callbackURLScheme: "learnly"` и получает `learnly://auth-callback?code=…`.
4. Меняет `code` и `code_verifier` на токены.

Проверь свой код на готовой паре:

| | |
| --- | --- |
| `code_verifier` | `dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk` |
| `code_challenge` | `E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM` |

### `GET /api/v1/auth/github/authorize`

```
https://learnly-backend-ydxa.onrender.com/api/v1/auth/github/authorize?redirect_to=learnly://auth-callback&code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&code_challenge_method=S256
```

| Параметр | Обязателен | Значение |
| --- | --- | --- |
| `code_challenge` | да | из шага 2 |
| `code_challenge_method` | нет | только `S256` |
| `redirect_to` | нет | только `learnly://auth-callback` |

Ответ — редирект `303` на GitHub. После входа браузер вернётся на `learnly://auth-callback?code=…`, а если пользователь отказался — на `learnly://auth-callback?error=access_denied`.

`501` значит, что на сервере не заданы ключи GitHub, см. [SERVER.md](SERVER.md#вход-через-github).

### `GET /api/v1/auth/github/callback`

Сюда возвращает GitHub. Приложение этот адрес не вызывает.

### `POST /api/v1/auth/github/token`

```json
{ "code": "<code из learnly://auth-callback>", "codeVerifier": "<code_verifier из шага 1>" }
```

Ответ `200` — [сессия](#сессия), как при обычном входе. `400` — код неверный или истёк, либо `codeVerifier` не подходит.

Код одноразовый и живёт 5 минут. После любой неудачной попытки обмена вход нужно начать заново.

Если аккаунт с таким email уже есть, GitHub привяжется к нему. Иначе создастся новый.

---

## Профиль

### `GET /api/v1/me` 🔒

```json
{
  "id": "00000000-0000-4000-8000-000000000001",
  "email": "alice@learnly.test",
  "displayName": "Алиса",
  "avatarUrl": "https://learnly-backend-ydxa.onrender.com/files/avatars/00000000-0000-4000-8000-000000000001/avatar-1a2b3c.jpg",
  "hasPassword": true,
  "githubLinked": false,
  "createdAt": "2026-11-27T12:50:50Z"
}
```

`hasPassword: false` — аккаунт создан через GitHub (смена пароля через «забыли пароль» всё равно работает).

### `PATCH /api/v1/me` 🔒 — изменить имя

```json
{ "displayName": "Алиса К." }
```

1–50 символов. Ответ — обновлённый профиль.

### `PUT /api/v1/me/avatar` 🔒 — загрузить аватар

`multipart/form-data`, поле `file`: JPEG или PNG до 2 МБ. Ответ — профиль с новым `avatarUrl`.
Имя файла меняется при каждой загрузке, так что `AsyncImage` сразу покажет новую картинку.

```bash
curl -X PUT https://learnly-backend-ydxa.onrender.com/api/v1/me/avatar \
  -H "Authorization: Bearer $TOKEN" \
  -F "file=@avatar.jpg;type=image/jpeg"
```

Ошибки: `413` (больше 2 МБ), `415` (не JPEG/PNG).

### `DELETE /api/v1/me/avatar` 🔒

Удаляет аватар. Ответ — профиль без `avatarUrl`.

### `GET /api/v1/profiles/{profileId}` 🔒

Публичный профиль другого пользователя: `{ "id", "displayName", "avatarUrl" }`.

---

## Курсы и прогресс

### `GET /api/v1/courses` 🔒 — каталог

| Параметр | Описание |
| --- | --- |
| `category` | `ios`, `design` или `backend` |
| `search` | подстрока в названии, без учёта регистра (`swift`, `Figma`) |
| `limit`, `cursor` | пагинация, по умолчанию 20 |

```json
{
  "items": [
    {
      "id": "00000000-0000-4000-8000-000000000101",
      "title": "SwiftUI с нуля",
      "description": "Строим интерфейсы декларативно: View, модификаторы, состояние, списки и навигация.",
      "category": "ios",
      "coverUrl": "https://learnly-backend-ydxa.onrender.com/files/covers/00000000-0000-4000-8000-000000000101.jpg",
      "lessonsCount": 6,
      "totalDurationSec": 2775,
      "createdAt": "2026-11-27T12:50:50Z"
    }
  ],
  "nextCursor": "00000000-0000-4000-8000-000000000101"
}
```

### `GET /api/v1/courses/{courseId}` 🔒 — курс с уроками

Уроки отсортированы по `position`. `progress` — прогресс **текущего** пользователя; если поля нет, урок не открывали.

```json
{
  "id": "00000000-0000-4000-8000-000000000101",
  "title": "SwiftUI с нуля",
  "description": "…",
  "category": "ios",
  "coverUrl": "https://learnly-backend-ydxa.onrender.com/files/covers/00000000-0000-4000-8000-000000000101.jpg",
  "createdAt": "2026-11-27T12:50:50Z",
  "lessons": [
    {
      "id": "00000000-0000-4000-8000-000000001001",
      "courseId": "00000000-0000-4000-8000-000000000101",
      "title": "Знакомство со SwiftUI",
      "position": 1,
      "durationSec": 330,
      "hlsUrl": "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_adv_example_hevc/master.m3u8",
      "progress": { "lessonId": "…1001", "positionSec": 0, "completed": true, "updatedAt": "2026-11-27T12:50:50Z" }
    },
    {
      "id": "00000000-0000-4000-8000-000000001003",
      "courseId": "00000000-0000-4000-8000-000000000101",
      "title": "@State и @Binding",
      "position": 3,
      "durationSec": 436,
      "hlsUrl": "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_adv_example_hevc/master.m3u8"
    }
  ]
}
```

`hlsUrl` отдавай в `AVPlayer(url:)`. Это тестовые потоки Apple, поэтому `durationSec` примерная: настоящую длину бери у плеера.

### `PUT /api/v1/lessons/{lessonId}/progress` 🔒 — сохранить прогресс

```json
{ "positionSec": 125, "completed": false }
```

Создаёт или обновляет **единственную** строку прогресса пользователя по уроку (повторные вызовы не плодят записи).
Удобно вызывать раз в 10–15 секунд воспроизведения, на паузе и при закрытии плеера.

Ответ: `{ "lessonId": "…", "positionSec": 125, "completed": false, "updatedAt": "…" }`.

### `GET /api/v1/me/progress` 🔒 — «Продолжить просмотр»

Массив (без пагинации, до 30) уроков, которые пользователь открывал, свежие сверху. Пройденные тоже приходят, у них `completed: true`:

```json
[
  {
    "lessonId": "00000000-0000-4000-8000-000000001002",
    "lessonTitle": "View и модификаторы",
    "lessonPosition": 2,
    "durationSec": 383,
    "hlsUrl": "https://…/main.m3u8",
    "courseId": "00000000-0000-4000-8000-000000000101",
    "courseTitle": "SwiftUI с нуля",
    "coverUrl": "https://learnly-backend-ydxa.onrender.com/files/covers/00000000-0000-4000-8000-000000000101.jpg",
    "positionSec": 95,
    "completed": false,
    "updatedAt": "2026-11-27T12:50:50Z"
  }
]
```

---

## Чат урока

### `GET /api/v1/lessons/{lessonId}/messages` 🔒 — история

Новые сверху, по умолчанию 30. `nextCursor` ведёт к более **старым** сообщениям (подгрузка при скролле вверх).

```json
{
  "items": [
    {
      "id": "6F1C…",
      "lessonId": "00000000-0000-4000-8000-000000001001",
      "text": "Попробуй закрыть лишние вкладки и перезапустить превью",
      "createdAt": "2026-11-27T12:50:50Z",
      "author": { "id": "00000000-0000-4000-8000-000000000002", "displayName": "Борис" }
    }
  ],
  "nextCursor": "6F1C…"
}
```

### `POST /api/v1/lessons/{lessonId}/messages` 🔒 — отправить

```json
{ "text": "Всем привет!" }
```

Текст обрезается по краям, длина 1–1000. Автор — всегда владелец токена (написать от чужого имени нельзя).
Ответ `201` — сообщение; оно же сразу приходит всем подписчикам WebSocket этого урока (включая отправителя).

### WebSocket чата

`wss://learnly-backend-ydxa.onrender.com/api/v1/lessons/{lessonId}/chat` 🔒

Авторизация: заголовок `Authorization: Bearer <token>` (в `URLRequest`) или параметр `?access_token=<token>`.

**События сервера** — JSON-текст:

```json
{"type": "connected", "lessonId": "00000000-0000-4000-8000-000000001001"}

{"type": "message.created",
 "lessonId": "00000000-0000-4000-8000-000000001001",
 "message": { "id": "…", "lessonId": "…", "text": "Привет", "createdAt": "…",
              "author": { "id": "…", "displayName": "Борис" } }}

{"type": "error", "reason": "text must be 1...1000 characters."}
```

**Отправка через сокет** (необязательно, можно через POST):

```json
{"type": "message.send", "text": "Привет"}
```

- Подписчик получает события **только своего урока**.
- Сервер шлёт ping каждые 25 секунд. При обрыве — переподключись и догрузи историю через GET.
- Свои сообщения тоже приходят как `message.created` — убирай дубли по `id`.

Проверить из терминала (нужен `websocat`):
```bash
websocat "wss://learnly-backend-ydxa.onrender.com/api/v1/lessons/00000000-0000-4000-8000-000000001001/chat?access_token=$TOKEN"
```

---

## Шортсы

### `GET /api/v1/shorts` 🔒 — лента

Новые сверху, по умолчанию 10.

```json
{
  "items": [
    {
      "id": "00000000-0000-4000-8000-000000005012",
      "videoUrl": "https://learnly-backend-ydxa.onrender.com/files/shorts/00000000-0000-4000-8000-000000000003/short-12.mp4",
      "caption": "Как я готовлюсь к код-ревью",
      "likesCount": 0,
      "likedByMe": false,
      "createdAt": "2026-11-27T12:50:50Z",
      "author": { "id": "00000000-0000-4000-8000-000000000003", "displayName": "Learnly Studio" }
    }
  ],
  "nextCursor": "00000000-0000-4000-8000-000000005012"
}
```

`likedByMe` — стоит ли лайк текущего пользователя (чужие лайки не раскрываются, только общий счётчик).

### `POST /api/v1/shorts` 🔒 — загрузить

`multipart/form-data`:

| Поле | Обязательно | Правила |
| --- | --- | --- |
| `video` | да | `video/mp4` или `video/quicktime`, до 50 МБ (лучше ≤ 60 с, 720p) |
| `caption` | нет | до 300 символов |

```bash
curl -X POST https://learnly-backend-ydxa.onrender.com/api/v1/shorts \
  -H "Authorization: Bearer $TOKEN" \
  -F "video=@clip.mp4;type=video/mp4" \
  -F "caption=Мой первый шортс"
```

Ответ `201` — объект шортса. Файл сохраняется в `shorts/<user_id>/<short_id>.mp4`: путь строит сервер,
поэтому записать в чужую папку невозможно. Ошибки: `413`, `415`, `400`.

Загруженные видео и аватары пропадают, когда общий сервер засыпает или обновляется.

### `DELETE /api/v1/shorts/{shortId}` 🔒

Только свой шортс (`403` для чужого). Удаляются запись, файл и лайки. Ответ `204`.

### `POST /api/v1/shorts/{shortId}/like` 🔒 — поставить/снять лайк

Без тела. Работает как переключатель:

```json
{ "shortId": "00000000-0000-4000-8000-000000005001", "liked": true, "likesCount": 3 }
```

Повторный вызов снимет лайк (`liked: false`, `likesCount: 2`). Для отзывчивого UI меняй состояние
оптимистично и сверяйся с ответом.

---

## Файлы

### `GET /files/{bucket}/{path}` — без авторизации

Бакеты: `covers`, `avatars`, `shorts`. Полные ссылки уже приходят в `coverUrl`, `avatarUrl`, `videoUrl` — собирать
их не нужно. Поддерживаются `Range`-запросы, поэтому `AVPlayer` проигрывает mp4 с перемоткой.

| Бакет | Кто пишет | Лимит | Типы |
| --- | --- | --- | --- |
| `covers` | только демо-данные | 2 МБ | JPEG, PNG |
| `avatars` | владелец через `PUT /me/avatar` | 2 МБ | JPEG, PNG |
| `shorts` | владелец через `POST /shorts` | 50 МБ | MP4, MOV |

---

## Служебное

| Метод | Описание |
| --- | --- |
| `GET /health` | `{"status":"ok"}` |
| `GET /docs/` | Swagger |
| `GET /openapi.yaml` | Спецификация OpenAPI 3 |
| `POST /graphql` | GraphQL, см. [GRAPHQL.md](GRAPHQL.md) |
| `GET /graphiql/` | GraphiQL |
| `GET /schema.graphql` | Схема GraphQL |
| `GET /reset-password?token=…` | Страница из письма сброса пароля |
