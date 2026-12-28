import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/services/table_api.dart';
import 'package:tablebid/widgets/price_formatter.dart';

class BidPriceAlert extends StatefulWidget {
  final String companyId;
  final TableModel table;
  final String userId;
  final ValueChanged<TableModel> onTableChanged;
  // 입찰 마감 사용(companies.is_bid_end). false면 마감 시간이 적용되지 않는다고 안내한다.
  final bool isBidEnd;

  const BidPriceAlert({
    super.key,
    required this.companyId,
    required this.table,
    required this.userId,
    required this.onTableChanged,
    this.isBidEnd = true,
  });

  @override
  State<BidPriceAlert> createState() => _BidPriceAlertState();
}

class _BidPriceAlertState extends State<BidPriceAlert> {
  late TextEditingController _priceController;
  late TextEditingController _offerProductsController;
  late TextEditingController _bidEndAtController;

  @override
  void initState() {
    super.initState();
    _priceController = TextEditingController();
    _priceController.text = widget.table.leastBidPrice == null
        ? ""
        : formatPrice(widget.table.leastBidPrice!);
    _offerProductsController = TextEditingController();
    _offerProductsController.text = widget.table.offerProducts ?? "";
    _bidEndAtController = TextEditingController();
    _bidEndAtController.text = widget.table.bidEndAt == null
        ? ""
        : DateFormat("MM-dd HH:mm").format(widget.table.bidEndAt!);
  }

  @override
  void dispose() {
    _priceController.dispose();
    _offerProductsController.dispose();
    _bidEndAtController.dispose();
    super.dispose();
  }

  Future<void> _showCupertinoTimerPicker(BuildContext context) async {
    if (widget.table.bidAvailable == false) {
      if (mounted) Navigator.pop(context); // info_alert 내리기
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('해당 테이블은 예약이 비활성화 되어있습니다. 예약 기능을 먼저 켜주세요'),
          duration: Duration(seconds: 3),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final threshold = DateTime.now().add(const Duration(minutes: 1));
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
    DateTime selectedDateTime = minimumDateTime;

    final confirmedDateTime = await showCupertinoModalPopup<DateTime>(
      context: context,
      builder: (BuildContext context) {
        return Container(
          height: 450,
          child: Material(
            color: CupertinoColors.systemBackground.resolveFrom(context),
            borderRadius: BorderRadius.circular(50),
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      '예약 마감 시간 설정',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: CupertinoDatePicker(
                      mode: CupertinoDatePickerMode.time, // mm:ss
                      initialDateTime: minimumDateTime,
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
      if (selectedDateTime.isBefore(DateTime.now())) {
        selectedDateTime = selectedDateTime.add(Duration(days: 1));
      } // 지금보다 늦은 오전 선택 시
      final messenger = ScaffoldMessenger.of(context);
      final navigator = Navigator.of(context);
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(child: CupertinoActivityIndicator()),
      );
      try {
        final table = await TableApi().updateTable(
          tableId: widget.table.id,
          userId: widget.userId,
          bidEndAt: selectedDateTime,
        );
        widget.onTableChanged(table);
      } catch (e) {
        print(e);
      }
      // 타이머 db로 보내기

      navigator.pop(); // 로딩창 끄기
      navigator.pop(); // info 내리기
      messenger.showSnackBar(
        SnackBar(
          content: Text("예약 마감 시간이 변경되었습니다."),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _changeBidAvailability(bool bidAvailable) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(bidAvailable ? '예약 기능 켜기' : '예약 기능 끄기'),
        content: Text(
          '${widget.table.tablename}번 테이블의 예약 기능을 ${bidAvailable ? 'on' : 'off'} 하시겠습니까?',
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('취소'),
                ),
              ),
              SizedBox(width: 12),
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
    if (confirm != true) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    showDialog(
      context: context,
      builder: (context) => const CupertinoActivityIndicator(),
      barrierDismissible: false,
    );
    try {
      final updatedTable = await TableApi().updateTable(
        tableId: widget.table.id,
        bidAvailable: bidAvailable,
      );
      if (!mounted) return;
      widget.onTableChanged(updatedTable);
      navigator.pop(); // 로딩바
      navigator.pop(); // 윈도우
    } catch (e) {
      if (!mounted) return;
      navigator.pop(); // 로딩바
      print('예약 ${bidAvailable ? '켜는' : '끄는'} 중 에러: $e');
      messenger.showSnackBar(
        SnackBar(
          content: Text('예약 기능 ${bidAvailable ? '켜는' : '끄는'} 중 오류 발생: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: AlertDialog(
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: Text('${widget.table.tablename} 예약 설정')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: widget.table.bidAvailable
                    ? Colors.red
                    : Colors.green,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadiusGeometry.circular(12),
                ),
              ),
              onPressed: () =>
                  _changeBidAvailability(!widget.table.bidAvailable),
              child: Text(
                widget.table.bidAvailable ? '예약 끄기' : '예약 켜기',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: MediaQuery.of(context).size.width * 0.9,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _priceController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: '최소 예약 금액 (단위: 원)'),
                  inputFormatters: [PriceFormatters()],
                ),
                SizedBox(height: 12),
                TextField(
                  controller: _offerProductsController,
                  decoration: InputDecoration(labelText: '제공 품목'),
                  minLines: null,
                  maxLines: null,
                ),
                SizedBox(height: 12),
                GestureDetector(
                  onTap: () => _showCupertinoTimerPicker(context),
                  child: InputDecorator(
                    child: Text(
                      _bidEndAtController.text,
                      style: TextStyle(fontSize: 16),
                    ),
                    decoration: InputDecoration(
                      labelText: '예약 마감 시간',
                      // 저장된 값은 그대로 두고, 지금 적용되지 않는다는 것만 알린다.
                      helperText: widget.isBidEnd
                          ? null
                          : '항상 예약받기가 켜져 있어 지금은 적용되지 않습니다.',
                      helperMaxLines: 2,
                    ),
                  ),
                ),
                SizedBox(height: 12),
              ],
            ),
          ),
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('취소'),
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final navigator = Navigator.of(context);
                    showDialog(
                      context: context,
                      barrierDismissible: false,
                      builder: (context) =>
                          const Center(child: CupertinoActivityIndicator()),
                    );
                    try {
                      final leastBidPrice = int.parse(
                        _priceController.text
                            .replaceAll(',', '')
                            .replaceAll('원', ''),
                      );
                      final table = await TableApi().updateTable(
                        tableId: widget.table.id,
                        leastBidPrice: leastBidPrice,
                        offerProducts: _offerProductsController.text,
                      );
                      widget.onTableChanged(table);
                      navigator.pop(); // 로딩창 끄기
                      navigator.pop(); // info 내리기
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text("최소 예약 금액과 제공 품목이 변경되었습니다."),
                          duration: Duration(seconds: 2),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    } catch (e) {
                      print('❌ 최소가 변경 중 에러 발생: $e');
                      navigator.pop(); // 로딩창 끄기
                      navigator.pop(); // info 내리기
                      messenger.showSnackBar(
                        const SnackBar(content: Text('최소가 변경 중 에러 발생')),
                      );
                    }
                  },
                  child: const Text('등록'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
