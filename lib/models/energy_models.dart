// 能耗 / 驾驶行为 / 充电行为领域模型。
//
// 真实接口字段以桌面 README 的记录为准，常见字段：
//   energyType="0"（AP4EM 纯电）、isAiSmartDriving、dataSource、ecPer100kmAvg、
//   sumElc、chargeDay、chargeMonth、chargeDuring（小时）、commSpeed、rapAccelsCnt、
//   dayInfo[].pt（YYYYMMDD，无序）、dmh*/oil*（混动分支）。
// 由于并非所有字段名都已确认，模型留出可空字段，normalizer 做多候选键解析，
// 不把缺失值或 0 当作真实数据。

class EnergyConfig {
  const EnergyConfig({
    this.energyType,
    this.energyTypeLabel,
    this.isAiSmartDriving = false,
    this.dataSource,
    this.hasData = false,
    this.raw = const <String, dynamic>{},
  });

  /// 上游 energyType，例："0"。
  final String? energyType;

  /// 由 energyType 推导的显示名，例："AP4EM · 纯电"；未知时为 null。
  final String? energyTypeLabel;

  final bool isAiSmartDriving;
  final String? dataSource;
  final bool hasData;
  final Map<String, dynamic> raw;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'energyType': energyType,
        'energyTypeLabel': energyTypeLabel,
        'isAiSmartDriving': isAiSmartDriving,
        'dataSource': dataSource,
        'hasData': hasData,
        'raw': raw,
      };

  factory EnergyConfig.fromJson(Map<String, dynamic> json) => EnergyConfig(
        energyType: _str(json['energyType']),
        energyTypeLabel: _str(json['energyTypeLabel']),
        isAiSmartDriving: json['isAiSmartDriving'] == true,
        dataSource: _str(json['dataSource']),
        hasData: json['hasData'] == true,
        raw: _map(json['raw']),
      );
}

class EnergyAccumulate {
  const EnergyAccumulate({
    this.totalDistanceKm,
    this.totalEnergyKwh,
    this.totalChargeKwh,
    this.avgConsumptionKwhPer100Km,
    this.updatedAt,
    this.hasData = false,
    this.raw = const <String, dynamic>{},
  });

  final double? totalDistanceKm;
  final double? totalEnergyKwh;
  final double? totalChargeKwh;
  final double? avgConsumptionKwhPer100Km;
  final DateTime? updatedAt;
  final bool hasData;
  final Map<String, dynamic> raw;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'totalDistanceKm': totalDistanceKm,
        'totalEnergyKwh': totalEnergyKwh,
        'totalChargeKwh': totalChargeKwh,
        'avgConsumptionKwhPer100Km': avgConsumptionKwhPer100Km,
        'updatedAt': updatedAt?.toIso8601String(),
        'hasData': hasData,
        'raw': raw,
      };

  factory EnergyAccumulate.fromJson(Map<String, dynamic> json) =>
      EnergyAccumulate(
        totalDistanceKm: _dbl(json['totalDistanceKm']),
        totalEnergyKwh: _dbl(json['totalEnergyKwh']),
        totalChargeKwh: _dbl(json['totalChargeKwh']),
        avgConsumptionKwhPer100Km: _dbl(json['avgConsumptionKwhPer100Km']),
        updatedAt: _date(json['updatedAt']),
        hasData: json['hasData'] == true,
        raw: _map(json['raw']),
      );
}

class EnergySummary {
  const EnergySummary({
    required this.month,
    this.distanceKm,
    this.energyKwh,
    this.chargeKwh,
    this.avgConsumptionKwhPer100Km,
    this.avgSpeedKmh,
    this.maxSpeedKmh,
    this.rapidAccelCount,
    this.rapidDecelCount,
    this.rapidTurnCount,
    this.activeDays,
    this.chargeDurationHours,
    this.chargeCount,
    this.aiDrivingKm,
    this.drivingDurationMinutes,
    this.oilLiters,
    this.raw = const <String, dynamic>{},
  });

