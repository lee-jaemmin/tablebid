import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// '전체' 탭 보기 설정 (홈·예약·이동·히스토리 화면).
/// 보기 방식만 바꾸는 설정이라 서버가 아니라 기기에 계정별로 저장한다. 기본값은 꺼짐.
class AllTabPreference {
  static final _preferences = SharedPreferencesAsync();

  static String _key(String userId) => 'staff_show_all_tab_$userId';

  static Future<bool> isOn(String userId) async {
    try {
      return await _preferences.getBool(_key(userId)) ?? false;
    } catch (e) {
      debugPrint('전체 탭 설정 읽기 실패: $e');
      return false;
    }
  }

  /// 저장 성공 여부를 돌려준다.
  static Future<bool> set(String userId, bool value) async {
    try {
      await _preferences.setBool(_key(userId), value);
      return true;
    } catch (e) {
      debugPrint('전체 탭 설정 저장 실패: $e');
      return false;
    }
  }
}
