# TableBid 직원용 Flutter 앱 — SLIP Supabase 통합 지침

## 목표

TableBid의 직원용 Flutter UI와 사용자 경험은 유지한다. 기존 FastAPI/Python 백엔드 의존성을 SLIP이 사용하는 Supabase 백엔드로 단계적으로 교체한다.

최종 구조:

```text
SLIP 고객용 React/Capacitor ─┐
                             ├─ Supabase Auth/PostgreSQL/RPC/Storage/Edge Functions
TableBid 직원용 Flutter ─────┘
```

이 작업은 Flutter 화면 재작성이나 디자인 변경 작업이 아니다. 우선 Flutter의 repository/service/data-source 계층만 교체한다.

## 절대 원칙

- 기존 직원용 Flutter UI, 화면 흐름, 라우팅, 문구를 임의로 변경하지 않는다.
- 기존 FastAPI를 곧바로 삭제하지 않는다. 대응 기능이 구현되고 검증된 뒤 의존성을 제거한다.
- Flutter 클라이언트에 Supabase `service_role` 키나 외부 서비스 비밀키를 넣지 않는다.
- 단순 조회는 Supabase SDK를 사용할 수 있지만, 예약 상태 변경과 중요한 업무 처리는 반드시 기존 SLIP RPC를 사용한다.
- RLS만 믿고 "내 예약"을 판단하지 않는다. 개인 조회는 `user_id`, 직원 조회는 관리 업장 범위를 명시한다.
- 직원은 자신이 관리하는 업장의 데이터만 읽고 변경할 수 있어야 한다.
- 관리자 전용 기능과 업장 직원 기능을 혼동하지 않는다.
- 결제 기능을 새로 추가하지 않는다. HighPass는 예약 전용이며 앱에서 결제하지 않는다.
- 기존 Supabase migration을 수정하지 않는다. 변경이 필요하면 새로운 순번 migration을 추가한다.
- DB 스키마나 RPC 시그니처를 추측하지 않는다. 현재 SLIP migration과 생성 타입을 확인한 뒤 구현한다.
- 작업과 무관한 코드를 정리하거나 포맷하지 않는다.
- 대규모 일괄 변환을 하지 말고 기능 단위로 변경하고 검증한다.

## SLIP 백엔드 규칙

### 인증과 권한

- 인증은 Supabase Auth를 사용한다.
- Flutter 세션은 `supabase_flutter`로 저장하고 갱신한다.
- 업장 관리 권한은 SLIP의 기존 `is_venue_manager` 및 관련 RLS/RPC 정책을 따른다.
- 클라이언트 권한 검사는 UX 보조일 뿐이다. 실제 보안은 RLS와 RPC에서 강제한다.

### 예약

- 직원의 업장 예약 목록은 기존 RLS가 허용하는 관리 업장 범위에서만 조회한다.
- 고객 본인의 예약 조회는 반드시 `user_id = auth.uid()` 조건을 명시한다.
- 테이블 예약 상태는 오직 `set_table_reservation_status` RPC로 변경한다.
- HighPass 예약 상태는 오직 `set_highpass_booking_status` RPC로 변경한다.
- `highpass_bookings` 상태를 Flutter에서 직접 update하지 않는다.
- 예약 마감, 판매 요일, 일일 수량, 일시정지는 DB 규칙을 우회하지 않는다.
- `requested` 예약은 자동 만료시키지 않는다. 업장이 처리할 때까지 유지한다.
- 과거 데이터 호환을 위해 `expired` 상태 표시는 유지한다.
- HighPass는 앱 내 결제를 받지 않는다.

### 패키지와 업장 관리

- 업장 직원은 자신의 업장 `highpass_packages`만 관리한다.
- `highpass_enabled`는 관리자 전용이다.
- 예약 일시정지는 `set_venue_booking_paused`를 사용한다.
- 패키지 좌석 사진은 `venue-images/packages/<venue_id>/` 경로에만 업로드한다.
- 판매 가능 여부와 마감 표시는 `get_package_availability` 결과를 사용한다.

### 채팅

- 사람 간 채팅 UI는 Flutter의 기존 입력창과 버튼을 유지한다.
- 메시지와 대화 참여 정보는 별도 RLS 보호 테이블 또는 기존 SLIP RPC를 사용한다.
- 공개 Realtime broadcast로 사적인 메시지를 노출하지 않는다.
- 기존 SLIP 매칭 채팅을 연동할 경우 다음 RPC를 우선 사용한다:
  - `get_match_messages`
  - `send_match_message`
  - `mark_match_read`
  - `my_match_chats`
- 현재 SLIP 정책이 4초 폴링이라면 첫 구현도 동일한 정책을 따른다. Realtime 전환은 별도 승인 없이 하지 않는다.
- 차단된 사용자 간 전송, 비참여자 조회, 길이 및 전송률 제한은 서버에서 강제한다.
- 채팅 알림과 읽음 처리를 구현하고, 앱이 백그라운드일 때는 기존 푸시 흐름을 사용한다.

### 서버 코드 대응

기존 구조를 다음 기준으로 변환한다.

| 기존 TableBid | 통합 후 |
|---|---|
| Flutter HTTP/Dio GET | `supabase.from(...).select(...)` 또는 조회 RPC |
| Flutter HTTP/Dio POST/PATCH | 업무 RPC 호출 |
| FastAPI 권한 검사 | Supabase Auth + RLS |
| FastAPI 트랜잭션/서비스 로직 | PostgreSQL SQL/PLpgSQL RPC와 트리거 |
| FastAPI 외부 API·비밀키 작업 | Supabase Edge Function |
| FastAPI 파일 처리 | Supabase Storage + RLS |
| 주기 작업 | 기존 PostgreSQL cron/DB 함수 체계 |

