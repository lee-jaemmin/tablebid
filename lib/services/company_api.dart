import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:tablebid/methods/firebase_auth.dart';
import 'package:tablebid/models/company_model.dart';
import 'package:tablebid/models/user_model.dart';
import 'package:tablebid/services/api_client.dart';
import 'package:http/http.dart' as http;

class CompanyApi {
  Future<CompanyModel> getCompany(String companyId) async {
    final url = Uri.parse('${ApiClient.baseUrl}/companies/${companyId}');
    // 손님 화면에서도 쓰므로 로그인 상태일 때만 토큰 첨부 (owner/admin에게만 초대코드 노출)
    final headers = FirebaseAuth.instance.currentUser == null
        ? null
        : await firebaseAuthHeaders();
    final response = await http.get(url, headers: headers);

    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      final company = CompanyModel.fromJson(data);
      return company;
    }
    throw Exception(
      'Failed to get Company: ${response.statusCode} ${response.body}',
    );
  }

  Future<List<CompanyModel>> getCompanies() async {
    final url = Uri.parse('${ApiClient.baseUrl}/companies');
    final response = await http.get(url);

    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((json) => CompanyModel.fromJson(json)).toList();
    }
    throw Exception(
      'Failed to get Companies: ${response.statusCode} ${response.body}',
    );
  }

  Future<CompanyModel> createCompany({
    required String name,
    required String address,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/companies');
    final body = {'name': name, 'address': address};

    final response = await http.post(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode(body),
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return CompanyModel.fromJson(data);
    }
    throw Exception(
      'Failed to create company: ${response.statusCode} ${response.body}',
    );
  }

  Future<CompanyModel> modifySection({
    required String companyId,
    required String oldName,
    required String newName,
  }) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/companies/$companyId/modify-section',
    );

    final body = {'old_name': oldName, 'new_name': newName};

    final response = await http.patch(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode(body),
    );

    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return CompanyModel.fromJson(data);
    }
    throw Exception(
      'Failed to update Section : ${response.statusCode} ${response.body}',
    );
  }

  Future<CompanyModel> addSection({
    required String companyId,
    required String addedSection,
  }) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/companies/$companyId/add-section/$addedSection',
    );

    final response = await http.post(url, headers: await firebaseAuthHeaders());

    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return CompanyModel.fromJson(data);
    }
    throw Exception(
      'Failed to add section : ${response.statusCode} ${response.body}',
    );
  }

  Future<CompanyModel> deleteSection({
    required String companyId,
    required String removedSection,
  }) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/companies/$companyId/remove-section/$removedSection',
    );

    final response = await http.post(url, headers: await firebaseAuthHeaders());

    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return CompanyModel.fromJson(data);
    }
    throw Exception(
      'Failed to remove section : ${response.statusCode} ${response.body}',
    );
  }

  Future<CompanyModel> regenerateInviteCode({required String companyId}) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/companies/$companyId/regenerate-invite-code',
    );

    final response = await http.patch(
      url,
      headers: await firebaseAuthHeaders(),
    );

    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return CompanyModel.fromJson(data);
    }
    throw Exception(
      'Failed to regenerate invite code : ${response.statusCode} ${response.body}',
    );
  }

  Future<CompanyModel> getCompanyByCode(String inviteCode) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/companies/invite-code/${inviteCode}',
    );
    final response = await http.get(url, headers: await firebaseAuthHeaders());

    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return CompanyModel.fromJson(data);
    }
    throw Exception(
      'Failed to get Company by Code: ${response.statusCode} ${response.body}',
    );
  }

  Future<UserModel> joinCompanyWithCode(String code) async {
    final url = Uri.parse('${ApiClient.baseUrl}/join-with-code');
    final body = {'code': code};
    final response = await http.post(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode(body),
    );
    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return UserModel.fromJson(data);
    }
    throw Exception(
      'Failed to join Company by Code: ${response.statusCode} ${response.body}',
    );
  }

  Future<void> toggleTablesBid(String companyId, bool bidAvailable) async {
    final url = Uri.parse('${ApiClient.baseUrl}/toggle-tables-bid');
    final body = {'company_id': companyId, 'bid_available': bidAvailable};
    final response = await http.patch(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode(body),
    );
    if (response.statusCode == 200) {
      return;
    }
    throw Exception(
      'Failed to toggle tables bid: ${response.statusCode} ${response.body}',
    );
  }

  Future<void> setTablesBidEndAt(String companyId, DateTime bidEndAt) async {
    final url = Uri.parse('${ApiClient.baseUrl}/set-tables-bid-end-at');
    final body = {
      'company_id': companyId,
      'bid_end_at': bidEndAt.toUtc().toIso8601String(),
    };
    final response = await http.patch(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode(body),
    );
    if (response.statusCode == 200) {
      return;
    }
    throw Exception(
      'Failed to set Bid End At: ${response.statusCode} ${response.body}',
    );
  }

  Future<CompanyModel> uploadInsta(String companyId, String instaUrl) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/companies/$companyId/upload-insta',
    );
    final body = {"insta": instaUrl};
    final response = await http.patch(
      url,
      body: jsonEncode(body),
      headers: await firebaseAuthHeaders(),
    );

    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return CompanyModel.fromJson(data);
    }
    throw Exception(
      'Failed to upload insta: ${response.statusCode} ${response.body}',
    );
  }

  // 회사 설정 변경(PATCH /companies/{id}). owner/admin만 가능. 보낸 값만 바뀐다.
  // sections: 현재 섹션 전체를 원하는 순서로 (구성이 다르면 409 Sections Changed)
  // sortSectionsAlphabetically: 서버가 알파벳 순으로 정렬. sections와 같이 보내지 않는다.
  // magicPassQuantity: null이면 보내지 않음(기존 값 유지), (value: null)이면 null을 보내 수량을 비운다.
  Future<CompanyModel> updateCompany(
    String companyId, {
    List<int>? bidDays,
    List<String>? sections,
    bool? sortSectionsAlphabetically,
    bool? isBidEnd, // 입찰 마감 사용 여부. owner/admin만 가능(그 외 403)
    bool? magicPassOn,
    ({int? value})? magicPassQuantity,
    bool? isDeposit,
    ({int? value})? depositRatio, // 0~100. (value: null)이면 비율을 비운다
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/companies/$companyId');
    final body = companyUpdateBody(
      bidDays: bidDays,
      sections: sections,
      sortSectionsAlphabetically: sortSectionsAlphabetically,
      isBidEnd: isBidEnd,
      magicPassOn: magicPassOn,
      magicPassQuantity: magicPassQuantity,
      isDeposit: isDeposit,
      depositRatio: depositRatio,
    );
    final response = await http.patch(
      url,
      body: jsonEncode(body),
      headers: await firebaseAuthHeaders(),
    );

    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return CompanyModel.fromJson(data);
    }
    throw Exception(
      'Failed to update company: ${response.statusCode} ${response.body}',
    );
  }

  // 입찰 운영 요일 저장.
  Future<CompanyModel> updateBidDays(String companyId, List<int> bidDays) {
    return updateCompany(companyId, bidDays: bidDays);
  }

  // 자동 수락/자동 노쇼 설정 저장. 바꿀 필드만 보낸다. owner/admin만 가능(그 외 403).
  Future<CompanyModel> updateAutoSettings(
    String companyId, {
    bool? autoAllow,
    bool? autoShift,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/companies/$companyId');
    final response = await http.patch(
      url,
      body: jsonEncode({
        if (autoAllow != null) 'auto_allow': autoAllow,
        if (autoShift != null) 'auto_shift': autoShift,
      }),
      headers: await firebaseAuthHeaders(),
    );

    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return CompanyModel.fromJson(data);
    }
    throw Exception(
      'Failed to update auto settings: ${response.statusCode} ${response.body}',
    );
  }
}