  /// YYYY-MM
  final String month;
  final double? distanceKm;
  final double? energyKwh;

  /// 充电量 kWh（上游 chargeMonth / chargeDay 等）。
  final double? chargeKwh;
  final double? avgConsumptionKwhPer100Km;
  final double? avgSpeedKmh;
  final double? maxSpeedKmh;
  final int? rapidAccelCount;
  final int? rapidDecelCount;
  final int? rapidTurnCount;
  final int? activeDays;
  final double? chargeDurationHours;
  final int? chargeCount;
  final double? aiDrivingKm;
  final double? drivingDurationMinutes;

  /// 混动车型的燃油消耗（L），纯电不显示。
  final double? oilLiters;
  final Map<String, dynamic> raw;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'month': month,
        'distanceKm': distanceKm,
        'energyKwh': energyKwh,
        'chargeKwh': chargeKwh,
        'avgConsumptionKwhPer100Km': avgConsumptionKwhPer100Km,
        'avgSpeedKmh': avgSpeedKmh,
        'maxSpeedKmh': maxSpeedKmh,
        'rapidAccelCount': rapidAccelCount,
        'rapidDecelCount': rapidDecelCount,
        'rapidTurnCount': rapidTurnCount,
        'activeDays': activeDays,
        'chargeDurationHours': chargeDurationHours,
        'chargeCount': chargeCount,
        'aiDrivingKm': aiDrivingKm,
        'drivingDurationMinutes': drivingDurationMinutes,
        'oilLiters': oilLiters,
        'raw': raw,
      };

  EnergySummary copyWith({
    String? month,
    double? distanceKm,
    double? energyKwh,
    double? chargeKwh,
    double? avgConsumptionKwhPer100Km,
    double? avgSpeedKmh,
    double? maxSpeedKmh,
    int? rapidAccelCount,
    int? rapidDecelCount,
    int? rapidTurnCount,
    int? activeDays,
    double? chargeDurationHours,
    int? chargeCount,
    double? aiDrivingKm,
    double? drivingDurationMinutes,
    double? oilLiters,
    Map<String, dynamic>? raw,
  }) =>
      EnergySummary(
        month: month ?? this.month,
        distanceKm: distanceKm ?? this.distanceKm,
        energyKwh: energyKwh ?? this.energyKwh,
        chargeKwh: chargeKwh ?? this.chargeKwh,
        avgConsumptionKwhPer100Km:
            avgConsumptionKwhPer100Km ?? this.avgConsumptionKwhPer100Km,
        avgSpeedKmh: avgSpeedKmh ?? this.avgSpeedKmh,
        maxSpeedKmh: maxSpeedKmh ?? this.maxSpeedKmh,
        rapidAccelCount: rapidAccelCount ?? this.rapidAccelCount,
        rapidDecelCount: rapidDecelCount ?? this.rapidDecelCount,
        rapidTurnCount: rapidTurnCount ?? this.rapidTurnCount,
        activeDays: activeDays ?? this.activeDays,
        chargeDurationHours: chargeDurationHours ?? this.chargeDurationHours,
        chargeCount: chargeCount ?? this.chargeCount,
        aiDrivingKm: aiDrivingKm ?? this.aiDrivingKm,
        drivingDurationMinutes:
            drivingDurationMinutes ?? this.drivingDurationMinutes,
        oilLiters: oilLiters ?? this.oilLiters,
        raw: raw ?? this.raw,
      );

  factory EnergySummary.fromJson(Map<String, dynamic> json) => EnergySummary(
        month: _str(json['month']) ?? '',
        distanceKm: _dbl(json['distanceKm']),
        energyKwh: _dbl(json['energyKwh']),
        chargeKwh: _dbl(json['chargeKwh']),
        avgConsumptionKwhPer100Km: _dbl(json['avgConsumptionKwhPer100Km']),
        avgSpeedKmh: _dbl(json['avgSpeedKmh']),
        maxSpeedKmh: _dbl(json['maxSpeedKmh']),
        rapidAccelCount: _int(json['rapidAccelCount']),
        rapidDecelCount: _int(json['rapidDecelCount']),
        rapidTurnCount: _int(json['rapidTurnCount']),
        activeDays: _int(json['activeDays']),
        chargeDurationHours: _dbl(json['chargeDurationHours']),
        chargeCount: _int(json['chargeCount']),
        aiDrivingKm: _dbl(json['aiDrivingKm']),
        drivingDurationMinutes: _dbl(json['drivingDurationMinutes']),
        oilLiters: _dbl(json['oilLiters']),
        raw: _map(json['raw']),
      );
}

