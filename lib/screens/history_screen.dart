import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tablebid/customer/section_chip.dart';
import 'package:tablebid/methods/all_tab_preference.dart';
import 'package:tablebid/methods/section_order.dart';
import 'package:tablebid/models/table_history_model.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/services/history_api.dart';
import 'package:tablebid/widgets/history_gridview.dart';

/// 기본 조회 기간: 현재 영업일 18:00 ~ 다음 날 14:00 (서울 시각).
/// 영업일 기준은 서버(get_business_date)와 같다: 18:00 전이면 전날 영업일.
/// 끝을 14:00로 잡는 이유: 매일 14:00 초기화로 아웃된 테이블의 히스토리도 포함.
({DateTime start, DateTime end}) defaultHistoryRange([DateTime? now]) {
  const kstOffset = Duration(hours: 9); // 한국은 서머타임 없음
  final kstNow = (now ?? DateTime.now()).toUtc().add(kstOffset);
  final businessDay = kstNow.hour >= 18
      ? kstNow
      : kstNow.subtract(const Duration(days: 1));
  // DateTime.utc로 서울 시각을 UTC로 바꿔 만든다(18시 KST = 09시 UTC).
  final start = DateTime.utc(
    businessDay.year,
    businessDay.month,
    businessDay.day,
    18,
  ).subtract(kstOffset);
  final end = DateTime.utc(
    businessDay.year,
    businessDay.month,
    businessDay.day + 1,
    14,
  ).subtract(kstOffset);
  return (start: start.toLocal(), end: end.toLocal());
}

class HistoryScreen extends StatefulWidget {
  final String companyId;
  final String userId; // 전체 탭 설정(기기 저장, 계정별)을 읽는 데 사용

  const HistoryScreen({
    super.key,
    required this.companyId,
    required this.userId,
  });

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late DateTime _startTime;
  late DateTime _endTime;
  List<TableModel> _tables = [];
  List<String> _sectionOrder = [];
  bool _showAllTab = false;
  Map<String, List<TableHistoryModel>> _historiesByTable = {};
  bool _isLoading = true; // 첫 로딩만 전체 화면 스피너. 기간 변경 시에는 화면 유지
  Object? _error;
  int _loadSeq = 0; // 기간을 빠르게 바꿨을 때 늦게 온 이전 응답 무시

  @override
  void initState() {
    super.initState();
    final range = defaultHistoryRange();
    _startTime = range.start;
    _endTime = range.end;
    _load();
  }

  // 테이블 목록과 기간 내 매장 히스토리를 한 번에 불러와 테이블별로 나눈다.
  Future<void> _load() async {
    final seq = ++_loadSeq;
    try {
      final results = await Future.wait([
        loadTablesWithSectionOrder(widget.companyId),
        HistoryApi().getHistoriesByCompany(
          companyId: widget.companyId,
          startTime: _startTime,
          endTime: _endTime,
        ),
        AllTabPreference.isOn(widget.userId),
      ]);
      if (!mounted || seq != _loadSeq) return;
      final loaded =
          results[0] as ({List<TableModel> tables, List<String> sectionOrder});
      final histories = results[1] as List<TableHistoryModel>;
      final showAllTab = results[2] as bool;
      final byTable = <String, List<TableHistoryModel>>{};
      for (final history in histories) {
        byTable.putIfAbsent(history.tableId, () => []).add(history);
      }
      setState(() {
        _tables = loaded.tables;
        _sectionOrder = loaded.sectionOrder;
        _showAllTab = showAllTab;
        _historiesByTable = byTable;
        _isLoading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      if (_isLoading) {
        setState(() {
          _error = e;
          _isLoading = false;
        });
        return;
      }
      // 이미 화면이 있으면 기존 데이터를 두고 알린다.
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('히스토리 불러오기 실패: $e')));
    }
  }

