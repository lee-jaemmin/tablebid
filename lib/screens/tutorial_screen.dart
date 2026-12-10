import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/widgets/information_window.dart';
import 'package:tablebid/widgets/table_card.dart';

/// 직원이 튜토리얼을 봤는지 기기에 사용자별로 저장한다.
class TutorialStore {
  static final _preferences = SharedPreferencesAsync();

  static String _key(String userId) => 'staff_tutorial_seen_$userId';

  static Future<bool> hasSeen(String userId) async {
    try {
      return await _preferences.getBool(_key(userId)) ?? false;
    } catch (e) {
      debugPrint('튜토리얼 기록 읽기 실패: $e');
      return true; // 읽지 못하면 매번 띄우지 않도록 본 것으로 둔다.
    }
  }

  static Future<void> markSeen(String userId) async {
    try {
      await _preferences.setBool(_key(userId), true);
    } catch (e) {
      debugPrint('튜토리얼 기록 저장 실패: $e');
    }
  }
}

/// 직원용 사용법 안내.
/// 예시 테이블과 예시 정보창만 쓰고 서버에는 아무것도 보내지 않는다.
/// 화면 전체를 덮는 오버레이가 모든 터치를 받기 때문에 실제 버튼은 눌리지 않는다.
class TutorialScreen extends StatefulWidget {
  final String userId;
  final String userName;
  final String companyName;

  const TutorialScreen({
    super.key,
    required this.userId,
    required this.userName,
    this.companyName = 'TableBid',
  });

  @override
  State<TutorialScreen> createState() => _TutorialScreenState();
}

enum _Target {
  none,
  firstTable,
  fields,
  actionButtons,
  purchaseButton,
  timerButton,
  cancelButton,
  expiredTable,
  bell,
}

class _TutorialStep {
  final _Target target;
  final String title;
  final String body;

  /// true면 강조된 곳을 직접 눌러야 다음으로 넘어간다.
  final bool tapTarget;

  const _TutorialStep(
    this.target,
    this.title,
    this.body, {
    this.tapTarget = false,
  });
}

const _steps = [
  _TutorialStep(
    _Target.none,
    'TableBid 사용법',
    '홈 화면에서 매장의 테이블을 한눈에 볼 수 있어요.\n간단한 사용법을 알려드릴게요.',
  ),
  _TutorialStep(
    _Target.firstTable,
    '테이블을 눌러보세요',
    '테이블을 누르면 손님 정보를 입력하는 창이 열려요.',
    tapTarget: true,
  ),
  _TutorialStep(
    _Target.fields,
    '손님 정보 입력',
    '이름, 전화번호, 인원, 담당 스태프, 비고를 입력할 수 있어요.',
  ),
  _TutorialStep(
    _Target.fields,
    '하나만 입력해도 돼요',
    '모든 칸을 채울 필요는 없어요.\n이름·전화번호·인원·비고 중 하나만 입력해도 등록할 수 있어요.\n스태프 칸에는 내 이름이 자동으로 들어가요.',
  ),
  _TutorialStep(
    _Target.actionButtons,
    '아래 버튼',
    '아웃: 손님이 나가면 테이블을 비워요.\n이동: 손님을 다른 테이블로 옮겨요.\n등록: 입력한 정보를 저장해요.',
  ),
  _TutorialStep(
    _Target.purchaseButton,
    '구매 내역 입력',
    '손님이 주문한 메뉴는 여기서 입력해요.\n총 가격은 구매 내역에 따라 채워져요.',
  ),
  _TutorialStep(
    _Target.timerButton,
    '타이머',
    '사용 중인 테이블에 시간을 정해둘 수 있어요.\n시간이 끝나면 테이블이 빨갛게 바뀌고 알림이 와요.',
  ),
  _TutorialStep(
    _Target.cancelButton,
    '창 닫기',
    '취소를 눌러 창을 닫아보세요.',
    tapTarget: true,
  ),
  _TutorialStep(
    _Target.expiredTable,
    '타이머가 끝난 테이블',
    '타이머 시간이 지나면 이렇게 빨간색으로 표시되고 알림이 와요.',
  ),
  _TutorialStep(
    _Target.bell,
    '알림 버튼',
    '짧게 누르면 알림을 켜고 끌 수 있어요.\n길게 누르면 지금까지 온 알림을 볼 수 있어요.',
  ),
  _TutorialStep(_Target.none, '준비 끝!', '설정에서 언제든 사용법을 다시 볼 수 있어요.'),
];

class _TutorialScreenState extends State<TutorialScreen> {
  static const _visibleFields = ['purchases', 'persons'];