class EnergyDay {
  const EnergyDay({
    required this.date,
    this.distanceKm,
    this.energyKwh,
    this.chargeKwh,
    this.avgConsumptionKwhPer100Km,
    this.avgSpeedKmh,
    this.chargeDurationHours,
    this.rapidAccelCount,
    this.rapidDecelCount,
    this.aiDrivingKm,
    this.raw = const <String, dynamic>{},
  });

  final DateTime date;
  final double? distanceKm;
  final double? energyKwh;
  final double? chargeKwh;
  final double? avgConsumptionKwhPer100Km;
  final double? avgSpeedKmh;
  final double? chargeDurationHours;
  final int? rapidAccelCount;
  final int? rapidDecelCount;
  final double? aiDrivingKm;
  final Map<String, dynamic> raw;

  bool get hasData => distanceKm != null || energyKwh != null || chargeKwh != null;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'date': _dateKey(date),
        'distanceKm': distanceKm,
        'energyKwh': energyKwh,
        'chargeKwh': chargeKwh,
        'avgConsumptionKwhPer100Km': avgConsumptionKwhPer100Km,
        'avgSpeedKmh': avgSpeedKmh,
        'chargeDurationHours': chargeDurationHours,
        'rapidAccelCount': rapidAccelCount,
        'rapidDecelCount': rapidDecelCount,
        'aiDrivingKm': aiDrivingKm,
        'raw': raw,
      };

  factory EnergyDay.fromJson(Map<String, dynamic> json) => EnergyDay(
        date: parseDayKey(_str(json['date']) ?? '') ?? DateTime(1970),
        distanceKm: _dbl(json['distanceKm']),
        energyKwh: _dbl(json['energyKwh']),
        chargeKwh: _dbl(json['chargeKwh']),
        avgConsumptionKwhPer100Km: _dbl(json['avgConsumptionKwhPer100Km']),
        avgSpeedKmh: _dbl(json['avgSpeedKmh']),
        chargeDurationHours: _dbl(json['chargeDurationHours']),
        rapidAccelCount: _int(json['rapidAccelCount']),
        rapidDecelCount: _int(json['rapidDecelCount']),
        aiDrivingKm: _dbl(json['aiDrivingKm']),
        raw: _map(json['raw']),
      );
}

class EnergyTrend {
  const EnergyTrend({this.days = const <EnergyDay>[]});

  /// 已按日期升序排列。
  final List<EnergyDay> days;

  bool get isEmpty => days.isEmpty;

