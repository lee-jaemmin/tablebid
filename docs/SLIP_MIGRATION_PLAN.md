# TableBid 직원용 앱 → SLIP Supabase 통합 계획 (v2)

작성일: 2026-12-04 · 브랜치: `withslip` · 상태: **보류** — 2026-12-04 결정으로 서버 연결(`docs/SLIP_BRIDGE_PLAN.md`)을 먼저 진행

## 0. 확정된 결정 (2026-12-04)

| # | 결정 |
|---|---|
| 1 | **B안**: TableBid 직원 UI·흐름은 그대로. FastAPI(`../gback`)의 백엔드 기능 전체를 SLIP Supabase로 옮긴다 |
| 2 | 손님 입찰은 **SLIP**에서 받는다 (SLIP 0087, `src/lib/table-bid.ts`). 업장은 TableBid 직원 앱에서 받는다 |
| 4 | 푸시는 SLIP의 기존 `send-push` 함수 방식에 맞춘다 |
| 5 | 기존 TableBid 데이터와 Firebase 계정은 옮기지 않는다. **새로 시작** |

참고 소스: SLIP `../club-sync-now`(migration 적용 순서는 `supabase/migrations` → `drizzle/migrations 0000~0087`), FastAPI `../gback`(`main.py` 103개 엔드포인트, `models.py` 18개 테이블, APScheduler 2개 작업).

---

## 1. SLIP 0087 테이블 입찰과 TableBid의 관계

SLIP 쪽에서 이미 정해 둔 것:
- `venues.table_mode`(`fixed`/`bid`), `venues.bid_weekdays`(기본 금·토), `venues.tablebid_company_id`(text). 세 값 모두 **SLIP 운영자만** 바꾼다.
- 입찰 요일 밤에는 손님의 '테이블 예약' 버튼이 `/table/:id/bid`로 연결된다. 정가 예약 달력에서는 그 요일이 빠진다.
- 손님 화면은 `TableBidPage`, `BidSheet`, `MyBidsPage`다. 지금은 `tableBidClient`가 **예시 데이터(localStorage)**를 쓴다. 그래서 `FEATURES.TABLE_BID = "testers"`로 운영자에게만 보인다.
- 연동 대상으로 적어 둔 TableBid API: `GET /public/companies/{id}/tables`, `/companies/{id}/floor-image-url`, `POST /tables/{id}/register-reservation`, `PATCH`/`DELETE /reservations/{id}`, `GET /mybids`.
- 테이블별 시작가, 입찰 켜고 끄기(VIP·단골), 마감 시각, 메뉴, 1등 확정은 **TableBid 직원 앱이 담당**한다.
- 규칙: 시작가 이상이어야 한다. 같은 금액이면 먼저 넣은 입찰이 앞선다. 동시에 3건까지, 테이블당 1건. 도착 2시간 전부터는 수정·취소할 수 없다. 매일 14시(서울)에 초기화한다. 결제는 현장에서만 한다.

**B안에서의 연결 방식:** TableBid 데이터가 SLIP DB에 함께 들어가므로 SLIP의 `tableBidClient`는 FastAPI가 아니라 **Supabase RPC를 호출**하도록 바뀐다.
- 업장 식별은 `venues.id`(uuid)를 그대로 쓴다. 새로 시작하므로 `tablebid_company_id`는 필요 없다. 이 컬럼은 건드리지 않는다.
- SLIP의 `src/lib/table-bid.ts` 교체는 SLIP 저장소에서 하는 작업이다. 함수 이름과 반환 모양은 이미 정의된 `BidBoard`/`BidTable`/`MyBid` 타입에 맞춘다.

---

## 2. 직원 역할 (질문 3에 대한 답)

TableBid(`gback`)의 역할은 **owner / admin / user 세 가지**다. `customer`는 손님용이라 이번에 없어진다.

| 역할 | 할 수 있는 일 (gback 기준) |
|---|---|
| owner (업장당 1명) | 아래 전부, 직원 관리(admin↔user 전환, 내보내기, 소유자 양도), 초대코드 카드 |
| admin | 도면 이미지 등록·교체, 업장 정보성 작업 (`role in {owner, admin}` 검사) |
| user | 테이블·예약·구매내역·히스토리·메뉴 등 일반 운영 |

