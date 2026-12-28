import 'package:tablebid/methods/all_tab_preference.dart';
import 'package:tablebid/methods/deposit_settings.dart';
import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:tablebid/customer/section_chip.dart';
import 'package:tablebid/methods/section_order.dart';
import 'package:tablebid/models/company_model.dart';
import 'package:tablebid/models/table_model.dart';
import 'package:tablebid/models/web_socket_event.dart';
import 'package:tablebid/services/company_api.dart';
import 'package:tablebid/services/reservation_api.dart';
import 'package:tablebid/services/table_api.dart';
import 'package:tablebid/services/user_api.dart';
import 'package:tablebid/services/websocket_service.dart';
import 'package:tablebid/widgets/reservation_gridview.dart';

class ReservationScreen extends StatefulWidget {
  final String companyId;
  final String userId;
  // 입찰 운영 요일은 owner/admin만 바꿀 수 있다.
  final String? userRole;
  const ReservationScreen({
    super.key,
    required this.companyId,
    required this.userId,
    this.userRole,
  });

  @override
  State<ReservationScreen> createState() => _ReservationScreenState();
}

class _ReservationScreenState extends State<ReservationScreen> {
  List<TableModel> _tables = [];
  StreamSubscription<WebSocketEvent>? _webSocketEventSubscription;
  bool isLoading = true;
  bool _hasLoadError = false;
  bool _isEditingMode = false;
  // 입찰 운영 요일(1=월 … 7=일). 서버 companies.bid_days 값.
  Set<int> _bidWeekdays = CompanyModel.defaultBidDays.toSet();
  bool _bidDaysLoaded = false;
  // 홈 화면과 같은 섹션 순서(companies.sections).
  List<String> _sectionOrder = const [];
  bool _showAllTab = false; // '전체' 탭 보기 (기기 저장, 설정 화면에서 변경)
  // 자동 수락/자동 노쇼(companies.auto_allow / auto_shift). owner/admin만 바꿀 수 있다.
  bool _autoAllow = false;
  bool _autoShift = false;
  // 입찰 마감 사용(companies.is_bid_end). false면 마감 시각·자동 수락이 적용되지 않는다.
  bool _isBidEnd = true;
  // 예약금 사용 / 비율(0~100 %, null = 미설정). 꺼도 비율은 서버에 남는다.
  bool _isDeposit = false;
  int? _depositRatio;
  bool _isManager = false;

  static const _weekdayLabels = ['월', '화', '수', '목', '금', '토', '일'];

  @override
  void initState() {
    super.initState();
    _subscribeToWebSocket();
    _loadTables(widget.companyId); // 여기서 실행 시 widgetbinding필요 x
    _loadBidDays();
    _loadRole();
    _loadAllTabPreference();
  }

  Future<void> _loadAllTabPreference() async {
    final value = await AllTabPreference.isOn(widget.userId);
    if (!mounted) return;
    setState(() => _showAllTab = value);
  }

  Future<void> _loadRole() async {
    try {
      final user = await UserApi().getUser(widget.userId);
      if (!mounted) return;
      setState(() => _isManager = user.role == 'owner' || user.role == 'admin');
    } catch (e) {
      print('권한 불러오기 실패: $e');
    }
  }

