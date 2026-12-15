import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:tablebid/models/company_model.dart';
import 'package:tablebid/services/company_api.dart';

/// 섹션 순서 변경 API 오류를 사용자 문구로 바꾼다.
String sectionOrderErrorMessage(Object e) {
  final text = e.toString();
  if (text.contains('Sections Changed')) {
    return '섹션 정보가 변경되었습니다. 다시 들어와주세요.';
  }
  if (text.contains('Permission Denied')) return '권한이 없습니다.';
  return '섹션 순서 변경 실패: $e';
}

/// 섹션 순서 직접 수정. 저장하면 바뀐 회사 정보를 돌려주며 닫힌다.
/// 그 사이 섹션 구성이 바뀌었으면(409) 안내 후 null로 닫힌다.
class SectionReorderScreen extends StatefulWidget {
  final String companyId;
  final List<String> sections;

  const SectionReorderScreen({
    super.key,
    required this.companyId,
    required this.sections,
  });

  @override
  State<SectionReorderScreen> createState() => _SectionReorderScreenState();
}

class _SectionReorderScreenState extends State<SectionReorderScreen> {
  late List<String> _sections = [...widget.sections];
  bool _isSaving = false;

  bool get _isChanged {
    for (var i = 0; i < _sections.length; i++) {
      if (_sections[i] != widget.sections[i]) return true;
    }
    return false;
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isSaving = true);
    try {
      final CompanyModel company = await CompanyApi().updateCompany(
        widget.companyId,
        sections: _sections,
      );
      if (!mounted) return;
      navigator.pop(company);
    } catch (e) {
      print('섹션 순서 저장 실패: $e');
      messenger.showSnackBar(
        SnackBar(
          content: Text(sectionOrderErrorMessage(e)),
          backgroundColor: Colors.red,
        ),
      );
      if (!mounted) return;
      if (e.toString().contains('Sections Changed')) {
        navigator.pop();
        return;
      }
      setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 저장 중에 뒤로 가면, 저장 응답 뒤의 pop이 구성관리 화면까지 닫는다.
    return PopScope(
      canPop: !_isSaving,
      child: Scaffold(
        appBar: AppBar(title: const Text('섹션 순서 변경')),
        // 회원가입 화면의 제출 버튼과 같은 스타일
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(40, 8, 40, 16),
            child: SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton(
                onPressed: _isSaving || !_isChanged ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                child: _isSaving
                    ? const CupertinoActivityIndicator()
                    : const Text(
                        '저장',
                        style: TextStyle(
                          fontSize: 16,
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ),
          ),
        ),
        body: ReorderableListView.builder(
          buildDefaultDragHandles: false,
          itemCount: _sections.length,
          onReorder: (oldIndex, newIndex) {
            if (_isSaving) return;
            setState(() {
              if (newIndex > oldIndex) newIndex -= 1;
              final moved = _sections.removeAt(oldIndex);
              _sections.insert(newIndex, moved);
            });
          },
          itemBuilder: (context, index) {
            final section = _sections[index];
            return ListTile(
              key: ValueKey(section),
              contentPadding: const EdgeInsets.symmetric(horizontal: 40),
              title: Text(section),
              trailing: ReorderableDragStartListener(
                index: index,
                enabled: !_isSaving,
                child: const Icon(Icons.drag_handle),
              ),
            );
          },
        ),
      ),
    );
  }
}