TypeScript Edge Function은 비밀키, 이메일, 푸시, 외부 API처럼 DB 함수만으로 처리하면 안 되는 작업에만 사용한다. CRUD를 전부 Edge Function으로 감싸지 않는다.

## 작업 순서

### 1. 조사만 수행

코드를 변경하기 전에 다음 결과를 문서로 보고한다.

1. Flutter 패키지 구조와 상태 관리 방식
2. API client, repository, service 위치
3. FastAPI 엔드포인트 전체 목록
4. 각 엔드포인트를 호출하는 Flutter 화면/메서드
5. 인증 토큰 저장과 갱신 방식
6. 예약, 업장, 패키지, 알림, 파일, 채팅 데이터 모델
7. SLIP Supabase의 대응 테이블/RPC/Edge Function
8. 대응 불가 또는 의미가 다른 항목
9. 데이터 이관 필요 여부
10. 위험 요소와 질문

조사 단계에서는 FastAPI 삭제, 스키마 변경, UI 변경을 하지 않는다.

### 2. 대응표 작성

다음 열을 가진 표를 만든다.

```text
기능 | Flutter 호출 위치 | 기존 FastAPI API | SLIP 대상 | 변경 방식 | 권한/RLS | 상태 | 테스트
```

각 기능을 다음 중 하나로 분류한다.

- 직접 조회
- 기존 RPC 사용
- 신규 RPC 필요
- 기존 Edge Function 사용
- 신규 Edge Function 필요
- 제거 후보
- 사용자 결정 필요

### 3. 기반 연결

- `supabase_flutter` 설정
- 환경별 Supabase URL과 publishable/anon key 설정
- Auth 세션 처리
- 공통 오류 변환
- repository 인터페이스 유지
- 기존 FastAPI 구현과 Supabase 구현을 교체 가능한 형태로 분리

가능하면 UI 계층은 repository 인터페이스 변경을 인식하지 않게 한다.

### 4. 기능별 이전

다음 순서로 하나씩 이전한다.

1. 로그인과 직원 권한 확인
2. 담당 업장 조회
3. 테이블 예약 목록과 상태 변경
4. HighPass 예약 목록과 상태 변경
5. 패키지 관리와 이미지 업로드
6. 알림
7. 채팅
8. 남은 부가 기능

각 단계는 구현, 테스트, 실제 계정 권한 검증이 끝난 뒤 다음 단계로 이동한다.

### 5. FastAPI 제거

다음 조건을 모두 만족한 API만 제거한다.

- Supabase 대응 구현 완료
- 정상 사용자 테스트 완료
- 다른 업장 접근 거부 테스트 완료
- 비로그인 접근 거부 테스트 완료
- 오류/빈 목록/네트워크 실패 UI 확인
- 기존 UI 회귀 없음
- 프로덕션 전환 및 롤백 방법 확보

## 구현 방식

- 기존 프로젝트의 상태 관리 방식(Provider/Riverpod/BLoC 등)을 유지한다.
- 기존 repository 추상화가 있으면 구현체만 Supabase로 교체한다.
- 없으면 화면에서 Supabase를 직접 호출하지 말고 최소한의 repository 계층을 만든다.
- DTO와 Supabase row 변환은 data 계층에 둔다.
- DB 오류 원문을 그대로 사용자에게 노출하지 않는다.
- 모든 mutation 이후 필요한 캐시/목록만 갱신한다.
- 날짜와 시간은 DB에서 timestamptz를 사용하고 UI에서 Asia/Seoul 기준으로 표시한다.
- 네트워크 요청에는 로딩, 재시도 가능한 오류, 중복 제출 방지가 있어야 한다.

예시:

```dart
await supabase.rpc(
  'set_table_reservation_status',
  params: {
    '_id': reservationId,
    '_status': status,
  },
);
```

실제 파라미터 이름과 반환형은 migration 또는 생성된 Supabase 타입을 확인한 뒤 사용한다. 위 코드를 그대로 추측해 적용하지 않는다.

## 검증 기준

각 기능마다 최소한 다음을 검증한다.

- `dart format` 통과
- `flutter analyze` 통과
- 관련 단위/위젯 테스트 통과
- 정상 직원이 자기 업장 데이터를 조회 가능
- 다른 업장 직원의 데이터는 조회 및 변경 불가
- 일반 고객과 비로그인 사용자는 직원 기능 접근 불가
- 상태 변경은 허용된 RPC로만 가능
- 중복 탭에도 예약 상태가 중복 처리되지 않음
- 세션 만료 후 재로그인 또는 오류 처리가 정상 동작
- 기존 화면 레이아웃과 사용자 흐름이 유지됨
- iOS와 Android에서 로그인, 딥링크, 이미지 업로드, 푸시 확인

## 보고 형식

매 작업 완료 시 다음만 간결하게 보고한다.

1. 변경한 기능
2. 변경 파일
3. 사용한 테이블/RPC/Edge Function
4. 실행한 검증과 결과
5. 남은 위험 또는 결정이 필요한 사항

확인되지 않은 내용을 완료로 표시하지 않는다. 테스트하지 못했다면 테스트하지 못했다고 명시한다.

## 첫 번째 작업

아직 구현하지 않는다. 저장소 전체에서 Flutter의 API 호출과 FastAPI 엔드포인트를 조사하고, 위 형식의 대응표와 3개월 마이그레이션 계획을 작성한다. 계획에는 주 단위 목표, 선행 조건, 테스트 범위, 롤백 전략을 포함한다. 조사 결과를 보고한 뒤 승인을 기다린다.
