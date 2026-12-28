import 'package:flutter/material.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/screens/reservation_list_screen.dart';
import 'package:tablebid/widgets/bid_price_alert.dart';
import 'package:tablebid/widgets/price_formatter.dart';
import 'package:tablebid/widgets/reservation_alert.dart';
import 'package:intl/intl.dart'; // DateTime포맷팅용

class ReservationCard extends StatelessWidget {
  final String companyId;
  final TableModel table;
  final String userId;
  final bool isEditingMode;
  final ValueChanged<TableModel> onTableChanged;
  // 입찰 마감 사용(companies.is_bid_end). false면 마감 시각을 표시하지 않는다.
  final bool isBidEnd;

  ReservationCard({
    super.key,
    required this.companyId,
    required this.table,
    required this.userId,
    required this.isEditingMode,
    required this.onTableChanged,
    this.isBidEnd = true,
  });

  @override
  Widget build(BuildContext context) {
    bool hasReservation = table.hasReservations == true;
    bool bidAvailable = table.bidAvailable == true;
    bool isReserved = table.isReserved == true;
    // 경매 마감 여부에 따른 카드 표시와 터치 차단은 보류한다.
    // bool isBidClosed =
    //     table.bidEndAt != null && !table.bidEndAt!.isAfter(DateTime.now());
    bool showBidEndAt =
        isBidEnd && !isEditingMode && bidAvailable && !isReserved;

    return Card(
      margin: EdgeInsets.zero,
      shadowColor: Colors.transparent,
      // 예약이 있으면 노랑, 없으면 하양
      color: bidAvailable
          ? isReserved
                ? Colors.green.shade200
                : hasReservation
                ? Color.fromARGB(229, 255, 153, 0)
                : Colors.grey.shade200
          : Colors.grey[400],
      elevation: hasReservation ? 4 : 1,
      child: InkWell(
        // onTap: isBidClosed && !isReserved ? null : () {
        onTap: () {
          if (isEditingMode) {
            showDialog(
              context: context,
              builder: (context) => BidPriceAlert(
                companyId: companyId,
                table: table,
                userId: userId,
                onTableChanged: onTableChanged,
                isBidEnd: isBidEnd,
              ),
            );
            return;
          }
          if (!hasReservation) {
            showDialog(
              context: context,
              builder: (context) => ReservationAlert(
                companyId: companyId,
                table: table,
                userId: userId,
              ),
            );
          } else
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => ReservationListScreen(
                  companyId: companyId,
                  tableId: table.id,
                  userId: userId,
                ),
              ),
            );
        },
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.shade300),
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.all(8.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                table.tablename,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: Colors.black,
                ),
                maxLines: 1,
              ),
              const SizedBox(height: 8),
              isEditingMode
                  ? Text(
                      '${formatPrice(table.leastBidPrice!)}',
                      style: TextStyle(color: Colors.black),
                    )
                  : bidAvailable
                  ? isReserved
                        ? Text(
                            textAlign: TextAlign.center,
                            DateFormat(
                              'HH:mm',
                            ).format(table.reservedAt!.toLocal()),
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          )
                        : hasReservation
                        ? const Text(
                            '예약 중',
                            style: TextStyle(fontSize: 12, color: Colors.black),
                          )
                        : const Text(
                            '예약 가능',
                            style: TextStyle(fontSize: 12, color: Colors.black),
                          )
                  : Text(
                      '예약 불가',
                      style: TextStyle(color: Colors.black, fontSize: 12),
                    ),
              if (showBidEndAt) ...[
                const SizedBox(height: 4),
                Text(
                  maxLines: 1,
                  '예약 마감 ${table.bidEndAt == null ? '--:--' : DateFormat('HH:mm').format(table.bidEndAt!.toLocal())}',
                  style: const TextStyle(fontSize: 12, color: Colors.black),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
