import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
// 인스타그램 메뉴 숨김 중. 복구하면 다시 쓴다.
// ignore: unused_import
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:tablebid/constants/gaps.dart';
import 'package:tablebid/customer/section_chip.dart';
import 'package:tablebid/methods/section_order.dart';
import 'package:tablebid/methods/natural_sort.dart';
import 'package:tablebid/models/company_model.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/models/user_model.dart';
import 'package:tablebid/models/web_socket_event.dart';
import 'package:tablebid/methods/all_tab_preference.dart';
import 'package:tablebid/route/route_names.dart';
import 'package:tablebid/route/routes.dart' show cacheWorkerUser;
import 'package:tablebid/screens/chat_room_list_screen.dart';
import 'package:tablebid/screens/company_entry_screen.dart';
import 'package:tablebid/screens/login_screen.dart';
import 'package:tablebid/screens/reservation_screen.dart';
import 'package:tablebid/screens/tutorial_screen.dart';
import 'package:tablebid/services/company_api.dart';
import 'package:tablebid/services/table_api.dart';
import 'package:tablebid/services/user_api.dart';
import 'package:tablebid/services/websocket_service.dart';
import 'package:tablebid/widgets/invite_code_card.dart';
import 'package:tablebid/widgets/notification_bell.dart';
import 'package:tablebid/widgets/sidebar_menu.dart';
import 'package:tablebid/widgets/table_gridview.dart';