SLIP에는 역할 구분이 없다. `venue_managers`에 들어 있으면 그 업장의 담당자이고(`is_venue_manager`), 그 외에는 전역 관리자(`user_roles.admin`)뿐이다. 담당자는 운영자만 등록한다.

**제안:**
- 새 migration으로 `venue_managers`에 `role text NOT NULL DEFAULT 'owner' CHECK (role IN ('owner','admin','user'))` 컬럼을 추가한다. 추가만 하므로 SLIP 웹에는 영향이 없다. 기존 담당자 행은 owner가 된다.
- 그러면 SLIP의 기존 RLS와 RPC(`is_venue_manager`)가 TableBid 직원 전원에게 그대로 적용된다. TableBid 전용 RPC는 필요할 때 역할을 추가로 검사한다.
- 초대코드는 새 테이블 `tb_invite_codes`와 RPC `tb_join_with_code`, `tb_regenerate_invite_code`로 처리한다.
- 업장 생성(`POST /companies`)은 SLIP에서 운영자 권한이다. 그래서 업장은 **운영자가 만들고 owner를 지정**(`add_venue_manager_by_email`)한다. 직원 앱의 업장 생성 버튼은 남기되 "운영자에게 요청" 흐름으로 바꿀지 결정이 필요하다(아래 결정 A).
- 주의할 점: user 역할 직원도 `is_venue_manager`가 참이 된다. 따라서 SLIP `/manage`에서 상품·일시정지 같은 화면을 쓸 수 있다. 이를 막으려면 SLIP RPC를 고쳐야 하므로 지금은 허용으로 둔다(결정 B).

---

## 3. 새 Supabase 스키마 (SLIP DB에 추가, `tb_` 접두사)

SLIP 기존 테이블 이름과 겹치지 않는 것을 확인했다. 모든 테이블은 `venue_id uuid → venues`를 갖는다. RLS는 `is_venue_manager(auth.uid(), venue_id) OR has_role(auth.uid(),'admin')`이다. 상태를 바꾸는 작업은 RPC로만 한다.

| gback 테이블 | 새 테이블 | 비고 |
|---|---|---|
| companies (sections, invite_code, floor image, insta) | `venues` + `tb_venue_settings`(sections text[], insta, floor_image_url) + `tb_invite_codes` | venues는 운영자 전용 쓰기라 별도 테이블을 둔다 |
| users (role, company_id, fcmtoken, tablecardfields, is_push_on…) | `venue_managers.role` + `tb_staff_prefs`(user_id, card_fields, is_push_on, display_name) | 토큰은 SLIP `push_tokens` |
| table_master | `tb_tables` | 착석 상태, 타이머, 합석(group/master), 입찰 설정(least_bid_price, offer_products, bid_available, bid_end_at) |
| reservations (+bid_histories) | `tb_reservations`(+`tb_bid_histories`) | `user_id`(SLIP 손님 uuid, 직원 등록이면 null), bid_price, reservation_time, is_fixed, fixed_at, arrival_at |
| table_text_purchases / _histories | `tb_text_purchases`, `tb_text_purchase_histories` | |
| table_histories, table_history_purchases | `tb_table_histories`, `tb_table_history_purchases` | |
| item_categories, items, set_menus, set_menu_items | `tb_menu_categories`, `tb_menu_items`, `tb_set_menus`, `tb_set_menu_items` | SLIP `venue_menu_items`(정가 테이블 예약용)와는 별개로 둔다(결정 C) |
| notifications | `tb_venue_notifications` | 업장 단위 알림 내역 |
| bid_list, table_purchases, table_purchases_log, log_histories, reservation_purchases | **옮기지 않음** | Flutter에서 사용처가 없거나 도달할 수 없는 화면에서만 쓰인다 |

