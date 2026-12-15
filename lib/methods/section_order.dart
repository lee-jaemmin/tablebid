import 'package:tablebid/methods/natural_sort.dart';

/// 화면에 보여줄 섹션 순서.
/// 회사에 저장된 순서(companies.sections)를 그대로 쓰고,
/// 회사 섹션 목록에는 없고 테이블에만 있는 섹션은 뒤에 이름순으로 붙인다.
List<String> orderSections(
  Iterable<String> companySections,
  Iterable<String> tableSections,
) {
  final ordered = <String>[];
  final seen = <String>{};
  for (final section in companySections) {
    if (section.isEmpty || !seen.add(section)) continue;
    ordered.add(section);
  }
  final extras =
      tableSections
          .where((section) => section.isNotEmpty && !seen.contains(section))
          .toSet()
          .toList()
        ..sort((a, b) => naturalSortCompare(a, b));
  return [...ordered, ...extras];
}
