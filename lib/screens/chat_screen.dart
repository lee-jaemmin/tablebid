import 'dart:async';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:tablebid/models/chat_message_model.dart';
import 'package:tablebid/models/chat_room_model.dart';
import 'package:tablebid/models/web_socket_event.dart';
import 'package:tablebid/services/chat_api.dart';
import 'package:tablebid/services/websocket_service.dart';
import 'package:tablebid/widgets/chat_member_picker.dart';
import 'package:url_launcher/url_launcher.dart';

/// 채팅방 화면. 소켓 신호(chat_message)를 받으면 after_id로 새 메시지만 가져온다.
class ChatScreen extends StatefulWidget {
  final String companyId;
  final int roomId;
  final String userId;
  final String? userRole;

  const ChatScreen({
    super.key,
    required this.companyId,
    required this.roomId,
    required this.userId,
    this.userRole,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final ChatApi _chatApi = ChatApi();
  final TextEditingController _inputCtrl = _NoComposingUnderlineController();
  final ScrollController _scrollCtrl = ScrollController();
  final Random _random = Random();

  ChatRoomModel? _room;
  List<ChatMessageModel> _messages = []; // 오래된 것 → 최신 순
  bool _isLoading = true;
  String? _loadError;
  bool _isLoadingOlder = false;
  bool _hasMoreOlder = true;
  bool _isFetchingNew = false;
  bool _fetchNewAgain = false;
  // 서버 응답 전에 먼저 그리는 내 메시지 (낙관적 UI). 보낸 순서대로 하나씩 전송한다.
  final List<_PendingMessage> _pending = [];
  bool _isProcessingQueue = false;
  int _lastMarkedReadId = 0;
  StreamSubscription<WebSocketEvent>? _webSocketEventSubscription;

  int get _lastMessageId => _messages.isEmpty ? 0 : _messages.last.id;

  bool get _canDeleteOthers =>
      widget.userRole == 'owner' || widget.userRole == 'admin';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollCtrl.addListener(_onScroll);
    _webSocketEventSubscription = WebsocketService.instance.events.listen(
      _handleWebSocketEvent,
      onError: (error) {
        print('채팅 웹소켓 이벤트 처리 실패: $error');
      },
    );
    _loadInitial();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _webSocketEventSubscription?.cancel();
    _scrollCtrl.dispose();
    _inputCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 백그라운드 동안 놓친 메시지 보충
    if (state == AppLifecycleState.resumed && !_isLoading) {
      _fetchNewMessages();
    }
  }

  void _handleWebSocketEvent(WebSocketEvent event) {
    if (!mounted) return;
    final roomId = event.payload['room_id'];
    if (roomId != widget.roomId) return;

    if (event.type == 'chat_message') {
      _fetchNewMessages();
    } else if (event.type == 'chat_message_deleted') {
      final messageId = event.payload['message_id'];
      _markDeletedLocally(messageId);
    } else if (event.type == 'chat_room_changed') {
      _loadRoom();
    }
  }

  Future<void> _loadInitial() async {
    try {
      final results = await Future.wait([
        _chatApi.getRooms(),
        _chatApi.getMessages(widget.roomId),
      ]);
      if (!mounted) return;
      final rooms = results[0] as List<ChatRoomModel>;
      final messages = results[1] as List<ChatMessageModel>;
      final room = rooms.where((r) => r.id == widget.roomId).firstOrNull;
      setState(() {
        _room = room;
        _messages = messages;
        _hasMoreOlder = messages.length >= 50;
        _loadError = room == null ? '참여 중인 채팅방이 아닙니다.' : null;
        _isLoading = false;
      });
      _markRead();
    } catch (e) {
      print('채팅 불러오기 실패: $e');
      if (!mounted) return;
      setState(() {
        _loadError = e is ChatApiException && e.statusCode == 403
            ? '참여 중인 채팅방이 아닙니다.'
            : '채팅을 불러오지 못했습니다.';
        _isLoading = false;
      });
    }
  }

  Future<void> _loadRoom() async {
    try {
      final rooms = await _chatApi.getRooms();
      if (!mounted) return;
      final room = rooms.where((r) => r.id == widget.roomId).firstOrNull;
      setState(() => _room = room);
    } catch (e) {
      print('채팅방 정보 갱신 실패: $e');
    }
  }

  Future<void> _fetchNewMessages() async {
    // 신호가 연달아 오면 진행 중인 요청이 끝난 뒤 한 번 더 가져온다.
    if (_isFetchingNew) {
      _fetchNewAgain = true;
      return;
    }
    _isFetchingNew = true;
    try {
      do {
        _fetchNewAgain = false;
        final newMessages = await _chatApi.getMessages(
          widget.roomId,
          afterId: _lastMessageId,
          limit: 100,
        );
        if (!mounted) return;
        if (newMessages.isNotEmpty) {
          setState(() => _appendMessages(newMessages));
          _markRead();
          if (newMessages.length >= 100) _fetchNewAgain = true;
        }
      } while (_fetchNewAgain && mounted);
    } catch (e) {
      print('새 메시지 불러오기 실패: $e');
    } finally {
      _isFetchingNew = false;
    }
  }

  void _appendMessages(List<ChatMessageModel> newMessages) {
    final existingIds = _messages.map((m) => m.id).toSet();
    final toAdd = newMessages.where((m) => !existingIds.contains(m.id));
    _messages = [..._messages, ...toAdd]..sort((a, b) => a.id.compareTo(b.id));
    final arrivedClientIds = newMessages
        .map((m) => m.clientMsgId)
        .whereType<String>()
        .toSet();
    _pending.removeWhere((p) => arrivedClientIds.contains(p.clientMsgId));
  }

  void _onScroll() {
    // reverse 리스트라서 maxScrollExtent 쪽이 과거 메시지
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 200) {
      _loadOlder();
    }
  }

