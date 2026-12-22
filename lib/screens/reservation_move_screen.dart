import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:tablebid/customer/section_chip.dart';
import 'package:tablebid/methods/natural_sort.dart';
import 'package:tablebid/methods/section_order.dart';
import 'package:tablebid/models/reservation_model.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/services/reservation_api.dart';

/// 직원용 예약 테이블 이동 화면.
/// 대상 테이블을 누르면 확인 창 없이 바로 이동하고, 이동한 테이블을 돌려준다.
class ReservationMoveScreen extends StatefulWidget {
  final String companyId;
  final TableModel fromTable;
  final ReservationModel reservation;

  const ReservationMoveScreen({
    super.key,
    required this.companyId,
    required this.fromTable,
    required this.reservation,
  });

  @override
  State<ReservationMoveScreen> createState() => _ReservationMoveScreenState();
}

class _ReservationMoveScreenState extends State<ReservationMoveScreen> {
  late Future<({List<TableModel> tables, List<String> sectionOrder})>
  _tablesFuture;
  final TextEditingController _reasonController = TextEditingController();
  bool _isSubmitting = false;
  String? _reasonError;

  // 자주 쓰는 이동 사유. 누르면 사유 입력란에 채워진다.
  static const _quickReasons = ['VIP 이용', '현장에서 상위 낙찰'];

  @override
  void initState() {
    super.initState();
    _tablesFuture = loadTablesWithSectionOrder(widget.companyId);
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  bool _canMoveTo(TableModel table) =>
      table.id != widget.fromTable.id &&
      table.status == 'available' &&
      table.bidAvailable &&
      !table.isReserved;

  Future<void> _moveTo(TableModel toTable) async {
    if (_isSubmitting || !_canMoveTo(toTable)) return;
    // 이동 사유는 필수(고객 알림톡에 쓰인다)
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      setState(() => _reasonError = '이동 사유를 입력해주세요.');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _reasonError = null;
      _isSubmitting = true;
    });
    try {
      await ReservationApi().updateReservation(
        reservationId: widget.reservation.id,
        tableId: toTable.id,
        reason: reason,
      );
      if (!mounted) return;
      Navigator.pop(context, toTable);
    } catch (e) {
      print('❌ 예약 테이블 이동 실패: $e');
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_moveErrorMessage(e.toString())),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _moveErrorMessage(String error) {
    if (error.contains("Fixed reservation can't be moved")) {
      return '확정된 예약은 이동할 수 없습니다.';
    }
    if (error.contains('Table already reserved')) {
      return '이동할 테이블에 이미 확정된 예약이 있습니다.';
    }
    if (error.contains('Table bid not available')) {
      return '입찰이 열려 있지 않은 테이블로는 이동할 수 없습니다.';
    }
    if (error.contains('Table not found')) {
      return '이동할 테이블을 찾을 수 없습니다.';
    }
    if (error.contains('Reservation not found')) {
      return '예약을 찾을 수 없습니다. 이미 삭제되었을 수 있습니다.';
    }
    if (error.contains('Permission Denied')) {
      return '이 매장의 테이블로만 이동할 수 있습니다.';
    }
    if (error.contains(' 422 ')) {
      return '이동 사유는 200자 이하로 입력해주세요.';
    }
    return '테이블 이동 중 오류가 발생했습니다.';
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _tablesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CupertinoActivityIndicator()),
          );
        }
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: ElevatedButton(
                onPressed: () => setState(() {
                  _tablesFuture = loadTablesWithSectionOrder(widget.companyId);
                }),
                child: const Text('다시 시도'),
              ),
            ),
          );
        }

        final tables = snapshot.data?.tables ?? [];
        // 홈 화면과 같은 섹션 순서.
        final sections = orderTableSections(
          snapshot.data?.sectionOrder ?? const [],
          tables
              .map((table) => table.section)
              .where((section) => section.trim().isNotEmpty),
        );

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: Stack(
            children: [
              DefaultTabController(
                length: sections.length,
                child: Scaffold(
                  appBar: AppBar(
                    title: Text('${widget.reservation.customerName} 테이블 이동'),
                    bottom: PreferredSize(
                      preferredSize: const Size.fromHeight(64),
                      child: Builder(
                        builder: (tabContext) {
                          final ctrl = DefaultTabController.of(tabContext);
                          return AnimatedBuilder(
                            animation: ctrl,
                            builder: (context, child) => SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              child: Row(
                                children: List.generate(sections.length, (
                                  index,
                                ) {
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minWidth: 56,
                                      ),
                                      child: SectionChip(
                                        region: sections[index],
                                        isSelected: ctrl.index == index,
                                        onTap: () => ctrl.animateTo(index),
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  body: Column(
                    children: [
                      // 이동 사유 입력란 + 빠른 선택 칩을 한 묶음으로 보여준다.
                      Container(
                        margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: _reasonController,
                              maxLength: 200,
                              onChanged: (_) =>
                                  setState(() => _reasonError = null),
                              decoration: InputDecoration(
                                labelText: '고객님께 알려드릴 이동 사유를 적어주세요.',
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
                      Expanded(
                        child: TabBarView(
                          children: sections.map((section) {
                            final sectionTables =
                                tables
                                    .where((table) => table.section == section)
                                    .toList()
                                  ..sort(
                                    (a, b) => naturalSortCompare(
                                      a.tablename,
                                      b.tablename,
                                    ),
                                  );
                            return _buildGrid(sectionTables);
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_isSubmitting)
                const Positioned.fill(
                  child: AbsorbPointer(
                    child: ColoredBox(
                      color: Color(0x66000000),
                      child: Center(child: CupertinoActivityIndicator()),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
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

  Widget _buildGrid(List<TableModel> tables) {
    return GridView.builder(
      padding: const EdgeInsets.all(10),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      itemCount: tables.length,
      itemBuilder: (context, index) {
        final table = tables[index];
        final isCurrent = table.id == widget.fromTable.id;
        final canMove = _canMoveTo(table);
        return GestureDetector(
          onTap: canMove ? () => _moveTo(table) : null,
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            // 이동 가능하면 파란색, 현재 테이블·사용 중·확정 예약·입찰 불가 테이블은 회색
            color: canMove
                ? const Color.fromARGB(255, 196, 210, 248)
                : Colors.grey[300],
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    table.tablename,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: canMove ? Colors.black : Colors.grey[600],
                    ),
                  ),
                  if (!canMove)
                    Text(
                      isCurrent
                          ? '현재 테이블'
                          : table.status != 'available'
                          ? '사용 중'
                          : table.isReserved
                          ? '확정 예약'
                          : '입찰 불가',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
