import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tablebid/models/company_model.dart';

// 예약금 설정(companies.is_deposit / deposit_ratio). 설정 화면과 예약 설정 시트가 함께 쓴다.

/// 예약금 설정 저장(화면 상태와 분리해 테스트 가능하게 둔다).
/// 성공하면 응답 값을, 실패하면 이전 값과 오류를 돌려준다.
Future<({bool isDeposit, int? depositRatio, Object? error})>
saveDepositSettings({
  required bool previousOn,
  required int? previousRatio,
  bool? on,
  ({int? value})? ratio,
  required Future<CompanyModel> Function({
    bool? isDeposit,
    ({int? value})? depositRatio,
  })
  update,
}) async {
  try {
    final company = await update(isDeposit: on, depositRatio: ratio);
    // 구버전 서버는 필드를 무시하고 200을 주므로, 응답 값으로 확인한다.
    if ((on != null && company.isDeposit != on) ||
        (ratio != null && company.depositRatio != ratio.value)) {
      throw Exception('deposit settings not applied');
    }
    return (
      isDeposit: company.isDeposit,
      depositRatio: company.depositRatio,
      error: null,
    );
  } catch (e) {
    return (isDeposit: previousOn, depositRatio: previousRatio, error: e);
  }
}

/// 예약금 비율 입력 창. 저장: (value: 0~100 또는 null=비우기), 취소: null.
Future<({int? value})?> showDepositRatioDialog(
  BuildContext context,
  int? current,
) {
  final controller = TextEditingController(text: current?.toString() ?? '');
  String? errorText;

  return showDialog<({int? value})>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: const Text('예약금 비율'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          // 0~100 정수만. 비워서 저장하면 비율 미설정(null).
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(3),
          ],
          decoration: InputDecoration(
            suffixText: '%',
            hintText: '0~100',
            errorText: errorText,
          ),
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
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    final text = controller.text.trim();
                    final ratio = text.isEmpty ? null : int.tryParse(text);
                    if (text.isNotEmpty &&
                        (ratio == null || ratio < 0 || ratio > 100)) {
                      setDialogState(() => errorText = '0~100 사이 숫자를 입력해주세요.');
                      return;
                    }
                    Navigator.pop(dialogContext, (value: ratio));
                  },
                  child: const Text('저장'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