예약(입찰) RPC. 규칙은 gback `crud.register_reservation` 등을 그대로 옮긴다. 이식할 때 원본을 한 줄씩 대조한다.
- 손님(SLIP): `tb_bid_board(_venue_id)` — 개인정보 없이 입찰 수와 상태만 준다. 그 밖에 `tb_place_bid`, `tb_update_bid`, `tb_cancel_bid`, `tb_my_bids`(`user_id = auth.uid()`)가 있다.
- 직원: `tb_fix_reservation`/`tb_unfix_reservation`(확정·해제), `tb_delete_reservation`, `tb_no_show`, `tb_check_in`(테이블 착석으로 전환), `tb_staff_register_reservation`, `tb_set_bid_end_at`, `tb_allow_all_bids`.
- 테이블 운영: `tb_table_in`, `tb_table_out`(히스토리 생성), `tb_re_register`, `tb_move_table`, `tb_set_timer`/`tb_clear_timer`, `tb_update_table`. 테이블 이름·섹션 CRUD는 직접 쓰기와 RLS로 처리한다.
- 주기 작업(gback APScheduler → pg_cron):
  - 14:00 KST 일일 초기화: `reset_daily_state`가 사용 중인 테이블을 모두 퇴장 처리한다.
  - 30초마다 타이머 만료 알림. pg_cron은 초 단위를 지원하지만 1분 단위로 충분한지 결정이 필요하다.

---

## 4. 푸시: SLIP `send-push`에 맞추기

`send-push`의 현재 동작:
- `user_notifications`에 행이 INSERT되면 트리거가 이 함수를 호출한다. 함수는 `push_tokens`에 있는 그 사용자의 토큰으로 보낸다.
- Android는 FCM v1을 쓴다. SLIP Firebase 서비스 계정을 사용하고 채널은 `slip_default`다.
- iOS는 APNs로 직접 보낸다. topic은 `APNS_BUNDLE_ID`이고 기본값은 `kr.slip.app`이다.

TableBid 앱(`com.lee.tablebid`, Firebase 프로젝트 `tablebid-4e1f4`)이 여기에 맞추려면:

| 플랫폼 | 함수 수정 없이 가능한가 | 방법 |
|---|---|---|
| Android | **가능** | SLIP Firebase 프로젝트에 Android 앱 `com.lee.tablebid`를 추가한다. 앱은 그 프로젝트의 `google-services.json`을 쓰고, `slip_default` 채널을 만들고, `register_push_token(_token, 'android')`를 호출한다 |
| iOS | **불가** | APNs topic이 앱 번들 ID와 같아야 한다. `kr.slip.app`으로는 TableBid 앱에 보낼 수 없다. 최소 변경안: 새 migration에서 `push_tokens.platform`에 `'ios_tablebid'`를 허용하고, `send-push`가 그 값이면 topic `com.lee.tablebid`를 쓰게 한다(약 10줄). 같은 Apple 팀이면 APNs 키를 그대로 쓸 수 있다 |

함께 생기는 일:
- 직원용 알림을 보내려면 `slip_notify(user_id, kind, title, body, link)`를 부르는 **새 트리거**가 필요하다. 대상 알림은 테이블 입장·퇴장, 타이머, 확정 예약 취소, 새 입찰이다. 같은 내용은 `tb_venue_notifications`(업장 내역)에도 남긴다.
- `user_notifications`는 사람 단위다. 그래서 같은 계정으로 SLIP 앱에 로그인하면 SLIP 알림 목록에도 이 알림이 보인다. 한 기기 토큰은 마지막 로그인 사용자에게 넘어간다.
- Firebase 프로젝트를 SLIP 것으로 바꾸면 기존 `tablebid-4e1f4`의 Firestore `config/app_version`(강제 업데이트)을 읽을 수 없다. 이 값은 Supabase 테이블로 옮긴다.
- gback의 Solapi 알림톡(손님에게 보내던 확정·취소 안내)은 SLIP 손님 알림(`user_notifications` → SLIP 앱 푸시)으로 대체한다. 알림톡을 유지하려면 비밀키 때문에 새 Edge Function이 필요하다(결정 D).

---

## 5. Flutter 쪽 변경 범위

- **삭제**:
  - `lib/customer/*`. 단 `section_chip.dart`는 직원 화면 6곳에서 쓰므로 `widgets/`로 옮긴다.
  - `route/company_route_page.dart`, `route/bid_list_route_page.dart`, `my_bid_api`, `my_bid_model`.
  - 공용 api 파일 안의 손님 전용 메서드.
  - `customer_table_model`, `customer_reservation_model`.
  - splash, user_type_selection, login, routes에 있는 `/customer` 분기.
