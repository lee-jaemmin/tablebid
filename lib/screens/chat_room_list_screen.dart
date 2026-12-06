import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:tablebid/models/chat_room_model.dart';
import 'package:tablebid/models/web_socket_event.dart';
import 'package:tablebid/services/chat_api.dart';
import 'package:tablebid/services/websocket_service.dart';
import 'package:tablebid/widgets/chat_member_picker.dart';

/// 하단 바 '채팅' 탭 본문. 내가 멤버인 방만 보인다.
class ChatRoomListScreen extends StatefulWidget {
  final String companyId;
  final String userId;

  const ChatRoomListScreen({
    super.key,
    required this.companyId,
    required this.userId,
  });

  @override
  State<ChatRoomListScreen> createState() => _ChatRoomListScreenState();
}

class _ChatRoomListScreenState extends State<ChatRoomListScreen> {
  List<ChatRoomModel> _rooms = [];
  bool _isLoading = true;
  StreamSubscription<WebSocketEvent>? _webSocketEventSubscription;
  Timer? _reloadDebounce;

  @override
  void initState() {
    super.initState();
    _loadRooms();
    _webSocketEventSubscription = WebsocketService.instance.events.listen(
      (event) {
        if (!mounted) return;
        if (event.type == 'chat_message' ||
            event.type == 'chat_message_deleted' ||
            event.type == 'chat_room_changed') {
          // 신호가 몰려와도 한 번만 다시 불러온다.
          _reloadDebounce?.cancel();
          _reloadDebounce = Timer(
            const Duration(milliseconds: 300),
            _loadRooms,
          );
        }
      },
      onError: (error) {
        print('채팅 웹소켓 이벤트 처리 실패: $error');
      },
    );
  }

  @override
  void dispose() {
    _reloadDebounce?.cancel();
    _webSocketEventSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadRooms() async {
    try {
      final rooms = await ChatApi().getRooms();
      if (!mounted) return;
      setState(() {
        _rooms = rooms;
        _isLoading = false;
      });
    } catch (e) {
      print('채팅방 목록 불러오기 실패: $e');
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  Future<void> _createRoom() async {
    final nameCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('채팅방 만들기'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          maxLength: 50,
          decoration: const InputDecoration(hintText: '방 이름 (예: 홀, 바)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, nameCtrl.text.trim()),
            child: const Text('다음'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;

    final memberIds = await showChatMemberPicker(
      context: context,
      companyId: widget.companyId,
      currentUserId: widget.userId,
      title: '초대할 직원',
      confirmLabel: '만들기',
    );
    if (memberIds == null || !mounted) return;

    try {
      final room = await ChatApi().createRoom(name: name, memberIds: memberIds);
      await _loadRooms();
      if (!mounted) return;
      _openRoom(room);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('채팅방을 만들지 못했습니다.')));
    }
  }

  Future<void> _openRoom(ChatRoomModel room) async {
    await context.pushNamed(
      'workerChat',
      pathParameters: {'roomId': '${room.id}'},
    );
    // 돌아오면 안 읽은 수 갱신
    if (mounted) _loadRooms();
  }

  String _formatTime(DateTime time) {
    final now = DateTime.now();
    if (now.year == time.year &&
        now.month == time.month &&
        now.day == time.day) {
      return DateFormat('HH:mm').format(time);
    }
    return DateFormat('MM/dd').format(time);
  }

  String _preview(ChatRoomModel room) {
    final message = room.lastMessage;
    if (message == null) return '';
    if (message.deleted) return '삭제된 메시지입니다.';
    if (message.isFile) return '${message.senderName}: 파일';
    return '${message.senderName}: ${message.body ?? ''}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('채팅'),
        actions: [
          IconButton(
            tooltip: '채팅방 만들기',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: _createRoom,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CupertinoActivityIndicator())
          : RefreshIndicator(
              onRefresh: _loadRooms,
              child: _rooms.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 120),
                        Center(child: Text('참여 중인 채팅방이 없습니다.')),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: _rooms.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 4),
                      itemBuilder: (context, index) {
                        final room = _rooms[index];
                        final lastMessage = room.lastMessage;
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          leading: CircleAvatar(
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.primaryContainer,
                            child: Icon(
                              room.isDefault ? Icons.campaign : Icons.forum,
                            ),
                          ),
                          title: Text(
                            '${room.name} (${room.memberCount})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            _preview(room),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              if (lastMessage != null)
                                Text(
                                  _formatTime(lastMessage.createdAt),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey,
                                  ),
                                ),
                              if (room.unreadCount > 0)
                                Container(
                                  margin: const EdgeInsets.only(top: 4),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.redAccent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    room.unreadCount > 99
                                        ? '99+'
                                        : '${room.unreadCount}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          onTap: () => _openRoom(room),
                        );
                      },
                    ),
            ),
    );
  }
}
