import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:tablebid/models/reservation_model.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/models/web_socket_event.dart';
import 'package:tablebid/screens/reservation_move_screen.dart';
import 'package:tablebid/services/company_api.dart';
import 'package:tablebid/services/no_show_api.dart';
import 'package:tablebid/services/reservation_api.dart';
import 'package:tablebid/services/table_api.dart';
import 'package:tablebid/services/websocket_service.dart';
import 'package:tablebid/widgets/price_formatter.dart';
import 'package:tablebid/widgets/reservation_alert.dart';
import 'package:intl/intl.dart';
// import 'package:tablebid/services/reservation_purchase_api.dart';
// import 'package:tablebid/models/reservation_purchase_model.dart';

class ReservationListScreen extends StatefulWidget {
  final String companyId;
  final String tableId;
  final String userId;

  ReservationListScreen({
    super.key,
    required this.companyId,
    required this.tableId,
    required this.userId,
  });

  @override
  State<ReservationListScreen> createState() => _ReservationListScreenState();
}

class _ReservationListScreenState extends State<ReservationListScreen> {
  StreamSubscription<WebSocketEvent>? _webSocketSubscription;
  List<ReservationModel> _reservations = [];
  // Map<int, List<ReservationPurchaseModel>> _resPurchasesByReservation = {};
  bool _isLoading = false;
  bool _tableReserved = false;
  TableModel? _table;
  // 자동 노쇼 매장(companies.auto_shift)이면 예약금 없이 운영한다고 보고 안내 문구를 바꾼다.
  bool _autoShift = false;
  // 입찰 마감 사용(companies.is_bid_end). false면 마감 시각 대신 '마감 없음'.
  bool _isBidEnd = true;

  @override
  void initState() {
    super.initState();
    loadData();
    _loadAutoShift();
    _subscribeToWebSocket();
  }

  Future<void> _loadAutoShift() async {
    try {
      final company = await CompanyApi().getCompany(widget.companyId);
      if (!mounted) return;
      setState(() {
        _autoShift = company.autoShift;
        _isBidEnd = company.isBidEnd;
      });
    } catch (e) {
      // 못 불러오면 기존(예약금) 안내를 유지한다.
      print('자동 노쇼 설정 불러오기 실패: $e');
    }
  }

  // 서버 auto_shift와 같은 기준: max(예약 시간, 확정 시각) + 10분. 예약 시간이 없으면 자동 노쇼 대상이 아니다.
  DateTime? _autoShiftDeadline(ReservationModel reservation) {
    final reservationTime = reservation.reservationTime;
    final fixedAt = reservation.fixedAt;
    if (!_autoShift || reservationTime == null || fixedAt == null) return null;
    final base = fixedAt.isAfter(reservationTime) ? fixedAt : reservationTime;
    return base.add(const Duration(minutes: 10));
  }

  String _fixedNotice(ReservationModel reservation) {
    final fixedAt = DateFormat('HH:mm').format(reservation.fixedAt!);
    final deadline = _autoShiftDeadline(reservation);
    if (deadline != null) {
      return 'SLIP이 $fixedAt에 ${reservation.customerName}님에게 예약 확정 알림톡을 전송했어요.\n'
          '${DateFormat('HH:mm').format(deadline)}까지 \'입장시키기\'를 누르지 않으면 노쇼로 간주하고 '
          '자동으로 이 예약을 취소하고 다음 예약을 확정지어요.';
    }
    return 'SLIP이 $fixedAt에 '
        '${reservation.customerName}님에게 예약금 입금 알림톡을 전송했어요.\n'
        '${DateFormat('HH:mm').format(reservation.fixedAt!.add(const Duration(minutes: 10)))}까지 '
        '미입금시 취소하기를 누르고 다른 고객님의 예약을 수락해주세요.';
  }

