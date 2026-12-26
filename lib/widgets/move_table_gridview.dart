import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:tablebid/methods/natural_sort.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/services/table_api.dart';
import 'package:tablebid/widgets/table_card.dart';

class MoveTableGridView extends StatelessWidget {
  final String companyId;
  final List<TableModel> tables;
  final TableModel fromTable;
  final String userId;

  MoveTableGridView({
    required this.companyId,
    required this.tables,
    required this.fromTable,
    required this.userId,
  });

  @override
  Widget build(BuildContext context) {
    tables.sort((a, b) => naturalSortCompare(a.tablename, b.tablename));
    final orientation = MediaQuery.of(context).orientation;
    final now = DateTime.now();
    return GridView.builder(
      padding: const EdgeInsets.all(10),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        childAspectRatio: orientation == Orientation.landscape ? 1.2 : 1.0,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      itemCount: tables.length,
      itemBuilder: (context, index) {
        final targetTable = tables[index];
        // 홈 화면과 같은 카드. 사용 중·예약 확정·자기 자신으로는 옮기지 않는다
        // (서버 move_table도 inuse, is_reserved를 거부한다).
        final blockedReason = targetTable.id == fromTable.id
            ? '현재 테이블입니다.'
            : targetTable.status == 'inuse'
            ? '사용 중인 테이블로는 이동할 수 없습니다.'
            : targetTable.isReserved
            ? '예약 확정된 테이블로는 이동할 수 없습니다.'
            : null;

        return TableCard(
          table: targetTable,
          companyId: companyId,
          visibleFields: const [],
          userId: userId,
          userName: '',
          now: now,
          reservedAt: targetTable.reservedAt,
          onTap: () {
            if (blockedReason != null) {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(blockedReason),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              return;
            }
            _confirmMove(context, targetTable);
          },
        );
      },
    );
  }

  void _confirmMove(BuildContext context, TableModel targetTable) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('테이블 이동'),
        content: Text(
          '${fromTable.tablename}의 정보를 ${targetTable.tablename}으로 이동하시겠습니까?',
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('취소'),
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    showDialog(
                      context: context,
                      barrierDismissible: false,
                      builder: (context) =>
                          const Center(child: CupertinoActivityIndicator()),
                    );
                    try {
                      await TableApi().moveTable(
                        fromTableId: fromTable.id,
                        toTableId: targetTable.id,
                      );
                      if (context.mounted) {
                        Navigator.pop(context); // 프로그레스바 닫기
                        Navigator.pop(context); // 다이얼로그 닫기
                        Navigator.pop(context); // 이동 화면 닫기
                        Navigator.pop(context); // 인포윈도우 닫기
                      }
                    } catch (e) {
                      print(e);
                      if (context.mounted) {
                        Navigator.pop(context); // 프로그레스바 닫기
                        Navigator.pop(context); // 다이얼로그 닫기

                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('이동 중 오류 발생: $e'),
                            backgroundColor: Colors.red,
                          ),
                        );
                      }
                    }
                  },
                  child: const Text('이동 확정', style: TextStyle()),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
