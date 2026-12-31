/// 车辆基础信息。字段全部来自上游只读接口或示例数据。
class Vehicle {
  const Vehicle({
    required this.vin,
    this.modelName,
    this.seriesName,
    this.plateNumber,
    this.relation,
    this.source = 'zone',
    this.raw = const <String, dynamic>{},
  });

  final String vin;
  final String? modelName;
  final String? seriesName;
  final String? plateNumber;

  /// 1 = 车主，2 = 授权用户；未知时为 null，不猜测。
  final String? relation;

  /// zone / legacy
  final String source;
  final Map<String, dynamic> raw;

  String get displayName {
    final m = modelName?.trim();
    if (m != null && m.isNotEmpty) return m;
    final s = seriesName?.trim();
    if (s != null && s.isNotEmpty) return s;
    return 'MG 车辆';
  }

  String get relationLabel {
    switch (relation) {
      case '1':
        return '车主';
      case '2':
        return '授权车辆';
      default:
        return '已绑定';
    }
  }

  /// 仅用于弱区分多车的短标识，不改变 VIN。
  String get shortVin => vin.length <= 6 ? vin : '…${vin.substring(vin.length - 6)}';

  factory Vehicle.fromZone(Map<String, dynamic> json) {
    return Vehicle(
      vin: _firstString(json, const ['vin', 'VIN', 'vinCode']) ?? '',
      modelName: _firstString(json, const [
        'modelName',
        'model_name',
        'vehicleModelName',
        'vehicle_model_name',
        'model',
        'vehicleModel',
        'materialName',
        'carModel',
      ]),
      seriesName: _firstString(json, const [
        'seriesName',
        'series_name',
        'vehicleSeriesName',
        'vehicle_series_name',
        'series',
      ]),
      plateNumber: _firstString(json, const [
        'plateNumber',
        'plate_number',
        'vehicleNo',
        'vehicle_no',
        'licensePlate',
        'license_plate',
      ]),
      relation: _firstString(json, const [
        'relation',
        'vehicleRelation',
        'vehicle_relation',
        'relationType',
      ]),
      source: 'zone',
      raw: json,
    );
  }

  factory Vehicle.fromLegacy(Map<String, dynamic> json) {
    return Vehicle(
      vin: _firstString(json, const ['vin', 'VIN']) ?? '',
      modelName: _firstString(json, const [
        'modelName',
        'model_name',
        'vehicleModel',
        'vehicle_model',
        'name',
      ]),
      seriesName: _firstString(json, const [
        'seriesName',
        'series_name',
        'vehicleSeriesName',
      ]),
      plateNumber: _firstString(json, const [
        'plateNumber',
        'plate_number',
        'vehicleNo',
        'vehicle_no',
        'licensePlate',
      ]),
      relation: _firstString(json, const ['relation', 'relationType']),
      source: 'legacy',
      raw: json,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vin': vin,
        'modelName': modelName,
        'seriesName': seriesName,
        'plateNumber': plateNumber,
        'relation': relation,
        'source': source,
        'raw': raw,
      };

  factory Vehicle.fromJson(Map<String, dynamic> json) => Vehicle(
        vin: _firstString(json, const ['vin']) ?? '',
        modelName: _firstString(json, const ['modelName']),
        seriesName: _firstString(json, const ['seriesName']),
        plateNumber: _firstString(json, const ['plateNumber']),
        relation: _firstString(json, const ['relation']),
        source: _firstString(json, const ['source']) ?? 'zone',
        raw: _map(json['raw']),
      );

  Vehicle copyWith({
    String? vin,
    String? modelName,
    String? seriesName,
    String? plateNumber,
    String? relation,
    String? source,
    Map<String, dynamic>? raw,
  }) =>
      Vehicle(
        vin: vin ?? this.vin,
        modelName: modelName ?? this.modelName,
        seriesName: seriesName ?? this.seriesName,
        plateNumber: plateNumber ?? this.plateNumber,
        relation: relation ?? this.relation,
        source: source ?? this.source,
        raw: raw ?? this.raw,
      );

  @override
  bool operator ==(Object other) => other is Vehicle && other.vin == vin;

  @override
  int get hashCode => vin.hashCode;
}

String? _firstString(Map<String, dynamic> json, List<String> keys) {
  for (final key in keys) {
    final value = json[key];
    if (value == null) continue;
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is num) return value.toString();
  }
  return null;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((k, v) => MapEntry(k.toString(), v));
  return const <String, dynamic>{};
}
