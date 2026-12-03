import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:tablebid/models/text_purchase_model.dart';
import 'package:tablebid/services/text_purchase_api.dart';
import 'package:tablebid/widgets/price_formatter.dart';

class TextPurchaseScreen extends StatefulWidget {
  final String tableId;
  final String tableName;

  const TextPurchaseScreen({
    super.key,
    required this.tableId,
    required this.tableName,
  });

  @override
  State<TextPurchaseScreen> createState() => _TextPurchaseScreenState();
}

class _TextPurchaseScreenState extends State<TextPurchaseScreen> {
  final TextPurchaseApi _api = TextPurchaseApi();
  final List<_TextPurchaseRow> _rows = [];
  final Set<int> _removedIds = {};
  bool _isLoading = true;
  bool _isSaving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _loadPurchases();
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPurchases() async {
    try {
      final purchases = await _api.getByTable(widget.tableId);
      if (!mounted) return;
      setState(() {
        for (final row in _rows) {
          row.dispose();
        }
        _rows
          ..clear()
          ..addAll(purchases.map(_TextPurchaseRow.fromModel));
        if (_rows.isEmpty) _rows.add(_TextPurchaseRow.empty());
        _isLoading = false;
        _errorText = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorText = _messageForError(e);
      });
    }
  }

  void _addRow() {
    setState(() {
      _rows.add(_TextPurchaseRow.empty());
      _errorText = null;
    });
  }

  void _removeRow(int index) {
    final row = _rows.removeAt(index);
    final purchaseId = row.purchase?.id;
    if (purchaseId != null) _removedIds.add(purchaseId);
    row.dispose();
    if (_rows.isEmpty) _rows.add(_TextPurchaseRow.empty());
    setState(() => _errorText = null);
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final values = <({String description, int price})?>[];
    for (var i = 0; i < _rows.length; i++) {
      final description = _rows[i].descriptionController.text.trim();
      final priceText = _rows[i].priceController.text.replaceAll(',', '');
      final isEmptyDeletionPlaceholder =
          description.isEmpty &&
          priceText.isEmpty &&
          _rows.length == 1 &&
          _removedIds.isNotEmpty;
      if (isEmptyDeletionPlaceholder) {
        values.add(null);
        continue;
      }
      final price = int.tryParse(priceText);
      if (description.isEmpty || price == null || price < 0) {
        setState(() {
          _errorText = '${i + 1}번째 구매내역과 0원 이상의 가격을 입력해주세요.';
        });
        return;
      }
      values.add((description: description, price: price));
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });
    try {
      for (final purchaseId in _removedIds.toList()) {
        await _api.delete(purchaseId);
        _removedIds.remove(purchaseId);
      }
      for (var i = 0; i < _rows.length; i++) {
        final value = values[i];
        if (value == null) continue;
        final row = _rows[i];
        final purchase = row.purchase;
        if (purchase == null) {
          row.setPurchase(
            await _api.create(
              tableId: widget.tableId,
              description: value.description,
              price: value.price,
            ),
          );
          continue;
        }
        final descriptionChanged = value.description != row.originalDescription;
        final priceChanged = value.price != row.originalPrice;
        if (!descriptionChanged && !priceChanged) continue;
        row.setPurchase(
          await _api.update(
            purchaseId: purchase.id,
            description: descriptionChanged ? value.description : null,
            price: priceChanged ? value.price : null,
          ),
        );
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorText = _messageForError(e);
      });
    }
  }

  String _messageForError(Object error) {
    if (error.toString().contains('로그인이 필요합니다')) {
      return '인증이 만료되었습니다. 다시 로그인해주세요.';
    }
    if (error is TextPurchaseApiException) {
      return switch (error.statusCode) {
        401 => '인증이 만료되었습니다. 다시 로그인해주세요.',
        403 => '해당 회사의 직원만 구매내역을 관리할 수 있습니다.',
        404 => '테이블 또는 구매내역이 삭제되었습니다.',
        422 => '구매내역과 가격을 확인해주세요.',
        _ => '구매내역 처리 중 오류가 발생했습니다.',
      };
    }
    return '구매내역 처리 중 오류가 발생했습니다.';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${widget.tableName} 구매내역')),
      body: _isLoading
          ? const Center(child: CupertinoActivityIndicator())
          : _errorText != null && _rows.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_errorText!),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () {
                      setState(() {
                        _isLoading = true;
                        _errorText = null;
                      });
                      _loadPurchases();
                    },
                    child: const Text('다시 불러오기'),
                  ),
                ],
              ),
            )
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (var i = 0; i < _rows.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _rows[i].descriptionController,
                              decoration: InputDecoration(
                                labelText: i == 0 ? '구매내역' : '구매내역 ${i + 1}',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _rows[i].priceController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [PriceFormatters()],
                              decoration: InputDecoration(
                                labelText: i == 0 ? '가격' : '가격 ${i + 1}',
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          if (_rows[i].purchase != null)
                            IconButton(
                              tooltip: '구매내역 삭제',
                              onPressed: _isSaving ? null : () => _removeRow(i),
                              icon: const Icon(Icons.delete_outline),
                            ),
                        ],
                      ),
                    ),
                  if (_errorText != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      _errorText!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton(
                          onPressed: _addRow,
                          child: Text('추가'),
                        ),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _isSaving ? null : _save,
                          child: _isSaving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CupertinoActivityIndicator(),
                                )
                              : const Text('저장'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}

class _TextPurchaseRow {
  TextPurchaseModel? purchase;
  String originalDescription;
  int originalPrice;
  final TextEditingController descriptionController;
  final TextEditingController priceController;

  _TextPurchaseRow({
    required this.purchase,
    required this.originalDescription,
    required this.originalPrice,
    required this.descriptionController,
    required this.priceController,
  });

  factory _TextPurchaseRow.empty() {
    return _TextPurchaseRow(
      purchase: null,
      originalDescription: '',
      originalPrice: 0,
      descriptionController: TextEditingController(),
      priceController: TextEditingController(),
    );
  }

  factory _TextPurchaseRow.fromModel(TextPurchaseModel purchase) {
    return _TextPurchaseRow(
      purchase: purchase,
      originalDescription: purchase.description,
      originalPrice: purchase.price,
      descriptionController: TextEditingController(text: purchase.description),
      priceController: TextEditingController(
        text: formatPrice(purchase.price).replaceAll('원', ''),
      ),
    );
  }

  void setPurchase(TextPurchaseModel value) {
    purchase = value;
    originalDescription = value.description;
    originalPrice = value.price;
    descriptionController.text = value.description;
    priceController.text = formatPrice(value.price).replaceAll('원', '');
  }

  void dispose() {
    descriptionController.dispose();
    priceController.dispose();
  }
}