  void _subscribeToWebSocket() {
    final service = WebsocketService.instance;
    _webSocketSubscription = service.events.listen((event) {
      if (!mounted) return;
      try {
        if (event.type == 'table_updated') {
          if (event.payload['id'] != widget.tableId) return;
          final table = TableModel.fromJson(event.payload);
          setState(() => _table = table);
          return;
        }
        if (event.type != 'reservation_updated' &&
            event.type != 'reservation_deleted')
          return;
        if (event.payload['table_id'] != widget.tableId) return;
        if (event.type == 'reservation_deleted') {
          setState(() {
            _reservations.removeWhere((item) => item.id == event.payload['id']);
            _tableReserved = _reservations.any((item) => item.isFixed == true);
          });
          return;
        }
        final reservation = ReservationModel.fromJson(event.payload);
        setState(() {
          final index = _reservations.indexWhere(
            (item) => item.id == reservation.id,
          );
          if (index == -1) {
            _reservations.add(reservation);
          } else {
            _reservations[index] = reservation;
          }
          _reservations.sort(
            (a, b) => (b.bidPrice ?? 0).compareTo(a.bidPrice ?? 0),
          );
          _tableReserved = _reservations.any((item) => item.isFixed == true);
        });
      } catch (e) {
        print(e);
      }
    });
    service.connect(widget.companyId, role: WebSocketRole.staff);
  }

  @override
  void dispose() {
    _webSocketSubscription?.cancel();
    super.dispose();
  }

  Future<void> loadData({bool showLoading = true}) async {
    if (showLoading) {
      setState(() {
        _isLoading = true;
      });
    }
    try {
      final table = await TableApi().getTable(widget.tableId);
      _table = table;
    } catch (e) {
      print('예약 리스트 스크린 에러: $e');
    }
    if (_table == null) return;
    final reservations = await ReservationApi().getReservationsByTable(
      _table!.id,
    );
    reservations.sort((a, b) => (b.bidPrice!).compareTo(a.bidPrice!));

    // final Map<int, List<ReservationPurchaseModel>> purchasesMap = {};
    // for (final reservation in reservations) {
    //   final purchases = await ReservationPurchaseApi()
    //       .getResPurchasesByReservation(reservation.id);
    //   purchasesMap[reservation.id] = purchases;
    // }

    if (!mounted) return;

    setState(() {
      _reservations = reservations;
      // _resPurchasesByReservation = purchasesMap;
      _isLoading = false;
      _tableReserved = _reservations.any(
        (reservation) => reservation.isFixed == true,
      );
    });
  }

