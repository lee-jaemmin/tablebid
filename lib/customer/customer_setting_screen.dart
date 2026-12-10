import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'package:tablebid/route/route_names.dart';
import 'package:tablebid/customer/phone_verification_dialog.dart';
import 'package:tablebid/models/user_model.dart';
import 'package:tablebid/services/user_api.dart';
import 'package:tablebid/services/websocket_service.dart';

class CustomerSettingScreen extends StatefulWidget {
  final ValueChanged<UserModel>? onUserChanged;
  const CustomerSettingScreen({super.key, required this.onUserChanged});

  @override
  State<CustomerSettingScreen> createState() => _CustomerSettingScreenState();
}

class _CustomerSettingScreenState extends State<CustomerSettingScreen> {
  UserModel? _user;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    if (FirebaseAuth.instance.currentUser != null) _loadUser();
  }

  Future<void> _loadUser() async {
    try {
      final firebaseUser = FirebaseAuth.instance.currentUser;
      if (firebaseUser == null) return;
      final user = await UserApi().getUser(firebaseUser.uid);
      if (!mounted) return;
      setState(() {
        _user = user;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('사용자 정보를 불러오지 못했습니다.')));
    }
  }

  Future<void> _signOutAndNavigate(BuildContext context) async {
    try {
      await WebsocketService.instance.disconnect();
      await FirebaseAuth.instance.signOut();
      if (!context.mounted) return;
      context.goNamed(customerSignUpRouteName);
    } catch (e) {
      if (!context.mounted) return;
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
      try {
        await kakao.UserApi.instance.unlink();
      } catch (_) {}
      await FirebaseFirestore.instance.collection('users').doc(uid).delete();
      // 인증 토큰이 필요하므로 Firebase 계정 삭제 전에 호출
      await UserApi().deleteUser(userId: uid);
      await user.delete();
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('회원 탈퇴가 완료되었습니다.')));
      context.goNamed(rootRouteName);
    } on FirebaseAuthException catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context);
      if (e.code == 'requires-recent-login') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('보안 정책에 의해 재로그인이 필요합니다. 다시 로그인 후 탈퇴해주세요.'),
          ),
        );
        await FirebaseAuth.instance.signOut();
        if (!context.mounted) return;
        context.goNamed(rootRouteName);
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Firebase 계정 삭제 실패: ${e.code}')));
      }
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('탈퇴 처리 중 오류가 발생했습니다: $e')));
    }
  }

  void _showWithdrawDialog(BuildContext context) {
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
                  child: const Text(
                    '취소',
                  
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red, side: BorderSide(color: Colors.red)),
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    _withdrawMembership(context);
                  },
                  child: const Text(
                    '탈퇴하기',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showPhoneVerificationDialog() async {
    final verifiedPhoneNumber = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const PhoneVerificationDialog(),
    );
    if (!mounted || verifiedPhoneNumber == null) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const CupertinoActivityIndicator(),
    );
    try {
      final user = await UserApi().verifyPhoneNumber();
      if (!mounted) return;
      setState(() {
        _user = user;
      });
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$verifiedPhoneNumber 번호 인증이 완료되었습니다.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      if (widget.onUserChanged != null) {
        widget.onUserChanged!(user);
      }
    } catch (e) {
      print('########### 번호 인증 중 오류 발생: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('번호 인증 중 오류 발생'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
  }

  Widget _statusBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 12, color: Colors.white, height: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final firebaseUser = FirebaseAuth.instance.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('설정'), elevation: 0.5),
      body: firebaseUser == null
          ? Center(
              child: OutlinedButton(
                onPressed: () => context.pushNamed(customerSignUpRouteName),
                child: const Text('가입하기'),
              ),
            )
          : _isLoading
          ? const Center(child: CupertinoActivityIndicator())
          : ListView(
              children: [
                ListTile(
                  leading: const Icon(Icons.person, size: 18),
                  title: const Text('이름'),
                  trailing: Text(_user?.userName ?? ''),
                ),
                Divider(height: 1, color: Colors.grey.shade100),
                ListTile(
                  leading: const Icon(Icons.gavel, size: 18),
                  title: const Text('내 예약 보기'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.pushNamed(customerMyBidsRouteName),
                ),
                Divider(height: 1, color: Colors.grey.shade100),
                ListTile(
                  leading: const Icon(Icons.warning_amber, size: 18),
                  title: const Text('No Show'),
                  subtitle: const Text('3회부터 서비스 이용이 제한됩니다.'),
                  trailing: _statusBadge(
                    '${_user?.noShowCount ?? 0}회',
                    Colors.orange,
                  ),
                ),
                Divider(height: 1, color: Colors.grey.shade100),
                ListTile(
                  leading: const Icon(Icons.phone_android, size: 18),
                  title: const Text('번호 인증'),
                  onTap: _showPhoneVerificationDialog,
                  trailing: _statusBadge(
                    _user?.phoneVerified == true ? '인증 완료' : '인증 안 됨',
                    _user?.phoneVerified == true ? Colors.green : Colors.red,
                  ),
                ),
                Divider(height: 1, color: Colors.grey.shade100,),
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
                  title: const Text(
                    '회원 탈퇴',
                    style: TextStyle(color: Colors.red),
                  ),
                  onTap: () => _showWithdrawDialog(context),
                ),
                Divider(height: 1, color: Colors.grey.shade100),
              ],
            ),
    );
  }
}
