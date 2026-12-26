import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:tablebid/methods/firebase_auth.dart';
import 'package:tablebid/models/table_history_model.dart';
import 'package:tablebid/services/api_client.dart';

class HistoryApi {
  Future<TableHistoryModel> getHistory(int historyId) async {
    final url = Uri.parse('${ApiClient.baseUrl}/histories/${historyId}');

    final response = await http.get(url, headers: await firebaseAuthHeaders());

    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return TableHistoryModel.fromJson(data);
    }
    throw Exception(
      'Failed to get History: ${response.statusCode} ${response.body}',
    );
  }

  /// 매장 전체 히스토리 중 아웃 시각이 [startTime]~[endTime]인 것.
  Future<List<TableHistoryModel>> getHistoriesByCompany({
    required String companyId,
    required DateTime startTime,
    required DateTime endTime,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/companies/$companyId/histories')
        .replace(
          queryParameters: {
            'start_time': startTime.toUtc().toIso8601String(),
            'end_time': endTime.toUtc().toIso8601String(),
          },
        );

    final response = await http.get(url, headers: await firebaseAuthHeaders());

    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((json) => TableHistoryModel.fromJson(json)).toList();
    }
    throw Exception(
      'Failed to get Histories: ${response.statusCode} ${response.body}',
    );
  }

  // 입장 후 20분 이내 아웃은 서버가 히스토리를 만들지 않고
  // {"message": "Table out succeeded without history"}만 돌려준다 → null.
  Future<TableHistoryModel?> tableOutAndCreateHistory({
    required String tableId,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/tables/$tableId/out');

    final response = await http.post(url, headers: await firebaseAuthHeaders());

    if (response.statusCode == 200 || response.statusCode == 201) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      if (data['id'] == null) return null;
      return TableHistoryModel.fromJson(data);
    }
    throw Exception(
      'Failed to out Table and Create a History: ${response.statusCode} ${response.body}',
    );
  }

  Future<void> reRegisterTable({
    required int historyId,
    required String tableId,
  }) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/tables/$tableId/re-register/histories/$historyId',
    );

    final response = await http.post(url, headers: await firebaseAuthHeaders());

    if (response.statusCode == 200) {
      return;
    }
    throw Exception(
      "Failed to reregister table: ${response.statusCode} ${response.body}",
    );
  }
}
