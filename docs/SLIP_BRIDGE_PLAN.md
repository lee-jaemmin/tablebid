# SLIP ↔ TableBid 서버 연결 계획 (v1)

작성일: 2026-12-04 · 상태: **승인 대기 (코드 변경 없음)**
이전 단계로 진행한다. 전체 이전 계획(`docs/SLIP_MIGRATION_PLAN.md`)은 보류하고, 연결이 안정된 뒤 다시 판단한다.

## 0. 목표

SLIP 손님이 SLIP 앱에서 테이블 입찰을 하면 TableBid 직원 앱이 지금처럼 받는다. 확정, 노쇼, 입장 처리도 지금 흐름 그대로 한다.

```text
SLIP 손님 앱 (TableBidPage, BidSheet, MyBidsPage)
   │  supabase.functions.invoke('tablebid-bridge')  ← SLIP 로그인 토큰
   ▼
SLIP Edge Function: tablebid-bridge
   │  로그인 확인 → venues.tablebid_company_id 조회 → 서버 간 비밀키로 호출
   ▼
TableBid FastAPI (gback): 새 /slip/* 엔드포인트
   │  기존 입찰 규칙 함수 재사용 · WebSocket 방송 · 직원 푸시
   ▼
TableBid 직원 앱 (Flutter, 변경 없음)
```

바꾸지 않는 것:
- 직원 앱의 Firebase Auth, FastAPI, WebSocket
- 기존 FastAPI 엔드포인트의 경로, 요청, 응답
- SLIP 기존 테이블과 RPC

---

## 1. 현재 상태 (확인한 사실)

**SLIP (0087, `src/lib/table-bid.ts`)**
- `venues.table_mode='bid'`, `bid_weekdays`, `tablebid_company_id`는 운영자만 설정한다.
- 손님 화면은 완성되어 있다. 데이터는 `tableBidClient`가 주는 **예시 데이터(localStorage)**다.
- `FEATURES.TABLE_BID = "testers"`다. 이 값이 꺼져 있으면 입찰제 업장도 정가 예약으로 열린다. 이것이 롤백 스위치가 된다.
- 클라이언트 인터페이스:
  - `board(venue) → BidBoard{sections, tables[{id,name,section,minPrice,offer,bidCount,off,fixed}], bidEndAt, floorImageUrl}`
  - `myBids() → MyBid[{id,venueId,venueName,tableId,tableName,price,arrival('HH:MM'),name,phone,createdAt,rank,fixed,bidEndAt}]`
  - `place({venue,tableId,price,arrival,name,phone})`
  - `update(id,{price,arrival})`
  - `cancel(id)`
- 손님 이름과 전화번호는 직접 입력한다. **SLIP에는 전화번호 인증이 없다.** 예약 동의는 `RESERVATION_CONSENT_ITEMS`로 받는다.

**TableBid FastAPI (gback)**
- 손님 입찰 경로 `POST /tables/{id}/register-reservation`의 조건:
  - Firebase 토큰
  - `role='customer'`
  - `phone_verified`
- 규칙은 `crud.register_reservation`에 있다:
  - 테이블 행을 잠근다(for update).
  - 손님 식별은 **전화번호**다. 전화번호당 3건, 테이블당 1건.
  - 1등은 가격 내림차순, 같으면 id 오름차순이다.
  - 1등이 바뀌면 이전 1등에게 알림톡을 보낸다.
- 확정(`PATCH /reservations/{id}` `is_fixed=true`)하면 **같은 전화번호의 다른 입찰을 삭제**하고 손님에게 알림톡을 보낸다.
- 손님 수정은 도착 2시간 전부터 거부(409)된다.
- 매일 14:00 KST(APScheduler)에 예약을 전부 삭제하고 테이블을 초기화한다.
- 내 입찰(`GET /mybids`)은 전화번호로 찾는다. 순위는 가격 내림차순, 같으면 생성 시각 순이다.
- `CustomerTableResponse`에는 입찰 수가 없다. SLIP의 `bidCount`를 채우려면 집계가 따로 필요하다.

---

## 2. 변경 내용

### 2-1. FastAPI (`../gback`)

모두 **추가**이고 기존 경로는 건드리지 않는다.

1. **서버 간 인증 의존성** `verify_slip_bridge`
   - `X-Slip-Bridge-Secret` 헤더를 환경변수 `SLIP_BRIDGE_SECRET`과 상수 시간으로 비교한다.
   - SLIP 사용자 ID는 `X-Slip-User-Id` 헤더로 받는다.