  EnergyTrend copyWithDays(List<EnergyDay> sortedDays) =>
      EnergyTrend(days: sortedDays);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'days': days.map((d) => d.toJson()).toList(growable: false),
      };

  factory EnergyTrend.fromJson(Map<String, dynamic> json) => EnergyTrend(
        days: (json['days'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => EnergyDay.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class EnergySegment {
  const EnergySegment({
    required this.label,
    required this.value,
    this.unit = 'kWh',
    this.colorIndex = 0,
  });

  final String label;
  final double value;
  final String unit;
  final int colorIndex;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'label': label,
        'value': value,
        'unit': unit,
        'colorIndex': colorIndex,
      };

  factory EnergySegment.fromJson(Map<String, dynamic> json) => EnergySegment(
        label: _str(json['label']) ?? '',
        value: _dbl(json['value']) ?? 0,
        unit: _str(json['unit']) ?? 'kWh',
        colorIndex: _int(json['colorIndex']) ?? 0,
      );
}

/// 分项能耗。真实接口若没有分项字段，segments 为空、hasData=false，
/// 界面显示「接口未提供分项数据」，绝不凭空拆分。
class EnergyBreakdown {
  const EnergyBreakdown({
    this.segments = const <EnergySegment>[],
    this.hasData = false,
    this.estimated = false,
  });

  final List<EnergySegment> segments;
  final bool hasData;

  /// 是否由汇总字段推导（而不是接口直接给出）。
  final bool estimated;

  double get totalKwh => segments.fold<double>(0, (a, b) => a + b.value);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'segments': segments.map((s) => s.toJson()).toList(growable: false),
        'hasData': hasData,
        'estimated': estimated,
      };

  factory EnergyBreakdown.fromJson(Map<String, dynamic> json) =>
      EnergyBreakdown(
        segments: (json['segments'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => EnergySegment.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        hasData: json['hasData'] == true,
        estimated: json['estimated'] == true,
      );
}

class DrivingBehavior {
  const DrivingBehavior({
    required this.month,
    this.distanceKm,
    this.avgSpeedKmh,
    this.maxSpeedKmh,
    this.rapidAccelCount,
    this.rapidDecelCount,
    this.rapidTurnCount,
    this.overspeedCount,
    this.aiDrivingKm,
    this.aiDrivingRatio,
    this.drivingDurationMinutes,
    this.energyKwh,
    this.raw = const <String, dynamic>{},
  });

  final String month;
  final double? distanceKm;
  final double? avgSpeedKmh;
  final double? maxSpeedKmh;
  final int? rapidAccelCount;
  final int? rapidDecelCount;
  final int? rapidTurnCount;
  final int? overspeedCount;
  final double? aiDrivingKm;

  /// 0..1。由里程推导或上游直接给出。
  final double? aiDrivingRatio;
  final double? drivingDurationMinutes;
  final double? energyKwh;
  final Map<String, dynamic> raw;

  /// 每百公里急加速次数。无里程时不计算。
  double? get rapidAccelPer100Km {
    final d = distanceKm;
    final c = rapidAccelCount;
    if (d == null || d <= 0 || c == null) return null;
    return c * 100 / d;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'month': month,
        'distanceKm': distanceKm,
        'avgSpeedKmh': avgSpeedKmh,
        'maxSpeedKmh': maxSpeedKmh,
        'rapidAccelCount': rapidAccelCount,
        'rapidDecelCount': rapidDecelCount,
        'rapidTurnCount': rapidTurnCount,
        'overspeedCount': overspeedCount,
        'aiDrivingKm': aiDrivingKm,
        'aiDrivingRatio': aiDrivingRatio,
        'drivingDurationMinutes': drivingDurationMinutes,
        'energyKwh': energyKwh,
        'raw': raw,
      };

  factory DrivingBehavior.fromJson(Map<String, dynamic> json) =>
      DrivingBehavior(
        month: _str(json['month']) ?? '',
        distanceKm: _dbl(json['distanceKm']),
        avgSpeedKmh: _dbl(json['avgSpeedKmh']),
        maxSpeedKmh: _dbl(json['maxSpeedKmh']),
        rapidAccelCount: _int(json['rapidAccelCount']),
        rapidDecelCount: _int(json['rapidDecelCount']),
        rapidTurnCount: _int(json['rapidTurnCount']),
        overspeedCount: _int(json['overspeedCount']),
        aiDrivingKm: _dbl(json['aiDrivingKm']),
        aiDrivingRatio: _dbl(json['aiDrivingRatio']),
        drivingDurationMinutes: _dbl(json['drivingDurationMinutes']),
        energyKwh: _dbl(json['energyKwh']),
        raw: _map(json['raw']),
      );
}

class ChargingBehavior {
  const ChargingBehavior({
    required this.month,
    this.chargeCount,
    this.chargedKwh,
    this.chargeDurationHours,
    this.fastCount,
    this.slowCount,
    this.chargeDays,
    this.avgPowerKw,
    this.maxPowerKw,
    this.raw = const <String, dynamic>{},
  });

  final String month;
  final int? chargeCount;
  final double? chargedKwh;
  final double? chargeDurationHours;
  final int? fastCount;
  final int? slowCount;
  final int? chargeDays;
  final double? avgPowerKw;
  final double? maxPowerKw;
  final Map<String, dynamic> raw;

  /// 平均充电功率（kW）= 充电量 / 时长；仅当两者都有且时长 > 0 时给出。
  double? get derivedAvgPowerKw {
    final kwh = chargedKwh;
    final h = chargeDurationHours;
    if (kwh == null || h == null || h <= 0) return null;
    return kwh / h;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'month': month,
        'chargeCount': chargeCount,
        'chargedKwh': chargedKwh,
        'chargeDurationHours': chargeDurationHours,
        'fastCount': fastCount,
        'slowCount': slowCount,
        'chargeDays': chargeDays,
        'avgPowerKw': avgPowerKw,
        'maxPowerKw': maxPowerKw,
        'raw': raw,
      };

  factory ChargingBehavior.fromJson(Map<String, dynamic> json) =>
      ChargingBehavior(
        month: _str(json['month']) ?? '',
        chargeCount: _int(json['chargeCount']),
        chargedKwh: _dbl(json['chargedKwh']),
        chargeDurationHours: _dbl(json['chargeDurationHours']),
        fastCount: _int(json['fastCount']),
        slowCount: _int(json['slowCount']),
        chargeDays: _int(json['chargeDays']),
        avgPowerKw: _dbl(json['avgPowerKw']),
        maxPowerKw: _dbl(json['maxPowerKw']),
        raw: _map(json['raw']),
      );
}

class EnergyMonthBundle {
  const EnergyMonthBundle({
    required this.vin,
    required this.month,
    required this.config,
    required this.accumulate,
    this.summary,
    this.trend = const EnergyTrend(),
    this.breakdown = const EnergyBreakdown(),
    this.driving,
    this.charging,
    this.rawResponses = const <String, Map<String, dynamic>>{},
    required this.fetchedAt,
    this.partial = false,
    this.warnings = const <String>[],
  });

  final String vin;
  final String month;
  final EnergyConfig config;
  final EnergyAccumulate accumulate;
  final EnergySummary? summary;
  final EnergyTrend trend;
  final EnergyBreakdown breakdown;
  final DrivingBehavior? driving;
  final ChargingBehavior? charging;

  /// 原始 envelope，键为 config/accumulate/summary/trend/driving/charging。
  final Map<String, Map<String, dynamic>> rawResponses;
  final DateTime fetchedAt;

  /// 是否部分接口失败、由缓存/空数据补齐。
  final bool partial;
  final List<String> warnings;

  bool get hasData =>
      summary != null ||
      trend.days.any((d) => d.hasData) ||
      driving != null ||
      charging != null;

  EnergyMonthBundle copyWith({
    EnergyConfig? config,
    EnergyAccumulate? accumulate,
    EnergySummary? summary,
    EnergyTrend? trend,
    EnergyBreakdown? breakdown,
    DrivingBehavior? driving,
    ChargingBehavior? charging,
    Map<String, Map<String, dynamic>>? rawResponses,
    DateTime? fetchedAt,
    bool? partial,
    List<String>? warnings,
  }) =>
      EnergyMonthBundle(
        vin: vin,
        month: month,
        config: config ?? this.config,
        accumulate: accumulate ?? this.accumulate,
        summary: summary ?? this.summary,
        trend: trend ?? this.trend,
        breakdown: breakdown ?? this.breakdown,
        driving: driving ?? this.driving,
        charging: charging ?? this.charging,
        rawResponses: rawResponses ?? this.rawResponses,
        fetchedAt: fetchedAt ?? this.fetchedAt,
        partial: partial ?? this.partial,
        warnings: warnings ?? this.warnings,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vin': vin,
        'month': month,
        'config': config.toJson(),
        'accumulate': accumulate.toJson(),
        'summary': summary?.toJson(),
        'trend': trend.toJson(),
        'breakdown': breakdown.toJson(),
        'driving': driving?.toJson(),
        'charging': charging?.toJson(),
        'rawResponses': rawResponses,
        'fetchedAt': fetchedAt.toIso8601String(),
        'partial': partial,
        'warnings': warnings,
      };

  factory EnergyMonthBundle.fromJson(Map<String, dynamic> json) {
    final rawMap = json['rawResponses'];
    return EnergyMonthBundle(
      vin: _str(json['vin']) ?? '',
      month: _str(json['month']) ?? '',
      config: json['config'] is Map
          ? EnergyConfig.fromJson(Map<String, dynamic>.from(json['config'] as Map))
          : const EnergyConfig(),
      accumulate: json['accumulate'] is Map
          ? EnergyAccumulate.fromJson(
              Map<String, dynamic>.from(json['accumulate'] as Map))
          : const EnergyAccumulate(),
      summary: json['summary'] is Map
          ? EnergySummary.fromJson(
              Map<String, dynamic>.from(json['summary'] as Map))
          : null,
      trend: json['trend'] is Map
          ? EnergyTrend.fromJson(Map<String, dynamic>.from(json['trend'] as Map))
          : const EnergyTrend(),
      breakdown: json['breakdown'] is Map
          ? EnergyBreakdown.fromJson(
              Map<String, dynamic>.from(json['breakdown'] as Map))
          : const EnergyBreakdown(),
      driving: json['driving'] is Map
          ? DrivingBehavior.fromJson(
              Map<String, dynamic>.from(json['driving'] as Map))
          : null,
      charging: json['charging'] is Map
          ? ChargingBehavior.fromJson(
              Map<String, dynamic>.from(json['charging'] as Map))
          : null,
      rawResponses: rawMap is Map
          ? rawMap.map((k, v) => MapEntry(
                k.toString(),
                v is Map
                    ? Map<String, dynamic>.from(v)
                    : <String, dynamic>{},
              ))
          : const <String, Map<String, dynamic>>{},
      fetchedAt: _date(json['fetchedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      partial: json['partial'] == true,
      warnings: (json['warnings'] as List? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

/// 解析 `YYYYMMDD` / `YYYY-MM-DD` / `YYYY-MM-DDTHH:mm:ss` 中的日期部分。
/// 无法解析时返回 null；日期按本地时间处理（与上游 `pt` 的日历日含义一致）。
DateTime? parseDayKey(String? raw) {
  final s = raw?.trim();
  if (s == null || s.isEmpty) return null;
  final digits = s.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length < 8) return null;
  final y = int.tryParse(digits.substring(0, 4));
  final m = int.tryParse(digits.substring(4, 6));
  final d = int.tryParse(digits.substring(6, 8));
  if (y == null || m == null || d == null) return null;
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final dt = DateTime(y, m, d);
  if (dt.month != m || dt.day != d) return null;
  return dt;
}

String formatDayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

String _dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

double? _dbl(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}

int? _int(Object? v) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return int.tryParse(v.trim());
  return null;
}

String? _str(Object? v) {
  if (v == null) return null;
  if (v is String) return v.isEmpty ? null : v;
  return v.toString();
}

DateTime? _date(Object? v) {
  final s = v is String ? v : null;
  if (s == null || s.isEmpty) return null;
  return DateTime.tryParse(s);
}

Map<String, dynamic> _map(Object? v) => v is Map
    ? Map<String, dynamic>.from(v)
    : const <String, dynamic>{};
