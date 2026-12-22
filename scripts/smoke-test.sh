#!/usr/bin/env bash
set -euo pipefail

BASE="${1:-http://localhost:8080}"
API="$BASE/api/v1"
PASSWORD="${DEMO_PASSWORD:-learnly123}"
PASS=0
FAIL=0

json() { python3 -c "import sys, json; d = json.load(sys.stdin); print(eval(sys.argv[1], {'d': d}))" "$1"; }
ok() { echo "  ✅ $1"; PASS=$((PASS + 1)); }
bad() { echo "  ❌ $1"; FAIL=$((FAIL + 1)); }
check() { if [ "$2" == "$3" ]; then ok "$1"; else bad "$1 (expected '$3', got '$2')"; fi; }
status() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

echo "Learnly smoke test → $BASE"

echo "• Health и документация"
check "GET /health" "$(status "$BASE/health")" 200
check "GET /openapi.yaml" "$(status "$BASE/openapi.yaml")" 200
check "GET /docs/ (Swagger UI)" "$(status "$BASE/docs/")" 200

echo "• Авторизация"
login() { curl -s -X POST "$API/auth/login" -H 'Content-Type: application/json' -d "{\"email\":\"$1\",\"password\":\"$PASSWORD\"}"; }
ALICE_SESSION=$(login alice@learnly.test)
ALICE=$(echo "$ALICE_SESSION" | json "d['accessToken']")
ALICE_REFRESH=$(echo "$ALICE_SESSION" | json "d['refreshToken']")
BOB=$(login bob@learnly.test | json "d['accessToken']")
[ -n "$ALICE" ] && [ -n "$ALICE_REFRESH" ] && ok "вход возвращает access- и refresh-токены" || bad "вход"
NEW_ACCESS=$(curl -s -X POST "$API/auth/refresh" -H 'Content-Type: application/json' -d "{\"refreshToken\":\"$ALICE_REFRESH\"}" | json "d['accessToken']")
[ -n "$NEW_ACCESS" ] && ok "обновление по refresh-токену работает" || bad "refresh"
check "повторное использование refresh-токена отклоняется" \
  "$(status -X POST "$API/auth/refresh" -H 'Content-Type: application/json' -d "{\"refreshToken\":\"$ALICE_REFRESH\"}")" 401
ALICE="$NEW_ACCESS"
check "запрос без токена не возвращает курсы" "$(status "$API/courses")" 401
check "запрос с мусорным токеном → 401" "$(status "$API/courses" -H 'Authorization: Bearer nope')" 401

echo "• Каталог"
COURSES=$(curl -s "$API/courses?limit=4" -H "Authorization: Bearer $ALICE")
check "первая страница из 4 курсов" "$(echo "$COURSES" | json "len(d['items'])")" 4
CURSOR=$(echo "$COURSES" | json "d['nextCursor']")
check "вторая страница по курсору" "$(curl -s "$API/courses?limit=4&cursor=$CURSOR" -H "Authorization: Bearer $ALICE" | json "len(d['items'])")" 2
check "фильтр по категории" "$(curl -s "$API/courses?category=design" -H "Authorization: Bearer $ALICE" | json "len(d['items'])")" 2
check "поиск по названию" "$(curl -s "$API/courses?search=swiftui" -H "Authorization: Bearer $ALICE" | json "d['items'][0]['title']")" "SwiftUI с нуля"
COURSE_ID=$(echo "$COURSES" | json "d['items'][0]['id']")
COVER=$(echo "$COURSES" | json "d['items'][0]['coverUrl']")
check "обложка курса отдаётся" "$(status "$COVER")" 200

echo "• Прогресс"
COURSE=$(curl -s "$API/courses/$COURSE_ID" -H "Authorization: Bearer $ALICE")
LESSON_ID=$(echo "$COURSE" | json "d['lessons'][2]['id']")
check "уроки по возрастанию position" "$(echo "$COURSE" | json "[l['position'] for l in d['lessons']] == sorted(l['position'] for l in d['lessons'])")" True
check "у Алисы есть прогресс по 1-му уроку" "$(echo "$COURSE" | json "d['lessons'][0].get('progress', {}).get('completed')")" True
curl -s -X PUT "$API/lessons/$LESSON_ID/progress" -H "Authorization: Bearer $ALICE" -H 'Content-Type: application/json' -d '{"positionSec":10,"completed":false}' > /dev/null
curl -s -X PUT "$API/lessons/$LESSON_ID/progress" -H "Authorization: Bearer $ALICE" -H 'Content-Type: application/json' -d '{"positionSec":42,"completed":false}' > /dev/null
check "повторное сохранение обновляет ту же строку" \
  "$(curl -s "$API/me/progress" -H "Authorization: Bearer $ALICE" | json "[p['positionSec'] for p in d if p['lessonId'] == '$LESSON_ID']")" "[42]"
