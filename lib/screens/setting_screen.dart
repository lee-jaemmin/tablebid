import 'package:tablebid/methods/all_tab_preference.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'package:tablebid/models/company_model.dart';
import 'package:tablebid/models/user_model.dart';
import 'package:go_router/go_router.dart';
import 'package:tablebid/route/route_names.dart';
import 'package:tablebid/screens/staff_management_screen.dart';
import 'package:tablebid/screens/tutorial_screen.dart';
import 'package:tablebid/services/company_api.dart';
import 'package:tablebid/services/user_api.dart';
import 'package:tablebid/services/websocket_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class SettingScreen extends StatefulWidget {
  final UserModel initialUser;

  const SettingScreen({super.key, required this.initialUser});

  @override
  State<SettingScreen> createState() => _SettingScreenState();
}

class _SettingScreenState extends State<SettingScreen> {
  static const List<String> _defaultTableCardFields = ['purchases', 'price'];
  static const Map<String, String> _tableCardFieldLabels = {
    'purchases': '구매목록',
    'price': '가격',
    'persons': '인원',
    'staff': '담당 스태프',
    'remark': '비고',
  };

  late UserModel _currentUser;
  bool? _showAllTab; // 불러오기 전 null

  // 회사 설정(매직패스). owner에게만 보인다.
  bool get _isOwner => _currentUser.role == 'owner';
  bool _companyLoaded = false;
  bool _companyLoadFailed = false;
  bool _magicPassOn = false;
  int? _magicPassQuantity; // null = 미설정
  bool _savingMagicPass = false;

  @override
  void initState() {
    super.initState();
    _currentUser = widget.initialUser;
    _loadAllTabPreference();
    if (_isOwner) _loadCompany();
  }