  Future<void> _loadOlder() async {
    if (_isLoadingOlder || !_hasMoreOlder || _messages.isEmpty) return;
    setState(() => _isLoadingOlder = true);
    try {
      final older = await _chatApi.getMessages(
        widget.roomId,
        beforeId: _messages.first.id,
      );
      if (!mounted) return;
      setState(() {
        final existingIds = _messages.map((m) => m.id).toSet();
        _messages = [
          ...older.where((m) => !existingIds.contains(m.id)),
          ..._messages,
        ];
        _hasMoreOlder = older.length >= 50;
        _isLoadingOlder = false;
      });
    } catch (e) {
      print('이전 메시지 불러오기 실패: $e');
      if (!mounted) return;
      setState(() => _isLoadingOlder = false);
    }
  }

  Future<void> _markRead() async {
    final lastId = _lastMessageId;
    if (lastId <= _lastMarkedReadId) return;
    _lastMarkedReadId = lastId;
    try {
      await _chatApi.markRead(roomId: widget.roomId, lastReadMessageId: lastId);
    } catch (e) {
      print('읽음 처리 실패: $e');
    }
  }

  String _newClientMsgId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 31)}';

  /// 웹: Enter = 전송, Shift+Enter = 줄바꿈
  KeyEventResult _handleWebEnter(FocusNode node, KeyEvent event) {
    if (!kIsWeb || event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    // 한글 조합 중인 마지막 글자가 확정된 뒤 보내도록 아주 잠깐 미룬다.
    Timer(const Duration(milliseconds: 30), _sendText);
    return KeyEventResult.handled;
  }

  void _sendText() {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    _inputCtrl.clear();
    _enqueue(_PendingMessage.text(clientMsgId: _newClientMsgId(), body: text));
  }

  Future<void> _sendImage() async {
    final XFile? picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;

    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 10 * 1024 * 1024) {
      _showSnackBar('10MB 이하 파일만 보낼 수 있습니다.');
      return;
    }
    _enqueue(
      _PendingMessage.image(
        clientMsgId: _newClientMsgId(),
        bytes: bytes,
        fileName: picked.name,
        contentType: picked.mimeType,
      ),
    );
  }

  void _enqueue(_PendingMessage pending) {
    setState(() => _pending.add(pending));
    if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
    _processQueue();
  }

  Future<void> _processQueue() async {
    if (_isProcessingQueue) return;
    _isProcessingQueue = true;
    try {
      while (mounted) {
        final next = _pending
            .where((p) => p.status == _PendingStatus.sending)
            .firstOrNull;
        if (next == null) break;

        try {
          final message = next.bytes != null
              ? await _chatApi.sendFile(
                  roomId: widget.roomId,
                  bytes: next.bytes!,
                  fileName: next.fileName ?? 'image.jpg',
                  contentType: next.contentType,
                  clientMsgId: next.clientMsgId,
                )
              : await _chatApi.sendMessage(
                  roomId: widget.roomId,
                  body: next.body!,
                  clientMsgId: next.clientMsgId,
                );
          if (!mounted) return;
          setState(() {
            _pending.remove(next);
            _appendMessages([message]);
          });
          _markRead();
        } catch (e) {
          print('메시지 전송 실패: $e');
          if (!mounted) return;
          setState(() {
            next.status = _PendingStatus.failed;
            next.errorText = e is ChatApiException && e.statusCode == 400
                ? '보낼 수 없는 파일 형식입니다. 사진 (jpg, png)만 전송 가능.'
                : null;
          });
        }
      }
    } finally {
      _isProcessingQueue = false;
    }
  }

  Future<void> _showFailedActions(_PendingMessage pending) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (pending.errorText != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(pending.errorText!),
              ),
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('다시 보내기'),
              onTap: () => Navigator.pop(sheetContext, 'retry'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('삭제'),
              onTap: () => Navigator.pop(sheetContext, 'remove'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'retry') {
      // 같은 client_msg_id로 재전송 → 이미 저장됐다면 서버가 기존 메시지를 돌려준다.
      setState(() {
        pending.status = _PendingStatus.sending;
        pending.errorText = null;
      });
      _processQueue();
    } else {
      setState(() => _pending.remove(pending));
    }
  }

  void _markDeletedLocally(dynamic messageId) {
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index < 0) return;
    final old = _messages[index];
    setState(() {
      _messages[index] = ChatMessageModel(
        id: old.id,
        roomId: old.roomId,
        senderId: old.senderId,
        senderName: old.senderName,
        messageType: old.messageType,
        deleted: true,
        createdAt: old.createdAt,
      );
    });
  }

  Future<void> _confirmDelete(ChatMessageModel message) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('메시지 삭제'),
        content: const Text('이 메시지를 삭제할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _chatApi.deleteMessage(message.id);
      _markDeletedLocally(message.id);
    } catch (e) {
      _showSnackBar('메시지를 삭제하지 못했습니다.');
    }
  }

  Future<void> _showMembers() async {
    try {
      final members = await _chatApi.getMembers(widget.roomId);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('참여자 ${members.length}명'),
          content: SizedBox(
            width: 320,
            height: 360,
            child: ListView(
              children: members
                  .map(
                    (member) => ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: Text(member.userName),
                      subtitle: member.role == 'owner'
                          ? const Text('대표')
                          : member.role == 'admin'
                          ? const Text('관리자')
                          : null,
                    ),
                  )
                  .toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('닫기'),
            ),
          ],
        ),
      );
    } catch (e) {
      _showSnackBar('참여자를 불러오지 못했습니다.');
    }
  }

  Future<void> _invite() async {
    List<ChatMemberModel> members;
    try {
      members = await _chatApi.getMembers(widget.roomId);
    } catch (e) {
      _showSnackBar('참여자를 불러오지 못했습니다.');
      return;
    }
    if (!mounted) return;
    final userIds = await showChatMemberPicker(
      context: context,
      companyId: widget.companyId,
      currentUserId: widget.userId,
      title: '직원 초대',
      confirmLabel: '초대',
      disabledUserIds: members.map((m) => m.userId).toSet(),
    );
    if (userIds == null || userIds.isEmpty) return;
    try {
      await _chatApi.addMembers(roomId: widget.roomId, userIds: userIds);
      await _loadRoom();
      _showSnackBar('초대했습니다.');
    } catch (e) {
      _showSnackBar(
        e is ChatApiException && e.statusCode == 409
            ? '이미 참여 중인 직원이 있습니다.'
            : '초대하지 못했습니다.',
      );
    }
  }

  Future<void> _rename() async {
    final ctrl = TextEditingController(text: _room?.name ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('방 이름 변경'),
        content: TextField(controller: ctrl, autofocus: true, maxLength: 50),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, ctrl.text.trim()),
            child: const Text('변경'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    try {
      await _chatApi.renameRoom(roomId: widget.roomId, name: name);
      await _loadRoom();
    } catch (e) {
      _showSnackBar('이름을 바꾸지 못했습니다.');
    }
  }

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('채팅방 나가기'),
        content: const Text('나가면 이 방의 메시지와 알림을 받지 않습니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('나가기'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _chatApi.leaveRoom(widget.roomId);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      _showSnackBar('채팅방에서 나가지 못했습니다.');
    }
  }

  Future<void> _openFile(ChatMessageModel message) async {
    final fileUrl = message.fileUrl;
    if (fileUrl == null) return;
    final uri = Uri.parse(fileUrl);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      _showSnackBar('파일을 열지 못했습니다.');
    }
  }

  void _showSnackBar(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    return Scaffold(
      appBar: AppBar(
        title: Text(room == null ? '채팅' : '${room.name} (${room.memberCount})'),
        actions: [
          if (room != null)
            PopupMenuButton<String>(
              onSelected: (value) {
                switch (value) {
                  case 'members':
                    _showMembers();
                  case 'invite':
                    _invite();
                  case 'rename':
                    _rename();
                  case 'leave':
                    _leave();
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'members', child: Text('참여자 보기')),
                const PopupMenuItem(value: 'invite', child: Text('직원 초대')),
                const PopupMenuItem(value: 'rename', child: Text('방 이름 변경')),
                if (!room.isDefault)
                  const PopupMenuItem(value: 'leave', child: Text('나가기')),
              ],
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CupertinoActivityIndicator());
    }
    if (_loadError != null) {
      return Center(child: Text(_loadError!));
    }

    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => FocusScope.of(context).unfocus(),
              child: ListView.builder(
                controller: _scrollCtrl,
                reverse: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                itemCount:
                    _pending.length +
                    _messages.length +
                    (_isLoadingOlder ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index < _pending.length) {
                    return _buildPendingMessage(
                      _pending[_pending.length - 1 - index],
                    );
                  }
                  index -= _pending.length;
                  if (index >= _messages.length) {
                    return const Padding(
                      padding: EdgeInsets.all(8),
                      child: Center(child: CupertinoActivityIndicator()),
                    );
                  }
                  final messageIndex = _messages.length - 1 - index;
                  final message = _messages[messageIndex];
                  final previous = messageIndex > 0
                      ? _messages[messageIndex - 1]
                      : null;
                  final showDate =
                      previous == null ||
                      !DateUtils.isSameDay(
                        previous.createdAt,
                        message.createdAt,
                      );
                  return Column(
                    children: [
                      if (showDate) _buildDateDivider(message.createdAt),
                      _buildMessage(message, previous),
                    ],
                  );
                },
              ),
            ),
          ),
          _buildInputBar(),
        ],
      ),
    );
  }

  Widget _buildDateDivider(DateTime date) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        DateFormat('yyyy년 M월 d일').format(date),
        style: const TextStyle(fontSize: 12, color: Colors.grey),
      ),
    );
  }

  Widget _buildMessage(ChatMessageModel message, ChatMessageModel? previous) {
    final isMine = message.senderId == widget.userId;
    final showSender =
        !isMine &&
        (previous == null ||
            previous.senderId != message.senderId ||
            !DateUtils.isSameDay(previous.createdAt, message.createdAt));
    final canDelete = !message.deleted && (isMine || _canDeleteOthers);
    final colorScheme = Theme.of(context).colorScheme;

    final bubble = Container(
      constraints: BoxConstraints(
        maxWidth: min(MediaQuery.of(context).size.width * 0.7, 420),
      ),
      padding: message.isImage && !message.deleted
          ? const EdgeInsets.all(4)
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isMine ? colorScheme.primary : Colors.grey.shade200,
        borderRadius: BorderRadius.circular(12),
      ),
      child: _buildMessageContent(message, isMine: isMine),
    );

    final time = Text(
      DateFormat('HH:mm').format(message.createdAt),
      style: const TextStyle(fontSize: 11, color: Colors.grey),
    );

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Column(
          crossAxisAlignment: isMine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (showSender)
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 2),
                child: Text(
                  message.senderName,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ),
            GestureDetector(
              onLongPress: canDelete ? () => _confirmDelete(message) : null,
              onTap: message.isFile && !message.deleted
                  ? () => _openFile(message)
                  : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: isMine
                    ? [time, const SizedBox(width: 4), bubble]
                    : [bubble, const SizedBox(width: 4), time],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingMessage(_PendingMessage pending) {
    final colorScheme = Theme.of(context).colorScheme;
    final isFailed = pending.status == _PendingStatus.failed;

    final bubble = Opacity(
      opacity: isFailed ? 1 : 0.6,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: min(MediaQuery.of(context).size.width * 0.7, 420),
        ),
        padding: pending.bytes != null
            ? const EdgeInsets.all(4)
            : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: colorScheme.primary,
          borderRadius: BorderRadius.circular(12),
        ),
        child: pending.bytes != null
            ? ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  pending.bytes!,
                  fit: BoxFit.cover,
                  width: 220,
                ),
              )
            : Text(
                pending.body ?? '',
                style: const TextStyle(color: Colors.white),
              ),
      ),
    );

    final status = isFailed
        ? const Icon(Icons.error, color: Colors.redAccent, size: 18)
        : const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 1.5),
          );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Align(
        alignment: Alignment.centerRight,
        child: GestureDetector(
          onTap: isFailed ? () => _showFailedActions(pending) : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [status, const SizedBox(width: 4), bubble],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageContent(ChatMessageModel message, {bool isMine = false}) {
    final textColor = isMine ? Colors.white : null;
    if (message.deleted) {
      return Text(
        '삭제된 메시지입니다.',
        style: TextStyle(
          color: isMine ? Colors.white70 : Colors.grey,
          fontStyle: FontStyle.italic,
        ),
      );
    }
    if (message.isImage && message.fileUrl != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          message.fileUrl!,
          fit: BoxFit.cover,
          width: 220,
          errorBuilder: (_, __, ___) => const SizedBox(
            width: 220,
            height: 120,
            child: Center(child: Icon(Icons.broken_image_outlined)),
          ),
          loadingBuilder: (context, child, progress) => progress == null
              ? child
              : const SizedBox(
                  width: 220,
                  height: 160,
                  child: Center(child: CupertinoActivityIndicator()),
                ),
        ),
      );
    }
    if (message.isFile) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.insert_drive_file_outlined, color: textColor),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              message.fileName ?? '첨부파일',
              style: TextStyle(
                color: textColor,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      );
    }
    return SelectableText(
      message.body ?? '',
      style: TextStyle(color: textColor),
    );
  }

  Widget _buildInputBar() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 6, 10, 6),
      color: Colors.white,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IconButton(
            tooltip: '사진 보내기',
            icon: Icon(Icons.add, color: Colors.grey.shade700, size: 26),
            onPressed: _sendImage,
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.only(bottom: 4),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    // 웹은 한 줄 높이가 38보다 작게 나와 아래로 붙으므로, 최소 38 안에서 세로 가운데 정렬
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 38),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Focus(
                          onKeyEvent: _handleWebEnter,
                          child: TextField(
                            controller: _inputCtrl,
                            minLines: 1,
                            maxLines: 5,
                            maxLength: 2000,
                            textInputAction: TextInputAction.newline,
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.2,
                              leadingDistribution: TextLeadingDistribution.even,
                            ),
                            strutStyle: const StrutStyle(
                              fontSize: 15,
                              height: 1.2,
                              leadingDistribution: TextLeadingDistribution.even,
                              forceStrutHeight: true,
                            ),
                            textAlignVertical: TextAlignVertical.center,
                            decoration: const InputDecoration(
                              hintText: '메시지 입력',
                              counterText: '',
                              isDense: true,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: EdgeInsets.fromLTRB(
                                14,
                                10,
                                8,
                                10,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // 글자가 있을 때만 입력창 안쪽 오른쪽에 동그란 보내기 버튼
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _inputCtrl,
                    builder: (context, value, _) {
                      if (value.text.trim().isEmpty) {
                        return const SizedBox(height: 38);
                      }
                      return SizedBox(
                        width: 38,
                        height: 38,
                        child: IconButton(
                          tooltip: '보내기',
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            Icons.send,
                            size: 20,
                            color: colorScheme.primary,
                          ),
                          onPressed: _sendText,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 한글 입력 중(조합 중) 글자 아래 밑줄을 그리지 않는다.
class _NoComposingUnderlineController extends TextEditingController {
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    return super.buildTextSpan(
      context: context,
      style: style,
      withComposing: false,
    );
  }
}

enum _PendingStatus { sending, failed }

class _PendingMessage {
  final String clientMsgId;
  final String? body;
  final Uint8List? bytes;
  final String? fileName;
  final String? contentType;
  _PendingStatus status = _PendingStatus.sending;
  String? errorText;

  _PendingMessage.text({required this.clientMsgId, required this.body})
    : bytes = null,
      fileName = null,
      contentType = null;

  _PendingMessage.image({
    required this.clientMsgId,
    required this.bytes,
    required this.fileName,
    required this.contentType,
  }) : body = null;
}
