import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tablebid/methods/natural_sort.dart';
import 'package:tablebid/models/table_history_model.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/screens/reregister_screen.dart';
import 'package:tablebid/services/table_history_purchase_api.dart';
import 'package:tablebid/services/text_purchase_api.dart';
import 'package:tablebid/widgets/price_formatter.dart';

class HistoryGridView extends StatelessWidget {
  final List<TableModel> tables;
  final String companyId;
  // 조회 기간 내 히스토리, 테이블 ID별 (HistoryScreen에서 한 번에 불러옴)
  final Map<String, List<TableHistoryModel>> historiesByTable;
  final DateTime startTime;
  final DateTime endTime;

  HistoryGridView({
    super.key,
    required this.tables,
    required this.companyId,
    required this.historiesByTable,
    required this.startTime,
    required this.endTime,
  });

  @override
  Widget build(BuildContext context) {
    tables.sort((a, b) => naturalSortCompare(a.tablename, b.tablename));
    final size = MediaQuery.of(context).size;
    final orientation = MediaQuery.of(context).orientation;

    final isTablet = size.shortestSide > 600;
    final isLandScape = orientation == Orientation.landscape;

    int crossAxisCount = isTablet
        ? (isLandScape ? 6 : 4)
        : (isLandScape ? 4 : 3);

    return GridView.builder(
      padding: const EdgeInsets.all(10),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        childAspectRatio: isLandScape ? 1.2 : 1.0,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      itemCount: tables.length,
      itemBuilder: (context, index) {
        final table = tables[index];
        final histories = historiesByTable[table.id] ?? const [];
        final hasHistory = histories.isNotEmpty;
        return GestureDetector(
          onTap: () => _showHistoryBottomSheet(context, table, histories),
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            // 히스토리 있으면 이동 화면의 이동 가능 색, 없으면 회색
            color: hasHistory
                ? const Color.fromARGB(255, 196, 210, 248)
                : Colors.grey[300],
            child: Stack(
              children: [
                Center(
                  child: Text(
                    table.tablename,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: hasHistory ? Colors.black : Colors.grey[600],
                    ),
                  ),
                ),
                if (hasHistory)
                  Positioned(
                    top: 8,
                    right: 10,
                    child: Text(
                      '${histories.length}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: Colors.black,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showHistoryBottomSheet(
    BuildContext context,
    TableModel table,
    List<TableHistoryModel> histories,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true, // 높이 조절 가능하게 설정
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(50)),
      builder: (context) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(50),
          color: Colors.grey.shade200,
        ),
        height: MediaQuery.of(context).size.height * 0.9, // 화면의 90% 채움
        padding: const EdgeInsets.all(20),

        child: Column(
          children: [
            Text(
              '${table.tablename} 히스토리',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              '${DateFormat('MM/dd HH:mm').format(startTime.toLocal())} ~ ${DateFormat('MM/dd HH:mm').format(endTime.toLocal())}',
              style: const TextStyle(
                fontSize: 13,
                color: Colors.black,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 12),
            Expanded(
              child: Builder(
                builder: (context) {
                  if (histories.isEmpty) {
                    return Center(child: Text('히스토리가 없습니다.'));
                  }

                  return ListView.builder(
                    itemCount: histories.length,
                    itemBuilder: (context, index) {
                      final history = histories[index];

                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          title: Text(
                            '손님: ${history.customerName} (${history.persons}명)',
                          ),
                          subtitle: FutureBuilder(
                            future: TableHistoryPurchaseApi().getHpByHistory(
                              history.id,
                            ),
                            builder: (context, snapshot) {
                              final menuPurchases = snapshot.data ?? [];
                              return FutureBuilder(
                                future: TextPurchaseApi().getByHistory(
                                  history.id,
                                ),
                                builder: (context, textSnapshot) {
                                  final textPurchases = textSnapshot.data ?? [];
                                  final purchaseItems = [
                                    ...menuPurchases.map(
                                      (purchase) => purchase.itemName,
                                    ),
                                    ...textPurchases.map(
                                      (purchase) =>
                                          '${purchase.description} (${formatPrice(purchase.price)})',
                                    ),
                                  ];
                                  final purchaseText = purchaseItems.isEmpty
                                      ? '없음'
                                      : purchaseItems.join(', ');
                                  return Text.rich(
                                    TextSpan(
                                      children: [
                                        const TextSpan(
                                          text: '구매 목록\n',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        TextSpan(text: '$purchaseText\n'),
                                        const TextSpan(
                                          text: '전화 번호\n',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        TextSpan(
                                          text: '${history.customerPhone}\n',
                                        ),
                                        const TextSpan(
                                          text: '아웃 스태프\n',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        TextSpan(text: '${history.userName}\n'),
                                        const TextSpan(
                                          text: '비고\n',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        TextSpan(text: '${history.remark}'),
                                      ],
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                          trailing: OutlinedButton(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => ReregisterScreen(
                                  companyId: companyId,
                                  historyData: history,
                                ),
                              ),
                            ),
                            child: const Text('재등록'),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
