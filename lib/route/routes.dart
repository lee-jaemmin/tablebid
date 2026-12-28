import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';
import 'package:tablebid/customer/confirm_arrival_time.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/models/user_model.dart';
import 'package:tablebid/route/bid_list_route_page.dart';
import 'package:tablebid/route/company_route_page.dart';
import 'package:tablebid/customer/customer_home_screen.dart';
import 'package:tablebid/route/route_names.dart';
import 'package:tablebid/customer/customer_setting_screen.dart';
import 'package:tablebid/customer/my_bids_screen.dart';
import 'package:tablebid/route/route_error_screen.dart';
import 'package:tablebid/screens/chat_screen.dart';
import 'package:tablebid/screens/history_screen.dart';
import 'package:tablebid/screens/home_screen.dart';
import 'package:tablebid/screens/login_screen.dart';
import 'package:tablebid/screens/menu_screen.dart';
import 'package:tablebid/screens/move_screen.dart';
import 'package:tablebid/screens/notification_screen.dart';
import 'package:tablebid/screens/reservation_list_screen.dart';
import 'package:tablebid/screens/reservation_screen.dart';
import 'package:tablebid/screens/setting_screen.dart';
import 'package:tablebid/screens/splash_screen.dart';
import 'package:tablebid/screens/staff_management_screen.dart';
import 'package:tablebid/screens/table_management_screen.dart';
import 'package:tablebid/screens/text_purchase_screen.dart';
import 'package:tablebid/services/user_api.dart';

/*
'/'가 있으면 최상위 루트 
없으면 그의 자식루트
*/

UserModel? _workerUser;

/// 홈 화면이 불러온 직원 정보를 라우터에도 저장한다.
/// 앱 시작 시 스플래시('/')가 HomeScreen을 바로 그려서 /worker redirect를 거치지 않기 때문에,
/// 이게 없으면 처음 여는 하위 화면(구매·이동 등)에서 사용자 조회를 한 번 더 기다린다.
/// 조건은 redirect와 같다. 직원이 아니면 저장하지 않는다.
void cacheWorkerUser(UserModel user) {
  final isWorker =
      user.role != null &&
      user.role != 'customer' &&
      (user.companyId ?? '').trim().isNotEmpty;
  _workerUser = isWorker ? user : null;
}

