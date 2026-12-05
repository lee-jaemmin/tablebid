class ChatMessageModel {
  final int id;
  final int roomId;
  final String? senderId;
  final String senderName;
  final String messageType; // 'text' | 'file'
  final String? body;
  final String? fileName;
  final int? fileSize;
  final String? contentType;
  final String? fileUrl;
  final String? clientMsgId;
  final bool deleted;
  final DateTime createdAt;

  const ChatMessageModel({
    required this.id,
    required this.roomId,
    this.senderId,
    required this.senderName,
    required this.messageType,
    this.body,
    this.fileName,
    this.fileSize,
    this.contentType,
    this.fileUrl,
    this.clientMsgId,
    required this.deleted,
    required this.createdAt,
  });

  bool get isFile => messageType == 'file';
  bool get isImage => isFile && (contentType ?? '').startsWith('image/');

  factory ChatMessageModel.fromJson(Map<String, dynamic> json) {
    return ChatMessageModel(
      id: json['id'],
      roomId: json['room_id'],
      senderId: json['sender_id'],
      senderName: json['sender_name'] ?? '',
      messageType: json['message_type'] ?? 'text',
      body: json['body'],
      fileName: json['file_name'],
      fileSize: json['file_size'],
      contentType: json['content_type'],
      fileUrl: json['file_url'],
      clientMsgId: json['client_msg_id'],
      deleted: json['deleted'] ?? false,
      createdAt: DateTime.parse(json['created_at']).toLocal(),
    );
  }
}
