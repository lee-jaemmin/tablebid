import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tablebid/methods/natural_sort.dart';
import 'package:tablebid/models/table_history_model.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/screens/reregister_screen.dart';
import 'package:tablebid/services/history_api.dart';
import 'package:tablebid/services/table_history_purchase_api.dart';
import 'package:tablebid/services/text_purchase_api.dart';
import 'package:tablebid/widgets/price_formatter.dart';

class HistoryGridView extends StatelessWidget {
  final List<TableModel> tables;
  final String companyId;
  final DateTime startTime;
  final DateTime endTime;

  HistoryGridView({
    super.key,
    required this.tables,
    required this.companyId,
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
      itemBuilder: (context, index) => GestureDetector(
        onTap: () =>
            _showHistoryBottomSheet(context, tables[index], tables[index].id),
        child: Card(
          color: Colors.white,
          child: Center(
            child: Text(
              tables[index].tablename,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.black,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showHistoryBottomSheet(
    BuildContext context,
    TableModel table,
    String tableId,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true, // 높이 조절 가능하게 설정
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(50)),
      builder: (context) => Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(50), color: Colors.grey.shade200),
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
              style: const TextStyle(fontSize: 13, color: Colors.black, fontWeight: FontWeight.bold),
            ),
            SizedBox(height:12),
            Expanded(
              child: FutureBuilder<List<TableHistoryModel>>(
                future: HistoryApi().getHistoriesByTable(
                  tableId: tableId,
                  startTime: startTime,
                  endTime: endTime,
                ),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Scaffold(
                      body: Center(child: CupertinoActivityIndicator()),
                    );
                  }
                  if (snapshot.hasError) {
                    return Scaffold(
                      appBar: AppBar(title: const Text('테이블별 히스토리')),
                      body: Center(
                        child: Text('테이블별 히스토리 로딩 실패: ${snapshot.error}'),
                      ),
                    );
                  }

                  final histories = [...snapshot.data ?? []];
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
