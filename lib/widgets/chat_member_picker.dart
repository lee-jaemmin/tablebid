import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:tablebid/models/user_model.dart';
import 'package:tablebid/services/user_api.dart';

/// 같은 매장 직원 중에서 선택. [disabledUserIds]는 이미 멤버라 선택 불가.
/// 선택한 user id 목록을 반환하고, 취소하면 null.
Future<List<String>?> showChatMemberPicker({
  required BuildContext context,
  required String companyId,
  required String currentUserId,
  required String title,
  required String confirmLabel,
  Set<String> disabledUserIds = const {},
}) {
  return showDialog<List<String>>(
    context: context,
    builder: (context) => _ChatMemberPickerDialog(
      companyId: companyId,
      currentUserId: currentUserId,
      title: title,
      confirmLabel: confirmLabel,
      disabledUserIds: disabledUserIds,
    ),
  );
}

class _ChatMemberPickerDialog extends StatefulWidget {
  final String companyId;
  final String currentUserId;
  final String title;
  final String confirmLabel;
  final Set<String> disabledUserIds;

  const _ChatMemberPickerDialog({
    required this.companyId,
    required this.currentUserId,
    required this.title,
    required this.confirmLabel,
    required this.disabledUserIds,
  });

  @override
  State<_ChatMemberPickerDialog> createState() =>
      _ChatMemberPickerDialogState();
}

class _ChatMemberPickerDialogState extends State<_ChatMemberPickerDialog> {
  List<UserModel> _staff = [];
  final Set<String> _selected = {};
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final users = await UserApi().getUsersByCompnay(widget.companyId);
      if (!mounted) return;
      setState(() {
        _staff =
            users
                .where(
                  (user) =>
                      user.id != widget.currentUserId &&
                      user.role != null &&
                      user.role != 'customer',
                )
                .toList()
              ..sort((a, b) => a.userName.compareTo(b.userName));
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '직원 목록을 불러오지 못했습니다.';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget content;
    if (_isLoading) {
      content = const Center(child: CupertinoActivityIndicator());
    } else if (_error != null) {
      content = Center(child: Text(_error!));
    } else if (_staff.isEmpty) {
      content = const Center(child: Text('선택할 수 있는 직원이 없습니다.'));
    } else {
      content = ListView(
        shrinkWrap: true,
        children: _staff.map((user) {
          final alreadyMember = widget.disabledUserIds.contains(user.id);
          return CheckboxListTile(
            value: alreadyMember || _selected.contains(user.id),
            title: Text(user.userName),
            subtitle: alreadyMember ? const Text('이미 참여 중') : null,
            onChanged: alreadyMember
                ? null
                : (checked) {
                    setState(() {
                      if (checked == true) {
                        _selected.add(user.id);
                      } else {
                        _selected.remove(user.id);
                      }
                    });
                  },
          );
        }).toList(),
      );
    }

    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(width: 360, height: 400, child: content),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _selected.toList()),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
