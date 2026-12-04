import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:tablebid/methods/firebase_auth.dart';
import 'package:tablebid/models/text_purchase_model.dart';
import 'package:tablebid/services/api_client.dart';

class TextPurchaseApiException implements Exception {
  final int statusCode;
  final String message;

  const TextPurchaseApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class TextPurchaseApi {
  Future<List<TextPurchaseModel>> getByTable(String tableId) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/tables/$tableId/text-purchases',
    );
    final response = await http.get(url, headers: await firebaseAuthHeaders());
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data
          .map(
            (json) => TextPurchaseModel.fromJson(json as Map<String, dynamic>),
          )
          .toList();
    }
    throw _exception(response);
  }

  Future<TextPurchaseModel> create({
    required String tableId,
    required String description,
    required int price,
  }) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/tables/$tableId/text-purchases',
    );
    final response = await http.post(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode({'description': description, 'price': price}),
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      return TextPurchaseModel.fromJson(jsonDecode(response.body));
    }
    throw _exception(response);
  }

  Future<TextPurchaseModel> update({
    required int purchaseId,
    String? description,
    int? price,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/text-purchases/$purchaseId');
    final response = await http.patch(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode({
        if (description != null) 'description': description,
        if (price != null) 'price': price,
      }),
    );
    if (response.statusCode == 200) {
      return TextPurchaseModel.fromJson(jsonDecode(response.body));
    }
    throw _exception(response);
  }

  Future<void> delete(int purchaseId) async {
    final url = Uri.parse('${ApiClient.baseUrl}/text-purchases/$purchaseId');
    final response = await http.delete(
      url,
      headers: await firebaseAuthHeaders(),
    );
    if (response.statusCode == 200 || response.statusCode == 204) return;
    throw _exception(response);
  }

  Future<List<TextPurchaseModel>> getByHistory(int historyId) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/histories/$historyId/text-purchases',
    );
    final response = await http.get(url, headers: await firebaseAuthHeaders());
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data
          .map(
            (json) => TextPurchaseModel.fromJson(json as Map<String, dynamic>),
          )
          .toList();
    }
    throw _exception(response);
  }

  TextPurchaseApiException _exception(http.Response response) {
    String message = response.body;
    try {
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic> && data['detail'] != null) {
        message = data['detail'].toString();
      }
    } catch (_) {}
    return TextPurchaseApiException(response.statusCode, message);
  }
}
