#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${BASE_URL:-http://localhost:8005}"
echo "== Q2 Smoke+: BASE_URL=$BASE_URL"

JQ=${JQ:-jq}

# 유틸: 상태코드와 본문을 함께 보여주는 래퍼
call() {
  local method="$1"; shift
  local url="$1"; shift
  local expect="${1:-}"; shift || true

  echo
  echo "---- $method $url"
  set +e
  resp=$(curl -sS -X "$method" "$url" -D - "$@" )
  code=$(printf "%s" "$resp" | sed -n '1 s/.* \([0-9][0-9][0-9]\).*/\1/p')
  body=$(printf "%s" "$resp" | sed -n '1,/^\r$/d')
  set -e

  echo "HTTP $code"
  if command -v $JQ >/dev/null 2>&1; then
    printf "%s" "$body" | $JQ . || printf "%s" "$body"
  else
    printf "%s" "$body"
  fi

  if [[ -n "${expect:-}" ]]; then
    if [[ "$code" != "$expect" ]]; then
      echo "!! 기대 상태코드 $expect 이지만 실제 $code"
    else
      echo "✓ 기대 상태코드 $expect OK"
    fi
  fi
}

require_non_null() {
  local value="$1"
  local label="$2"
  if [[ -z "$value" || "$value" == "null" ]]; then
    echo "!! ${label} 없음(이전 단계 실패). 스크립트를 중단합니다."
    exit 1
  fi
}

# 0) 헬스
call GET "$BASE_URL/health" 200

TS="$(date +%s%N)"
RND="${RANDOM}"

# 1) 회원가입/로그인 기본 플로우
EMAIL="smoke_q2_${TS}_${RND}@test.com"
PASSWORD="Aa1!testtest"
NICK="u$(echo -n "${TS}_${RND}" | md5 | cut -c1-9)"
call POST "$BASE_URL/auth/signup" 201 \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\",\"nickname\":\"$NICK\"}"

TOKEN=$(curl -sS -X POST "$BASE_URL/auth/login" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\"}" | $JQ -r '.accessToken')
echo "TOKEN=$TOKEN"

require_non_null "$TOKEN" "TOKEN"

call GET "$BASE_URL/auth/check" 200 -H "Authorization: Bearer $TOKEN"

# 2) 게시글 기본 플로우
POST_ID=$(curl -sS -X POST "$BASE_URL/posts" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"첫 글","body":"본문입니다"}' | $JQ -r '.id')
echo "POST_ID=$POST_ID"

require_non_null "$POST_ID" "POST_ID"

# 두 번째 사용자 생성
EMAIL2="smoke_b_${TS}_${RND}@test.com"
NICK2="u$((TS%1000000000))"
curl -sS -X POST "$BASE_URL/auth/signup" -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL2\",\"password\":\"$PASSWORD\",\"nickname\":\"$NICK2\"}" >/dev/null

# 로그인해서 TOKEN2 획득 + 가드
TOKEN2=$(curl -sS -X POST "$BASE_URL/auth/login" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL2\",\"password\":\"$PASSWORD\"}" | $JQ -r '.accessToken')
echo "TOKEN2=$TOKEN2"
require_non_null "$TOKEN2" "TOKEN2"

# TOKEN2로 원글 수정 시도 → 여기서 403 기대
call PUT "$BASE_URL/posts/$POST_ID" 403 \
  -H "Authorization: Bearer $TOKEN2" \
  -H "Content-Type: application/json" \
  -d '{"title":"남이 수정","body":"남이 수정"}'

call GET "$BASE_URL/posts?skip=0&limit=20" 200
call GET "$BASE_URL/posts/$POST_ID" 200
call PUT "$BASE_URL/posts/$POST_ID" 200 \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"수정된 제목","body":"수정된 본문"}'

COMMENT_ID=$(curl -sS -X POST "$BASE_URL/posts/$POST_ID/comments" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"text":"댓글입니다"}' | $JQ -r '.id')
echo "COMMENT_ID=$COMMENT_ID"

require_non_null "$COMMENT_ID" "COMMENT_ID"

call POST "$BASE_URL/posts/$POST_ID/like" 200 -H "Authorization: Bearer $TOKEN"

# 3) 유효성/에러 케이스

# 3-1) 로그인 실패 (잘못된 비번) → 401
call POST "$BASE_URL/auth/login" 401 \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"Wrong1!\"}"

# 3-2) 토큰 없이 보호 API → 401
call GET "$BASE_URL/auth/check" 401

# 3-3) 잘못된 쿼리(limit 음수) → Q2는 기본 구현상 200([])일 수 있음 (통지만)
call GET "$BASE_URL/posts?limit=-1" 422 || echo "Q2는 422가 아닐 수 있어요(빈 배열 가능)."

# 3-4) 잘못된 바디(제목 너무 짧음) → 422 기대
call POST "$BASE_URL/posts" 422 \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"", "body":"본문"}'

# 3-5) 댓글 빈 텍스트 → 422 기대
call POST "$BASE_URL/posts/$POST_ID/comments" 422 \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"text":""}'

# 3-6) 존재하지 않는 게시글 → 404
call GET "$BASE_URL/posts/99999999" 404

# 3-7) 타인 권한 체크 (작성자 아님 → 403)
EMAIL2="smoke_q2_b_$(date +%s)@test.com"
PASSWORD2="Aa1!testtest"
NICK2="q2user2"
curl -sS -X POST "$BASE_URL/auth/signup" -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL2\",\"password\":\"$PASSWORD2\",\"nickname\":\"$NICK2\"}" >/dev/null
TOKEN2=$(curl -sS -X POST "$BASE_URL/auth/login" -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL2\",\"password\":\"$PASSWORD2\"}" | $JQ -r '.accessToken')


# 4) 정리: 삭제는 원작성자 토큰으로
call DELETE "$BASE_URL/posts/$POST_ID" 200 -H "Authorization: Bearer $TOKEN"

echo
echo "== Q2 smoke+ done."