- **유지**: 직원 화면, 위젯, 문구, 레이아웃 전부.
- **교체**:
  - 화면이 `XxxApi()`를 직접 호출하는 구조다. 그래서 각 `*_api.dart`의 public 메서드 시그니처와 반환 모델은 그대로 두고 내부만 Supabase로 바꾼다. 화면 수정은 최소로 한다.
  - FastAPI 구현은 `--dart-define BACKEND=fastapi|supabase`로 전환할 수 있게 남겨 둔다.
- **인증**: Firebase Auth를 Supabase Auth로 바꾼다. 이메일, 카카오(OAuth), 애플을 지원하고 딥링크는 `com.lee.tablebid://auth-callback`이다. 지금 쓰는 "카카오 uid로 만든 비밀번호" 우회 방식은 쓰지 않는다.
- **실시간**: WebSocket을 Supabase Realtime(`tb_tables`, `tb_reservations`의 postgres_changes, RLS 적용)으로 바꾼다. 매장 여러 기기가 동시에 쓰는 화면이라 폴링으로는 기존 UX를 유지하기 어렵다(결정 E).
- **모델 id 타입**: `ReservationModel.id`가 `int`다. uuid로 바꿀지, `bigint identity`로 int를 유지할지 결정해야 한다. 기존 모델을 유지하려면 `tb_reservations.id`를 bigint로 두는 것을 권장한다.

---

## 6. 기능 대응표

상태는 전부 `미착수`. 권한은 특별히 적지 않으면 "담당 업장(is_venue_manager) + RPC 내부 검사"다.

