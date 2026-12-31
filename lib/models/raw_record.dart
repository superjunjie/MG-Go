/// 本地原始记录（仅存于应用私有数据库，不包含任何凭据）。
class RawRecord {
  const RawRecord({
    this.id,
    required this.source,
    required this.bizKey,
    this.vin,
    required this.payload,
    required this.fetchedAt,
  });

  final int? id;

  /// 例：vehicles / status / energy.config / energy.summary / energy.trend …
  final String source;

  /// 幂等键：同一来源同一业务键 UPSERT。
  final String bizKey;

  final String? vin;

  /// 原始响应的 JSON 字符串（可能含 VIN 等，界面默认脱敏展示）。
  final String payload;

  final DateTime fetchedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'source': source,
        'bizKey': bizKey,
        'vin': vin,
        'payload': payload,
        'fetchedAt': fetchedAt.toIso8601String(),
      };

  factory RawRecord.fromJson(Map<String, dynamic> json) => RawRecord(
        id: json['id'] is int ? json['id'] as int : null,
        source: json['source']?.toString() ?? '',
        bizKey: json['bizKey']?.toString() ?? '',
        vin: json['vin'] is String ? json['vin'] as String : null,
        payload: json['payload']?.toString() ?? '{}',
        fetchedAt: DateTime.tryParse(json['fetchedAt']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );

  RawRecord copyWith({int? id}) => RawRecord(
        id: id ?? this.id,
        source: source,
        bizKey: bizKey,
        vin: vin,
        payload: payload,
        fetchedAt: fetchedAt,
      );
}