2. **새 migration** (gback `supabase/migrations`에 새 순번 추가)
   - `reservations.slip_user_id text NULL` + 인덱스
   - `reservations.source text NULL` (`'slip'` 표시용, 선택)
3. **새 엔드포인트 `/slip/*`** (전부 `verify_slip_bridge`)

   | 메서드·경로 | 동작 | 재사용 |
   |---|---|---|
   | `GET /slip/companies/{company_id}/board` | 섹션, 테이블(시작가, 제공 상품, 입찰 가능, 확정 여부, 입찰 수), 마감 시각, 도면 URL | `get_tables_by_company`, 도면 URL 로직, 입찰 수 집계 쿼리 1회 |
   | `GET /slip/mybids` | `slip_user_id`로 조회, 순위·확정·도착 시각 포함 | `/mybids`의 순위 계산 |
   | `POST /slip/tables/{table_id}/bids` | 입찰 등록 | `_register_reservation_and_broadcast` (직원 WebSocket·푸시 그대로) |
   | `PATCH /slip/bids/{id}` | 가격·도착 시각 수정 | 기존 손님 수정 규칙(2시간 등) |
   | `DELETE /slip/bids/{id}` | 취소 | 기존 삭제 로직 |

4. **식별 규칙**
   - SLIP 손님은 TableBid `users`에 행을 만들지 않는다.
   - 3건 제한, 테이블당 1건, 내 입찰, 수정·삭제 권한은 **`slip_user_id` 기준**으로 판단한다. 전화번호는 인증되지 않은 값이므로 식별에 쓰지 않는다.
   - 기존 함수가 user 객체의 `role`, `phonenumber`, `phone_verified`를 읽는 부분은 구현 전에 한 줄씩 확인하고 최소 변경으로 분기한다.
5. **확정 시 다른 입찰 삭제**
   - 지금은 같은 전화번호 기준으로 지운다.
   - SLIP 입찰이면 **같은 `slip_user_id` 기준**으로 지운다. 이렇게 하면 남의 번호를 입력한 사람 때문에 다른 손님의 입찰이 지워지는 일이 없다.
   - 이 부분만 기존 `crud.update_reservation`을 수정한다(결정 2).
6. **손님 알림** (결정 3)
   - 알림톡은 인증되지 않은 번호로 나간다.
   - 권장: SLIP 입찰은 알림톡 대신 SLIP 앱 알림으로 보낸다. 방법은 FastAPI가 SLIP Edge Function `tablebid-notify`를 비밀키로 호출하고, 그 함수가 `slip_notify`를 실행하는 것이다. 그러면 기존 `send-push`가 SLIP 앱으로 푸시한다.
7. **CORS**: 변경하지 않는다. 브라우저가 아니라 Edge Function이 호출한다.

### 2-2. SLIP (`../club-sync-now`)

SLIP 저장소는 공동 작업자 리뷰를 받는다.

1. **Edge Function `tablebid-bridge`**
   - 시크릿: `TABLEBID_API_URL`, `SLIP_BRIDGE_SECRET`
   - Authorization 헤더로 `auth.getUser()`를 호출해 로그인한 사용자를 확인한다.
   - `action`은 `board`, `mybids`, `place`, `update`, `cancel` 중 하나다.
   - 업장 ID는 클라이언트가 보낸 값을 믿지 않는다. 함수가 직접 `venues`를 읽어 `booking_mode='table' AND table_mode='bid' AND tablebid_company_id IS NOT NULL`인지 확인한다.
   - `company_id ↔ venue_id` 변환도 함수가 한다(MyBid의 `venueId`, `venueName`).
   - FastAPI 오류는 사용자용 한국어 메시지로 바꿔 준다. DB 오류 원문은 노출하지 않는다.
2. **`src/lib/table-bid.ts`**
   - `tableBidClient`의 내부만 `functions.invoke`로 바꾼다. 타입과 화면은 유지한다.
   - `tablebid_company_id`가 없는 업장은 지금처럼 예시 데이터를 보여 줄지, 숨길지 결정이 필요하다(결정 4).
3. **(결정 3 채택 시) Edge Function `tablebid-notify`**
   - 비밀키를 검증한 뒤 `slip_notify(user_id,'tablebid',…)`를 호출한다.
   - 대상 알림: 확정, 1등을 뺏김, 직원이 삭제