final GoRouter appRouter = GoRouter(
  redirect: (context, state) async {
    final path = state.uri.path;
    if (path != '/worker' && !path.startsWith('/worker/')) {
      return null;
    } // 직원 화면 아니면 검사진행 x

    final firebaseUser = await FirebaseAuth.instance
        .authStateChanges()
        .first; // currentUser: 그 즉시 값을 읽음. 얘는 로그인 상태가 복원되기를 기다려줌
    if (firebaseUser == null) {
      _workerUser = null;
      return '/signup';
    }

    /// extra 핸들링
    String? checkExtra() {
      // 이동 화면
      if (path == '/worker/moveScreen' && state.extra is! TableModel) {
        return '/worker';
      }
      // 구매 화면
      if (path == '/worker/purchaseScreen') {
        final extra = state.extra;
        if (extra is! Map<String, dynamic> ||
            extra['tableId'] is! String ||
            extra['tableName'] is! String) {
          return '/worker';
        }
      }
      return null;
    }

    // 하위 화면(구매·이동 등)은 이미 확인한 같은 계정이면 서버 조회를 건너뛴다(화면 진입 지연 방지).
    // 직원 홈(/worker)으로 갈 때는 항상 다시 조회해 역할·매장 변경을 반영한다.
    // 데이터 권한은 서버가 요청마다 검사한다.
    final cachedUser = _workerUser;
    if (path != '/worker' &&
        cachedUser != null &&
        cachedUser.id == firebaseUser.uid) {
      return checkExtra();
    }

    try {
      final user = await UserApi().getUser(firebaseUser.uid);
      if (user.role == null ||
          user.role == 'customer' ||
          (user.companyId ?? '').trim().isEmpty) {
        _workerUser = null;
        return '/customer';
      }

      final extraRedirect = checkExtra();
      if (extraRedirect != null) return extraRedirect;
      _workerUser = user;
      return null;
    } catch (_) {
      _workerUser = null;
      rethrow;
    }
  },
  routes: [
    GoRoute(
      path: '/',
      name: rootRouteName,
      builder: (context, state) => SplashScreen(),
    ),
    GoRoute(
      path: '/signup',
      name: customerSignUpRouteName,
      builder: (context, state) => LoginScreen(),
    ),
    GoRoute(
      path: '/customer',
      name: customerHomeRouteName,
      builder: (context, state) => const CustomerHomeScreen(),
      routes: [
        GoRoute(
          path: 'settings',
          name: customerSettingsRouteName,
          builder: (context, state) =>
              const CustomerSettingScreen(onUserChanged: null),
        ),
        GoRoute(
          path: 'bids',
          name: customerMyBidsRouteName,
          builder: (context, state) => const MyBidsScreen(),
        ),
        GoRoute(
          path: 'arrival/:reservationId',
          name: customerArrivalRouteName,
          builder: (context, state) {
            final reservationId = int.tryParse(
              state.pathParameters['reservationId'] ?? '',
            );
            if (reservationId == null) {
              return const RouteErrorScreen(message: '잘못된 예약 주소입니다.');
            }
            return ConfirmArrivalTime(reservationId: reservationId);
          },
        ),
        GoRoute(
          // 'companies/: abc'이면
          path: 'companies/:companyId',
          name: customerCompanyRouteName,
          builder: (context, state) => CustomerCompanyRoutePage(
            companyId: state.pathParameters['companyId']!, // 여기도 ['abc']마지
          ),
          routes: [
            // 자식 라우트
            GoRoute(
              path: 'tables/:tableId/bids',
              name: customerBidListRouteName,
              builder: (context, state) => CustomerBidListRoutePage(
                companyId: state.pathParameters['companyId']!,
                tableId: state.pathParameters['tableId']!,
              ),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/worker',
      name: 'workerHome',
      builder: (context, state) => HomeScreen(),
      routes: [
        GoRoute(
          path: 'settings',
          name: 'workerSettings',
          builder: (context, state) => SettingScreen(initialUser: _workerUser!),
        ),
        GoRoute(
          path: 'bidTables',
          name: 'workerBidTables',
          builder: (context, state) => ReservationScreen(
            companyId: _workerUser!.companyId!,
            userId: _workerUser!.id,
            userRole: _workerUser!.role,
          ),
          routes: [
            GoRoute(
              path: ':tableId/bids',
              name: 'workerBidLists',
              builder: (context, state) {
                final tableId = state.pathParameters['tableId']!;
                return ReservationListScreen(
                  companyId: _workerUser!.companyId!,
                  tableId: tableId,
                  userId: _workerUser!.id,
                );
              },
            ),
          ],
        ),
        GoRoute(
          path: 'chat/:roomId',
          name: 'workerChat',
          builder: (context, state) {
            final roomId = int.tryParse(state.pathParameters['roomId'] ?? '');
            if (roomId == null) {
              return const RouteErrorScreen(message: '잘못된 채팅방 주소입니다.');
            }
            return ChatScreen(
              companyId: _workerUser!.companyId!,
              roomId: roomId,
              userId: _workerUser!.id,
              userRole: _workerUser!.role,
            );
          },
        ),
        GoRoute(
          path: 'tableSettings',
          name: 'workerTableSettings',
          builder: (context, state) => TableManagementScreen(
            companyId: _workerUser!.companyId!,
            userId: _workerUser!.id,
          ),
        ),
        GoRoute(
          path: 'staffManagement',
          name: 'staffManagement',
          builder: (context, state) {
            return StaffmanagementScreen(companyId: _workerUser!.companyId!);
          },
        ),
        GoRoute(
          // 'companies/: abc'이면
          path: 'histories',
          name: 'histories',
          builder: (context, state) => HistoryScreen(
            companyId: _workerUser!.companyId!,
            userId: _workerUser!.id,
          ),
        ),
        GoRoute(
          path: 'menuManagement',
          name: 'menuManagement',
          builder: (context, state) =>
              MenuScreen(companyId: _workerUser!.companyId!),
        ),
        GoRoute(
          path: 'workerNotification',
          name: 'workerNotification',
          builder: (context, state) =>
              NotificationHistoryScreen(companyId: _workerUser!.companyId!),
        ),
        GoRoute(
          path: 'moveScreen',
          name: 'moveScreen',
          builder: (context, state) => MoveScreen(
            companyId: _workerUser!.companyId!,
            fromTable: state.extra as TableModel,
            userId: _workerUser!.id,
          ),
        ),
        GoRoute(
          path: 'purchaseScreen',
          name: 'purchaseScreen',
          builder: (context, state) {
            final data = state.extra as Map<String, dynamic>;
            return TextPurchaseScreen(
              tableId: data['tableId'],
              tableName: data['tableName'],
            );
          },
        ),
      ],
    ),
  ],
);