| 기능 | Flutter 호출 위치 | 기존 FastAPI API | SLIP 대상 | 변경 방식 | 권한/RLS | 테스트 |
|---|---|---|---|---|---|---|
| 손님 화면 | `lib/customer/*`, 손님 route page | `/companies`, `/public/*`, `/customer/*`, `/mybids`, `/reservations-under` 등 | (SLIP 손님 앱이 대체) | 제거 | — | analyze, 직원 흐름 회귀 |
| 로그인/세션 | login, signup, existing_user_login, password_reset, splash | `PUT /users/me` | Supabase Auth | SDK | Auth | 로그인·로그아웃·세션 만료·재실행 |
| 직원 여부/역할/업장 | `routes.dart`, `home_screen`, `setting_screen` | `GET /users/{id}` | `venue_managers`(+role) | 직접조회(`user_id = auth.uid()`) | 본인 행 | 비담당자·손님·비로그인 차단 |
| 직원 개인 설정 | `setting_screen`, `notification_bell` | `PATCH /users/{id}` | `tb_staff_prefs` | 신규 테이블 | 본인 행 | — |
| 초대코드 합류/재발급 | `company_entry_screen`, `invite_code_card` | `/join-with-code`, `/regenerate-invite-code` | `tb_invite_codes` | 신규 RPC | owner | 잘못된 코드, 중복 합류 |
| 업장 생성 | `company_entry_screen` | `POST /companies` | venues(운영자) | 결정 A | 관리자 | — |
| 직원 관리 | `staff_management_screen` | `/companies/{id}/users`, `/change-role`, `/remove`, `/change-owner` | `venue_managers` | 신규 RPC | owner | 권한 상승 거부 |
| 업장 정보·섹션·인스타 | `home_screen`, `table_management_screen` | `/companies/{id}`, `/add-section` 등, `/upload-insta` | venues + `tb_venue_settings` | 직접조회 + 신규 RPC | owner/admin | — |
| 도면 이미지 | `company_floor_image` | `/floor-image(-url)` | Storage `venue-images` | 기존 Storage 정책. 경로는 `packages/<venue_id>/floor-<uuid>`(기존 정책 경로 안). public URL | can_manage_package_image | 타 업장 경로 업로드 거부 |
| 테이블 CRUD | `admin_table_grid`, `admin_table_card` | `/tables` POST/PATCH/DELETE | `tb_tables` | 직접 쓰기 | RLS | — |
| 테이블 목록/실시간 | `home_screen`, `reservation_screen` 등 | `GET /companies/{id}/tables`, WS | `tb_tables` + Realtime | 직접조회 | RLS | 다기기 동기화 |
| 착석·타이머·퇴장·재등록·이동 | `information_window`, `move_table_gridview`, `reregister_*` | `PATCH /tables/{id}`, `/out`, `/re-register`, `/table-move` | `tb_*` | 신규 RPC | RPC | 동시 수정, 중복 탭 |
| 구매내역 | `text_purchase_screen`, `history_gridview` | `/text-purchases*` | `tb_text_purchases` | 직접 쓰기 | RLS | — |
| 히스토리 | `history_screen`, `history_gridview` | `/tables/{id}/histories`, `/histories/{id}/*` | `tb_table_histories` 등 | 직접조회 | RLS | 서울 기준 시간대 |
| 메뉴/세트메뉴 | `menu_screen`, `inactive_menu_screen`, `set_menu_create_screen`, `menu_window` 등 | `/categories`, `/items`, `/set-menus`, `/menu-cache` | `tb_menu_*` | 직접 쓰기 | RLS | — |
| 예약(입찰) 목록 | `reservation_screen`, `reservation_list_screen` | `GET /tables/{id}/reservations`, WS | `tb_reservations` + Realtime | 직접조회 | RLS(업장) | 타 업장 0건 |
| 확정·해제·삭제·노쇼·입장 | `reservation_list_screen` | `PATCH/DELETE /reservations/{id}`, `/no-show`, `/check-in` | `tb_*` | 신규 RPC | RPC | 중복 탭, 손님 알림 |
| 직원 직접 예약 | `reservation_alert` | `POST /staff/tables/{id}/register-reservation` | `tb_staff_register_reservation` | 신규 RPC | RPC | — |
| 입찰 설정 | `bid_price_alert`, `reservation_screen` | `PATCH /tables/{id}`, `/set-tables-bid-end-at`, `/allow-all-bids` | `tb_tables` | 신규 RPC | RPC | — |
| 손님 입찰 (SLIP) | — (SLIP `tableBidClient`) | `/public/companies/{id}/tables`, `POST /tables/{id}/register-reservation`, `/mybids` | `tb_bid_board`, `tb_place_bid` 등 | 신규 RPC (+SLIP 저장소 수정) | 손님 본인(`user_id = auth.uid()`) | 3건 제한, 동점, 2시간 규칙, 마감 |
| 업장 알림 내역 | `notification_screen` | `GET /companies/{id}/notifications` | `tb_venue_notifications` | 직접조회 | RLS | — |
| 푸시 토큰 | login, setting | `PATCH /users/{id}` fcmtoken | `register_push_token`/`unregister_push_token` | 기존 RPC | RPC | iOS/Android 실기기 |
| 직원 푸시 발송 | (서버) | `firebase_push` | 트리거 → `slip_notify` → 기존 EF `send-push` | 신규 트리거 + send-push iOS topic 수정 | — | 실기기 |
| 손님 알림 | (서버) | Solapi 알림톡 | `slip_notify` → SLIP 앱 | 신규 트리거 (결정 D) | — | — |
| 일일 초기화·타이머 알림 | (서버) | APScheduler | pg_cron + DB 함수 | 신규 | — | 시간 경계 |
| 강제 업데이트 | `splash_screen` | Firestore `config/app_version` | 신규 설정 테이블 | 직접조회 | anon select | — |
| 주소 검색 | `address_screen` | 외부 juso API | — | 유지(결정 A에 따름) | — | — |

---

## 7. 13주 계획 (2026-12-07 ~ 2027-03-05)

각 주는 다음 순서로 진행한다: 구현 → `dart format`(변경 파일만) → `flutter analyze` → 관련 테스트 → 실계정 검증(담당 업장 / 타 업장 / 일반 손님 / 비로그인). migration은 새 순번만 추가한다. 적용은 로컬·스테이징 Supabase에서 먼저 한다.

