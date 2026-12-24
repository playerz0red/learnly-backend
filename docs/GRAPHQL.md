# GraphQL

| Что | Адрес |
| --- | --- |
| Запросы | `POST https://learnly-backend-ydxa.onrender.com/graphql` |
| GraphiQL — попробовать в браузере | https://learnly-backend-ydxa.onrender.com/graphiql/ |
| Схема файлом | https://learnly-backend-ydxa.onrender.com/schema.graphql |

Локально всё то же самое на `http://localhost:8080`.

GraphiQL сам входит как `alice@learnly.test` и открывается с готовыми запросами. Нажми ▶, и придёт ответ. Другой аккаунт — вверху страницы.

GraphQL и REST работают с одними данными, их можно смешивать.

## Что через что делать

| Задача | Как |
| --- | --- |
| Курсы, прогресс, история чата, лента, лайки, профиль | GraphQL |
| Вход, регистрация, обновление токена, GitHub, сброс пароля | REST, см. [API.md](API.md#авторизация) |
| Загрузка видео и аватара | REST: `POST /api/v1/shorts`, `PUT /api/v1/me/avatar` |
| Новые сообщения чата в реальном времени | WebSocket, см. [API.md](API.md#чат-урока) |

## Токен

Возьми `accessToken` из `POST /api/v1/auth/login` и отправляй с каждым запросом:

```
Authorization: Bearer <accessToken>
```

Без токена доступна только схема. Если токена нет или он истёк, придёт HTTP `401` с кодом `UNAUTHENTICATED`: обнови токен через `POST /api/v1/auth/refresh` и повтори запрос.

## Флоу: от каталога до «Продолжить»

**1. Каталог.** Фильтр `category` (`ios`, `design`, `backend`) и поиск `search` необязательны.

```graphql
query Courses($category: CourseCategory, $search: String, $after: String) {
  courses(first: 20, category: $category, search: $search, after: $after) {
    edges {
      node { id title category coverUrl lessonsCount totalDurationSec }
    }
    pageInfo { hasNextPage endCursor }
  }
}
```

**2. Курс.** `progress` — мой прогресс, `null` — урок ещё не открывали.

```graphql
query Course($id: ID!) {
  course(id: $id) {
    id title description coverUrl
    lessons {
      id position title durationSec hlsUrl
      progress { positionSec completed }
    }
  }
}
```

**3. Сохранить прогресс.** Возвращается сам урок, поэтому Apollo обновит его в кеше, и экран курса перерисуется без нового запроса.

```graphql
mutation SaveProgress($lessonId: ID!, $positionSec: Int!, $completed: Boolean) {
  saveProgress(lessonId: $lessonId, positionSec: $positionSec, completed: $completed) {
    id
    progress { positionSec completed }
  }
}
```

**4. Продолжить просмотр.** Уроки, которые пользователь открывал, свежие сверху. Пройденные тоже приходят, у них `completed: true`.

```graphql
query ContinueWatching {
  continueWatching {
    course { id title coverUrl }
    lesson { id title durationSec hlsUrl progress { positionSec completed } }
  }
}
```

## Остальное

```graphql
query Messages($lessonId: ID!, $after: String) {
  messages(lessonId: $lessonId, first: 30, after: $after) {
    edges { node { id text createdAt author { id displayName avatarUrl } } }
    pageInfo { hasNextPage endCursor }
  }
}

mutation SendMessage($lessonId: ID!, $text: String!) {
  sendMessage(lessonId: $lessonId, text: $text) { id text createdAt author { id displayName avatarUrl } }
}

query Shorts($after: String) {
  shorts(first: 10, after: $after) {
    edges { node { id videoUrl caption likesCount likedByMe author { id displayName avatarUrl } } }
    pageInfo { hasNextPage endCursor }
  }
}

mutation ToggleLike($shortId: ID!) {
  toggleLike(shortId: $shortId) { id likesCount likedByMe }
}
```

Ещё есть `me`, `profile(id:)`, `updateProfile(displayName:)`, `deleteShort(id:)` и `deleteAccount`. Все поля с описаниями — в GraphiQL, кнопка с книжкой слева.

## Страницы

Возьми `pageInfo.endCursor` и передай его в `after`. Когда `hasNextPage` равен `false`, данных больше нет. `first` — от 1 до 30.

## Ошибки

Ошибка запроса приходит с HTTP `200` в массиве `errors`, смотри `extensions.code`:

| Код | Значит |
| --- | --- |
| `UNAUTHENTICATED` | Нет токена или он истёк. Единственный код с HTTP `401` |
| `BAD_REQUEST` | Ошибка в запросе или аргументах, причина в `message` |
| `NOT_FOUND` | Нет такого урока или шортса |
| `FORBIDDEN` | Нельзя менять чужое |
| `INTERNAL_SERVER_ERROR` | Сломалось на сервере |

Если курса или профиля нет, `course` и `profile` возвращают `null` без ошибки.

## Apollo iOS

Скачай схему и укажи её в `apollo-codegen-config.json`:

```bash
curl -o schema.graphqls https://learnly-backend-ydxa.onrender.com/schema.graphql
```

- Интроспекция открыта без токена, так что `apollo-ios-cli fetch-schema` тоже работает.
- `ID` — это UUID строкой, `DateTime` — дата в ISO 8601.
- Бесплатный сервер засыпает, первый запрос может идти до минуты. Поставь таймаут 90 секунд.
