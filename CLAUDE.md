# TableBid 직원용 앱 — 작업 지침

일반 작업 규칙(최소 diff, 범위 통제, Flutter↔FastAPI 계약, 검증, 응답 스타일)은 `AGENTS.md`를 따른다. 이 문서는 **현재 목표와 SLIP 연결 구조**만 다룬다.

## 목표

1. **SLIP과 안정적으로 연결 유지.** SLIP 손님은 SLIP 앱에서 입찰하고, TableBid 직원은 이 앱에서 지금처럼 받는다(확정·노쇼·입장).
2. **서비스 자체의 안정성과 코드 품질.** 실제 매장이 쓰는 서비스다. 새 구조보다 기존 동작 보존과 버그 감소가 우선이다.

Supabase로 전체 이전하는 계획(`docs/SLIP_MIGRATION_PLAN.md`)은 **보류**다. 직원 앱의 Firebase Auth, FastAPI, WebSocket 구조는 그대로 유지한다.

## 저장소

| 저장소 | 역할 | 브랜치 |
|---|---|---|
| `tablebid` (여기) | 직원용 Flutter 앱 | `develop` |
| `../gback` | TableBid FastAPI + SQLAlchemy, 별도 Supabase DB | `develop` → Railway staging 자동 배포, `master` → 운영 |
| `../club-sync-now` | SLIP 손님 앱 (React/Capacitor) + SLIP Supabase | `main`만 있음 (push 시 Vercel 운영 + OTA 배포) |

## SLIP 연결 구조 (메모)

```text
SLIP 손님 앱 (TableBidPage / BidSheet / MyBidsPage)
  │ src/lib/table-bid.ts → tableBidClient
  │ supabase.functions.invoke('tablebid-bridge')  ← SLIP 로그인 토큰
  ▼
SLIP Edge Function: supabase/functions/tablebid-bridge/index.ts
  │ getUser(token)로 SLIP 사용자 확인
  │ venues.tablebid_company_id로 TableBid 매장 찾기
  │ 헤더: X-Slip-Bridge-Secret, X-Slip-User-Id
  ▼
gback FastAPI: /slip/* (main.py "SLIP BRIDGE API" 섹션, 규칙은 crud.py)
  │ 기존 테이블/예약 테이블 사용 · WebSocket 방송 · 직원 푸시
  ▼
TableBid 직원 앱 (이 저장소, 변경 없음)
```

### 엔드포인트 (gback)

| 브리지 action | FastAPI | 비고 |
|---|---|---|
| `board` | `GET /slip/companies/{company_id}/board` | 로그인 불필요. 테이블·최고가·입찰 수·도면 |
| `mybids` | `GET /slip/mybids` | `slip_user_id` 기준, 순위는 `/mybids`와 같음 |
| `place` | `POST /slip/tables/{table_id}/bids` | |
| `update` | `PATCH /slip/bids/{reservation_id}` | 가격/도착시간 |
| `cancel` | `DELETE /slip/bids/{reservation_id}` | 확정 건 취소 시 직원 알림+푸시 |

### 핵심 규칙

- **SLIP 손님은 전화번호가 아니라 `reservations.slip_user_id`로 식별한다.** SLIP에서 번호 인증은 하지만 여러 SLIP 계정이 같은 번호를 쓸 수 있고, 기존 손님(전화번호 기준)과 데이터를 섞지 않기 위해서다. SLIP 건의 전화번호는 직원 표시와 알림톡 발송에만 쓴다.
- 입찰 규칙은 기존 손님 입찰과 같다: 한 사람당 3건, 테이블당 1건, 시작가 이상, 마감 후 불가, 도착 2시간 전부터 수정·취소 불가, 테이블 행 잠금(`with_for_update`).
- 확정하면 같은 손님의 다른 입찰을 삭제한다. SLIP 건은 `slip_user_id`로, 기존 건은 전화번호로 찾고 서로 섞지 않는다(`crud.delete_fixed_users_reservations`).
- SLIP 건도 예약에 적힌(SLIP에서 인증된) 번호로 알림톡을 보낸다: 확정, 낙찰 밀림, 직원의 테이블 이동. SLIP 손님 푸시는 아직 없다.
- 매일 14:00 KST 초기화는 SLIP 건도 함께 지운다. SLIP의 입찰 영업일은 서울 시각 −14시간이다.
- 오류 문구는 브리지 `toMessage`가 SLIP의 기존 한국어 문구로 바꾼다. 서버 `detail`을 바꾸면 이 매핑도 같이 확인한다.

### 설정값

