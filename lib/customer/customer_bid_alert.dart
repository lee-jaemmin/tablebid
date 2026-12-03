import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:tablebid/models/customer_table_model.dart';
import 'package:tablebid/services/reservation_api.dart';
import 'package:tablebid/widgets/price_formatter.dart';

class CustomerBidAlert extends StatefulWidget {
  final String companyId;
  final CustomerTableModel table;
  final String userId;

  const CustomerBidAlert({
    super.key,
    required this.companyId,
    required this.table,
    required this.userId,
  });

  @override
  State<CustomerBidAlert> createState() => _CustomerBidAlertState();
}

class _CustomerBidAlertState extends State<CustomerBidAlert> {
  late final TextEditingController _priceController;
  late final TextEditingController _timeController;
  late DateTime _selectedDateTime;
  String? _errorText;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _priceController = TextEditingController(
      text: widget.table.leastBidPrice == null
          ? ''
          : formatPrice(widget.table.leastBidPrice!),
    );
    _timeController = TextEditingController();
    final now = DateTime.now();
    _selectedDateTime = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      (now.minute / 5).round() * 5,
    );
  }

  @override
  void dispose() {
    _priceController.dispose();
    _timeController.dispose();
    super.dispose();
  }

  Future<void> _selectReservationTime() async {
    var temporaryDateTime = _selectedDateTime;
    FocusScope.of(context).unfocus();
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (context) => Container(
        height: 300,
        color: CupertinoColors.systemBackground.resolveFrom(context),
        child: SafeArea(
          top: false,
          child: CupertinoDatePicker(
            mode: CupertinoDatePickerMode.time,
            initialDateTime: temporaryDateTime,
            use24hFormat: true,
            minuteInterval: 5,
            onDateTimeChanged: (newDateTime) {
              temporaryDateTime = newDateTime;
              setState(() {
                _selectedDateTime = newDateTime;
                _timeController.text =
                    '${newDateTime.hour.toString().padLeft(2, '0')}:${newDateTime.minute.toString().padLeft(2, '0')}';
              });
            },
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_timeController.text.isEmpty || _priceController.text.isEmpty) {
      setState(() {
        _errorText = '필수 정보를 모두 입력해주세요.';
      });
      return;
    }

    int bidPrice = int.parse(
      _priceController.text.replaceAll(',', '').replaceAll('원', ''),
    );
    int standard = widget.table.leastBidPrice ?? 0;

    if (bidPrice < standard) {
      setState(() {
        _errorText =
            '테이블 최소 금액보다 낮은 액수는 입찰 불가합니다.\n최소 금액: ${formatPrice(standard)}';
      });
      return;
    }

    if (_isSubmitting) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.userId) {
      setState(() {
        _errorText = '로그인 정보를 확인해주세요.';
      });
      return;
    }
    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });
    try {
      final token = await user.getIdToken();
      if (token == null || token.isEmpty) {
        throw Exception('Firebase ID Token 없음');
      }
      await ReservationApi().registerCustomerReservation(
        reservationTime: _selectedDateTime,
        tableId: widget.table.id,
        bidPrice: bidPrice,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, true);
      messenger.showSnackBar(
        SnackBar(content: Text('입찰 성공: ${widget.table.tablename}')),
      );
    } catch (e) {
      if (e.toString().contains("Too many reservations")) {
        if (!mounted) return;
        setState(() {
          _errorText = "최대 예약 개수는 3개입니다.\n다른 예약을 삭제하고 다시 시도해주세요";
          _isSubmitting = false;
        });
        return;
      } else if (e.toString().contains("Phone verification needed")) {
        setState(() {
          _errorText = "아직 번호 인증을 하지 않았습니다.\n설정 > 번호 인증을 완료해주세요.";
          _isSubmitting = false;
        });
      }
      if (!mounted) return;
      setState(() {
        print("예약 등록 중 오류: $e");
        _errorText = '입찰 등록 중 오류가 발생했습니다.';
        _isSubmitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final offerProducts = widget.table.offerProducts?.trim() ?? '';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: AlertDialog(
        title: Text('${widget.table.tablename} 경매 참여'),
        content: SizedBox(
          width: MediaQuery.of(context).size.width * 0.9,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (offerProducts.isNotEmpty) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '제공 품목: $offerProducts',
                      style: TextStyle(
                        fontSize: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _timeController,
                  readOnly: true,
                  onTap: _selectReservationTime,
                  decoration: InputDecoration(
                    labelText: '(필수) 도착 예정 시간',
                    helperText: "도착 예정 시간 1시간 전부터는\n예약 삭제가 불가하니 유의바랍니다.",
                    helperStyle: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontSize: 14,
                    ),
                    suffixIcon: Icon(Icons.access_time),
                  ),
                ),
                SizedBox(height: 12),
                TextField(
                  controller: _priceController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '입찰가 (단위: 원)'),
                  inputFormatters: [PriceFormatters()],
                ),
                if (_errorText != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _errorText!,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: _isSubmitting
                      ? null
                      : () => Navigator.pop(context, false),
                  child: Text('취소'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: _isSubmitting ? null : _submit,
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CupertinoActivityIndicator(
                            color: Colors.black,
                          ),
                        )
                      : const Text('등록', style: TextStyle(color: Colors.white)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