  final _stackKey = GlobalKey();
  final _firstTableKey = GlobalKey();
  final _expiredTableKey = GlobalKey();
  final _bellKey = GlobalKey();
  final _dialogKeys = InformationWindowTutorialKeys();

  late final DateTime _now = DateTime.now();
  late final List<TableModel> _tables = _buildDemoTables();

  int _stepIndex = 0;
  bool _dialogOpen = false;
  Rect? _hole;
  bool _measuring = false;

  _TutorialStep get _step => _steps[_stepIndex];

  @override
  void dispose() {
    // 건너뛰기·완료·뒤로 가기 모두 본 것으로 기록한다.
    TutorialStore.markSeen(widget.userId);
    super.dispose();
  }

  TableModel _demoTable(
    String name, {
    bool inUse = false,
    int persons = 0,
    List<String>? purchases,
    Duration? timerLeft,
  }) {
    return TableModel(
      id: 'tutorial-$name',
      tablename: name,
      section: '예시',
      status: inUse ? 'inuse' : 'empty',
      customer: '',
      phonenumber: '',
      persons: persons,
      remark: '',
      totalPrice: 0,
      registeredAt: inUse ? _now.subtract(const Duration(hours: 1)) : null,
      isMaster: true,
      timerStartedAt: timerLeft == null
          ? null
          : _now.subtract(const Duration(hours: 1)),
      timerEndAt: timerLeft == null ? null : _now.add(timerLeft),
      createdAt: _now,
      updatedAt: _now,
      companyId: '',
      userName: inUse ? widget.userName : null,
      purchaseSummary: purchases,
      isReserved: false,
      bidAvailable: false,
      hasReservations: false,
      fromBid: false,
      basePrice: 0,
    );
  }

  List<TableModel> _buildDemoTables() {
    return [
      _demoTable('A1'),
      _demoTable('A2', inUse: true, persons: 4, purchases: ['예시 세트 1']),
      _demoTable(
        'A3',
        inUse: true,
        persons: 3,
        purchases: ['예시 세트 2'],
        timerLeft: const Duration(minutes: -5),
      ),
      _demoTable('B1'),
      _demoTable(
        'B2',
        inUse: true,
        persons: 2,
        timerLeft: const Duration(minutes: 40),
      ),
      _demoTable('B3'),
    ];
  }

  List<GlobalKey> _targetKeys(_Target target) {
    switch (target) {
      case _Target.none:
        return const [];
      case _Target.firstTable:
        return [_firstTableKey];
      case _Target.fields:
        return [_dialogKeys.firstField, _dialogKeys.lastField];
      case _Target.actionButtons:
        return [_dialogKeys.actionButtons];
      case _Target.purchaseButton:
        return [_dialogKeys.purchaseButton];
      case _Target.timerButton:
        return [_dialogKeys.timerButton];
      case _Target.cancelButton:
        return [_dialogKeys.cancelButton];
      case _Target.expiredTable:
        return [_expiredTableKey];
      case _Target.bell:
        return [_bellKey];
    }
  }

