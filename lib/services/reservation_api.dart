import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:tablebid/methods/reservation_phone_number.dart';
import 'package:tablebid/methods/firebase_auth.dart';
import 'package:tablebid/models/customer_reservation_model.dart';
import 'package:tablebid/models/reservation_model.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/screens/reservation_purchase_screen.dart';
import 'package:tablebid/services/api_client.dart';

class ReservationApi {
  Future<ReservationModel> getReservation(int reservationId) async {
    final url = Uri.parse('${ApiClient.baseUrl}/reservations/$reservationId');

    final response = await http.get(url, headers: await firebaseAuthHeaders());

    if (response.statusCode == 200) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return ReservationModel.fromJson(data);
    }
    throw Exception(
      "Failed to get Reservation: ${response.statusCode} ${response.body}",
    );
  }

  // 직원용
  Future<List<ReservationModel>> getReservationsByTable(String tableId) async {
    final url = Uri.parse('${ApiClient.baseUrl}/tables/$tableId/reservations');

    final response = await http.get(url, headers: await firebaseAuthHeaders());

    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((elem) => ReservationModel.fromJson(elem)).toList();
    }
    throw Exception(
      "Failed to get Reservations: ${response.statusCode} ${response.body}",
    );
  }

  // 손님용
  Future<List<CustomerReservationModel>> getCustomerReservationsByTable(
    String tableId,
  ) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/public/tables/$tableId/reservations',
    );

    final response = await http.get(url, headers: await firebaseAuthHeaders());

    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data
          .map((elem) => CustomerReservationModel.fromJson(elem))
          .toList();
    }
    throw Exception(
      "Failed to get Reservations: ${response.statusCode} ${response.body}",
    );
  }

  // 손님용
  Future<void> customerReservationMove({
    required int reservationId,
    required String fromTableId,
    required String toTableId,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/customer-reservation-move');
    final body = {
      'reservation_id': reservationId,
      'from_table_id': fromTableId,
      'to_table_id': toTableId,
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
      "Failed to change customer bid table: ${response.statusCode} ${response.body}",
    );
  }

  Future<ReservationModel> updateReservation({
    required int reservationId,
    String? tableId,
    DateTime? reservationTime,
    String? customerName,
    String? customerPhone,
    int? bidPrice,
    bool? isFixed,
    DateTime? fixedAt,
    DateTime? arrivalAt,
    String? reason, // 직원 테이블 이동 사유(최대 200자)
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/reservations/$reservationId');

    final body = {
      if (tableId != null) 'table_id': tableId,
      if (reservationTime != null)
        'reservation_time': reservationTime.toUtc().toIso8601String(),
      if (customerName != null) 'customer_name': customerName,
      if (customerPhone != null)
        'customer_phone': toReservationServerPhone(customerPhone),
      if (bidPrice != null) 'bid_price': bidPrice,
      if (isFixed != null) 'is_fixed': isFixed,
      if (fixedAt != null) 'fixed_at': fixedAt.toUtc().toIso8601String(),
      if (arrivalAt != null) 'arrival_at': arrivalAt.toUtc().toIso8601String(),
      if (reason != null) 'reason': reason,
    };

    final response = await http.patch(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode(body),
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return ReservationModel.fromJson(data);
    }
    throw Exception(
      'Failed to update Reservation: ${response.statusCode} ${response.body}',
    );
  }

  Future<void> deleteReservation({
    required int reservationId,
    String? idToken,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/reservations/$reservationId');
    final response = await http.delete(
      url,
      headers: await firebaseAuthHeaders(),
    );

    if (response.statusCode == 200 || response.statusCode == 204) {
      return;
    }
    throw Exception(
      'Failed to delete Reservation: ${response.statusCode} ${response.body}',
    );
  }

  Future<ReservationModel> registerCustomerReservation({
    DateTime? reservationTime,
    required String tableId,
    List<SelectedItem>? items,
    int? bidPrice,
  }) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/tables/${tableId}/register-reservation',
    );

    final body = {
      if (reservationTime != null)
        'reservation_time': reservationTime.toUtc().toIso8601String(),
      'bid_price': bidPrice,
      'purchases': (items ?? [])
          .map((item) => {'item_id': item.itemId, 'quantity': item.quantity})
          .toList(),
    };

    final response = await http.post(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode(body),
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return ReservationModel.fromJson(data);
    }
    throw Exception(
      'Failed to register Reservation: ${response.statusCode} ${response.body}',
    );
  }

  Future<ReservationModel> registerStaffReservation({
    DateTime? reservationTime,
    required String tableId,
    required String customerName,
    required String customerPhone,
    List<SelectedItem>? items,
    int? bidPrice,
    bool isFixed = false,
  }) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/staff/tables/${tableId}/register-reservation',
    );

    final body = {
      if (reservationTime != null)
        'reservation_time': reservationTime.toUtc().toIso8601String(),
      'customer_name': customerName,
      'customer_phone': toReservationServerPhone(customerPhone),
      'bid_price': bidPrice,
      'is_fixed': isFixed,
      'purchases': (items ?? [])
          .map((item) => {'item_id': item.itemId, 'quantity': item.quantity})
          .toList(),
    };

    final response = await http.post(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode(body),
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return ReservationModel.fromJson(data);
    }
    throw Exception(
      'Failed to register Reservation: ${response.statusCode} ${response.body}',
    );
  }

  Future<ReservationModel> createReservation({
    DateTime? reservationTime,
    required String tableId,
    required String customerName,
    required String customerPhone,
    int? bidPrice,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/reservations');

    final body = {
      if (reservationTime != null)
        'reservation_time': reservationTime.toUtc().toIso8601String(),
      'customer_name': customerName,
      'customer_phone': toReservationServerPhone(customerPhone),
      if (bidPrice != null) 'bid_price': bidPrice,
    };

    final response = await http.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      final Map<String, dynamic> data = jsonDecode(response.body);
      return ReservationModel.fromJson(data);
    }
    throw Exception(
      'Failed to register Reservation: ${response.statusCode} ${response.body}',
    );
  }

  Future<TableModel> reservationCheckIn({required int reservationId}) async {
    final url = Uri.parse(
      '${ApiClient.baseUrl}/reservations/${reservationId}/check-in',
    );
    print("ReservationId: $reservationId");
    print("URl: $url");

    final response = await http.post(url, headers: await firebaseAuthHeaders());

    if (response.statusCode == 200 || response.statusCode == 201) {
      print('check-in response body: ${response.body}');
      final Map<String, dynamic> data = jsonDecode(response.body);
      return TableModel.fromJson(data);
    }
    throw Exception(
      'Failed to check-in Reservation: ${response.statusCode} ${response.body}',
    );
  }

  Future<ReservationModel?> reservationUnder() async {
    final url = Uri.parse('${ApiClient.baseUrl}/reservations-under');
    final response = await http.get(url, headers: await firebaseAuthHeaders());

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>?;
      if (data == null) {
        return null;
      }
      return ReservationModel.fromJson(data);
    }
    throw Exception(
      'Failed to check reservation under: ${response.statusCode} ${response.body}',
    );
  }

  Future<void> allowAllBids(String companyId) async {
    final url = Uri.parse('${ApiClient.baseUrl}/allow-all-bids/$companyId');
    final response = await http.patch(
      url,
      headers: await firebaseAuthHeaders(),
    );

    if (response.statusCode == 200) {
      return;
    }
    throw Exception(
      'Failed to allow all bids: ${response.statusCode} ${response.body}',
    );
  }
}