| 위치 | 값 |
|---|---|
| gback Railway (staging/운영 각각) | `SLIP_BRIDGE_SECRET` — 없으면 `/slip/*`만 503, 나머지는 정상 |
| SLIP Supabase Secrets (`cjgigkkcxbotbaqcxhaa`, SLIP1, 운영 프로젝트 하나뿐) | `TABLEBID_API_URL`, `SLIP_BRIDGE_SECRET` (연결할 gback과 같은 값) |
| SLIP `venues` (운영자 설정) | `booking_mode='table'`, `table_mode='bid'`, `bid_weekdays`, `tablebid_company_id` = gback `companies.id` |
| gback DB | `reservations.slip_user_id` (migration `20261207000000_…`) |

- SLIP은 한 번에 gback **하나**에만 붙는다(`TABLEBID_API_URL`). 현재는 staging(`https://gback-staging.up.railway.app`), 개발 OASIS `f3dfae72-1773-414e-828d-fd52f1bb2ae1`.
- staging과 운영의 `SLIP_BRIDGE_SECRET`은 다른 값을 쓴다. 비밀값은 채팅·코드·로그에 남기지 않는다.
- `tablebid_company_id`는 환경별로 다르다. 운영 전환 시 업장 설정도 운영 매장 ID로 바꾼다.

### 끄는 법 (롤백)

1. SLIP `FEATURES.TABLE_BID` 끄기 → 입찰제 업장이 정가 예약으로 돌아감
2. Railway `SLIP_BRIDGE_SECRET` 삭제 → `/slip/*` 503
3. 업장의 `tablebid_company_id` 비우기 → 그 업장만 예시 데이터로

`slip_user_id`는 nullable이라 기존 데이터·기존 API에 영향이 없다.

### 배포 순서 (운영)

1. gback 운영 DB에 migration 적용 (**먼저**. 컬럼 없이 배포하면 예약 API 전부 500)
2. `feature/slip-bridge` → `master` 배포, 운영 Railway에 새 비밀값
3. SLIP Secrets 교체 후 `supabase functions deploy tablebid-bridge` (전체 함수 배포 워크플로 말고 단일 배포)
4. SLIP `feature/tablebid-bridge` → `main` (Vercel/OTA 운영 반영)

## 품질 원칙 (이 프로젝트에서 특히)

- **계약은 3곳이다.** `/slip/*`를 바꾸면 gback, SLIP 브리지(`index.ts`), SLIP 클라이언트(`table-bid.ts`)를 함께 확인한다. 직원 앱 API는 gback과 Flutter 양쪽을 본다.
- 입찰·확정·취소처럼 돈과 순위가 걸린 로직은 `crud.py`의 한 곳에서만 처리하고, 동시성(행 잠금)과 동점 순위 규칙을 바꾸지 않는다.
- 기존 전화번호 기반 손님 로직과 SLIP 로직이 서로의 데이터를 건드리지 않게 한다.
- 시간은 DB에서 UTC(timezone-aware), 표시와 영업일 계산은 Asia/Seoul. naive datetime 비교에 주의한다(`_as_utc`).
- Flutter는 현재 구조(StatefulWidget/setState, `lib/services/*_api.dart`의 `http`)를 유지한다. 구조 전환은 요청이 있을 때만 한다.
- 손님용 화면(`lib/customer/` 등)은 제거 후보다. 지울 때는 직원 화면이 쓰는 위젯(예: `section_chip.dart`)과 라우팅(splash, user_type_selection, login의 `/customer` 분기)을 먼저 확인한다.
- 비밀값(Railway env, service_role, Firebase 서비스 계정)은 클라이언트·저장소·채팅에 넣지 않는다.
/
## 알려진 남은 일·위험

- SLIP 손님 푸시가 없다(알림톡만 감) → 필요하면 SLIP `send-push`에 맞춘 `tablebid-notify`.
- 확정 시 직원 앱에 보내는 `reservation_deleted` 대상(`main.py` 예약 수정 API)은 전화번호만으로 고른다. 실제 삭제(`crud.delete_fixed_users_reservations`)는 SLIP을 `slip_user_id`로 고르므로, 같은 번호를 쓰는 다른 예약이 직원 화면에서만 사라졌다가 새로고침하면 다시 보인다. 기준을 맞춰야 한다.
- 노쇼 처리 시 고객 카운트가 전화번호 기준으로 올라간다(SLIP 손님은 해당 없음/부정확).
- 엔드투엔드 테스트(SLIP 미리보기 입찰 → 직원 앱 표시 → 확정 반영)는 staging에서 확인 후 운영 전환.
- 상세 배경: `docs/SLIP_BRIDGE_PLAN.md`, 도메인: `docs/CODEX_CONTEXT.md`.

## 검증

- Flutter: 바꾼 파일만 `dart format`, `flutter analyze`
- gback: `python -m py_compile <파일>`, `/slip/*`는 비밀값 없이 401/503 확인
- SLIP: `npx tsc --noEmit`, eslint. vitest는 Node 25 환경 문제로 기존부터 일부 실패
- 확인하지 못한 것은 완료로 보고하지 않는다.
