import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 하단에서 올라오는 피커 시트.
/// '확인'을 누를 때만 [onConfirm]의 값을 돌려주고,
/// '취소'나 바깥 영역을 누르면 null을 돌려준다(취소).
Future<T?> showConfirmPickerSheet<T>({
  required BuildContext context,
  required String title,
  required Widget picker,
  required T Function() onConfirm,
  double height = 380,
}) {
  return showCupertinoModalPopup<T>(
    context: context,
    builder: (sheetContext) => SizedBox(
      height: height,
      child: Material(
        borderRadius: BorderRadius.circular(50),
        color: CupertinoColors.systemBackground.resolveFrom(sheetContext),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(child: picker),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        child: const Text('취소'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () =>
                            Navigator.pop(sheetContext, onConfirm()),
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
    ),
  );
}