  Future<void> _loadTables(
    String companyId, {
    bool showErrorState = true,
  }) async {
    try {
      final tables = await TableApi().getTables(companyId);
      if (!mounted) return;
      setState(() {
        _tables = tables;
        isLoading = false;
        _hasLoadError = false;
      });
    } catch (e) {
      print("getTable 실패: $e");
      if (!mounted) return;
      if (showErrorState) {
        setState(() {
          isLoading = false;
          _hasLoadError = true;
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('테이블을 불러오는 데 실패했습니다.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _loadBidDays() async {
    try {
      final company = await CompanyApi().getCompany(widget.companyId);
      if (!mounted) return;
      setState(() {
        _bidWeekdays = company.bidDays.toSet();
        _sectionOrder = company.sections
            .map((section) => section.trim())
            .toList();
        _autoAllow = company.autoAllow;
        _autoShift = company.autoShift;
        _isBidEnd = company.isBidEnd;
        _isDeposit = company.isDeposit;
        _depositRatio = company.depositRatio;
        _bidDaysLoaded = true;
      });
    } catch (e) {
      print('예약 운영 요일 불러오기 실패: $e');
    }
  }

  void _subscribeToWebSocket() {
    final service = WebsocketService.instance;
    _webSocketEventSubscription = service.events.listen(
      (event) {
        if (!mounted) return;
        try {
          if (event.type == 'table_updated') {
            final updatedTable = TableModel.fromJson(event.payload);
            setState(() {
              final index = _tables.indexWhere(
                (table) => table.id == updatedTable.id,
              );
              if (index != -1) {
                _tables[index] = updatedTable;
              }
            });
            _loadTables(widget.companyId, showErrorState: false);
          }
        } catch (e) {
          print('예약 실시간 업데이트 처리 실패: $e');
        }
      },
      onError: (error) {
        print('웹소켓 이벤트 처리 실패: $error');
      },
    );
    service.connect(widget.companyId, role: WebSocketRole.staff);
  }

  Future<void> allowAllBids() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: const Text(
          '모든 테이블의 최상위 예약을 수락하시겠습니까?',
          style: TextStyle(fontSize: 16),
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('아니오'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('예'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    showDialog<void>(
      context: context,
      builder: (_) => const Center(child: CupertinoActivityIndicator()),
      barrierDismissible: false,
    );

    try {
      await ReservationApi().allowAllBids(widget.companyId);
      if (!mounted) return;
      navigator.pop();
    } catch (e) {
      if (!mounted) return;
      print('>>>>>>>>>>>>>> 전체 수락 실패: $e');
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text('전체 수락 실패: $e')));
    }
  }

  Future<void> _showCupertinoTimerPicker(BuildContext context) async {
    // 날짜 없이 시각만 고른다(매일 같은 시각에 마감). 초기값은 지금 + 1시간(정각 분).
    final initialThreshold = DateTime.now().add(const Duration(hours: 1));
    final initialDateTime = DateTime(
      initialThreshold.year,
      initialThreshold.month,
      initialThreshold.day,
      initialThreshold.hour,
      initialThreshold.minute,
    );
    DateTime selectedDateTime = initialDateTime;
    // 요일을 못 불러온 상태로 저장하면 기본값으로 덮어쓰므로, 불러온 뒤에만 요일을 보여준다.
    if (!_bidDaysLoaded) await _loadBidDays();
    if (!mounted) return;
    final canEditBidDays =
        widget.userRole == 'owner' || widget.userRole == 'admin';
    final showWeekdays = _bidDaysLoaded && canEditBidDays;
    // 두 번째 탭(예약금 및 수락 방식)은 owner/admin에게만.
    final showDepositTab = showWeekdays && _isManager;
    final selectedWeekdays = {..._bidWeekdays};
    var savingAutoSetting = false;
    String? autoSettingError;
    // 확인: (time: 마감 시각). 입찰 마감을 쓰지 않으면 time은 null(마감 시각은 보내지 않음). 취소: null.
    final confirmed = await showCupertinoModalPopup<({DateTime? time})>(
      context: context,
      builder: (BuildContext context) {
        final primary = Theme.of(context).colorScheme.primary;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            // 스위치는 바로 저장한다. 저장 중에는 모든 스위치를 잠근다.
            Future<void> saveToggle(Future<String?> Function() save) async {
              setSheetState(() {
                savingAutoSetting = true;
                autoSettingError = null;
              });
              final error = await save();
              if (!context.mounted) return;
              setSheetState(() {
                savingAutoSetting = false;
                autoSettingError = error;
              });
            }

            // 탭 1: 예약 요일 및 시간 설정 (운영 요일 → 항상 예약받기 → 마감 시간)
            final scheduleTab = SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showWeekdays) ...[
                    const Text(
                      '매장 운영 요일',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (var day = 1; day <= 7; day++) ...[
                          if (day > 1) const SizedBox(width: 6),
                          Expanded(
                            child: _weekdayButton(
                              label: _weekdayLabels[day - 1],
                              selected: selectedWeekdays.contains(day),
                              primary: primary,
                              onTap: () => setSheetState(() {
                                if (!selectedWeekdays.remove(day)) {
                                  selectedWeekdays.add(day);
                                }
                              }),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  // '항상 예약받기' = is_bid_end의 반대. 켜면 is_bid_end=false(마감 없음).
                  // owner/admin만 조작. 다른 직원에게는 상태만 보인다.
                  _autoSettingTile(
                    title: '항상 예약받기',
                    description: '마감 시간 없이 언제든 예약을 받습니다.',
                    value: !_isBidEnd,
                    saving: savingAutoSetting || !_isManager,
                    onChanged: (alwaysOpen) =>
                        saveToggle(() => _saveIsBidEnd(!alwaysOpen)),
                  ),
                  // 항상 예약받기를 켜면 마감 시간은 보이지 않는다.
                  if (_isBidEnd) ...[
                    const SizedBox(height: 16),
                    const Text(
                      '예약 마감 시간',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(
                      height: _bidEndPickerHeight,
                      child: CupertinoDatePicker(
                        mode: CupertinoDatePickerMode.time,
                        initialDateTime: selectedDateTime,
                        onDateTimeChanged: (DateTime newDateTime) {
                          selectedDateTime = newDateTime;
                        },
                      ),
                    ),
                  ],
                ],
              ),
            );

            // 탭 2: 예약금 및 수락 방식 (자동 노쇼 → 자동 수락 → 예약금 → 비율). owner/admin만.
            final depositTab = SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _autoSettingTile(
                    title: '자동 노쇼 처리',
                    description:
                        '예약이 확정된 손님이 10분이 지나도 입장하지 않으면 자동으로 노쇼 처리하고 같은 테이블의 다음 최고 입찰을 확정합니다.\n예약금이 없는 매장에 추천합니다.',
                    value: _autoShift,
                    saving: savingAutoSetting,
                    onChanged: (value) =>
                        saveToggle(() => _saveAutoSetting(autoShift: value)),
                  ),
                  // 항상 예약받기를 켜면 마감이 없어 자동 수락은 보이지 않는다.
                  if (_isBidEnd)
                    _autoSettingTile(
                      title: '자동 수락',
                      description: '설정된 예약 마감 시간에 테이블별 최고 입찰을 자동으로 확정합니다.',
                      value: _autoAllow,
                      saving: savingAutoSetting,
                      onChanged: (value) =>
                          saveToggle(() => _saveAutoSetting(autoAllow: value)),
                    ),
                  // 꺼도 저장된 비율은 지우지 않는다(스위치 값만 보낸다).
                  _autoSettingTile(
                    title: '예약금 사용',
                    description: '예약 확정 시 SLIP이 10분 이내 입금 안내 알림톡을 발송해드립니다.',
                    value: _isDeposit,
                    saving: savingAutoSetting,
                    onChanged: (value) =>
                        saveToggle(() => _saveDeposit(on: value)),
                  ),
                  // 예약금을 끄면 비율은 보이지 않는다.
                  if (_isDeposit)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text(
                        '예약금 비율',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        _depositRatio == null
                            ? '비율이 설정되지 않았습니다.'
                            : '예약 금액의 $_depositRatio%',
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _depositRatio == null ? '미설정' : '$_depositRatio%',
                          ),
                          const Icon(Icons.chevron_right),
                        ],
                      ),
                      enabled: !savingAutoSetting,
                      onTap: () async {
                        final ratio = await showDepositRatioDialog(
                          context,
                          _depositRatio,
                        );
                        if (ratio == null || ratio.value == _depositRatio) {
                          return;
                        }
                        await saveToggle(() => _saveDeposit(ratio: ratio));
                      },
                    ),
                ],
              ),
            );

            return Container(
              height: MediaQuery.sizeOf(context).height * 0.7,
              child: Material(
                borderRadius: BorderRadius.circular(50),
                color: CupertinoColors.systemBackground.resolveFrom(context),
                child: SafeArea(
                  top: false,
                  child: DefaultTabController(
                    length: showDepositTab ? 2 : 1,
                    child: Column(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(16.0),
                          child: Text(
                            '테이블 예약 설정',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        // 히스토리 조회 기간 시트와 같은 탭. 관리자가 아니면 탭 없이 첫 화면만.
                        if (showDepositTab)
                          const TabBar(
                            dividerColor: Colors.transparent,
                            indicatorSize: TabBarIndicatorSize.tab,
                            // 탭 이름이 길어 좌우 여백을 줄인다(작은 화면에서 잘림 방지).
                            labelPadding: EdgeInsets.symmetric(horizontal: 4),
                            tabs: [
                              Tab(text: '예약 요일 및 시간 설정'),
                              Tab(text: '예약금 및 수락 방식'),
                            ],
                          ),
                        Expanded(
                          child: showDepositTab
                              ? TabBarView(children: [scheduleTab, depositTab])
                              : scheduleTab,
                        ),
                        // 스위치 저장 오류는 어느 탭에서든 보이게 아래에 둔다.
                        if (autoSettingError != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                            child: Text(
                              autoSettingError!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.red,
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Expanded(
                                child: ElevatedButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('취소'),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => Navigator.pop(context, (
                                    time: _isBidEnd ? selectedDateTime : null,
                                  )),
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
          },
        );
      },
    );

    if (confirmed == null) return;
    final confirmedDateTime = confirmed.time;
    if (!context.mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CupertinoActivityIndicator()),
    );
    // 입찰 운영 요일: 바뀐 경우에만 저장. 실패해도 마감 시간 설정은 그대로 진행한다.
    var bidDaysFailed = false;
    var bidDaysSaved = false;
    if (showWeekdays &&
        (selectedWeekdays.length != _bidWeekdays.length ||
            !selectedWeekdays.containsAll(_bidWeekdays))) {
      try {
        final company = await CompanyApi().updateBidDays(
          widget.companyId,
          selectedWeekdays.toList()..sort(),
        );
        if (mounted) {
          setState(() => _bidWeekdays = company.bidDays.toSet());
        }
        bidDaysSaved = true;
      } catch (e) {
        print('예약 운영 요일 저장 실패: $e');
        bidDaysFailed = true;
      }
      if (!mounted) return;
    }

    // 입찰 마감을 쓰지 않으면 마감 시각은 보내지 않는다(저장된 값 유지).
    if (confirmedDateTime == null) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            bidDaysFailed ? '예약 운영 요일 저장에 실패했습니다.' : '예약 설정이 적용되었습니다.',
          ),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // 고른 시각의 가장 가까운 미래 시점(오늘 지났으면 내일)으로 보낸다.
    final now = DateTime.now();
    selectedDateTime = DateTime(
      now.year,
      now.month,
      now.day,
      confirmedDateTime.hour,
      confirmedDateTime.minute,
    );
    if (!selectedDateTime.isAfter(now)) {
      selectedDateTime = selectedDateTime.add(const Duration(days: 1));
    }
    // 타이머 db로 보내기
    try {
      await CompanyApi().setTablesBidEndAt(widget.companyId, selectedDateTime);
      if (!mounted) return;
      Navigator.pop(context);
      await _loadTables(widget.companyId, showErrorState: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            bidDaysFailed
                ? '마감 시간은 저장됐지만 예약 운영 요일 저장에 실패했습니다.'
                : '예약 설정이 적용되었습니다.',
          ),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      Navigator.pop(context);
      if (!mounted) return;
      // 요일 저장은 마감 시간과 별개라 되돌리지 않는다. 무엇이 저장됐는지 그대로 알린다.
      final tableReserved = e.toString().contains("Table already reserved");
      final String? message;
      if (bidDaysSaved) {
        message = tableReserved
            ? '예약 운영 요일은 저장됐지만, 예약 진행 중인 테이블이 있어 마감 시간은 바꾸지 못했습니다.'
            : '예약 운영 요일은 저장됐지만, 마감 시간은 바꾸지 못했습니다.';
      } else if (bidDaysFailed) {
        message = tableReserved
            ? '예약 운영 요일 저장에 실패했고, 예약 진행 중인 테이블이 있어 마감 시간도 바꾸지 못했습니다.'
            : '예약 운영 요일과 마감 시간을 저장하지 못했습니다.';
      } else {
        message = tableReserved
            ? '예약 진행 중인 테이블이 있어 예약 마감 시간 일괄 설정에 실패하였습니다.'
            : null;
      }
      if (message != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  // 시계 높이: 가운데 줄 위아래로 3줄씩 보이는 높이(기존보다 한 줄씩 적게).
  static const double _bidEndPickerHeight = 170;

  // 항상 예약받기 스위치(is_bid_end 저장). 바로 저장하고, 실패하면 이전 값으로 되돌리고 에러 문구를 돌려준다.
  Future<String?> _saveIsBidEnd(bool value) async {
    final previous = _isBidEnd;
    setState(() => _isBidEnd = value);
    try {
      final company = await CompanyApi().updateCompany(
        widget.companyId,
        isBidEnd: value,
      );
      // 구버전 서버는 필드를 무시하므로, 응답 값으로 확인한다.
      if (company.isBidEnd != value) {
        throw Exception('is_bid_end not applied');
      }
      if (!mounted) return null;
      setState(() => _isBidEnd = company.isBidEnd);
      return null;
    } catch (e) {
      print('항상 예약받기(is_bid_end) 설정 저장 실패: $e');
      if (mounted) setState(() => _isBidEnd = previous);
      return e.toString().contains('403')
          ? '관리자만 변경할 수 있습니다.'
          : '설정을 저장하지 못했습니다. 다시 시도해주세요.';
    }
  }

  // 예약금 설정 저장. 바꿀 값만 보낸다(ratio를 주지 않으면 비율은 유지).
  // 실패하면 이전 값으로 되돌리고 에러 문구를 돌려준다.
  Future<String?> _saveDeposit({bool? on, ({int? value})? ratio}) async {
    final previousOn = _isDeposit;
    final previousRatio = _depositRatio;
    setState(() {
      if (on != null) _isDeposit = on;
      if (ratio != null) _depositRatio = ratio.value;
    });
    final result = await saveDepositSettings(
      previousOn: previousOn,
      previousRatio: previousRatio,
      on: on,
      ratio: ratio,
      update: ({isDeposit, depositRatio}) => CompanyApi().updateCompany(
        widget.companyId,
        isDeposit: isDeposit,
        depositRatio: depositRatio,
      ),
    );
    if (mounted) {
      setState(() {
        _isDeposit = result.isDeposit;
        _depositRatio = result.depositRatio;
      });
    }
    final error = result.error;
    if (error == null) return null;
    print('예약금 설정 저장 실패: $error');
    final text = error.toString();
    return text.contains('403')
        ? '관리자만 변경할 수 있습니다.'
        : text.contains('422')
        ? '비율은 0~100 사이 정수로 입력해주세요.'
        : '설정을 저장하지 못했습니다. 다시 시도해주세요.';
  }

  // 토글은 바로 저장한다. 실패하면 이전 값으로 되돌리고 에러 문구를 돌려준다.
  Future<String?> _saveAutoSetting({bool? autoAllow, bool? autoShift}) async {
    final previousAllow = _autoAllow;
    final previousShift = _autoShift;
    setState(() {
      if (autoAllow != null) _autoAllow = autoAllow;
      if (autoShift != null) _autoShift = autoShift;
    });
    try {
      final company = await CompanyApi().updateAutoSettings(
        widget.companyId,
        autoAllow: autoAllow,
        autoShift: autoShift,
      );
      // 구버전 서버는 필드를 무시하고 200을 주므로, 저장된 값으로 확인한다.
      if ((autoAllow != null && company.autoAllow != autoAllow) ||
          (autoShift != null && company.autoShift != autoShift)) {
        throw Exception('auto settings not applied');
      }
      if (!mounted) return null;
      setState(() {
        _autoAllow = company.autoAllow;
        _autoShift = company.autoShift;
      });
      return null;
    } catch (e) {
      print('자동 처리 설정 저장 실패: $e');
      if (mounted) {
        setState(() {
          _autoAllow = previousAllow;
          _autoShift = previousShift;
        });
      }
      return e.toString().contains('403')
          ? '관리자만 변경할 수 있습니다.'
          : '설정을 저장하지 못했습니다. 다시 시도해주세요.';
    }
  }

  Widget _autoSettingTile({
    required String title,
    required String description,
    required bool value,
    required bool saving,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(
        title,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(description, style: const TextStyle(fontSize: 12)),
      value: value,
      onChanged: saving ? null : onChanged,
    );
  }

  Widget _weekdayButton({
    required String label,
    required bool selected,
    required Color primary,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? primary : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: selected ? primary : Colors.grey.shade300),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 40,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : Colors.black,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _webSocketEventSubscription?.cancel();
    super.dispose();
  }

  // 히스토리 화면의 '조회 기간 변경하기' 버튼과 같은 모양
  Widget _buildSettingsBar() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          height: 55,
          child: ElevatedButton(
            onPressed: () {
              // 예약 설정은 owner/admin만. 일반 직원은 열지 않고 안내만 한다.
              final isManager =
                  widget.userRole == 'owner' || widget.userRole == 'admin';
              if (!isManager) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text(
                        '관리자 이상만 접근 가능한 권한입니다.',
                        style: TextStyle(color: Colors.white),
                      ),
                      backgroundColor: Colors.black,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                return;
              }
              _showCupertinoTimerPicker(context);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 0,
            ),
            child: const Text(
              '예약 설정하기',
              style: TextStyle(
                fontSize: 16,
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGrid(
    List<TableModel> tables, {
    List<String> sectionOrder = const [],
  }) {
    return ReservationGridView(
      companyId: widget.companyId,
      tables: tables,
      userId: widget.userId,
      isEditingMode: _isEditingMode,
      isBidEnd: _isBidEnd,
      sectionOrder: sectionOrder,
      onTableChanged: (updatedTable) {
        final index = _tables.indexWhere(
          (table) => table.id == updatedTable.id,
        );
        if (index != -1) {
          setState(() {
            _tables[index] = updatedTable;
          });
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return Scaffold(body: const Center(child: CupertinoActivityIndicator()));
    }
    if (_hasLoadError) {
      return Scaffold(
        appBar: AppBar(title: const Text('예약 관리')),
        body: Center(
          child: ElevatedButton(
            onPressed: () {
              setState(() {
                isLoading = true;
                _hasLoadError = false;
              });
              _loadTables(widget.companyId);
            },
            child: const Text('다시 시도'),
          ),
        ),
      );
    }

    // 홈 화면과 같은 섹션 순서.
    final sections = orderTableSections(
      _sectionOrder,
      _tables.map((table) => table.section),
    );

    // 전체 탭은 맨 앞(0번). 섹션이 있는 테이블만, 섹션 순서 → 이름순.
    final labels = [if (_showAllTab) allTabLabel, ...sections];

    return DefaultTabController(
      key: ValueKey('${_showAllTab}-${sections.length}'),
      length: labels.length,
      child: Scaffold(
        appBar: AppBar(
          centerTitle: true,
          title: !_isEditingMode ? const Text('예약 관리') : const Text('예약 설정 변경'),
          actions: [
            if (!_isEditingMode)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 0.0),
                child: IconButton(
                  onPressed: () => allowAllBids(),
                  icon: const Icon(Icons.check),
                ),
              ),
            Padding(
              padding: EdgeInsets.only(top: 8, bottom: 8, right: 8, left: 2),
              child: !_isEditingMode
                  ? IconButton(
                      onPressed: () => setState(() {
                        _isEditingMode = !_isEditingMode;
                      }),
                      icon: Icon(Icons.settings),
                    )
                  : GestureDetector(
                      onTap: () => setState(() {
                        _isEditingMode = !_isEditingMode;
                      }),
                      child: Padding(
                        padding: const EdgeInsets.only(
                          right: 8.0,
                          left: 4.0,
                          top: 8.0,
                          bottom: 8.0,
                        ),
                        child: Text(
                          '완료',
                          style: TextStyle(
                            fontSize: 16,
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
          bottom: sections.isEmpty
              ? null
              : PreferredSize(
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
                              children: List.generate(labels.length, (index) {
                                return Padding(
                                  padding: const EdgeInsets.only(right: 8.0),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(minWidth: 56),
                                    child: SectionChip(
                                      region: labels[index],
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
        // 설정 모드에서만: 예약 전반 설정(마감 시간·운영 요일·자동 처리) 팝업을 여는 하단 버튼
        bottomNavigationBar: _isEditingMode ? _buildSettingsBar() : null,
        body: sections.isEmpty
            ? const Center(child: Text('섹션이 없습니다.'))
            : TabBarView(
                children: [
                  if (_showAllTab)
                    _buildGrid(
                      _tables
                          .where((table) => sections.contains(table.section))
                          .toList(),
                      sectionOrder: sections,
                    ),
                  ...sections.map(
                    (section) => _buildGrid(
                      _tables
                          .where((table) => table.section == section)
                          .toList(),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
