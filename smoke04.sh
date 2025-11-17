#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${BASE_URL:-http://localhost:8006}"
echo "== Q4 Smoke+: BASE_URL=$BASE_URL"

JQ=${JQ:-jq}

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

# 1) 회원가입/로그인
EMAIL="smoke_q4_${TS}_${RND}@test.com"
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

# 2) 글 기본 플로우
POST_ID=$(curl -sS -X POST "$BASE_URL/posts" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"Q4 첫 글","body":"모델 계층 추가본"}' | $JQ -r '.id')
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
  -d '{"title":"Q4 수정 제목","body":"Q4 수정 본문"}'

COMMENT_ID=$(curl -sS -X POST "$BASE_URL/posts/$POST_ID/comments" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"text":"Q4 댓글"}' | $JQ -r '.id')
echo "COMMENT_ID=$COMMENT_ID"

require_non_null "$COMMENT_ID" "COMMENT_ID"

call POST "$BASE_URL/posts/$POST_ID/like" 200 -H "Authorization: Bearer $TOKEN"

# 3) 유효성/에러 케이스 (Q4는 쿼리/경로 제약 적용 전제)

# 3-1) 로그인 실패 → 401
call POST "$BASE_URL/auth/login" 401 \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"Wrong1!\"}"

# 3-2) 토큰 없이 보호 API → 401
call GET "$BASE_URL/auth/check" 401

# 3-3) limit 음수 → 422
call GET "$BASE_URL/posts?limit=-1" 422

# 3-4) skip 음수 → 422
call GET "$BASE_URL/posts?skip=-5" 422

# 3-5) 제목 빈 값 → 422
call POST "$BASE_URL/posts" 422 \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"", "body":"본문"}'

# 3-6) 댓글 빈 텍스트 → 422
call POST "$BASE_URL/posts/$POST_ID/comments" 422 \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"text":""}'

# 3-7) 존재하지 않는 게시글 → 404
call GET "$BASE_URL/posts/99999999" 404

# 3-8) 타인 권한 체크 (작성자 아님 → 403)
EMAIL2="smoke_q4_b_$(date +%s)@test.com"
PASSWORD2="Aa1!testtest"
NICK2="q4user2"
curl -sS -X POST "$BASE_URL/auth/signup" -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL2\",\"password\":\"$PASSWORD2\",\"nickname\":\"$NICK2\"}" >/dev/null
TOKEN2=$(curl -sS -X POST "$BASE_URL/auth/login" -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL2\",\"password\":\"$PASSWORD2\"}" | $JQ -r '.accessToken')


# (선택) 3-9) 이미지 용량 초과 → 413 기대 (검증을 구현했을 때만 유효)
# dd if=/dev/zero of=./big.bin bs=1M count=6 >/dev/null 2>&1
# call POST "$BASE_URL/posts/$POST_ID/image" 413 \
#   -H "Authorization: Bearer $TOKEN" \
#   -F "file=@./big.bin"
# rm -f ./big.bin

# 4) 정리
call DELETE "$BASE_URL/posts/$POST_ID" 200 -H "Authorization: Bearer $TOKEN"

echo
echo "== Q4 smoke+ done."
