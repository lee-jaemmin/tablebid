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
    );
  }
}
