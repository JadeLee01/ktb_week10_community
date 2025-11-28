# FastAPI Community Backend

FastAPI와 HTTP REST 원리를 기반으로 구현한 커뮤니티 백엔드 API입니다.

## Features
- 회원가입 / 로그인 / 인증 (Bearer Token)
- 게시글 CRUD
- 댓글 CRUD
- 좋아요 기능
- 파일(이미지) 업로드
- 공통 에러 핸들링 구조 적용

## Tech Stack
- FastAPI
- Python 3.11
- In-memory storage (dictionary 기반)
- Pydantic (Schema validation)
- Postman (API 테스트)

## Notes
- 데이터베이스는 사용하지 않고, 메모리 기반 저장 방식으로 구현했습니다.
- 모든 API는 Postman 요청 시 예외 처리가 적용되어 있습니다.