/// PATCH /companies/{id} 본문. 값이 null인 필드는 보내지 않는다(서버에서 기존 값 유지).
/// 예외: magicPassQuantity·depositRatio는 (value: null)이면 null을 그대로 보내 값을 비운다.
/// (레코드 자체를 주지 않으면 보내지 않아 유지된다.)
Map<String, dynamic> companyUpdateBody({
  List<int>? bidDays,
  List<String>? sections,
  bool? sortSectionsAlphabetically,
  bool? isBidEnd,
  bool? magicPassOn,
  ({int? value})? magicPassQuantity,
  bool? isDeposit,
  ({int? value})? depositRatio,
}) {
  return {
    if (isBidEnd != null) 'is_bid_end': isBidEnd,
    if (bidDays != null) 'bid_days': bidDays,
    if (sections != null) 'sections': sections,
    if (sortSectionsAlphabetically != null)
      'sort_sections_alphabetically': sortSectionsAlphabetically,
    if (magicPassOn != null) 'magic_pass_on': magicPassOn,
    if (magicPassQuantity != null)
      'magic_pass_quantity': magicPassQuantity.value,
    if (isDeposit != null) 'is_deposit': isDeposit,
    if (depositRatio != null) 'deposit_ratio': depositRatio.value,
  };
}