4. **개인정보**
   - 이름과 전화번호가 TableBid 서버로 넘어간다.
   - `RESERVATION_CONSENT_ITEMS`와 개인정보처리방침에 제3자 제공 또는 처리위탁 문구가 있는지 확인한다.

### 2-3. TableBid 직원 앱 (이 저장소)

- 손님/공개 화면을 삭제한다. 사용자 지시이고, 손님은 이제 SLIP에서 들어온다.
  - `lib/customer/*` 삭제. 단 `section_chip.dart`는 `widgets/`로 옮긴다.
  - 손님 전용 route page, 모델, api 메서드를 삭제한다.
  - splash, user_type_selection, login, routes의 `/customer` 분기를 정리한다.
- 직원 화면은 그대로 둔다. SLIP 입찰도 같은 `reservations`에 들어가므로 예약 목록, 확정, 노쇼, 입장 처리 흐름이 그대로 동작한다.
- (선택) 예약 카드에 "SLIP" 표시. UI 변경이므로 승인을 받은 뒤에만 한다.

---

## 3. 일정 (2026-12-07 ~ 2027-01-01, 4주)

| 주 | 작업 | 저장소 | 검증 |
|---|---|---|---|
| 1 (12/07) | 손님 코드 삭제, `section_chip` 이동, `/customer` 분기 정리 | tablebid | `flutter analyze`, 직원 로그인 → 홈 → 각 메뉴 회귀 |
| 1 (12/07) | `verify_slip_bridge`, `slip_user_id` migration, `/slip/*` 5개 | gback | `py_compile`, 로컬 DB에서 규칙 시나리오(3건, 테이블당 1건, 동점, 2시간, 마감, 확정 시 삭제) |
| 2 (12/14) | `tablebid-bridge` 함수, `table-bid.ts` 교체 | club-sync-now | 비로그인 거부, 입찰제가 아닌 업장 거부, 다른 사람 입찰 수정·삭제 거부, 잘못된 비밀키 401 |
| 2 (12/14) | (결정 3) `tablebid-notify` + FastAPI 호출부 | 양쪽 | SLIP 앱 푸시 수신 |
| 3 (12/21) | 스테이징 E2E: SLIP 테스터 입찰 → 직원 앱 실시간 수신 → 확정 → SLIP 내 입찰에 확정 표시 → 14시 초기화 | 전체 | iOS/Android, 웹 |
| 3~4 (12/25~12/27) | 파일럿 업장 1곳: 운영자가 `table_mode='bid'`, `tablebid_company_id` 설정. `TABLE_BID="testers"` 상태로 금·토 실운영 | 운영 | 실매장 확인 |
| 4 (12/28) | `TABLE_BID=true` 손님 공개 | club-sync-now | 오류율, 직원 피드백 |

## 4. 롤백

- **즉시**: `FEATURES.TABLE_BID`를 `"testers"` 또는 `false`로 되돌린다. SLIP 입찰제 업장이 정가 예약으로 돌아가고 TableBid는 영향을 받지 않는다.
- **서버**: gback에서 `SLIP_BRIDGE_SECRET`을 빼면 `/slip/*`이 전부 401을 반환한다. 기존 엔드포인트는 바뀐 것이 없다.
- **DB**: `slip_user_id` 컬럼은 nullable 추가라 기존 데이터와 코드에 영향이 없다.
- **직원 앱**: 손님 코드 삭제는 커밋 하나로 묶어서 revert할 수 있게 한다.

## 5. 결정 필요

1. **파일럿 업장**과 `tablebid_company_id` 값. TableBid의 기존 매장 ID를 쓴다.
2. **확정 시 다른 입찰 삭제 기준**: SLIP 입찰은 `slip_user_id` 기준으로 지우는 것을 권장한다. 기존 `crud.update_reservation`을 일부 수정한다.
3. **SLIP 손님 알림**: SLIP 앱 푸시(권장)와 기존 알림톡 중 무엇을 쓸지. 알림톡은 인증되지 않은 번호로 발송된다.
4. **연결되지 않은 입찰제 업장**(`tablebid_company_id` 없음)을 어떻게 보여 줄지: 예시 데이터, 정가 예약, 숨김 중에서 고른다.
5. **SLIP 저장소 변경 권한과 리뷰 방식**. 공동 작업자 커밋이 있는 저장소다.
6. **배포 환경**: gback 스테이징 서버가 있는지(Railway). SLIP 스테이징 Supabase 프로젝트가 있는지.
