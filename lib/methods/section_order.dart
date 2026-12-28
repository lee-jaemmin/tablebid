import 'package:tablebid/methods/natural_sort.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/services/company_api.dart';
import 'package:tablebid/services/table_api.dart';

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

/// 테이블이 있는 섹션만, 회사 섹션 순서(홈 화면과 같은 순서)로.
List<String> orderTableSections(
  Iterable<String> companySections,
  Iterable<String> tableSections,
) {
  final present = tableSections.where((section) => section.isNotEmpty).toSet();
  return orderSections(
    companySections,
    present,
  ).where(present.contains).toList();
}

/// '전체' 탭 이름. 탭은 이름이 아니라 위치(맨 앞)로 구분한다.
/// 매장에 '전체'라는 섹션이 있어도 섞이지 않게 하기 위해서다.
const allTabLabel = '전체';

/// 섹션 순서([sectionOrder], 테이블 관리에서 정한 순서)대로, 같은 섹션 안에서는 이름순.
/// 순서에 없는 섹션은 뒤로. 한 섹션만 있으면 이름순과 같다.
int compareTablesBySectionOrder(
  List<String> sectionOrder,
  TableModel a,
  TableModel b,
) {
  int rank(String section) {
    final index = sectionOrder.indexOf(section);
    return index < 0 ? sectionOrder.length : index;
  }

  final bySection = rank(a.section).compareTo(rank(b.section));
  if (bySection != 0) return bySection;
  return naturalSortCompare(a.tablename, b.tablename);
}

/// 회사에 저장된 섹션 순서. 못 불러오면 빈 리스트(이름순으로 대체).
Future<List<String>> loadCompanySectionOrder(String companyId) async {
  try {
    final company = await CompanyApi().getCompany(companyId);
    return company.sections.map((section) => section.trim()).toList();
  } catch (e) {
    print('섹션 순서 불러오기 실패: $e');
    return const [];
  }
}

/// 테이블 목록과 섹션 순서를 같이 불러온다. 테이블 조회 실패는 그대로 던진다.
Future<({List<TableModel> tables, List<String> sectionOrder})>
loadTablesWithSectionOrder(String companyId) async {
  final sectionOrder = loadCompanySectionOrder(companyId);
  final tables = await TableApi().getTables(companyId);
  return (tables: tables, sectionOrder: await sectionOrder);
}
