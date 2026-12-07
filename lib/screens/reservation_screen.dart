import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:tablebid/customer/section_chip.dart';
import 'package:tablebid/methods/natural_sort.dart';
import 'package:tablebid/models/company_model.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/models/web_socket_event.dart';
import 'package:tablebid/services/company_api.dart';
import 'package:tablebid/services/reservation_api.dart';
import 'package:tablebid/services/table_api.dart';
import 'package:tablebid/services/websocket_service.dart';
import 'package:tablebid/widgets/reservation_gridview.dart';

class ReservationScreen extends StatefulWidget {
  final String companyId;
  final String userId;
  const ReservationScreen({
    super.key,
    required this.companyId,
    required this.userId,
  });

  @override
  State<ReservationScreen> createState() => _ReservationScreenState();
}

class _ReservationScreenState extends State<ReservationScreen> {
  List<TableModel> _tables = [];
  StreamSubscription<WebSocketEvent>? _webSocketEventSubscription;
  bool isLoading = true;
  bool _hasLoadError = false;
  bool _isEditingMode = false;
  // 입찰 운영 요일(1=월 … 7=일). 서버 companies.bid_days 값.
  Set<int> _bidWeekdays = CompanyModel.defaultBidDays.toSet();
  bool _bidDaysLoaded = false;

  static const _weekdayLabels = ['월', '화', '수', '목', '금', '토', '일'];

  @override
  void initState() {
    super.initState();
    _subscribeToWebSocket();
    _loadTables(widget.companyId); // 여기서 실행 시 widgetbinding필요 x
    _loadBidDays();
  }

