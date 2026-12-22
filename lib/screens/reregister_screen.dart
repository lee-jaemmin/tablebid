import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:tablebid/customer/section_chip.dart';
import 'package:tablebid/methods/section_order.dart';
import 'package:tablebid/models/table_history_model.dart';
import 'package:tablebid/widgets/reregister_table_gridview.dart';

class ReregisterScreen extends StatelessWidget {
  final String companyId;
  final TableHistoryModel historyData; // 히스토리에서 넘어온 데이터]

  const ReregisterScreen({
    super.key,
    required this.companyId,
    required this.historyData,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: loadTablesWithSectionOrder(companyId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(body: Center(child: CupertinoActivityIndicator()));
        }
        if (snapshot.hasError) {
          return Center(child: Text('${snapshot.error}'));
        }

        final tables = snapshot.data?.tables ?? [];
        // 홈 화면과 같은 섹션 순서.
        final sections = orderTableSections(
          snapshot.data?.sectionOrder ?? const [],
          tables.map((table) => table.section),
        );

        return DefaultTabController(
          key: ValueKey(sections.length),
          length: sections.length,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('재등록 위치 선택'),
              bottom: PreferredSize(
                preferredSize: Size.fromHeight(64),
                child: Builder(
                  builder: (tabContext) {
                    final ctrl = DefaultTabController.of(tabContext);
                    return AnimatedBuilder(
                      animation: ctrl,
                      builder: (context, child) {
                        return SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: List.generate(sections.length, (index) {
                              return Padding(
                                padding: const EdgeInsets.only(right: 8.0),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(minWidth: 56),
                                  child: SectionChip(
                                    region: sections[index],
                                    isSelected: ctrl.index == index,
                                    onTap: () => ctrl.animateTo(index),
                                  ),
                                ),
                              );
                            }),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
            body: TabBarView(
              physics: NeverScrollableScrollPhysics(),
              children: sections.map((section) {
                final sectionTables = tables
                    .where((table) => table.section == section)
                    .toList();
                return ReregisterTableGridView(
                  companyId: companyId,
                  tables: sectionTables,
                  historyData: historyData,
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }
}
