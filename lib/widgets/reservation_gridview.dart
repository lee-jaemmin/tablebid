import 'package:flutter/material.dart';
import 'package:tablebid/methods/section_order.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/widgets/reservation_card.dart';

class ReservationGridView extends StatelessWidget {
  final String companyId;
  final List<TableModel> tables;
  final String userId;
  final bool isEditingMode;
  final ValueChanged<TableModel> onTableChanged;
  // 입찰 마감 사용(companies.is_bid_end). false면 마감 시각을 표시하지 않는다.
  final bool isBidEnd;
  // 정렬용 섹션 순서. 전체 탭에서 섹션 순서 → 이름순으로 놓는다.
  final List<String> sectionOrder;

  ReservationGridView({
    required this.companyId,
    required this.tables,
    required this.userId,
    required this.isEditingMode,
    required this.onTableChanged,
    this.isBidEnd = true,
    this.sectionOrder = const [],
  });

  @override
  Widget build(BuildContext context) {
    tables.sort((a, b) => compareTablesBySectionOrder(sectionOrder, a, b));
    final orientation = MediaQuery.of(context).orientation;

    final isLandScape = orientation == Orientation.landscape;

    return GridView.builder(
      // 단독 화면(workerBidTables)에서는 아래 막대가 없어 홈 인디케이터 영역만큼 더한다.
      // 홈 안에서는 Scaffold가 하단 탭 때문에 이 값을 0으로 넘겨준다.
      padding: EdgeInsets.fromLTRB(
        10,
        10,
        10,
        10 + MediaQuery.paddingOf(context).bottom,
      ),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        childAspectRatio: isLandScape ? 1.2 : 1.0,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      itemCount: tables.length,
      itemBuilder: (context, index) {
        final table = tables[index];
        return ReservationCard(
          companyId: companyId,
          table: table,
          userId: userId,
          isEditingMode: isEditingMode,
          onTableChanged: onTableChanged,
          isBidEnd: isBidEnd,
        );
      },
    );
  }
}