  void _goTo(int index, {bool? dialogOpen}) {
    if (index >= _steps.length) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _stepIndex = index;
      if (dialogOpen != null) _dialogOpen = dialogOpen;
      _hole = null;
      _measuring = _steps[index].target != _Target.none;
    });
    _measureHole(index);
  }

  void _next() {
    if (_step.tapTarget) return;
    _goTo(_stepIndex + 1);
  }

  Future<void> _measureHole(int index) async {
    final keys = _targetKeys(_steps[index].target);
    if (keys.isEmpty) return;

    await SchedulerBinding.instance.endOfFrame;
    if (!mounted || index != _stepIndex) return;

    // 정보창 안쪽은 스크롤되므로 작은 화면에서도 보이도록 먼저 스크롤한다.
    final firstContext = keys.first.currentContext;
    if (firstContext != null) {
      await Scrollable.ensureVisible(
        firstContext,
        alignment: 0.2,
        duration: const Duration(milliseconds: 200),
      );
    }
    await SchedulerBinding.instance.endOfFrame;
    if (!mounted || index != _stepIndex) return;

    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    Rect? rect;
    for (final key in keys) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || stackBox == null) continue;
      final topLeft = stackBox.globalToLocal(box.localToGlobal(Offset.zero));
      final r = topLeft & box.size;
      rect = rect == null ? r : rect.expandToInclude(r);
    }

    setState(() {
      _hole = rect?.inflate(6);
      _measuring = false;
    });
  }

  void _onOverlayTap(Offset position) {
    final step = _step;
    if (!step.tapTarget) {
      _next();
      return;
    }
    final hole = _hole;
    if (hole == null || !hole.contains(position)) return;
    switch (step.target) {
      case _Target.firstTable:
        _goTo(_stepIndex + 1, dialogOpen: true);
        break;
      case _Target.cancelButton:
        _goTo(_stepIndex + 1, dialogOpen: false);
        break;
      default:
        _goTo(_stepIndex + 1);
    }
  }

  Widget _buildMockHome() {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.companyName),
        automaticallyImplyLeading: false,
        actions: [
          KeyedSubtree(
            key: _bellKey,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 15.0),
              child: Icon(Icons.notifications_active, color: Colors.black),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(right: 20.0),
            child: Icon(Icons.menu),
          ),
        ],
      ),
      body: GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(10),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          childAspectRatio:
              MediaQuery.of(context).orientation == Orientation.landscape
              ? 1.2
              : 1.0,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
        ),
        itemCount: _tables.length,
        itemBuilder: (context, index) {
          final table = _tables[index];
          final card = TableCard(
            table: table,
            companyId: '',
            visibleFields: _visibleFields,
            userId: widget.userId,
            userName: widget.userName,
            now: _now,
          );
          if (index == 0) return KeyedSubtree(key: _firstTableKey, child: card);
          if (index == 2) {
            return KeyedSubtree(key: _expiredTableKey, child: card);
          }
          return card;
        },
      ),
      bottomNavigationBar: BottomNavigationBar(
        backgroundColor: Colors.white,
        unselectedItemColor: Colors.grey,
        selectedItemColor: Theme.of(context).colorScheme.primary,
        currentIndex: 0,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: '홈'),
          BottomNavigationBarItem(icon: Icon(Icons.gavel), label: '예약'),
          BottomNavigationBarItem(
            icon: Icon(Icons.chat_bubble_outline),
            label: '채팅',
          ),
        ],
      ),
    );
  }

  Widget _buildCoachCard(Size size) {
    final step = _step;
    final isLast = _stepIndex == _steps.length - 1;
    final card = Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_stepIndex + 1} / ${_steps.length}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 4),
            Text(
              step.title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                step.body,
                style: const TextStyle(fontSize: 15, height: 1.5),
              ),
            ),
            Row(
              children: [
                if (!isLast)
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      '건너뛰기',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
                const Spacer(),
                if (!step.tapTarget)
                  TextButton(
                    onPressed: _next,
                    child: Text(isLast ? '시작하기' : '다음'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );

    final hole = _hole;
    const margin = 16.0;
    if (hole == null) {
      return Positioned(
        left: margin,
        right: margin,
        top: size.height * 0.35,
        child: card,
      );
    }
    // 강조 영역이 위쪽에 있으면 아래에, 아래쪽에 있으면 위에 붙인다.
    if (hole.center.dy < size.height / 2) {
      return Positioned(
        left: margin,
        right: margin,
        top: hole.bottom + 12,
        child: card,
      );
    }
    return Positioned(
      left: margin,
      right: margin,
      bottom: size.height - hole.top + 12,
      child: card,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      key: _stackKey,
      children: [
        _buildMockHome(),
        if (_dialogOpen)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black54,
              child: InformationWindow(
                companyId: '',
                table: _tables.first,
                userId: widget.userId,
                userName: widget.userName,
                tutorialKeys: _dialogKeys,
              ),
            ),
          ),
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              return Stack(
                children: [
                  // 모든 터치를 여기서 받는다. 아래의 예시 화면은 눌리지 않는다.
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (details) =>
                          _onOverlayTap(details.localPosition),
                      child: CustomPaint(
                        painter: _SpotlightPainter(
                          hole: _hole,
                          dimOnly: _measuring,
                        ),
                      ),
                    ),
                  ),
                  if (!_measuring) _buildCoachCard(size),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  final Rect? hole;
  final bool dimOnly;

  _SpotlightPainter({required this.hole, required this.dimOnly});

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Path()..addRect(Offset.zero & size);
    final dim = Paint()..color = Colors.black.withValues(alpha: 0.6);
    final hole = this.hole;
    if (hole == null || dimOnly) {
      canvas.drawPath(screen, dim);
      return;
    }
    final rrect = RRect.fromRectAndRadius(hole, const Radius.circular(12));
    canvas.drawPath(
      Path.combine(PathOperation.difference, screen, Path()..addRRect(rrect)),
      dim,
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) =>
      old.hole != hole || old.dimOnly != dimOnly;
}