/// FirebaseAuth.instance.currentUser로 UID 획득
/// -> Firestore에서 해당 UID 문서 조회
/// -> AppUser.fromMap으로 변환 -> UI에서 사용
class HomeScreen extends StatefulWidget {
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final Map<String, TableModel> _tablesById = {};
  final Map<String, ValueNotifier<TableModel>> _tableNotifierById = {};
  Map<String, List<ValueNotifier<TableModel>>> _tableNotifierBySection = {};
  List<String> _sections = [];
  bool _showAllTab = false; // '전체' 탭 보기 (기기 저장, 설정 화면에서 변경)
  StreamSubscription<WebSocketEvent>? _webSocketEventSubscription;
  UserModel? _currentUser;
  CompanyModel? _company;
  bool _isLoading = true;
  int _selectedBottomIndex = 0;
  int _refreshCount = 0;
  TextEditingController _instaUrlCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // initState(빌드 중)에서 바로 화면 이동·ScaffoldMessenger를 쓰면 Navigator가 잠긴다.
    // 첫 프레임 이후에 불러온다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadInitialData();
    });
  }

  Future<void> _loadInitialData() async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        context.goNamed(customerSignUpRouteName); // 로그인 화면(/signup)으로 스택 전체 교체
        return;
      }
      final user = await UserApi().getUser(currentUser.uid);
      cacheWorkerUser(user);
      final companyId = user.companyId?.trim();
      if (companyId == null) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (context) => CompanyEntryScreen(userId: user.id),
          ),
          (route) => false,
        );
        return;
      }
      final result = await Future.wait([
        CompanyApi().getCompany(companyId),
        TableApi().getTables(companyId),
      ]);
      if (!mounted) return;
      final company = result[0] as CompanyModel;
      final tables = result[1] as List<TableModel>;
      final showAllTab = await AllTabPreference.isOn(user.id);
      if (!mounted) return;
      setState(() {
        _company = company;
        _setTables(tables);
        _currentUser = user;
        _showAllTab = showAllTab;
        _instaUrlCtrl.text = company.instaUrl ?? '';
        _isLoading = false;
      });
      _subscribeToWebSocket(companyId);
      _showTutorialIfFirstTime(user, company.name);
    } catch (e) {
      print('이니셜 d 중 오류: $e');
      if (e.toString().contains('404') && mounted) {
        context.goNamed(customerSignUpRouteName); // 로그인 화면(/signup)으로 스택 전체 교체
        return;
      }
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("이니셜 d 중 오류 발생")));
    }
  }

  Future<void> _showTutorialIfFirstTime(
    UserModel user,
    String companyName,
  ) async {
    if (await TutorialStore.hasSeen(user.id)) return;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => TutorialScreen(
          userId: user.id,
          userName: user.userName,
          companyName: companyName,
        ),
      ),
    );
  }

  void _subscribeToWebSocket(String companyId) {
    final service = WebsocketService.instance;
    _webSocketEventSubscription ??= service.events.listen(
      (event) {
        if (!mounted || event.type != 'table_updated') return;
        try {
          final updatedTable = TableModel.fromJson(event.payload);
          _applyTableUpdate(updatedTable);
        } catch (e) {
          print('테이블 실시간 업데이트 처리 실패: $e');
        }
      },
      onError: (error) {
        print('웹소켓 이벤트 처리 실패: $error');
      },
    );
    service.connect(companyId, role: WebSocketRole.staff);
  }

  // 전체 조회 필요할 때 (테이블 수정, 삭제, 추가 등)
  void _setTables(List<TableModel> tables) {
    final newIds = tables.map((table) => table.id.toString()).toSet();
    final removedIds = _tablesById.keys
        .where((id) => !newIds.contains(id))
        .toList(); // Id들의 리스트

    // 삭제 테이블 정리
    for (final id in removedIds) {
      _tablesById.remove(id);
      final notifier = _tableNotifierById.remove(id);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        notifier?.dispose();
      });
    }

    // 새 테이블
    for (final table in tables) {
      final id = table.id;
      _tablesById[id] = table;

      final notifier = _tableNotifierById[id];
      if (notifier == null) {
        // table이 새로운 거면
        _tableNotifierById[id] = ValueNotifier<TableModel>(table);
      } else {
        // 있던 거면 값만 변경
        notifier.value = table;
      }
    }
    _rebuildSections();
  }

  void _rebuildSections() {
    final temporarySectionMap = <String, List<ValueNotifier<TableModel>>>{};

    for (final section in _company?.sections ?? <String>[]) {
      final name = section.trim();
      if (name.isEmpty) continue;
      temporarySectionMap.putIfAbsent(name, () => []);
    }

    for (final table in _tablesById.values) {
      final section = table.section.trim();
      if (section.isEmpty) continue;

      final notifier = _tableNotifierById[table.id];
      if (notifier == null) continue;

      temporarySectionMap.putIfAbsent(section, () => []).add(notifier);
    }

    // 회사에 저장된 섹션 순서를 따르고, 테이블에만 있는 섹션은 뒤에 이름순.
    final sortedSections = orderSections(
      (_company?.sections ?? <String>[]).map((section) => section.trim()),
      temporarySectionMap.keys,
    );

    final sortedSectionMap = <String, List<ValueNotifier<TableModel>>>{};

    for (final section in sortedSections) {
      final notifiers = temporarySectionMap[section]!;
      notifiers.sort(
        (a, b) => naturalSortCompare(a.value.tablename, b.value.tablename),
      );
      sortedSectionMap[section] = notifiers;
    }

    _sections = sortedSections;
    _tableNotifierBySection = sortedSectionMap;
  }

  void _applyTableUpdate(TableModel updatedTable) {
    final id = updatedTable.id;
    final oldTable = _tablesById[id];
    final notifier = _tableNotifierById[id];

    final layoutChanged =
        oldTable == null ||
        oldTable.section != updatedTable.section ||
        oldTable.tablename != updatedTable.tablename;
    // 새 테이블이거나, 변경사항이 있으면 True

    if (notifier == null) {
      setState(() {
        _tablesById[id] = updatedTable;
        _tableNotifierById[id] = ValueNotifier<TableModel>(updatedTable);
        _rebuildSections();
      });
      return;
    }

    _tablesById[id] = updatedTable;
    notifier.value = updatedTable;

    if (layoutChanged) {
      setState(_rebuildSections);
    }
  }

  Future<void> _refreshHomeData() async {
    try {
      if (_company == null || _currentUser == null) {
        return;
      }
      final result = await Future.wait([
        CompanyApi().getCompany(_company!.id),
        TableApi().getTables(_company!.id),
        UserApi().getUser(_currentUser!.id),
      ]);
      if (!mounted) return;
      final company = result[0] as CompanyModel;
      final tables = result[1] as List<TableModel>;
      final user = result[2] as UserModel;
      cacheWorkerUser(user);
      setState(() {
        _company = company;
        _setTables(tables);
        _currentUser = user;
        _refreshCount++;
      });

      await WebsocketService.instance.connect(
        _company!.id,
        role: WebSocketRole.staff,
      );
    } catch (e) {
      print('홈 새로고침 실패: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('새로고침 중 오류가 발생했습니다.')));
    }
  }

  Future<void> _reloadCurrentUser() async {
    final currentUser = _currentUser;
    if (currentUser == null) return;

    try {
      final updatedUser = await UserApi().getUser(currentUser.id);
      cacheWorkerUser(updatedUser); // 설정 화면을 다시 열 때 바뀐 값이 보이도록
      final showAllTab = await AllTabPreference.isOn(updatedUser.id);
      if (!mounted) return;
      setState(() {
        _currentUser = updatedUser;
        _showAllTab = showAllTab;
      });
    } catch (e) {
      print('사용자 설정 새로고침 실패: $e');
    }
  }

  Future<void> _syncTablesOnResume() async {
    // 화면 열면 바로 동기화하는 함수
    try {
      final company = _company;
      final currentUser = _currentUser;
      if (company == null || currentUser == null) return;

      final tables = await TableApi().getTables(company.id);
      final user = await UserApi().getUser(currentUser.id);
      cacheWorkerUser(user);
      if (!mounted) return;
      setState(() {
        _setTables(tables);
        _currentUser = user;
        _refreshCount++;
      });

      await WebsocketService.instance.connect(
        company.id,
        role: WebSocketRole.staff,
      );
    } catch (e) {
      print('복귀 동기화 실패: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncTablesOnResume();
    }
  }

  // scaffold key to open side bar safely
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  // logout Function
  Future<void> signOutAndNavigate(BuildContext context) async {
    try {
      await WebsocketService.instance.disconnect();
      await FirebaseAuth.instance.signOut();

      if (context.mounted) {
        context.goNamed(customerSignUpRouteName); // 로그인 화면(/signup)으로 스택 전체 교체
      }
    } catch (e) {
      print("로그아웃 오류: $e");
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('로그아웃 중 오류가 발생했습니다.')));
    }
  }

  Future<void> sendInstaUrl(String instaUrl) async {
    try {
      final updatedCompany = await CompanyApi().uploadInsta(
        _company!.id,
        instaUrl,
      );
      if (!mounted) return;
      setState(() {
        _company = updatedCompany;
        _instaUrlCtrl.text = updatedCompany.instaUrl ?? '';
      });
    } catch (e) {
      print("인스타 업로드 오류: $e");
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('인스타 주소 업로드 중 오류가 발생했습니다.')));
    }
  }

  // 인스타그램 메뉴 숨김 중. 복구하면 다시 쓴다.
  // ignore: unused_element
  Future<void> _showInstaUrlDialog() async {
    var editedUrl = _instaUrlCtrl.text;
    final instaUrl = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('인스타그램 주소'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: editedUrl,
              onChanged: (value) => editedUrl = value,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                hintText: 'https://www.instagram.com/...',
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: Colors.grey),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: Colors.grey, width: 2),
                ),
              ),
            ),
            SizedBox(height: 12),
            Text('매장 인스타 > 상단 점 세개 > 프로필 URL 복사'),
          ],
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('취소'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: () =>
                      Navigator.pop(dialogContext, editedUrl.trim()),
                  child: const Text('저장'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (instaUrl == null) return;
    await sendInstaUrl(instaUrl);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _webSocketEventSubscription?.cancel();
    for (final notifier in _tableNotifierById.values) {
      notifier.dispose();
    }
    _instaUrlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: CupertinoActivityIndicator(),
            ),
          ),
        ),
      );
    }
    final currentUser = _currentUser;
    final company = _company;

    if (currentUser == null) {
      return const LoginScreen();
    }

    if (company == null) {
      return CompanyEntryScreen(userId: currentUser.id);
    }

    final sections = _sections;
    // 전체 탭은 맨 앞(0번). 섹션 순서대로, 섹션 안은 이름순(섹션별 목록이 이미 이름순).
    final labels = [if (_showAllTab) allTabLabel, ...sections];
    final allTableNotifiers = [
      for (final section in sections) ...?_tableNotifierBySection[section],
    ];
    return DefaultTabController(
      key: ValueKey('${_showAllTab}-${sections.length}'),
      length: labels.length,
      child: Scaffold(
        key: _scaffoldKey,
        endDrawerEnableOpenDragGesture: _selectedBottomIndex == 0,
        endDrawer: Drawer(
          backgroundColor: Colors.grey.shade200,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 100.0),
            child: SingleChildScrollView(
              child: Builder(
                builder: (context) {
                  final currentRole = currentUser.role;
                  return Column(
                    children: [
                      if (currentRole == 'owner') ...[
                        InviteCodeCard(
                          company: company,
                          onCompanyChanged: (updatedCompany) {
                            setState(() {
                              _company = updatedCompany;
                            });
                          },
                        ),
                        Gaps.v4(context),
                        // 인스타그램 메뉴는 일단 숨김 (복구 시 아래 주석 해제)
                        // if (currentRole != 'customer' &&
                        // currentRole != null) ...[
                        // Material(
                        // color: Colors.transparent,
                        // child: ListTile(
                        // contentPadding: const EdgeInsets.symmetric(
                        // horizontal: 24,
                        // vertical: 8,
                        // ),
                        // leading: const FaIcon(
                        // FontAwesomeIcons.instagram,
                        // size: 16,
                        // ),
                        // title: const Text(
                        // '인스타그램',
                        // style: TextStyle(
                        // fontSize: 16,
                        // color: Colors.black,
                        // ),
                        // ),
                        // subtitle: Text(
                        // company.instaUrl?.isNotEmpty == true
                        // ? company.instaUrl!
                        // : '프로필 주소를 등록해주세요.',
                        // maxLines: 1,
                        // overflow: TextOverflow.ellipsis,
                        // ),
                        // trailing: const Icon(Icons.edit_outlined),
                        // onTap: _showInstaUrlDialog,
                        // ),
                        // ),
                        // Gaps.v4(context),
                        // ],
                      ],

                      if (currentRole == "owner" || currentRole == "admin") ...[
                        SidebarMenu(
                          icon: Icons.table_bar,
                          name: '테이블 배치 관리',
                          onTapFunc: () async {
                            Navigator.pop(context);
                            if (!context.mounted) return;
                            await context.pushNamed('workerTableSettings');
                            await _refreshHomeData();
                          },
                        ),
                        Gaps.v4(context),
                        if (currentRole == 'owner') ...[
                          SidebarMenu(
                            icon: Icons.person_3,
                            name: '직원 관리',
                            onTapFunc: () async {
                              Navigator.pop(context);
                              await context.pushNamed('staffManagement');
                              await _refreshHomeData();
                            },
                          ),
                          Gaps.v4(context),
                        ],
                        // SidebarMenu(
                        //   icon: Icons.restaurant_menu,
                        //   name: '메뉴 관리',
                        //   onTapFunc: () {
                        //     Navigator.pop(context);
                        //     context.pushNamed('menuManagement');
                        //   },
                        // ),
                        // Gaps.v4(context),
                      ],

                      SidebarMenu(
                        icon: Icons.rotate_left,
                        name: '히스토리',
                        onTapFunc: () {
                          Navigator.pop(context);
                          context.pushNamed('histories');
                        },
                      ),
                      Gaps.v4(context),
                      SidebarMenu(
                        icon: Icons.settings,
                        name: '설정',
                        onTapFunc: () async {
                          Navigator.pop(context);
                          await context.pushNamed('workerSettings');
                          await _reloadCurrentUser();
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        appBar: _selectedBottomIndex == 0
            ? AppBar(
                title: Text(company.name),
                actions: [
                  NotificationBell(user: currentUser, companyId: company.id),
                  Padding(
                    padding: const EdgeInsets.only(right: 20.0),
                    child: GestureDetector(
                      onTap: () => _scaffoldKey.currentState?.openEndDrawer(),
                      child: const Icon(Icons.menu),
                    ),
                  ),
                ],
                bottom: PreferredSize(
                  preferredSize: Size.fromHeight(64),
                  child: Builder(
                    builder: (tabContext) {
                      final ctrl = DefaultTabController.of(tabContext);
                      return AnimatedBuilder(
                        animation: ctrl,
                        builder: (context, child) {
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              children: List.generate(labels.length, (index) {
                                return Padding(
                                  padding: const EdgeInsets.only(right: 8.0),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(minWidth: 56),
                                    child: SectionChip(
                                      region: labels[index],
                                      isSelected: ctrl.index == index,
                                      onTap: () => ctrl.animateTo(index),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              )
            : null,
        body: _selectedBottomIndex == 0
            ? TabBarView(
                children: [
                  if (_showAllTab)
                    RefreshIndicator(
                      onRefresh: _refreshHomeData,
                      child: TableGridView(
                        key: ValueKey('all-tab-$_refreshCount'),
                        companyId: company.id,
                        tableNotifiers: allTableNotifiers,
                        visibleFields: currentUser.cardfields,
                        userId: currentUser.id,
                        userName: currentUser.userName,
                        physics: const AlwaysScrollableScrollPhysics(),
                      ),
                    ),
                  ...sections.map((section) {
                    return RefreshIndicator(
                      onRefresh: _refreshHomeData,
                      child: TableGridView(
                        key: ValueKey('$section-$_refreshCount'),
                        companyId: company.id,
                        tableNotifiers:
                            _tableNotifierBySection[section] ?? const [],
                        visibleFields: currentUser.cardfields,
                        userId: currentUser.id,
                        userName: currentUser.userName,
                        physics: const AlwaysScrollableScrollPhysics(),
                      ),
                    );
                  }),
                ],
              )
            : _selectedBottomIndex == 1
            ? ReservationScreen(
                companyId: company.id,
                userId: currentUser.id,
                userRole: currentUser.role,
              )
            : ChatRoomListScreen(companyId: company.id, userId: currentUser.id),
        bottomNavigationBar: BottomNavigationBar(
          backgroundColor: Colors.white,
          unselectedItemColor: Colors.grey,
          selectedItemColor: Theme.of(context).colorScheme.primary,
          key: ValueKey(_selectedBottomIndex),
          currentIndex: _selectedBottomIndex,
          onTap: (index) {
            if (_selectedBottomIndex == index) return;
            setState(() => _selectedBottomIndex = index);
            if (index == 0) _syncTablesOnResume();
          },
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.home), label: '홈'),
            BottomNavigationBarItem(icon: Icon(Icons.gavel), label: '예약'),
            BottomNavigationBarItem(
              icon: Icon(Icons.chat_bubble_outline),
              label: '채팅',
            ),
          ],
        ),
      ),
    );
  }
}