  Future<void> _showHistoryRangePicker() async {
    DateTime selectedStartTime = _startTime;
    DateTime selectedEndTime = _endTime;

    final selectedRange = await showCupertinoModalPopup<List<DateTime>>(
      context: context,
      builder: (popupContext) => StatefulBuilder(
        builder: (context, setPopupState) => Container(
          height: MediaQuery.sizeOf(context).height * .7,
          child: Material(
            borderRadius: BorderRadius.circular(50),
            color: CupertinoColors.systemBackground.resolveFrom(context),
            child: SafeArea(
              top: false,
              child: DefaultTabController(
                length: 2,
                child: Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        '히스토리 조회 기간 설정',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const TabBar(
                      dividerColor: Colors.transparent,
                      indicatorSize: TabBarIndicatorSize.tab,
                      tabs: [
                        Tab(text: '시작'),
                        Tab(text: '종료'),
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          CupertinoDatePicker(
                            mode: CupertinoDatePickerMode.dateAndTime,
                            initialDateTime: selectedStartTime,
                            maximumDate: selectedEndTime,
                            onDateTimeChanged: (newDateTime) {
                              setPopupState(() {
                                selectedStartTime = newDateTime;
                              });
                            },
                          ),
                          CupertinoDatePicker(
                            mode: CupertinoDatePickerMode.dateAndTime,
                            initialDateTime: selectedEndTime,
                            minimumDate: selectedStartTime,
                            onDateTimeChanged: (newDateTime) {
                              setPopupState(() {
                                selectedEndTime = newDateTime;
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () => Navigator.pop(popupContext),
                              child: const Text('취소'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(popupContext, [
                                selectedStartTime,
                                selectedEndTime,
                              ]),
                              child: const Text('설정'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (selectedRange == null || !mounted) return;
    setState(() {
      _startTime = selectedRange[0];
      _endTime = selectedRange[1];
    });
    _load();
  }

  // 하단 CTA: 현재 조회 기간 + 조회 기간 변경 버튼
  Widget _buildRangeBar() {
    final format = DateFormat('MM/dd HH:mm');
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '현재 조회 기간 ${format.format(_startTime)} ~ ${format.format(_endTime)}',
              style: TextStyle(fontSize: 14, color: Colors.black),
            ),
            const SizedBox(height: 8),
            // 일반 회원가입의 '가입 및 입장하기' 버튼과 같은 모양
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton(
                onPressed: _showHistoryRangePicker,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                child: const Text(
                  '조회 기간 변경하기',
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('테이블별 히스토리')),
        body: const Center(child: CupertinoActivityIndicator()),
      );
    }
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('테이블별 히스토리')),
        body: Center(child: Text('히스토리 화면 로딩 실패: $_error')),
        bottomNavigationBar: _buildRangeBar(),
      );
    }

    final tables = _tables;
    // 홈 화면과 같은 섹션 순서.
    final sections = orderTableSections(
      _sectionOrder,
      tables.map((table) => table.section),
    );

    // 전체 탭은 맨 앞(0번). 섹션이 있는 테이블만, 섹션 순서 → 이름순.
    final labels = [if (_showAllTab) allTabLabel, ...sections];

    if (sections.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('테이블별 히스토리')),
        body: const Center(child: Text('설정된 섹션이 없습니다.')),
        bottomNavigationBar: _buildRangeBar(),
      );
    }

    return DefaultTabController(
      length: labels.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('테이블별 히스토리'),
          bottom: PreferredSize(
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
                        children: List.generate(labels.length, (index) {
                          return Padding(
                            padding: const EdgeInsets.only(right: 8.0),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minWidth: 56),
                              child: SectionChip(
                                region: labels[index],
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
        body: TabBarView(
          children: [
            if (_showAllTab)
              HistoryGridView(
                companyId: widget.companyId,
                tables: tables
                    .where((table) => sections.contains(table.section))
                    .toList(),
                sectionOrder: sections,
                historiesByTable: _historiesByTable,
                startTime: _startTime,
                endTime: _endTime,
                onReregistered: _load,
              ),
            ...sections.map((section) {
              final sectionTables = tables
                  .where((table) => table.section == section)
                  .toList();
              return HistoryGridView(
                companyId: widget.companyId,
                tables: sectionTables,
                historiesByTable: _historiesByTable,
                startTime: _startTime,
                endTime: _endTime,
                onReregistered: _load,
              );
            }),
          ],
        ),
        bottomNavigationBar: _buildRangeBar(),
      ),
    );
  }
}