| 주 | 목표 | 선행 조건 | 테스트 |
|---|---|---|---|
| 1 (12/07) | 손님 코드 제거, `section_chip` 이동, `/customer` 분기 정리 | — | analyze, 직원 흐름 회귀 |
| 2 (12/14) | 스키마 설계 확정(§3, 결정 A~F), migration 초안 리뷰 | gback 모델 전수 대조 | SQL 리뷰 |
| 3 (12/21) | migration 1: `venue_managers.role`, `tb_venue_settings`, `tb_staff_prefs`, `tb_invite_codes` + RPC. Flutter `supabase_flutter`, env 설정, 공통 오류 변환 | 스테이징 Supabase | RLS 테스트 SQL |
| 4 (12/28) | Supabase Auth(이메일·카카오·애플), 딥링크, 라우터 가드를 `venue_managers` 기준으로 교체, 초대코드 합류, 직원 관리 | OAuth redirect 등록 | 역할별·타 업장·비로그인 |
| 5 (01/04) | migration 2: `tb_tables`, 메뉴 4종, 텍스트 구매내역. 테이블 CRUD, 메뉴 화면 | 3주차 | CRUD·RLS |
| 6 (01/11) | 테이블 운영 RPC(착석·퇴장·히스토리·재등록·이동·타이머), Realtime 전환 | 결정 E | 다기기 동시성, 중복 탭 |
| 7 (01/18) | migration 3: `tb_reservations`, `tb_bid_histories`. 직원 예약 RPC와 화면 연결 | gback 규칙 대조표 | 상태 전이, 중복 탭 |
| 8 (01/25) | 손님 입찰 RPC(`tb_bid_board`, `tb_place_bid` 등), SLIP `tableBidClient` 교체(SLIP 저장소) | SLIP 쪽 작업 승인 | 3건·동점·2시간·마감·14시 |
| 9 (02/01) | pg_cron: 14시 초기화, 타이머 알림. 도면 이미지 Storage, 강제 업데이트 테이블 | — | 시간 경계 |
| 10 (02/08) | 푸시: SLIP Firebase에 Android 앱 등록, `send-push` iOS topic 수정, 직원·손님 알림 트리거, `tb_venue_notifications` | 결정 F, Apple 팀 확인 | iOS/Android 실기기 |
| 11 (02/15) | 오류·빈 목록·네트워크 실패 UI 점검, 세션 만료, 회귀 전체 | — | 전체 |
| 12 (02/22) | 파일럿 업장 1곳: 운영자가 venue와 owner 지정, `table_mode='bid'`, `TABLE_BID` 테스터 공개 | 롤백 리허설 | 실매장 금·토 운영 |
| 13 (03/01) | 전체 전환, `TABLE_BID` 공개, CLAUDE.md 5장 조건을 만족한 FastAPI API부터 제거 | 2주 안정 운영 | — |

### 롤백
- 모든 `*_api.dart`에 FastAPI 구현을 남기고 `BACKEND` dart-define으로 빌드 단위 전환. FastAPI 서버와 gback DB는 전환 후에도 최소 2주 유지한다.
- SLIP DB 변경은 추가만 한다(새 `tb_` 테이블, 새 컬럼, 새 RPC). 문제가 생기면 새 RPC의 EXECUTE를 회수하고, `TABLE_BID`를 `"testers"`로 되돌리면 손님 입찰 경로가 막힌다. 그래도 SLIP 기존 기능에는 영향이 없다.
- `send-push` 수정은 기존 `ios`/`android` 경로를 그대로 두고 분기만 추가한다. 되돌릴 때는 이전 버전을 재배포한다.

---

## 8. 남은 결정

- **A. 업장 생성**: 직원 앱의 "새 업장 만들기"를 (1) 운영자 요청 안내로 바꿀지, (2) 신규 RPC로 직원이 직접 `venues`를 만들게 할지. SLIP 원칙상 업장은 운영자가 등록하므로 (1)을 권장한다. 문구가 조금 바뀐다.
- **B. user 역할 직원의 SLIP `/manage` 접근**을 허용할지.
- **C. 메뉴**: TableBid 메뉴(`tb_menu_*`)와 SLIP 정가 테이블 예약 메뉴(`venue_menu_items`)를 따로 둘지, 하나로 합칠지. 따로 두기를 권장한다.
- **D. 손님 알림**: Solapi 알림톡을 SLIP 앱 푸시로 대체할지.
- **E. 실시간**: Supabase Realtime 도입. 테이블과 예약에만 쓰고 채팅은 아니다.
- **F. iOS 푸시**: SLIP과 TableBid가 같은 Apple 개발자 팀인지. `send-push`를 약 10줄 고쳐야 한다.
- **G. SLIP 정가 예약 명단**(`highpass_bookings`)도 직원 앱에 보여줄지. 지금 계획은 "보여주지 않음, SLIP `/manage` 사용"이다.
- 채팅: SLIP에 직원↔손님 채팅이 없으므로 범위에서 제외한다.