  Future<void> _loadCompany() async {
    final companyId = _currentUser.companyId;
    if (companyId == null) {
      // 회사 ID가 없으면 로딩에 멈추지 않도록 실패로 표시한다.
      // (initState에서 불리므로 첫 프레임 뒤에 setState)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _companyLoadFailed = true);
      });
      return;
    }
    // 다시 시도할 때만 실패 표시를 지운다. initState(첫 빌드 전)에서는 setState를 부르면 안 된다.
    if (_companyLoadFailed) setState(() => _companyLoadFailed = false);
    try {
      final company = await CompanyApi().getCompany(companyId);
      if (!mounted) return;
      setState(() {
        _applyMagicPass(company);
        _companyLoaded = true;
      });
    } catch (e) {
      print('회사 설정 불러오기 실패: $e');
      if (!mounted) return;
      setState(() => _companyLoadFailed = true);
    }
  }

  void _applyMagicPass(CompanyModel company) {
    _magicPassOn = company.magicPassOn;
    _magicPassQuantity = company.magicPassQuantity;
  }

  // 매직패스 설정 저장. 바꿀 값만 보낸다(quantity를 주지 않으면 수량은 보내지 않아 그대로 유지).
  // 저장 중에는 잠그고, 성공하면 응답 값으로, 실패하면 이전 값으로 되돌린다.
  Future<void> _saveMagicPass({bool? on, ({int? value})? quantity}) async {
    final companyId = _currentUser.companyId;
    if (_savingMagicPass || companyId == null) return;
    final previousOn = _magicPassOn;
    final previousQuantity = _magicPassQuantity;
    setState(() {
      _savingMagicPass = true;
      if (on != null) _magicPassOn = on;
      if (quantity != null) _magicPassQuantity = quantity.value;
    });
    try {
      final company = await CompanyApi().updateCompany(
        companyId,
        magicPassOn: on,
        magicPassQuantity: quantity,
      );
      // 구버전 서버는 필드를 무시하고 200을 주므로, 응답 값으로 확인한다.
      if ((on != null && company.magicPassOn != on) ||
          (quantity != null && company.magicPassQuantity != quantity.value)) {
        throw Exception('magic pass settings not applied');
      }
      if (!mounted) return;
      setState(() {
        _applyMagicPass(company);
        _savingMagicPass = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('매직패스 설정이 변경되었습니다.')));
    } catch (e) {
      print('매직패스 설정 저장 실패: $e');
      if (!mounted) return;
      setState(() {
        _magicPassOn = previousOn;
        _magicPassQuantity = previousQuantity;
        _savingMagicPass = false;
      });
      final text = e.toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            text.contains('403')
                ? '매장 관리자만 변경할 수 있습니다.'
                : text.contains('422')
                ? '수량은 0 이상의 정수로 입력해주세요.'
                : '설정 변경 실패: $e',
          ),
        ),
      );
    }
  }

  void _showMagicPassQuantityDialog(BuildContext context) {
    final controller = TextEditingController(
      text: _magicPassQuantity?.toString() ?? '',
    );

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('매직패스 수량'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          // 0 이상의 정수만. 비워서 저장하면 수량 미설정(null).
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          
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
              SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    final text = controller.text.trim();
                    final quantity = text.isEmpty ? null : int.tryParse(text);
                    if (text.isNotEmpty && quantity == null) return;
                    Navigator.pop(dialogContext);
                    if (quantity == _magicPassQuantity) return;
                    _saveMagicPass(quantity: (value: quantity));
                  },
                  child: const Text('저장'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Colors.grey.shade600,
        ),
      ),
    );
  }

  List<Widget> _companySettingTiles(BuildContext context) {
    if (_companyLoadFailed) {
      return [
        ListTile(
          leading: const Icon(Icons.error_outline, size: 18),
          title: const Text('회사 설정을 불러오지 못했습니다.'),
          subtitle: const Text('눌러서 다시 시도'),
          onTap: _loadCompany,
        ),
      ];
    }
    if (!_companyLoaded) {
      return [const ListTile(title: CupertinoActivityIndicator())];
    }
    final quantityText = _magicPassQuantity == null
        ? '미설정'
        : '$_magicPassQuantity개';
    return [
      SwitchListTile(
        secondary: const Icon(Icons.auto_awesome, size: 18),
        title: const Text('매직패스 사용'),
        value: _magicPassOn,
        onChanged: _savingMagicPass
            ? null
            : (value) => _saveMagicPass(on: value),
      ),
      Divider(height: 1, color: Colors.grey.shade100),
      ListTile(
        leading: const Icon(Icons.confirmation_number_outlined, size: 18),
        title: const Text('매직패스 수량 입력하기'),
        // 사용·차감 기능이 아직 없어 남은 수량 = 설정한 수량.
        subtitle: Text(
          _magicPassQuantity == null
              ? '수량이 설정되지 않았습니다.'
              : '오늘 남은 수량 $_magicPassQuantity개',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [Text(quantityText), const Icon(Icons.chevron_right)],
        ),
        enabled: !_savingMagicPass,
        onTap: () => _showMagicPassQuantityDialog(context),
      ),
    ];
  }

  Future<void> _loadAllTabPreference() async {
    final value = await AllTabPreference.isOn(_currentUser.id);
    if (!mounted) return;
    setState(() => _showAllTab = value);
  }

  Future<void> _setAllTabPreference(bool value) async {
    final previous = _showAllTab;
    setState(() => _showAllTab = value);
    final saved = await AllTabPreference.set(_currentUser.id, value);
    if (saved || !mounted) return;
    setState(() => _showAllTab = previous);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('설정 저장에 실패했습니다.')));
  }

  Future<void> _updateUsername(BuildContext context, String username) async {
    try {
      final updatedUser = await UserApi().updateUser(
        userId: _currentUser.id,
        userName: username,
      );

      if (!context.mounted) return;
      setState(() {
        _currentUser = updatedUser;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('이름이 변경되었습니다.')));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('이름 변경 실패: $e')));
    }
  }

  void _showUsernameDialog(BuildContext context, String currentName) {
    final controller = TextEditingController(text: currentName);

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('이름 변경'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: '새 이름을 입력하세요'),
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
              SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final newName = controller.text.trim();
                    if (newName.isEmpty || newName == currentName) return;

                    Navigator.pop(dialogContext);
                    await _updateUsername(context, newName);
                  },
                  child: const Text('변경'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<String> _sanitizeTableCardFields(List<String> rawFields) {
    final fields = rawFields
        .map((field) => field.toString())
        .where(_tableCardFieldLabels.containsKey)
        .take(2)
        .toList();

    return fields.length == 2 ? fields : _defaultTableCardFields;
  }

  Future<void> _updateTableCardFields(List<String> fields) async {
    try {
      showDialog(
        context: context,
        builder: (context) => CupertinoActivityIndicator(),
        barrierDismissible: false,
      );
      await UserApi().updateUser(userId: _currentUser.id, cardfields: fields);
      final updatedUser = await UserApi().getUser(_currentUser.id);

      if (!mounted) return;
      setState(() {
        _currentUser = updatedUser;
      });
      Navigator.pop(context);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('테이블 카드 표시 설정이 변경되었습니다.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('설정 변경 실패: $e')));
    }
  }

  void _showTableCardFieldsDialog(
    BuildContext context,
    List<String> selectedFields,
  ) {
    final selected = selectedFields.toSet();

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('테이블 카드 설정'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('홈 화면의 테이블에 표시될 정보를 선택합니다.'),
                  ..._tableCardFieldLabels.entries.map((entry) {
                    final isSelected = selected.contains(entry.key);
                    return CheckboxListTile(
                      value: isSelected,
                      title: Text(entry.value),
                      controlAffinity: ListTileControlAffinity.leading,
                      onChanged: (checked) {
                        setDialogState(() {
                          if (checked == true) {
                            if (selected.length >= 2) return;
                            selected.add(entry.key);
                          } else {
                            selected.remove(entry.key);
                          }
                        });
                      },
                    );
                  }).toList(),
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
                    SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: selected.length == 2
                            ? () async {
                                Navigator.pop(dialogContext);
                                await _updateTableCardFields(selected.toList());
                              }
                            : null,
                        child: const Text('저장'),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  // logout Function
  Future<void> _signOutAndNavigate(BuildContext context) async {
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

  Future<void> _withdrawMembership(BuildContext context) async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('user가 존재하지 않습니다')));
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CupertinoActivityIndicator()),
    );

    try {
      final uid = user.uid;

      // 카카오 로그인 유저면 카카오 연결 해제 시도
      try {
        await kakao.UserApi.instance.unlink();
      } catch (_) {}

      // 기존 Firestore 유저 문서 삭제
      await FirebaseFirestore.instance.collection('users').doc(uid).delete();

      // FastAPI 유저 삭제 (인증 토큰이 필요하므로 Firebase 계정 삭제 전에 호출)
      await UserApi().deleteUser(userId: uid);

      // Firebase Auth 계정 삭제
      await user.delete();

      if (!context.mounted) return;

      Navigator.pop(context); // 로딩창 닫기

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('회원 탈퇴가 완료되었습니다.')));

      context.goNamed(customerSignUpRouteName); // 로그인 화면(/signup)으로 스택 전체 교체
    } on FirebaseAuthException catch (e) {
      if (!context.mounted) return;

      Navigator.pop(context); // 로딩창 닫기

      if (e.code == 'requires-recent-login') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('보안 정책에 의해 재로그인이 필요합니다. 다시 로그인 후 탈퇴해주세요.'),
          ),
        );

        await FirebaseAuth.instance.signOut();

        context.goNamed(customerSignUpRouteName); // 로그인 화면(/signup)으로 스택 전체 교체
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Firebase 계정 삭제 실패: ${e.code}')));
      }
    } catch (e) {
      if (!context.mounted) return;

      Navigator.pop(context); // 로딩창 닫기

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('탈퇴 처리 중 오류가 발생했습니다: $e')));
    }
  }

  // 탈퇴 재확인 팝업 (실시간 currentRole을 받도록 수정)
  void _showWithdrawDialog(
    BuildContext context,
    UserModel currentUser,
    String currentRole,
  ) async {
    if (currentRole == 'owner') {
      // 소속원 수를 세기 위해 잠깐 로딩
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(child: CupertinoActivityIndicator()),
      );

      try {
        // 현재 회사에 소속된 유저가 몇 명인지 파이어베이스에서 검색
        final users = await UserApi().getUsersByCompnay(currentUser.companyId!);

        final memberCount = users.length;

        if (!context.mounted) return;
        Navigator.pop(context); // 로딩창 닫기

        // 소속원이 2명 이상일 때만 위임 팝업을 띄우고 함수를 종료합니다.
        if (memberCount >= 2) {
          showDialog(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('권한 위임 필요'),
              content: const Text(
                '현재 매장의 사장(Owner) 권한을 가지고 계십니다. '
                '탈퇴하시려면 먼저 다른 직원에게 사장 권한을 위임해야 합니다.\n\n확인 버튼을 누르면 직원 관리 화면으로 이동합니다.',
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
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => StaffmanagementScreen(
                                companyId: currentUser.companyId!,
                              ),
                            ),
                          );
                        },
                        child: const Text('확인'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
          return; // 위임이 필요하므로 여기서 탈퇴 프로세스 중단
        }

        // memberCount가 1명(본인 혼자)이라면 이 if문을 무사히 빠져나가
        // 아래의 일반 탈퇴 로직으로 자연스럽게 넘어가게 됩니다!
      } catch (e) {
        if (!context.mounted) return;
        Navigator.pop(context); // 로딩창 닫기
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('정보를 불러오는 중 오류가 발생했습니다. 다시 시도해주세요.')),
        );
        return;
      }
    }
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('회원 탈퇴'),
        content: const Text(
          '애플 앱스토어 규정 및 2026 보안 가이드라인에 따라, 탈퇴 즉시 귀하의 모든 개인정보와 식별 데이터는 서버에서 영구 삭제(익명화)됩니다. '
          '탈퇴 보류 기간이 없으므로 삭제된 데이터는 복구할 수 없습니다. 정말 탈퇴하시겠습니까?',
          style: TextStyle(fontSize: 14),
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
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.red,
                    side: BorderSide(color: Colors.red),
                  ),
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    _withdrawMembership(context);
                  },
                  child: const Text('탈퇴하기'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _reAssignToken(BuildContext context, UserModel user) async {
    showDialog(
      context: context,
      builder: (context) => CupertinoActivityIndicator(),
    );
    try {
      final uid = user.id;
      print('uid: $uid');
      final fcmtoken = await FirebaseMessaging.instance.getToken();
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'fcmtoken': fcmtoken,
      }, SetOptions(merge: true));
      await UserApi().updateUser(userId: uid, fcmToken: fcmtoken);
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('토큰 재발급 성공'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      Navigator.pop(context);
      print('토큰 재발급 오류: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('토큰 재발급 실패'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tableCardFields = _sanitizeTableCardFields(_currentUser.cardfields);
    final tableCardFieldText = tableCardFields
        .map((field) => _tableCardFieldLabels[field])
        .whereType<String>()
        .join(', ');

    return Scaffold(
      appBar: AppBar(title: const Text('설정'), elevation: 0.5),
      body: ListView(
        children: [
          _sectionHeader('개인별 설정'),
          ListTile(
            leading: const Icon(Icons.person, size: 18),
            title: Text(_currentUser.userName),
            subtitle: const Text('이름'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showUsernameDialog(context, _currentUser.userName),
          ),
          Divider(height: 1, color: Colors.grey.shade100),
          ListTile(
            leading: const Icon(Icons.table_chart, size: 18),
            title: const Text('테이블 카드 표시 항목'),
            subtitle: Text(tableCardFieldText),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showTableCardFieldsDialog(context, tableCardFields),
          ),
          Divider(height: 1, color: Colors.grey.shade100),
          SwitchListTile(
            secondary: const Icon(Icons.view_module, size: 18),
            title: const Text('전체 탭 보기'),
            subtitle: const Text('홈·예약·이동·히스토리 화면 맨 앞에 전체 탭을 보여줍니다.'),
            value: _showAllTab ?? false,
            onChanged: _showAllTab == null ? null : _setAllTabPreference,
          ),
          Divider(height: 1, color: Colors.grey.shade100),
          ListTile(
            leading: const Icon(Icons.help_outline, size: 18),
            title: const Text('사용법 다시 보기'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => TutorialScreen(
                  userId: _currentUser.id,
                  userName: _currentUser.userName,
                ),
              ),
            ),
          ),
          Divider(height: 1, color: Colors.grey.shade100),
          ListTile(
            leading: const Icon(Icons.confirmation_number, size: 18),
            title: const Text('알림이 오지 않나요?'),
            subtitle: const Text('토큰 다시 발급 받기'),
            onTap: () => _reAssignToken(context, _currentUser),
          ),
          if (_isOwner) ...[
            _sectionHeader('회사 설정'),
            ..._companySettingTiles(context),
          ],
          const SizedBox(height: 20),
          Divider(height: 1, color: Colors.grey.shade100),
          ListTile(
            leading: const Icon(Icons.logout, size: 18),
            title: const Text('로그아웃'),
            onTap: () => _signOutAndNavigate(context),
          ),
          Divider(height: 1, color: Colors.grey.shade100),

          ListTile(
            leading: const Icon(
              Icons.person_remove,
              size: 18,
              color: Colors.red,
            ),
            title: const Text('회원 탈퇴', style: TextStyle(color: Colors.red)),
            onTap: () =>
                _showWithdrawDialog(context, _currentUser, _currentUser.role!),
          ),
        ],
      ),
    );
  }
}
