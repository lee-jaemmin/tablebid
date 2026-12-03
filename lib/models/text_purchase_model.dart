class TextPurchaseModel {
  final int id;
  final String? tableId;
  final int? historyId;
  final String description;
  final int price;
  final String? createdById;
  final String? createdByName;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  TextPurchaseModel({
    required this.id,
    this.tableId,
    this.historyId,
    required this.description,
    required this.price,
    this.createdById,
    this.createdByName,
    this.createdAt,
    this.updatedAt,
  });

  factory TextPurchaseModel.fromJson(Map<String, dynamic> json) {
    return TextPurchaseModel(
      id: json['id'],
      tableId: json['table_id'],
      historyId: json['history_id'],
      description: json['description'] ?? '',
      price: json['price'] ?? 0,
      createdById: json['created_by_id'],
      createdByName: json['created_by_name'],
      createdAt: json['created_at'] == null
          ? null
          : DateTime.parse(json['created_at']),
      updatedAt: json['updated_at'] == null
          ? null
          : DateTime.parse(json['updated_at']),
    );
  }
}