  Future<void> _loadTables(
    String companyId, {
    bool showErrorState = true,
  }) async {
    try {
      final tables = await TableApi().getTables(companyId);
      if (!mounted) return;
      setState(() {
        _tables = tables;
        isLoading = false;
        _hasLoadError = false;
      });
    } catch (e) {
      print("getTable 실패: $e");
      if (!mounted) return;
      if (showErrorState) {
        setState(() {
          isLoading = false;
          _hasLoadError = true;
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('테이블을 불러오는 데 실패했습니다.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _loadBidDays() async {
    try {
      final company = await CompanyApi().getCompany(widget.companyId);
      if (!mounted) return;
      setState(() {
        _bidWeekdays = company.bidDays.toSet();
        _bidDaysLoaded = true;
      });
    } catch (e) {
      print('입찰 운영 요일 불러오기 실패: $e');
    }
  }

  void _subscribeToWebSocket() {
    final service = WebsocketService.instance;
    _webSocketEventSubscription = service.events.listen(
      (event) {
        if (!mounted) return;
        try {
          if (event.type == 'table_updated') {
            final updatedTable = TableModel.fromJson(event.payload);
            setState(() {
              final index = _tables.indexWhere(
                (table) => table.id == updatedTable.id,
              );
              if (index != -1) {
                _tables[index] = updatedTable;
              }
            });
            _loadTables(widget.companyId, showErrorState: false);
          }
        } catch (e) {
          print('예약 실시간 업데이트 처리 실패: $e');
        }
      },
      onError: (error) {
        print('웹소켓 이벤트 처리 실패: $error');
      },
    );
    service.connect(widget.companyId, role: WebSocketRole.staff);
  }

  Future<void> allowAllBids() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: const Text(
          '모든 테이블의 최상위 입찰을 수락하시겠습니까?',
          style: TextStyle(fontSize: 16),
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('아니오'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('예'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    showDialog<void>(
      context: context,
      builder: (_) => const Center(child: CupertinoActivityIndicator()),
      barrierDismissible: false,
    );

    try {
      await ReservationApi().allowAllBids(widget.companyId);
      if (!mounted) return;
      navigator.pop();
    } catch (e) {
      if (!mounted) return;
      print('>>>>>>>>>>>>>> 전체 수락 실패: $e');
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text('전체 수락 실패: $e')));
    }
  }

  Future<void> _showCupertinoTimerPicker(BuildContext context) async {
    final now = DateTime.now();
    final threshold = now.add(const Duration(minutes: 1));
    final minimumDateTime =
        DateTime(
          threshold.year,
          threshold.month,
          threshold.day,
          threshold.hour,
          threshold.minute,
        ).add(
          threshold.second > 0 ||
                  threshold.millisecond > 0 ||
                  threshold.microsecond > 0
              ? const Duration(minutes: 1)
              : Duration.zero,
        );
    final initialThreshold = now.add(const Duration(hours: 1));
    final initialDateTime =
        DateTime(
          initialThreshold.year,
          initialThreshold.month,
          initialThreshold.day,
          initialThreshold.hour,
          initialThreshold.minute,
        ).add(
          initialThreshold.second > 0 ||
                  initialThreshold.millisecond > 0 ||
                  initialThreshold.microsecond > 0
              ? const Duration(minutes: 1)
              : Duration.zero,
        );
    DateTime selectedDateTime = initialDateTime;
    // 요일을 못 불러온 상태로 저장하면 기본값으로 덮어쓰므로, 불러온 뒤에만 요일을 보여준다.
    if (!_bidDaysLoaded) await _loadBidDays();
    if (!mounted) return;
    final showWeekdays = _bidDaysLoaded;
    final selectedWeekdays = {..._bidWeekdays};
    final confirmedDateTime = await showCupertinoModalPopup<DateTime>(
      context: context,
      builder: (BuildContext context) {
        final primary = Theme.of(context).colorScheme.primary;
        return Container(
          height: 560,
          child: Material(
            borderRadius: BorderRadius.circular(50),
            color: CupertinoColors.systemBackground.resolveFrom(context),
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Text(
                      '테이블 경매 설정',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (showWeekdays)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: StatefulBuilder(
                        builder: (context, setSheetState) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '입찰 운영 요일',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                for (var day = 1; day <= 7; day++) ...[
                                  if (day > 1) const SizedBox(width: 6),
                                  Expanded(
                                    child: _weekdayButton(
                                      label: _weekdayLabels[day - 1],
                                      selected: selectedWeekdays.contains(day),
                                      primary: primary,
                                      onTap: () => setSheetState(() {
                                        if (!selectedWeekdays.remove(day)) {
                                          selectedWeekdays.add(day);
                                        }
                                      }),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '선택하지 않은 날은 정가제 운영으로 손님들께 공지됩니다.',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: CupertinoDatePicker(
                      mode: CupertinoDatePickerMode.dateAndTime,
                      initialDateTime: initialDateTime,
                      minimumDate: minimumDateTime,
                      onDateTimeChanged: (DateTime newDateTime) {
                        selectedDateTime = newDateTime;
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('취소'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                Navigator.pop(context, selectedDateTime),
                            child: const Text('확인'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (confirmedDateTime != null) {
      selectedDateTime = confirmedDateTime;
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(child: CupertinoActivityIndicator()),
      );
      // 입찰 운영 요일: 바뀐 경우에만 저장. 실패해도 마감 시간 설정은 그대로 진행한다.
      var bidDaysFailed = false;
      var bidDaysSaved = false;
      if (showWeekdays &&
          (selectedWeekdays.length != _bidWeekdays.length ||
              !selectedWeekdays.containsAll(_bidWeekdays))) {
        try {
          final company = await CompanyApi().updateBidDays(
            widget.companyId,
            selectedWeekdays.toList()..sort(),
          );
          if (mounted) {
            setState(() => _bidWeekdays = company.bidDays.toSet());
          }
          bidDaysSaved = true;
        } catch (e) {
          print('입찰 운영 요일 저장 실패: $e');
          bidDaysFailed = true;
        }
        if (!mounted) return;
      }
      // 타이머 db로 보내기
      try {
        await CompanyApi().setTablesBidEndAt(
          widget.companyId,
          selectedDateTime,
        );
        if (!mounted) return;
        Navigator.pop(context);
        await _loadTables(widget.companyId, showErrorState: false);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              bidDaysFailed
                  ? '마감 시간은 저장됐지만 입찰 운영 요일 저장에 실패했습니다.'
                  : "경매 설정이 저장되었습니다.",
            ),
            duration: Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } catch (e) {
        Navigator.pop(context);
        if (!mounted) return;
        // 요일 저장은 마감 시간과 별개라 되돌리지 않는다. 무엇이 저장됐는지 그대로 알린다.
        final tableReserved = e.toString().contains("Table already reserved");
        final String? message;
        if (bidDaysSaved) {
          message = tableReserved
              ? '입찰 운영 요일은 저장됐지만, 경매 진행 중인 테이블이 있어 마감 시간은 바꾸지 못했습니다.'
              : '입찰 운영 요일은 저장됐지만, 마감 시간은 바꾸지 못했습니다.';
        } else if (bidDaysFailed) {
          message = tableReserved
              ? '입찰 운영 요일 저장에 실패했고, 경매 진행 중인 테이블이 있어 마감 시간도 바꾸지 못했습니다.'
              : '입찰 운영 요일과 마감 시간을 저장하지 못했습니다.';
        } else {
          message = tableReserved
              ? '경매 진행 중인 테이블이 있어 경매 마감 시간 일괄 설정에 실패하였습니다.'
              : null;
        }
        if (message != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
        }
      }
    }
  }

  Widget _weekdayButton({
    required String label,
    required bool selected,
    required Color primary,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? primary : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: selected ? primary : Colors.grey.shade300),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 40,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : Colors.black,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _webSocketEventSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return Scaffold(body: const Center(child: CupertinoActivityIndicator()));
    }
    if (_hasLoadError) {
      return Scaffold(
        appBar: AppBar(title: const Text('경매(예약) 관리')),
        body: Center(
          child: ElevatedButton(
            onPressed: () {
              setState(() {
                isLoading = true;
                _hasLoadError = false;
              });
              _loadTables(widget.companyId);
            },
            child: const Text('다시 시도'),
          ),
        ),
      );
    }

    final sections = _tables
        .map((table) => table.section)
        .where((section) => section.isNotEmpty)
        .toSet()
        .toList();

    sections.sort((a, b) => naturalSortCompare(a, b));

    return DefaultTabController(
      key: ValueKey(sections.length),
      length: sections.length,
      child: Scaffold(
        appBar: AppBar(
          centerTitle: true,
          title: !_isEditingMode
              ? const Text('경매(예약) 관리')
              : const Text('경매 설정 변경'),
          actions: [
            if (!_isEditingMode)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 0.0),
                child: IconButton(
                  onPressed: () => allowAllBids(),
                  icon: const Icon(Icons.check),
                ),
              ),
            _isEditingMode
                ? Padding(
                    padding: EdgeInsets.symmetric(horizontal: 2.0),
                    child: IconButton(
                      onPressed: () => _showCupertinoTimerPicker(context),
                      icon: Icon(Icons.timer),
                    ),
                  )
                : SizedBox.shrink(),
            Padding(
              padding: EdgeInsets.only(top: 8, bottom: 8, right: 8, left: 2),
              child: !_isEditingMode
                  ? IconButton(
                      onPressed: () => setState(() {
                        _isEditingMode = !_isEditingMode;
                      }),
                      icon: Icon(Icons.settings),
                    )
                  : GestureDetector(
                      onTap: () => setState(() {
                        _isEditingMode = !_isEditingMode;
                      }),
                      child: Padding(
                        padding: const EdgeInsets.only(
                          right: 8.0,
                          left: 4.0,
                          top: 8.0,
                          bottom: 8.0,
                        ),
                        child: Text(
                          '완료',
                          style: TextStyle(
                            fontSize: 16,
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
          bottom: sections.isEmpty
              ? null
              : PreferredSize(
                  preferredSize: Size.fromHeight(64),
                  child: Builder(
                    builder: (tabContext) {
                      final ctrl = DefaultTabController.of(tabContext);
                      return AnimatedBuilder(
                        animation: ctrl,
                        builder: (context, child) {
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              children: List.generate(sections.length, (index) {
                                return Padding(
                                  padding: const EdgeInsets.only(right: 8.0),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(minWidth: 56),
                                    child: SectionChip(
                                      region: sections[index],
                                      isSelected: ctrl.index == index,
                                      onTap: () => ctrl.animateTo(index),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
        ),
        body: sections.isEmpty
            ? const Center(child: Text('섹션이 없습니다.'))
            : TabBarView(
                children: sections.map((section) {
                  final sectionTables = _tables
                      .where((table) => table.section == section)
                      .toList();
                  return ReservationGridView(
                    companyId: widget.companyId,
                    tables: sectionTables,
                    userId: widget.userId,
                    isEditingMode: _isEditingMode,
                    onTableChanged: (updatedTable) {
                      final index = _tables.indexWhere(
                        (table) => table.id == updatedTable.id,
                      );
                      if (index != -1) {
                        setState(() {
                          _tables[index] = updatedTable;
                        });
                      }
                    },
                  );
                }).toList(),
              ),
      ),
    );
  }
}