check "Борис не видит прогресс Алисы" \
  "$(curl -s "$API/courses/$COURSE_ID" -H "Authorization: Bearer $BOB" | json "[l for l in d['lessons'] if l.get('progress')]")" "[]"

echo "• GraphQL"
gql() { curl -s -X POST "$BASE/graphql" -H 'Content-Type: application/json' -H "Authorization: Bearer $1" -d "$2"; }
check "курс с уроками и тем же прогрессом, что в REST" \
  "$(gql "$ALICE" "{\"query\":\"{course(id:\\\"$COURSE_ID\\\"){lessons{progress{positionSec}}}}\"}" | json "d['data']['course']['lessons'][2]['progress']['positionSec']")" 42
check "без токена → 401" "$(status -X POST "$BASE/graphql" -H 'Content-Type: application/json' -d '{"query":"{me{id}}"}')" 401
check "GET /schema.graphql" "$(status "$BASE/schema.graphql")" 200
check "GET /graphiql/" "$(status "$BASE/graphiql/")" 200

echo "• Чат"
MSG=$(curl -s -X POST "$API/lessons/$LESSON_ID/messages" -H "Authorization: Bearer $BOB" -H 'Content-Type: application/json' -d '{"text":"Привет из smoke-теста"}')
check "сообщение создаётся от имени автора токена" "$(echo "$MSG" | json "d['author']['displayName']")" "Борис"
check "пустое сообщение отклоняется" \
  "$(status -X POST "$API/lessons/$LESSON_ID/messages" -H "Authorization: Bearer $BOB" -H 'Content-Type: application/json' -d '{"text":"   "}')" 400
check "история: новые сверху" \
  "$(curl -s "$API/lessons/$LESSON_ID/messages?limit=5" -H "Authorization: Bearer $ALICE" | json "d['items'][0]['text']")" "Привет из smoke-теста"

echo "• Шортсы и лайки"
FEED=$(curl -s "$API/shorts?limit=3" -H "Authorization: Bearer $BOB")
check "лента: 3 шортса" "$(echo "$FEED" | json "len(d['items'])")" 3
SHORT_ID=$(echo "$FEED" | json "d['items'][0]['id']")
VIDEO=$(echo "$FEED" | json "d['items'][0]['videoUrl']")
check "видео поддерживает Range (206)" "$(status -H 'Range: bytes=0-99' "$VIDEO")" 206
BEFORE=$(echo "$FEED" | json "d['items'][0]['likesCount']")
AFTER=$(curl -s -X POST "$API/shorts/$SHORT_ID/like" -H "Authorization: Bearer $BOB" | json "d['likesCount']")
BACK=$(curl -s -X POST "$API/shorts/$SHORT_ID/like" -H "Authorization: Bearer $BOB" | json "d['likesCount']")
check "лайк: +1" "$AFTER" "$((BEFORE + 1))"
check "повторный лайк: обратно" "$BACK" "$BEFORE"

echo "• Загрузка и удаление аккаунта"
TMP_EMAIL="smoke-$(date +%s)@learnly.test"
TMP=$(curl -s -X POST "$API/auth/signup" -H 'Content-Type: application/json' -d "{\"email\":\"$TMP_EMAIL\",\"password\":\"password123\"}" | json "d['accessToken']")
[ -n "$TMP" ] && ok "регистрация сразу выдаёт сессию" || bad "регистрация"
VIDEO_FILE=$(mktemp -t learnly).mp4
curl -s -o "$VIDEO_FILE" "$VIDEO"
UPLOADED=$(curl -s -X POST "$API/shorts" -H "Authorization: Bearer $TMP" -F "video=@$VIDEO_FILE;type=video/mp4" -F "caption=Smoke test")
NEW_SHORT=$(echo "$UPLOADED" | json "d['id']")
NEW_VIDEO=$(echo "$UPLOADED" | json "d['videoUrl']")
check "загрузка шортса" "$(status "$NEW_VIDEO")" 200
check "чужой шортс удалить нельзя" "$(status -X DELETE "$API/shorts/$NEW_SHORT" -H "Authorization: Bearer $BOB")" 403
curl -s -X POST "$API/shorts/$SHORT_ID/like" -H "Authorization: Bearer $TMP" > /dev/null
check "удаление аккаунта" "$(status -X DELETE "$API/auth/account" -H "Authorization: Bearer $TMP")" 204
check "файлы удалённого пользователя удалены" "$(status "$NEW_VIDEO")" 404
check "лайк удалённого пользователя снят" \
  "$(curl -s "$API/shorts?limit=1" -H "Authorization: Bearer $BOB" | json "d['items'][0]['likesCount']")" "$BEFORE"
check "токен удалённого пользователя больше не работает" "$(status "$API/me" -H "Authorization: Bearer $TMP")" 401
rm -f "$VIDEO_FILE"

echo
echo "Итог: $PASS ✅, $FAIL ❌"
[ "$FAIL" -eq 0 ]
