import 'package:tablebid/models/chat_message_model.dart';

class ChatRoomModel {
  final int id;
  final String companyId;
  final String name;
  final bool isDefault;
  final String? createdBy;
  final DateTime createdAt;
  final int memberCount;
  final int unreadCount;
  final int lastReadMessageId;
  final ChatMessageModel? lastMessage;

  const ChatRoomModel({
    required this.id,
    required this.companyId,
    required this.name,
    required this.isDefault,
    this.createdBy,
    required this.createdAt,
    required this.memberCount,
    required this.unreadCount,
    required this.lastReadMessageId,
    this.lastMessage,
  });

  factory ChatRoomModel.fromJson(Map<String, dynamic> json) {
    final lastMessage = json['last_message'];
    return ChatRoomModel(
      id: json['id'],
      companyId: json['company_id'],
      name: json['name'] ?? '',
      isDefault: json['is_default'] ?? false,
      createdBy: json['created_by'],
      createdAt: DateTime.parse(json['created_at']).toLocal(),
      memberCount: json['member_count'] ?? 0,
      unreadCount: json['unread_count'] ?? 0,
      lastReadMessageId: json['last_read_message_id'] ?? 0,
      lastMessage: lastMessage is Map<String, dynamic>
          ? ChatMessageModel.fromJson(lastMessage)
          : null,
    );
  }
}

class ChatMemberModel {
  final String userId;
  final String userName;
  final String? role;

  const ChatMemberModel({
    required this.userId,
    required this.userName,
    this.role,
  });

  factory ChatMemberModel.fromJson(Map<String, dynamic> json) {
    return ChatMemberModel(
      userId: json['user_id'],
      userName: json['username'] ?? '이름 미지정',
      role: json['role'],
    );
  }
}
