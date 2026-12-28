import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:tablebid/customer/section_chip.dart';
import 'package:tablebid/methods/all_tab_preference.dart';
import 'package:tablebid/methods/section_order.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/models/web_socket_event.dart';
import 'package:tablebid/services/websocket_service.dart';
import 'package:tablebid/widgets/move_table_gridview.dart';

class MoveScreen extends StatefulWidget {
  final String companyId;
  final TableModel fromTable;
  final String userId;

  const MoveScreen({
    super.key,
    required this.companyId,
    required this.fromTable,
    required this.userId,
  });

  @override
  State<MoveScreen> createState() => _MoveScreenState();
}

class _MoveScreenState extends State<MoveScreen> {
  final Map<String, TableModel> _tablesById = {};
  List<String> _sectionOrder = [];
  bool _showAllTab = false;
  bool _isLoading = true;
  Object? _error;
  StreamSubscription<WebSocketEvent>? _webSocketSubscription;

  @override
  void initState() {
    super.initState();
    // 연결은 홈 화면이 유지한다. 여기서는 구독만(이벤트 유실 방지로 로딩 전에 시작).
    _webSocketSubscription = WebsocketService.instance.events.listen((event) {
      if (!mounted || event.type != 'table_updated') return;
      try {
        final table = TableModel.fromJson(event.payload);
        setState(() => _tablesById[table.id] = table);
      } catch (e) {
        print('이동 화면 테이블 업데이트 처리 실패: $e');
      }
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        loadTablesWithSectionOrder(widget.companyId),
        AllTabPreference.isOn(widget.userId),
      ]);
      final loaded =
          results[0] as ({List<TableModel> tables, List<String> sectionOrder});
      final showAllTab = results[1] as bool;
      if (!mounted) return;
      setState(() {
        // 로딩 중 웹소켓으로 먼저 받은 최신 값은 덮어쓰지 않는다.
        final live = Map<String, TableModel>.of(_tablesById);
        _tablesById
          ..clear()
          ..addEntries(loaded.tables.map((t) => MapEntry(t.id, t)))
          ..addAll(live);
        _sectionOrder = loaded.sectionOrder;
        _showAllTab = showAllTab;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _isLoading = false;
      });
    }
  }

  // 당겨서 새로고침. 실패해도 지금 보이는 테이블은 그대로 둔다.
  Future<void> _refresh() async {
    try {
      final loaded = await loadTablesWithSectionOrder(widget.companyId);
      if (!mounted) return;
      setState(() {
        _tablesById
          ..clear()
          ..addEntries(loaded.tables.map((t) => MapEntry(t.id, t)));
        _sectionOrder = loaded.sectionOrder;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('새로고침 실패: $e')));
    }
  }

  @override
  void dispose() {
    _webSocketSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fromTable = widget.fromTable;
    if (_isLoading)
      return Scaffold(body: const Center(child: CupertinoActivityIndicator()));

    if (_error != null) return Center(child: Text('테이블 로딩 실패: $_error'));

    final tables = _tablesById.values.toList();
    // 홈 화면과 같은 섹션 순서.
    final sections = orderTableSections(
      _sectionOrder,
      tables
          .map((table) => table.section)
          .where((section) => section.trim().isNotEmpty),
    );
    // 전체 탭은 맨 앞(0번). 섹션이 있는 테이블만, 섹션 순서 → 이름순.
    final labels = [if (_showAllTab) allTabLabel, ...sections];

    return DefaultTabController(
      length: labels.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${fromTable.tablename} 이동 위치 선택'),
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
              RefreshIndicator(
                onRefresh: _refresh,
                child: MoveTableGridView(
                  companyId: widget.companyId,
                  fromTable: fromTable,
                  userId: widget.userId,
                  tables: tables
                      .where((table) => sections.contains(table.section))
                      .toList(),
                  sectionOrder: sections,
                ),
              ),
            ...sections.map((section) {
              final sectionTables = tables
                  .where((table) => table.section == section)
                  .toList();
              return RefreshIndicator(
                onRefresh: _refresh,
                child: MoveTableGridView(
                  companyId: widget.companyId,
                  fromTable: fromTable,
                  userId: widget.userId,
                  tables: sectionTables,
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
