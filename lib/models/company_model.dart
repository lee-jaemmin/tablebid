class CompanyModel {
  final String id;
  final String name;
  final String inviteCode;
  final String region;
  final String address;
  final List<String> sections;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? floorImagePath;
  final String? instaUrl;
  // 입찰 운영 요일(1=월 … 7=일, DateTime.weekday와 같음). 빈 리스트면 매일 정가제.
  final List<int> bidDays;
  // 입찰 마감 시각에 테이블별 최고 입찰 자동 확정(전체 수락과 같은 동작).
  final bool autoAllow;
  // 확정 손님이 예약 시간 10분 지나도 미입장이면 자동 노쇼 처리 후 다음 입찰 자동 확정.
  final bool autoShift;
  // 입찰 마감 사용 여부. false면 bid_end_at을 무시한다(마감 없이 예약 가능, 자동 수락도 작동 안 함).
  // false여도 서버는 bid_end_at·auto_allow 값을 그대로 내려준다.
  final bool isBidEnd;
  // 매직패스 사용 여부 / 수량(null = 미설정). 꺼도 수량은 서버에 그대로 남는다.
  final bool magicPassOn;
  final int? magicPassQuantity;
  // 예약금 사용 여부 / 비율(0~100 %, null = 미설정). 꺼도 비율은 서버에 그대로 남는다.
  // true면 예약 확정 알림톡에 "10분 이내 입금" 기한이 담긴다.
  final bool isDeposit;
  final int? depositRatio;

  CompanyModel({
    required this.id,
    required this.name,
    required this.inviteCode,
    required this.region,
    required this.address,
    required this.sections,
    required this.createdAt,
    required this.updatedAt,
    this.floorImagePath,
    this.instaUrl,
    this.bidDays = defaultBidDays,
    this.autoAllow = false,
    this.autoShift = false,
    this.isBidEnd = true,
    this.magicPassOn = false,
    this.magicPassQuantity,
    this.isDeposit = false,
    this.depositRatio,
  });

  static const List<int> defaultBidDays = [1, 2, 3, 4, 5, 6, 7];

  factory CompanyModel.fromJson(Map<String, dynamic> json) {
    return CompanyModel(
      id: json['id'],
      name: json['name'],
      inviteCode: json['invite_code'],
      region: json['region'],
      address: json['address'],
      sections: List<String>.from(
        json['sections'] ?? [],
      ), // FastApi에서 Dart로 처음 넘어오면 List<dynamic>으로 넘어옴.
      createdAt: DateTime.parse(json['created_at']),
      updatedAt: DateTime.parse(json['updated_at']),
      floorImagePath: json['floor_image_path'],
      instaUrl: json['insta'],
      bidDays: json['bid_days'] == null
          ? defaultBidDays
          : List<int>.from(json['bid_days']),
      // 구버전 서버는 필드가 없으므로 false로 본다.
      autoAllow: json['auto_allow'] == true,
      autoShift: json['auto_shift'] == true,
      // 서버 배포 전(필드 없음)이나 null이면 기존 동작(마감 사용)으로 본다.
      isBidEnd: json['is_bid_end'] != false,
      // 구버전 서버(필드 없음)나 null이면 꺼짐 / 미설정.
      magicPassOn: json['magic_pass_on'] == true,
      magicPassQuantity: (json['magic_pass_quantity'] as num?)?.toInt(),
      // 구버전 서버(필드 없음)나 null이면 꺼짐 / 미설정.
      isDeposit: json['is_deposit'] == true,
      depositRatio: (json['deposit_ratio'] as num?)?.toInt(),
    );
  }
}
