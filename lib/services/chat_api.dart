import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:tablebid/methods/firebase_auth.dart';
import 'package:tablebid/models/chat_message_model.dart';
import 'package:tablebid/models/chat_room_model.dart';
import 'package:tablebid/services/api_client.dart';

class ChatApiException implements Exception {
  final int statusCode;
  final String message;

  const ChatApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class ChatApi {
  ChatApiException _error(http.Response response) {
    var message = '요청 처리 중 오류가 발생했습니다.';
    try {
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic> && data['detail'] != null) {
        message = data['detail'].toString();
      }
    } catch (_) {}
    return ChatApiException(response.statusCode, message);
  }

  Future<List<ChatRoomModel>> getRooms() async {
    final url = Uri.parse('${ApiClient.baseUrl}/chat/rooms');
    final response = await http.get(url, headers: await firebaseAuthHeaders());
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((elem) => ChatRoomModel.fromJson(elem)).toList();
    }
    throw _error(response);
  }

  Future<ChatRoomModel> createRoom({
    required String name,
    required List<String> memberIds,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/chat/rooms');
    final response = await http.post(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode({'name': name, 'member_ids': memberIds}),
    );
    if (response.statusCode == 200) {
      return ChatRoomModel.fromJson(jsonDecode(response.body));
    }
    throw _error(response);
  }

  Future<void> renameRoom({required int roomId, required String name}) async {
    final url = Uri.parse('${ApiClient.baseUrl}/chat/rooms/$roomId');
    final response = await http.patch(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode({'name': name}),
    );
    if (response.statusCode != 200) throw _error(response);
  }

  Future<List<ChatMemberModel>> getMembers(int roomId) async {
    final url = Uri.parse('${ApiClient.baseUrl}/chat/rooms/$roomId/members');
    final response = await http.get(url, headers: await firebaseAuthHeaders());
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((elem) => ChatMemberModel.fromJson(elem)).toList();
    }
    throw _error(response);
  }

  Future<void> addMembers({
    required int roomId,
    required List<String> userIds,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/chat/rooms/$roomId/members');
    final response = await http.post(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode({'user_ids': userIds}),
    );
    if (response.statusCode != 200) throw _error(response);
  }

  Future<void> leaveRoom(int roomId) async {
    final url = Uri.parse('${ApiClient.baseUrl}/chat/rooms/$roomId/members/me');
    final response = await http.delete(
      url,
      headers: await firebaseAuthHeaders(),
    );
    if (response.statusCode != 200) throw _error(response);
  }

  Future<List<ChatMessageModel>> getMessages(
    int roomId, {
    int? beforeId,
    int? afterId,
    int limit = 50,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/chat/rooms/$roomId/messages')
        .replace(
          queryParameters: {
            if (beforeId != null) 'before_id': '$beforeId',
            if (afterId != null) 'after_id': '$afterId',
            'limit': '$limit',
          },
        );
    final response = await http.get(url, headers: await firebaseAuthHeaders());
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((elem) => ChatMessageModel.fromJson(elem)).toList();
    }
    throw _error(response);
  }

  Future<ChatMessageModel> sendMessage({
    required int roomId,
    required String body,
    required String clientMsgId,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/chat/rooms/$roomId/messages');
    final response = await http.post(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode({'body': body, 'client_msg_id': clientMsgId}),
    );
    if (response.statusCode == 200) {
      return ChatMessageModel.fromJson(jsonDecode(response.body));
    }
    throw _error(response);
  }

  Future<ChatMessageModel> sendFile({
    required int roomId,
    required List<int> bytes,
    required String fileName,
    String? contentType,
    required String clientMsgId,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiClient.baseUrl}/chat/rooms/$roomId/files'),
    );
    request.headers.addAll(
      await firebaseAuthHeaders(includeContentType: false),
    );
    request.fields['client_msg_id'] = clientMsgId;
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: fileName,
        contentType: contentType == null ? null : MediaType.parse(contentType),
      ),
    );
    final response = await http.Response.fromStream(await request.send());
    if (response.statusCode == 200) {
      return ChatMessageModel.fromJson(jsonDecode(response.body));
    }
    throw _error(response);
  }

  Future<void> deleteMessage(int messageId) async {
    final url = Uri.parse('${ApiClient.baseUrl}/chat/messages/$messageId');
    final response = await http.delete(
      url,
      headers: await firebaseAuthHeaders(),
    );
    if (response.statusCode != 200) throw _error(response);
  }

  Future<void> markRead({
    required int roomId,
    required int lastReadMessageId,
  }) async {
    final url = Uri.parse('${ApiClient.baseUrl}/chat/rooms/$roomId/read');
    final response = await http.put(
      url,
      headers: await firebaseAuthHeaders(),
      body: jsonEncode({'last_read_message_id': lastReadMessageId}),
    );
    if (response.statusCode != 200) throw _error(response);
  }
}
