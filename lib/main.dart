import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_app_badger/flutter_app_badger.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:tablebid/constants/sizes.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:tablebid/route/routes.dart';
import 'package:tablebid/services/signup_ref_store.dart';
import 'package:flutter/services.dart' show appFlavor;
import 'package:tablebid/firebase_options_production.dart' as production;
import 'package:tablebid/firebase_options_staging.dart' as staging;

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  print("백그라운드 메시지 수신: ${message.messageId}");
}

const AndroidNotificationChannel channel = AndroidNotificationChannel(
  'high_importance_channel', // id
  'High Importance Notifications', // name
  description:
      'This channel is used for important notifications.', // description
  importance: Importance.high,
);

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoRouter.optionURLReflectsImperativeAPIs = true; // 웹 주소 반영 켜기
  if (kIsWeb) await SignupRefStore.capture(Uri.base);

  final environment = kIsWeb
      ? const String.fromEnvironment('APP_ENV')
      : appFlavor;
  if (environment != 'production' && environment != 'staging') {
    throw StateError('알 수 없는 환경: $environment');
  }
  await Firebase.initializeApp(
    options: environment == 'staging'
        ? staging.DefaultFirebaseOptions.currentPlatform
        : production.DefaultFirebaseOptions.currentPlatform,
  );

  if (!kIsWeb) FlutterAppBadger.removeBadge();

  if (kIsWeb) {
    kakao.KakaoSdk.init(javaScriptAppKey: '0221b4ec3e80fe16833271e7da979edc');
  }
  if (!kIsWeb) {
    kakao.KakaoSdk.init(nativeAppKey: 'f13eb4135ede439e8492dca27ef1d8fe');
  }
  await _initAsyncTasks();
  runApp(const tablebid());
}

Future<void> _initAsyncTasks() async {
  if (kIsWeb) return;
  await FirebaseAppCheck.instance.activate(
    // 웹 환경이 아니라면 androidProvider에 Play Integrity를 설정합니다.
    androidProvider: AndroidProvider.playIntegrity,
    appleProvider: AppleProvider.deviceCheck,
  );
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  const initializationSettings = InitializationSettings(
    android: AndroidInitializationSettings('ic_launcher_foreground'),
    iOS: DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    ),
  );

  if (defaultTargetPlatform == TargetPlatform.iOS) {
    await FirebaseMessaging.instance
        .setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
  }

  // 2. 플러그인 초기화 실행
  await flutterLocalNotificationsPlugin.initialize(
    settings: initializationSettings,
  );

  await flutterLocalNotificationsPlugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.createNotificationChannel(channel);

  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    RemoteNotification? notification = message.notification;
    AndroidNotification? android = message.notification?.android;

    if (notification != null) {
      if (defaultTargetPlatform == TargetPlatform.android && android != null) {
        // 안드로이드 수동 알림
        flutterLocalNotificationsPlugin.show(
          id: notification.hashCode,
          title: notification.title,
          body: notification.body,
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              channel.id,
              channel.name,
              channelDescription: channel.description,
              icon: 'ic_launcher_foreground',
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
        );
      }
    }
  });
}

class tablebid extends StatefulWidget {
  const tablebid({super.key});

  @override
  State<tablebid> createState() => _tablebidState();
}

class _tablebidState extends State<tablebid> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this); // 감지기 부착
    if (!kIsWeb) FlutterAppBadger.removeBadge(); // 앱 껐다 켜질 때 배지 지우기
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this); // 감지기 해제
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!kIsWeb && state == AppLifecycleState.resumed) {
      FlutterAppBadger.removeBadge();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      routerConfig: appRouter,
      // 웹에서 마우스 드래그로도 섹션 칩·TabBarView 등을 좌우로 넘길 수 있게 한다.
      scrollBehavior: const _AppScrollBehavior(),
      builder: (context, child) {
        if (!kIsWeb) return child!;
        return ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: child!,
            ),
          ),
        );
      },
      title: 'TABLEBID',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ko', 'KR'),
      supportedLocales: const [Locale('ko', 'KR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        fontFamily: 'NotoSansKR',
        scaffoldBackgroundColor: Color.fromARGB(255, 247, 247, 247),
        colorScheme: const ColorScheme.light(
          primary: Color.fromARGB(255, 89, 121, 218), // cursor color
          surface: Color.fromARGB(
            255,
            247,
            247,
            247,
          ), // textfield color, background
          onSurface: Colors.black,
          secondary: Color.fromARGB(255, 234, 239, 253),
        ),
        primaryColor: Color.fromARGB(255, 234, 239, 253),
        appBarTheme: const AppBarTheme(
          centerTitle: true,
          foregroundColor: Colors.black,
          backgroundColor: Color.fromARGB(255, 247, 247, 247),

          titleTextStyle: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: Sizes.size18,
            color: Colors.black,
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: UnderlineInputBorder(),
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: Colors.grey),
          ),
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: Colors.black, width: 2),
          ),
          floatingLabelStyle: TextStyle(color: Colors.black),
        ),
        // 진행바 색
        progressIndicatorTheme: const ProgressIndicatorThemeData(
          color: Color.fromARGB(255, 234, 239, 253),
        ),
        // BottomNavigationBar 색
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: Colors.black,
          selectedItemColor: Colors.white,
          unselectedItemColor: Colors.white70,
          type: BottomNavigationBarType.fixed,
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: Color.fromARGB(255, 247, 247, 247),
          surfaceTintColor: Colors.white,
          elevation: 24,
          shadowColor: Colors.black87,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.24)),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            elevation: 0,
            side: BorderSide(color: Color.fromARGB(255, 234, 239, 253)),
            backgroundColor: Colors.grey.shade200,
            foregroundColor: Color.fromARGB(255, 89, 121, 218),
          ), // 취소
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: Color.fromARGB(255, 89, 121, 218),
            side: BorderSide(color: Color.fromARGB(255, 89, 121, 218)),
            foregroundColor: Colors.white,
          ), // 취소
        ),
      ),
    );
  }
}

// Flutter 기본 스크롤 동작은 마우스 드래그를 막는다(웹/데스크톱). 마우스를 추가한다.
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    PointerDeviceKind.mouse,
  };
}