  Future<void> _showReservationAlert(
    BuildContext context,
    TableModel table,
  ) async {
    // final bidEndAt = table.bidEndAt;
    // if (bidEndAt != null && !bidEndAt.isAfter(DateTime.now())) {
    //   ScaffoldMessenger.of(context).showSnackBar(
    //     const SnackBar(
    //       content: Text('경매가 마감되어 예약할 수 없습니다.'),
    //       behavior: SnackBarBehavior.floating,
    //     ),
    //   );
    //   return;
    // }
    // if (_tableReserved == true) {
    //   ScaffoldMessenger.of(context).showSnackBar(
    //     SnackBar(
    //       content: Text('예약이 확정된 테이블은 경매에 참여할 수 없습니다.'),
    //       behavior: SnackBarBehavior.floating,
    //     ),
    //   );
    //   return;
    // }
    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => ReservationAlert(
        companyId: widget.companyId,
        table: table,
        userId: widget.userId,
      ),
    );
    if (confirm == false) return;
    if (!mounted) return;
    setState(() {
      loadData();
    });
  }

  // Future<void> _showReservationModifyAlert(
  //   BuildContext context,
  //   TableModel table,
  //   int reservationId,
  //   DateTime? reservationTime,
  //   String? customerName,
  //   String? phonenumber,
  //   int? bidPrice,
  // ) async {
  //   bool? confirm = await showDialog<bool>(
  //     context: context,
  //     builder: (context) => ReservationModifyAlert(
  //       companyId: widget.companyId,
  //       table: table,
  //       reservationId: reservationId,
  //       customerName: customerName,
  //       userId: widget.userId,
  //       reservationTime: reservationTime,
  //       phonenumber: phonenumber,
  //       bidPrice: bidPrice,
  //     ),
  //   );
  //   if (confirm == false) return;
  //   if (!mounted) return;
  //   setState(() {
  //     loadData();
  //   });
  // }

  Future<void> _fixReservation(
    BuildContext context,
    TableModel table,
    ReservationModel reservation,
  ) async {
    if (_tableReserved == true) {
      await showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('예약 확정 불가'),
          content: Text(
            '${table.tablename}번 테이블의 확정된 예약이 이미 존재합니다.\n해당 예약을 취소해주세요.',
          ),
          actions: [
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      side: BorderSide(color: Colors.white),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      '확인',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
      return;
    }
    final confirm =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('예약 확정'),
            content: Text('이 예약을 ${table.tablename}번 테이블로\n확정하시겠습니까?'),
            actions: [
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('아니오'),
                    ),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('예'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ) ??
        false;

    if (!confirm) return;
    // context는 예약 한 줄의 context라 목록이 바뀌면 사라질 수 있어 미리 잡아 둔다.
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    showDialog(
      context: context,
      builder: (dialogContext) => CupertinoActivityIndicator(),
      barrierDismissible: false,
    );
    try {
      await ReservationApi().updateReservation(
        reservationId: reservation.id,
        isFixed: true,
        fixedAt: DateTime.now(),
      );
      if (!mounted) return;
      navigator.pop();
    } catch (e) {
      if (!mounted) return;
      navigator.pop();
      print('❌ 예약 확정 실패: $e');
      messenger.showSnackBar(SnackBar(content: Text('예약 확정 중 오류 발생: $e')));
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: this.context,
      barrierDismissible: false,
      barrierColor: Theme.of(this.context).colorScheme.surface,
      builder: (lottieContext) {
        return Center(
          child: Lottie.asset(
            'assets/lottie/sold.json',
            repeat: false,
            // lottieObject: 로티 파일즈 객체
            // 이게 로딩 되면 onLoaded실행
            // duration: 애니메이션 길이
            // 만큼 기다렸다가 콜백 (pop) 실행
            onLoaded: (lottieObject) {
              Future.delayed(lottieObject.duration, () {
                if (lottieContext.mounted) {
                  Navigator.pop(lottieContext);
                }
              });
            },
          ),
        );
      },
    );
  }

  Future<void> _unfixReservation(
    BuildContext context,
    TableModel table,
    ReservationModel reservation,
  ) async {
    if (reservation.isFixed == false) {
      await showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('예약 확정 취소 불가'),
          content: Text(
            '${table.tablename}번 테이블에 확정된 예약이 없습니다.\n먼저 예약 확정을 해주세요.',
          ),
          actions: [
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      side: BorderSide(color: Colors.white),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      '확인',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
      return;
    }
    // 취소 사유 입력. null이면 사유 단계에서 취소한 것이라 API를 호출하지 않는다.
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => _UnfixReasonDialog(tableName: table.tablename),
    );
    if (reason == null) return;
    showDialog(
      context: context,
      builder: (context) => CupertinoActivityIndicator(),
      barrierDismissible: false,
    );
    try {
      print("ReservationId: ${reservation.id}");
      await ReservationApi().updateReservation(
        reservationId: reservation.id,
        isFixed: false,
        reason: reason,
      );
    } catch (e) {
      print('❌ 예약 확정 취소 실패: $e');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('예약 확정 취소 중 오류 발생')));
    }
    Navigator.pop(context);
  }

  Future<void> _admitReservation(
    BuildContext context,
    TableModel table,
    ReservationModel reservation,
  ) async {
    if (table.status == 'inuse') {
      await showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('입장 불가'),
          content: Text(
            '${table.tablename}번 테이블이 현재 사용 중입니다.\n기존 손님을 먼저 아웃 처리해주세요.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('확인', style: TextStyle(color: Colors.black)),
            ),
          ],
        ),
      );
      return;
    }
    final confirm =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('예약 입장'),
            content: Text(
              '${table.tablename}번 테이블에 ${reservation.customerName} 손님을 등록할까요?',
            ),
            actions: [
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('아니오'),
                    ),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('입장'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ) ??
        false;

    if (!confirm) return;
    showDialog(
      context: context,
      builder: (context) => CupertinoActivityIndicator(),
      barrierDismissible: false,
    );
    try {
      print("ReservationId: ${reservation.id}");
      await ReservationApi().reservationCheckIn(reservationId: reservation.id);
    } catch (e) {
      print('❌ ReservationCheckIn 입장 실패: $e');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('입장 처리 중 오류 발생')));
    }
    Navigator.pop(context);
    await loadData();
  }

  // 선택받지 못한 예약(회색 카드)과 '예약 마감' 띠가 같이 쓰는 회색
  static const _dimmedBackground = Color.fromARGB(255, 238, 238, 238);
  static final _dimmedBorder = Colors.grey.shade500;

  // 예약 목록 위의 상태 띠(예약 진행 중 / 확정된 예약 / 예약 마감). 카드와 같은 너비.
  Widget _statusBand({
    required String title,
    String? detail,
    required Color background,
    required Color foreground,
    Color? border,
    required bool centerAlign,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: border == null ? null : Border.all(color: border, width: 1.2),
      ),
      child: Text.rich(
        textAlign: centerAlign ? TextAlign.center : TextAlign.left,
        TextSpan(
          children: [
            TextSpan(
              text: title,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (detail != null) TextSpan(text: ' · $detail'),
          ],
        ),
        style: TextStyle(fontSize: 14, color: foreground),
      ),
    );
  }

  // 카드 아래 버튼. primary면 파란 바탕, 아니면 흰 바탕.
  Widget _cardButton(
    String label,
    VoidCallback? onPressed, {
    bool primary = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Expanded(
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: primary ? colorScheme.primary : Colors.white,
          foregroundColor: primary ? Colors.white : Colors.black,
          disabledBackgroundColor: Colors.grey.shade300,
          disabledForegroundColor: Colors.grey.shade600,
          side: BorderSide(
            color: primary && onPressed != null
                ? colorScheme.primary
                : Colors.grey.shade300,
          ),
          minimumSize: const Size.fromHeight(44),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
        ),
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    );
  }

  // 예약 한 건 카드: 이름 / 번호 / 가격·도착 시간 + 버튼들.
  // dimmed: 확정되지 못한 예약(회색). 채도·테두리 형식은 파란 카드와 같다.
  Widget _reservationCard({
    required ReservationModel reservation,
    required List<Widget> buttons,
    bool dimmed = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final time = reservation.reservationTime;
    final priceAndTime = [
      formatPrice(reservation.bidPrice!),
      if (time != null) '도착 ${DateFormat('HH:mm').format(time)}',
    ].join(' · ');
    final subStyle = TextStyle(fontSize: 13, color: Colors.grey.shade700);
    final children = <Widget>[];
    for (final button in buttons) {
      if (children.isNotEmpty) children.add(const SizedBox(width: 8));
      children.add(button);
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: dimmed ? _dimmedBackground : colorScheme.secondary,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: dimmed ? _dimmedBorder : colorScheme.primary,
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            reservation.customerName,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(reservation.customerPhone, style: subStyle),
          const SizedBox(height: 2),
          Text(priceAndTime, style: subStyle),
          const SizedBox(height: 12),
          Row(children: children),
        ],
      ),
    );
  }

  // 예약을 다른 테이블로 이동한다. 이 테이블 목록에서는 웹소켓 reservation_deleted로 빠진다.
  Future<void> _moveReservation(
    BuildContext context,
    TableModel table,
    ReservationModel reservation,
  ) async {
    // context는 예약 한 줄의 context라 이동 후 사라지므로 미리 잡아 둔다.
    final messenger = ScaffoldMessenger.of(context);
    final movedTo = await Navigator.of(context).push<TableModel>(
      MaterialPageRoute(
        builder: (_) => ReservationMoveScreen(
          companyId: widget.companyId,
          fromTable: table,
          reservation: reservation,
        ),
      ),
    );
    if (movedTo == null || !mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '${reservation.customerName} 예약을 ${movedTo.tablename} 테이블로 이동했습니다.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
    await loadData(showLoading: false);
  }

  Future<void> _noShow(
    BuildContext context,
    TableModel table,
    ReservationModel reservation,
  ) async {
    if (reservation.isFixed == false) {
      await showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('노쇼 처리 불가'),
          content: Text('확정되지 않은 예약에 노쇼 처리를 할 수 없습니다.\n먼저 예약을 확정해주세요.'),
          actions: [
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      side: BorderSide(color: Colors.white),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      '확인',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
      return;
    }
    final confirm =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('노쇼'),
            content: Text(
              '${table.tablename}번 테이블에 확정된 이 예약을 노쇼 처리 하시겠습니까?\n노쇼 처리 당한 이용자는 서비스 이용에 제약이 있을 수 있습니다.',
            ),
            actions: [
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('아니오'),
                    ),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.red,
                        side: BorderSide(color: Colors.red),
                      ),
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('예'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ) ??
        false;

    if (!confirm) return;
    showDialog(
      context: context,
      builder: (context) => CupertinoActivityIndicator(),
      barrierDismissible: false,
    );
    try {
      print("ReservationId: ${reservation.id}");
      await NoShowApi().noShow(reservationId: reservation.id);
    } catch (e) {
      print('❌ 노쇼 처리 실패: $e');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('노쇼 처리 중 오류 발생')));
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CupertinoActivityIndicator()));
    } else if (_table == null) {
      return const Scaffold(
        body: Center(child: Text('예약 리스트를 불러오는데 실패했습니다. 다시 시도해주세요.')),
      );
    }

    final fixedReservationIndex = _reservations.indexWhere(
      (reservation) => reservation.isFixed == true,
    );
    final fixedReservation = fixedReservationIndex == -1
        ? null
        : _reservations[fixedReservationIndex];
    final List<ReservationModel> leftBidList = fixedReservationIndex == -1
        ? _reservations
        : ([..._reservations]..removeAt(fixedReservationIndex));
    return Scaffold(
      appBar: AppBar(
        title: Text('${_table!.tablename} 예약'),
        actions: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 12, 12),
            child: Tooltip(
              message: "새로 고침",
              child: IconButton(
                onPressed: () {
                  loadData();
                },
                icon: Icon(Icons.refresh),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: FloatingActionButton(
          backgroundColor: Theme.of(context).colorScheme.primary,
          foregroundColor: Colors.white,
          onPressed: () => _showReservationAlert(context, _table!),
          tooltip: '예약 추가',
          child: const Icon(Icons.add),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: _reservations.isEmpty
          ? const Center(child: Text('예약 없음'))
          : SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 88),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (fixedReservation != null) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                      child: _statusBand(
                        title: '확정된 예약',
                        background: Colors.green,
                        foreground: Colors.white,
                        centerAlign: false,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                      child: _reservationCard(
                        reservation: fixedReservation,

                        buttons: [
                          _cardButton(
                            '노쇼처리',
                            () => _noShow(context, _table!, fixedReservation),
                          ),
                          _cardButton(
                            '취소하기',
                            () => _unfixReservation(
                              context,
                              _table!,
                              fixedReservation,
                            ),
                          ),
                          _cardButton(
                            '입장시키기',
                            () => _admitReservation(
                              context,
                              _table!,
                              fixedReservation,
                            ),
                            primary: true,
                          ),
                        ],
                      ),
                    ),
                    // 확정 시 손님에게 알림톡이 간다. 예약금 매장은 미입금 시 취소 안내, 자동 노쇼 매장은 자동 처리 안내.
                    if (fixedReservation.fixedAt != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Text(
                          _fixedNotice(fixedReservation),
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ),
                  ],
                  if (fixedReservation == null || leftBidList.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                      child: fixedReservation == null
                          ? _statusBand(
                              title: '예약 진행 중',
                              detail: !_isBidEnd
                                  ? '마감 없음'
                                  : '${_table!.bidEndAt == null ? '--:--' : DateFormat('HH:mm').format(_table!.bidEndAt!.toLocal())} 마감',
                              background: Colors.white,
                              foreground: Colors.black,
                              centerAlign: false,
                            )
                          : _statusBand(
                              title: '예약 마감',
                              // 띠 없이 글자만
                              background: Colors.transparent,
                              foreground: Colors.black,
                              centerAlign: true,
                            ),
                    ),
                  ListView.separated(
                    shrinkWrap:
                        true, // single~: 자식에게 무제한 높이 제공 -> Listview높이를 못 정해서 Render Error
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(12),
                    itemCount: leftBidList.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final reservation = leftBidList[index];
                      // final purchases =
                      //     _resPurchasesByReservation[reservation.id] ?? [];
                      // final purchaseText = purchases
                      //     .map(
                      //       (purchase) => "${purchase.itemName} ${purchase.quantity}",
                      //     )
                      //     .join(', ');
                      // final resTotalPrice = purchases.fold<int>(
                      //   0,
                      //   (sum, item) => (sum += item.unitPrice * item.quantity),
                      // );
                      return _reservationCard(
                        reservation: reservation,
                        // 확정 예약이 있으면 나머지는 선택받지 못한 예약(회색)
                        dimmed: fixedReservation != null,
                        buttons: [
                          _cardButton(
                            '테이블 바꾸기',
                            reservation.isFixed == true
                                ? null
                                : () => _moveReservation(
                                    context,
                                    _table!,
                                    reservation,
                                  ),
                          ),
                          _cardButton(
                            '예약 수락하기',
                            // 이미 확정된 예약이 있으면 서버가 거부(409)하므로 막는다.
                            fixedReservation != null
                                ? null
                                : () => _fixReservation(
                                    context,
                                    _table!,
                                    reservation,
                                  ),
                            primary: true,
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
    );
  }
}

/// 확정 취소 사유 입력 창. 확인 시 앞뒤 공백을 뺀 사유(빈 값 불가)를, 취소 시 null을 돌려준다.
/// 입력란·빠른 선택 칩은 테이블 이동 사유(ReservationMoveScreen)와 같은 모양이다.
class _UnfixReasonDialog extends StatefulWidget {
  final String tableName;

  const _UnfixReasonDialog({required this.tableName});

  @override
  State<_UnfixReasonDialog> createState() => _UnfixReasonDialogState();
}

class _UnfixReasonDialogState extends State<_UnfixReasonDialog> {
  static const _defaultReason = '예약금 미입금';
  static const _quickReasons = [_defaultReason];

  final TextEditingController _reasonController = TextEditingController(
    text: _defaultReason,
  );
  String? _reasonError;

  // 취소 사유는 필수(고객 알림톡에 쓰인다). 비어 있으면 창을 닫지 않는다.
  void _submit() {
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      setState(() => _reasonError = '취소 사유를 입력해주세요.');
      return;
    }
    Navigator.pop(context, reason);
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Widget _reasonChip(String reason) {
    final primary = Theme.of(context).colorScheme.primary;
    final selected = _reasonController.text.trim() == reason;
    return ActionChip(
      label: Text(reason),
      labelStyle: TextStyle(
        fontSize: 12,
        color: selected ? Colors.white : primary,
      ),
      backgroundColor: selected ? primary : Colors.white,
      side: BorderSide(color: primary),
      shape: const StadiumBorder(),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onPressed: () => setState(() {
        _reasonController.text = reason;
        _reasonController.selection = TextSelection.collapsed(
          offset: reason.length,
        );
        _reasonError = null;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('예약 확정 취소'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${widget.tableName}번 테이블에 확정된 이 예약을 취소하시겠습니까?'),
            TextField(
              controller: _reasonController,
              maxLength: 200,
              onChanged: (_) => setState(() => _reasonError = null),
              decoration: InputDecoration(
                labelText: '고객님께 알려드릴 취소 사유를 적어주세요.',
                labelStyle: const TextStyle(color: Colors.grey),
                errorText: _reasonError,
              ),
            ),
            Wrap(
              spacing: 8,
              children: _quickReasons
                  .map((reason) => _reasonChip(reason))
                  .toList(),
            ),
          ],
        ),
      ),
      actions: [
        Row(
          children: [
            Expanded(
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('아니오'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(onPressed: _submit, child: const Text('예')),
            ),
          ],
        ),
      ],
    );
  }
}
