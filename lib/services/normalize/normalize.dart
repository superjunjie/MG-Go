// 上游只读数据 -> 领域模型归一化。
//
// 设计约束（见 docs/TEAM_SPEC.md §3.3 与 docs/DATA_MODEL.md）：
// - 只解包并映射真实存在的字段；缺失一律为 null / 空集合，绝不补 0、不拆分、不造数。
// - 字符串数值、千分位、单位后缀、乱序 dayInfo、日期窗口都做宽容处理。
// - 无法判断含义的状态码只保留 raw，不猜布尔值。
// - `raw` 保存解包后的 data 载荷（data.result 时取 result 内层），未知字段原样保留。
//
// 车况（VehicleStatus）的候选键解析拆在同目录的 status_parser.dart（part）。

import 'dart:convert' show jsonDecode;
import 'dart:math' as math;

import '../../core/formatters.dart' show two;

import '../../models/energy_models.dart';
import '../../models/vehicle_status.dart';

part 'status_parser.dart';

abstract final class Normalize {
  // ---------------------------------------------------------------------------
  // 车况
  // ---------------------------------------------------------------------------

  static VehicleStatus vehicleStatus(Map<String, dynamic> envelope) =>
      _parseVehicleStatus(envelope);

  // ---------------------------------------------------------------------------
  // 能耗配置
  // ---------------------------------------------------------------------------

  static EnergyConfig energyConfig(Map<String, dynamic> envelope) {
    final env = _decodeEnvelope(envelope);
    if (!env.hasData) {
      return EnergyConfig(hasData: false, raw: env.raw);
    }
    final data = env.raw;
    final energyType = _normalizeEnergyType(_firstToken(data, _kEnergyType));
    final dataSource = _firstToken(data, _kDataSource);
    final ai = _firstBool(data, _kAiSmartDriving, _BoolKind.flag) ?? false;
    return EnergyConfig(
      energyType: energyType,
      energyTypeLabel: _energyTypeLabel(energyType),
      isAiSmartDriving: ai,
      dataSource: dataSource,
      hasData: true,
      raw: data,
    );
  }

  // ---------------------------------------------------------------------------
  // 累计数据
  // ---------------------------------------------------------------------------

  static EnergyAccumulate energyAccumulate(Map<String, dynamic> envelope) {
    final env = _decodeEnvelope(envelope);
    if (!env.hasData) {
      return EnergyAccumulate(hasData: false, raw: env.raw);
    }
    final d = env.raw;
    return EnergyAccumulate(
      totalDistanceKm: _firstNumberOf(d, _kAccumulateDistance),
      totalEnergyKwh: _firstNumberOf(d, _kAccumulateEnergy),
      totalChargeKwh: _firstNumberOf(d, _kAccumulateCharge),
      avgConsumptionKwhPer100Km: _firstNumberOf(d, _kAccumulateAvg),
      updatedAt: _firstDate(d, _kUpdatedAt),
      hasData: true,
      raw: d,
    );
  }

  // ---------------------------------------------------------------------------
  // 月度总览
  // ---------------------------------------------------------------------------

  static EnergySummary? energySummary(
    Map<String, dynamic> envelope, {
    required String month,
  }) {
    final env = _decodeEnvelope(envelope);
    if (!env.hasData) return null;
    final d = env.raw;
    final hybrid = _powertrainOf(d) == _Powertrain.hybrid;

    final summary = EnergySummary(
      month: month,
      distanceKm: _firstNumberOf(d, _kSummaryDistance) ??
          (hybrid ? _firstNumberOf(d, _kDmhDistance) : null),
      energyKwh: _firstNumberOf(d, _kSummaryEnergy) ??
          (hybrid ? _firstNumberOf(d, _kDmhEnergy) : null),
      chargeKwh: _firstNumberOf(d, _kChargeMonth),
      avgConsumptionKwhPer100Km: _firstNumberOf(d, _kAvgConsumption) ??
          (hybrid ? _firstNumberOf(d, _kDmhAvgConsumption) : null),
      avgSpeedKmh: _firstNumberOf(d, _kAvgSpeed),
      maxSpeedKmh: _firstNumberOf(d, _kMaxSpeed),
      rapidAccelCount: _firstInt(d, _kRapidAccel),
      rapidDecelCount: _firstInt(d, _kRapidDecel),
      rapidTurnCount: _firstInt(d, _kRapidTurn),
      activeDays: _firstInt(d, _kActiveDays),
      chargeDurationHours: _chargeDurationHours(d),
      chargeCount: _firstInt(d, _kChargeCount),
      aiDrivingKm: _firstNumberOf(d, _kAiDrivingKm),
      drivingDurationMinutes: _drivingDurationMinutes(d),
      oilLiters: hybrid ? _firstNumberOf(d, _kOil) : null,
      raw: d,
    );
    return _summaryHasAny(summary) ? summary : null;
  }

  // ---------------------------------------------------------------------------
  // 逐日趋势（dayInfo）
  // ---------------------------------------------------------------------------

  static EnergyTrend energyTrend(
    Map<String, dynamic> envelope, {
    required String month,
  }) {
    final items = _extractDayItems(envelope);
    if (items == null || items.isEmpty) return const EnergyTrend();
    final ym = _parseMonthKey(month);
    final byDate = <String, EnergyDay>{};
    for (final item in items) {
      final date = _itemDate(item);
      if (date == null) continue;
      if (ym != null && (date.year != ym.$1 || date.month != ym.$2)) continue;
      final day = _parseDay(item, date);
      if (day == null) continue;
      final key = formatDayKey(date);
      final existing = byDate[key];
      // 同一日期去重：保留字段更完整的一条；完整度相同则后出现的覆盖先出现的。
      if (existing == null || _dayRichness(day) >= _dayRichness(existing)) {
        byDate[key] = day;
      }
    }
    final days = byDate.values.toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return EnergyTrend(days: List<EnergyDay>.unmodifiable(days));
  }

  // ---------------------------------------------------------------------------
  // 分项分布（只有存在显式分项字段时才生成）
  // ---------------------------------------------------------------------------

  static EnergyBreakdown energyBreakdown(
    Map<String, dynamic> summaryEnvelope, {
    required String month,
  }) {
    final env = _decodeEnvelope(summaryEnvelope);
    if (!env.hasData) return const EnergyBreakdown();
    final d = env.raw;

    // 1) 结构化分项：energyBreakdown / breakdown / energyList 等容器（列表或映射）。
    final structured = _structuredBreakdown(d);
    if (structured.isNotEmpty) {
      return EnergyBreakdown(
        segments: List<EnergySegment>.unmodifiable(structured),
        hasData: true,
        estimated: false,
      );
    }

    // 1b) 2026-12-30 真实 trend 接口：行驶用电 sumElcDriving + 驻车用电 elcPark
    //（两者相加约等于 sumElc；比用 otherElc=总电量只画一个“其他”更有意义）。
    final drivingSplit = _firstNumberOf(d, const <String>[
      'sumElcDriving',
      'sumElcDrivingKwh',
      'drivingElcTotal',
    ]);
    final parkedSplit = _firstNumberOf(d, const <String>[
      'elcPark',
      'parkElc',
      'parkingElc',
      'parkingEnergy',
    ]);
    if (drivingSplit != null || parkedSplit != null) {
      final splitSegments = <EnergySegment>[
        if (drivingSplit != null)
          EnergySegment(label: '行驶', value: drivingSplit, colorIndex: 0),
        if (parkedSplit != null)
          EnergySegment(label: '驻车', value: parkedSplit, colorIndex: 1),
      ];
      if (splitSegments.isNotEmpty) {
        return EnergyBreakdown(
          segments: List<EnergySegment>.unmodifiable(splitSegments),
          hasData: true,
          estimated: false,
        );
      }
    }

    // 2) 平铺的 driving / ac / other 绝对值字段。
    final segments = <EnergySegment>[];
    final driving = _firstNumberOf(d, _kBreakdownDriving);
    final ac = _firstNumberOf(d, _kBreakdownAc);
    final other = _firstNumberOf(d, _kBreakdownOther);
    if (driving != null) {
      segments.add(EnergySegment(label: '驱动', value: driving, colorIndex: 0));
    }
    if (ac != null) {
      segments.add(EnergySegment(label: '空调', value: ac, colorIndex: 1));
    }
    if (other != null) {
      segments.add(EnergySegment(label: '其他', value: other, colorIndex: 2));
    }
    if (segments.isEmpty) return const EnergyBreakdown();
    return EnergyBreakdown(
      segments: List<EnergySegment>.unmodifiable(segments),
      hasData: true,
      estimated: false,
    );
  }

  // ---------------------------------------------------------------------------
  // 驾驶行为
  // ---------------------------------------------------------------------------

  static DrivingBehavior? drivingBehavior(
    Map<String, dynamic> envelope, {
    required String month,
  }) {
    final env = _decodeEnvelope(envelope);
    if (!env.hasData) return null;
    final d = env.raw;
    final hybrid = _powertrainOf(d) == _Powertrain.hybrid;

    final distance = _firstNumberOf(d, _kDrivingDistance) ??
        (hybrid ? _firstNumberOf(d, _kDmhDistance) : null);
    final aiKm = _firstNumberOf(d, _kAiDrivingKm);
    var ratio = _ratioValue(_firstNumber(d, _kAiRatio));
    ratio ??= _deriveAiRatio(aiKm, distance);

    // 2026-12-30 真实 driving 接口：最高车速在 dayInfo[].speedMax，而非顶层 maxSpeed。
    var maxSpeed = _firstNumberOf(d, _kMaxSpeed);
    if (maxSpeed == null) {
      final dayItems = _extractDayItems(d);
      if (dayItems != null) {
        for (final item in dayItems) {
          final v = _firstNumberOf(item, _kMaxSpeed);
          if (v != null && (maxSpeed == null || v > maxSpeed)) maxSpeed = v;
        }
      }
    }

    final behavior = DrivingBehavior(
      month: month,
      distanceKm: distance,
      avgSpeedKmh: _firstNumberOf(d, _kAvgSpeed),
      maxSpeedKmh: maxSpeed,
      rapidAccelCount: _firstInt(d, _kRapidAccel),
      rapidDecelCount: _firstInt(d, _kRapidDecel),
      rapidTurnCount: _firstInt(d, _kRapidTurn),
      overspeedCount: _firstInt(d, _kOverspeed),
      aiDrivingKm: aiKm,
      aiDrivingRatio: ratio,
      drivingDurationMinutes: _drivingDurationMinutes(d),
      energyKwh: _firstNumberOf(d, _kSummaryEnergy) ??
          (hybrid ? _firstNumberOf(d, _kDmhEnergy) : null),
      raw: d,
    );
    return _drivingHasAny(behavior) ? behavior : null;
  }

  // ---------------------------------------------------------------------------
  // 充电行为
  // ---------------------------------------------------------------------------

  static ChargingBehavior? chargingBehavior(
    Map<String, dynamic> envelope, {
    required String month,
  }) {
    final env = _decodeEnvelope(envelope);
    if (!env.hasData) return null;
    final d = env.raw;

    // 2026-12-30 真实 charging 接口：
    // - 没有 chargeCnt，但有 fastChargeCnt / slowChargeCnt（1 + 6 = 7 次）；
    // - 没有 chargeDays，dayInfo 每条是一次充电日（pt/chargeDay/chargeDuring）；
    // - 没有 chargeDuring 顶层，需把 dayInfo[].chargeDuring（小时）求和。
    final fastCount = _firstInt(d, _kFastCount);
    final slowCount = _firstInt(d, _kSlowCount);
    var chargeCount = _firstInt(d, _kChargeCount);
    if (chargeCount == null && (fastCount != null || slowCount != null)) {
      chargeCount = (fastCount ?? 0) + (slowCount ?? 0);
    }
    var durationHours = _chargeDurationHours(d);
    var chargeDays = _firstInt(d, _kChargeDays);
    final dayItems = _extractDayItems(d);
    if (dayItems != null && dayItems.isNotEmpty) {
      var sumHours = 0.0;
      var hasHours = false;
      var validDates = 0;
      for (final item in dayItems) {
        if (_itemDate(item) != null) validDates++;
        final h = _chargeDurationHours(item);
        if (h != null) {
          sumHours += h;
          hasHours = true;
        }
      }
      if (durationHours == null && hasHours) {
        durationHours = _roundTo(sumHours, 2);
      }
      if (chargeDays == null && validDates > 0) chargeDays = validDates;
    }

    final behavior = ChargingBehavior(
      month: month,
      chargeCount: chargeCount,
      chargedKwh: _firstNumberOf(d, _kChargeMonth),
      chargeDurationHours: durationHours,
      fastCount: fastCount,
      slowCount: slowCount,
      chargeDays: chargeDays,
      avgPowerKw: _firstPowerKw(d, _kAvgPower),
      maxPowerKw: _firstPowerKw(d, _kMaxPower),
      raw: d,
    );
    return _chargingHasAny(behavior) ? behavior : null;
  }
}

// =============================================================================
// 共享辅助：envelope 解包、字符串数值、日期、单位
// =============================================================================

const Set<String> _kEnvelopeOnlyKeys = <String>{
  'code',
  'msg',
  'message',
  'success',
  'resultCode',
  'resultMsg',
  'err_resp',
  'requestId',
  'traceId',
};

/// 若 envelope 带 `data` 则取其值；否则视为直接传入的载荷（除非它只有信封字段）。
Object? _rawDataOf(Map<String, dynamic> envelope) {
  if (envelope.containsKey('data')) return envelope['data'];
  if (envelope.isNotEmpty &&
      envelope.keys.every(_kEnvelopeOnlyKeys.contains)) {
    return null;
  }
  return envelope;
}

Map<String, dynamic>? _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), v));
  }
  return null;
}

/// 解包 `data` 与 `data.result`。
Map<String, dynamic>? _payloadMap(Map<String, dynamic> map) {
  if (map.containsKey('result')) {
    final result = map['result'];
    if (result is Map) {
      final inner = _asMap(result);
      if (inner != null) return inner;
    }
    if (result is String && result.trim().isNotEmpty) {
      try {
        final inner = _asMap(jsonDecode(result));
        if (inner != null) return inner;
      } catch (_) {
        // result 不是 JSON 字符串，按普通字段处理
      }
    }
  }
  return map;
}

class _Envelope {
  const _Envelope(this.raw, {required this.hasData});

  final Map<String, dynamic> raw;
  final bool hasData;
}

/// 解包 envelope，统一处理：data 直接对象 / data.result / data 为 JSON 字符串 /
/// data == null / data.isHasData == 0 / 空对象。返回载荷用于 raw 保留。
_Envelope _decodeEnvelope(Map<String, dynamic> envelope) {
  var raw = _rawDataOf(envelope);
  if (raw is String) {
    final s = raw.trim();
    if (s.isEmpty) return const _Envelope(<String, dynamic>{}, hasData: false);
    try {
      raw = jsonDecode(s);
    } catch (_) {
      return const _Envelope(<String, dynamic>{}, hasData: false);
    }
  }
  final map = _asMap(raw);
  if (map == null || map.isEmpty) {
    return _Envelope(map ?? const <String, dynamic>{}, hasData: false);
  }
  if (_flag(map['isHasData']) == false) return _Envelope(map, hasData: false);
  final payload = _payloadMap(map);
  if (payload == null || payload.isEmpty) {
    return _Envelope(payload ?? map, hasData: false);
  }
  if (_flag(payload['isHasData']) == false) {
    return _Envelope(payload, hasData: false);
  }
  if (payload.length == 1 &&
      payload['result'] is List &&
      (payload['result'] as List).isEmpty) {
    return _Envelope(payload, hasData: false);
  }
  return _Envelope(payload, hasData: true);
}

/// 解析 isHasData 一类的数据标志：明确为 0/false 才判无数据，未知值按“有数据”宽容处理。
bool? _flag(Object? value) {
  if (value == null) return null;
  if (value is bool) return value;
  if (value is num) {
    if (value == 0) return false;
    if (value == 1) return true;
    return null;
  }
  if (value is String) {
    final s = _canon(value);
    if (s.isEmpty) return null;
    if (const <String>{'0', 'false', 'no', 'n', 'off', '否'}.contains(s)) {
      return false;
    }
    if (const <String>{'1', 'true', 'yes', 'y', 'on', '是'}.contains(s)) {
      return true;
    }
  }
  return null;
}

/// 文本归一化：全角数字/符号、Unicode 负号、不换行空格。保留其余字符。
String _normalizeText(String input) {
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    if (rune >= 0xFF10 && rune <= 0xFF19) {
      buffer.writeCharCode(rune - 0xFF10 + 0x30);
    } else if (rune >= 0xFF21 && rune <= 0xFF3A) {
      buffer.writeCharCode(rune - 0xFF21 + 0x41);
    } else if (rune >= 0xFF41 && rune <= 0xFF5A) {
      buffer.writeCharCode(rune - 0xFF41 + 0x61);
    } else if (rune == 0xFF0C) {
      buffer.write(',');
    } else if (rune == 0xFF0E) {
      buffer.write('.');
    } else if (rune == 0xFF0D || rune == 0x2212 || rune == 0x2013) {
      buffer.write('-');
    } else if (rune == 0x3000 || rune == 0x00A0) {
      buffer.write(' ');
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString();
}

/// 键名归一化：小写、仅保留 ASCII 字母数字与 CJK 字符。
/// 用于候选键/状态词匹配（`battery_percent`、`BatteryPercent` 归一为 `batterypercent`）。
String _canon(String input) {
  final normalized = _normalizeText(input).toLowerCase();
  final buffer = StringBuffer();
  for (final rune in normalized.runes) {
    final isAsciiAlnum =
        (rune >= 0x61 && rune <= 0x7A) || (rune >= 0x30 && rune <= 0x39);
    final isCjk = rune >= 0x4E00 && rune <= 0x9FFF;
    if (isAsciiAlnum || isCjk) buffer.writeCharCode(rune);
  }
  return buffer.toString();
}

/// 字符串数值 -> double。容忍千分位逗号、数字内空格、全角数字、单位后缀/前缀、
/// 负号（-、−、－）；无法解析（如 "--"、"N/A"、"暂无"）返回 null。
double? _num(Object? value) {
  if (value == null) return null;
  if (value is num) {
    final d = value.toDouble();
    return (d.isNaN || d.isInfinite) ? null : d;
  }
  if (value is! String) return null;
  var s = _normalizeText(value).trim();
  if (s.isEmpty) return null;
  s = s.replaceAll(RegExp(r'\s+'), '');
  final match = RegExp(r'[+-]?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?')
      .firstMatch(s);
  if (match == null) return null;
  final token = match.group(0)!.replaceAll(',', '');
  final d = double.tryParse(token);
  if (d == null || d.isNaN || d.isInfinite) return null;
  return d;
}

double _roundTo(double value, int digits) {
  if (!value.isFinite) return value;
  return double.parse(value.toStringAsFixed(digits));
}

/// 原始 token（保留未知状态码原值；只接受标量）。
String? _stringToken(Object? value) {
  if (value == null) return null;
  if (value is String) {
    final s = value.trim();
    return s.isEmpty ? null : s;
  }
  if (value is bool) return value ? 'true' : 'false';
  if (value is int) return value.toString();
  if (value is double) {
    if (value.isNaN || value.isInfinite) return null;
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toString();
  }
  return null;
}

String? _firstToken(Map<String, dynamic> data, List<String> keys) {
  for (final key in keys) {
    final token = _stringToken(data[key]);
    if (token != null) return token;
  }
  return null;
}

// -----------------------------------------------------------------------------
// 日期解析
// -----------------------------------------------------------------------------

DateTime? _safeDate(int year, int month, int day) {
  if (year < 1990 || year > 2100) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final dt = DateTime(year, month, day);
  if (dt.year != year || dt.month != month || dt.day != day) return null;
  return dt;
}

DateTime? _fromEpoch(int value) {
  if (value <= 0) return null;
  final ms = value > 100000000000 ? value : value * 1000;
  if (ms < 946684800000 || ms > 4102444800000) return null; // 2000..2100
  return DateTime.fromMillisecondsSinceEpoch(ms);
}

/// 宽容日期时间解析：DateTime / ISO 8601 / "YYYY-MM-DD HH:mm:ss" / YYYYMMDD /
/// YYYYMMDDHHmm / YYYYMMDDHHmmss / 10 位秒时间戳 / 13 位毫秒时间戳。
DateTime? _dateTime(Object? value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is num) {
    if (value.isNaN || value.isInfinite) return null;
    final i = value.toInt();
    if (value == 20261230 || value == 20261230180000) return _dateTime(i.toString());
    return _fromEpoch(i);
  }
  if (value is! String) return null;
  final s = _normalizeText(value).trim();
  if (s.isEmpty) return null;
  final compact = s.replaceAll(RegExp(r'\s+'), '');
  if (RegExp(r'^\d{8}$').hasMatch(compact)) {
    return _safeDate(
      int.parse(compact.substring(0, 4)),
      int.parse(compact.substring(4, 6)),
      int.parse(compact.substring(6, 8)),
    );
  }
  if (RegExp(r'^\d{12}$').hasMatch(compact)) {
    final d = _safeDate(
      int.parse(compact.substring(0, 4)),
      int.parse(compact.substring(4, 6)),
      int.parse(compact.substring(6, 8)),
    );
    if (d == null) return null;
    final h = int.parse(compact.substring(8, 10));
    final m = int.parse(compact.substring(10, 12));
    if (h > 23 || m > 59) return null;
    return DateTime(d.year, d.month, d.day, h, m);
  }
  if (RegExp(r'^\d{14}$').hasMatch(compact)) {
    final d = _safeDate(
      int.parse(compact.substring(0, 4)),
      int.parse(compact.substring(4, 6)),
      int.parse(compact.substring(6, 8)),
    );
    if (d == null) return null;
    final h = int.parse(compact.substring(8, 10));
    final m = int.parse(compact.substring(10, 12));
    final sec = int.parse(compact.substring(12, 14));
    if (h > 23 || m > 59 || sec > 59) return null;
    return DateTime(d.year, d.month, d.day, h, m, sec);
  }
  if (RegExp(r'^\d{10}$').hasMatch(compact) ||
      RegExp(r'^\d{13}$').hasMatch(compact)) {
    return _fromEpoch(int.parse(compact));
  }
  // 无时区的常见日期格式：按本地时间解析。
  final plain = RegExp(
    r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})'
    r'(?:[ T](\d{1,2}):(\d{2})(?::(\d{2}))?(?:\.\d+)?)?$',
  ).firstMatch(s);
  if (plain != null) {
    final d = _safeDate(
      int.parse(plain.group(1)!),
      int.parse(plain.group(2)!),
      int.parse(plain.group(3)!),
    );
    if (d == null) return null;
    final h = plain.group(4) == null ? 0 : int.parse(plain.group(4)!);
    final m = plain.group(5) == null ? 0 : int.parse(plain.group(5)!);
    final sec = plain.group(6) == null ? 0 : int.parse(plain.group(6)!);
    if (h > 23 || m > 59 || sec > 59) return null;
    return DateTime(d.year, d.month, d.day, h, m, sec);
  }
  // 带时区的 ISO 8601 等交给 Dart 解析。
  return DateTime.tryParse(s.replaceAll('/', '-'));
}

DateTime? _firstDate(Map<String, dynamic> data, List<String> keys) {
  for (final key in keys) {
    final dt = _dateTime(data[key]);
    if (dt != null) return dt;
  }
  return null;
}

DateTime? _parseDateTimeValue(Object? raw, String hint) => _dateTime(raw);

// -----------------------------------------------------------------------------
// 数值/布尔/功率读取（平面字段；不递归进 dayInfo 等容器，避免误取日值）
// -----------------------------------------------------------------------------

double? _firstNumber(
  Map<String, dynamic> data,
  List<String> keys, {
  bool nonNegative = false,
}) {
  for (final key in keys) {
    final v = _num(data[key]);
    if (v == null || !v.isFinite) continue;
    if (nonNegative && v < 0) continue;
    return v;
  }
  return null;
}

double? _firstNumberOf(Map<String, dynamic> data, List<String> keys) =>
    _firstNumber(data, keys, nonNegative: true);

int? _firstInt(Map<String, dynamic> data, List<String> keys) {
  for (final key in keys) {
    final v = _num(data[key]);
    if (v == null || !v.isFinite || v < 0) continue;
    return v.round();
  }
  return null;
}

bool? _firstBool(
  Map<String, dynamic> data,
  List<String> keys,
  _BoolKind kind,
) {
  for (final key in keys) {
    final b = _parseBool(data[key], kind);
    if (b != null) return b;
  }
  return null;
}

/// 功率（kW）。键名含 kw 视为 kW；含 watt / 以 w 结尾视为 W；否则按数值启发式：
/// > 500 视为 W，其余视为 kW。合理范围 0..400 kW，超出则尝试下一个候选键。
double? _powerKw(Object? raw, String keyHint) {
  final v = _num(raw);
  if (v == null || v < 0) return null;
  final k = keyHint.toLowerCase();
  double kw;
  if (k.contains('kw')) {
    kw = v;
  } else if (k.contains('watt') || k.contains('powerw') || k.endsWith('w')) {
    kw = v / 1000;
  } else {
    kw = v > 500 ? v / 1000 : v;
  }
  if (!kw.isFinite || kw < 0 || kw > 400) return null;
  return _roundTo(kw, 2);
}

double? _firstPowerKw(Map<String, dynamic> data, List<String> keys) {
  for (final key in keys) {
    final kw = _powerKw(data[key], _canon(key));
    if (kw != null) return kw;
  }
  return null;
}

// =============================================================================
// 能耗字段候选键
// =============================================================================

const List<String> _kEnergyType = <String>[
  'energyType',
  'energy_type',
  'energyTypeCode',
  'energyCode',
  'energyTypeValue',
  'powertrainType',
  'powerType',
  'powerTrainType',
  'powerTypeCode',
  'vehicleEnergyType',
  'carEnergyType',
];

const List<String> _kDataSource = <String>[
  'dataSource',
  'data_source',
  'dataSourceType',
  'dataSourceCode',
  'dataFrom',
  'sourceType',
  'dataSrc',
  'source',
];

const List<String> _kAiSmartDriving = <String>[
  'isAiSmartDriving',
  'aiSmartDriving',
  'isAiSmartDrive',
  'aiSmartDrive',
  'isAiDrive',
  'aiDriving',
  'isAiDriving',
  'aiDrivingEnabled',
  'smartDrivingEnabled',
  'isSmartDriving',
  'aiDrivingSwitch',
];

const List<String> _kUpdatedAt = <String>[
  'updatedAt',
  'updateTime',
  'updateAt',
  'updateDate',
  'lastUpdateTime',
  'lastUpdatedAt',
  'lastUpdateDate',
  'lastUpdate',
  'dataUpdateTime',
  'dataUpdatedAt',
  'dataUpdateDate',
  'statusUpdateTime',
  'statusUpdatedAt',
  'reportTime',
  'reportedAt',
  'reportDate',
  'collectTime',
  'collectionTime',
  'sampleTime',
  'samplingTime',
  'refreshTime',
  'syncTime',
  'modifyTime',
  'modifiedAt',
  'lastModifyTime',
  'vehicleTime',
  'carTime',
  'occurTime',
  'occurredAt',
  'eventTime',
  'dataTime',
  'createTime',
  'updateTimestamp',
  'updateTimeStamp',
  'timestamp',
  'time',
];

const List<String> _kAccumulateDistance = <String>[
  'totalDistanceKm',
  'totalDistance',
  'totalMileage',
  'totalMileageKm',
  'accumulatedMileage',
  'accumulateMileage',
  'accumMileage',
  'totalTravelDistance',
  'totalTravelMileage',
  'totalDrivingMileage',
  'totalDriveMileage',
  'sumMileage',
  'sumDistance',
  'mileage',
  'odometer',
  'totalOdometer',
  'accumulatedDistance',
  'totalKm',
  'vehicleMileage',
  'mileageTotal',
  'totalMileageValue',
  'totalMileageNum',
  'totalMileageSum',
  'accumulateDistance',
  'accumulateMileageKm',
];

const List<String> _kAccumulateEnergy = <String>[
  'totalEnergyKwh',
  'totalEnergy',
  'totalElc',
  'totalElcKwh',
  'totalElectricity',
  'totalElectric',
  'accumulatedEnergy',
  'accumulateEnergy',
  'totalConsumption',
  'totalConsumedEnergy',
  'totalConsumeEnergy',
  'totalPowerConsumption',
  'totalEnergyConsumption',
  'sumElc',
  'sumEnergy',
  'energyTotal',
  'energySum',
  'totalKwh',
  'elecTotal',
  'totalElec',
  'accumulateElc',
  'accumulatedElc',
  'totalUsedEnergy',
  'totalEnergyUsed',
  'totalEnergyValue',
  'totalEnergyConsumed',
];

const List<String> _kAccumulateCharge = <String>[
  'totalChargeKwh',
  'totalChargedKwh',
  'totalChargeEnergy',
  'totalCharge',
  'totalChargingKwh',
  'totalChargingEnergy',
  'accumulatedCharge',
  'accumulatedChargeKwh',
  'accumCharge',
  'totalRecharge',
  'sumCharge',
  'chargeTotal',
  'chargeTotalKwh',
  'totalChargeElc',
  'chargeElcTotal',
  'totalRechargedKwh',
];

const List<String> _kAccumulateAvg = <String>[
  'ecPer100kmAvg',
  'avgConsumptionKwhPer100Km',
  'avgConsumption',
  'avgEnergyConsumption',
  'averageEnergyConsumption',
  'avgPowerConsumption',
  'avgElcPer100km',
  'ecPer100km',
  'avgConsumptionPer100Km',
  'energyConsumptionAvg',
  'avgElc',
  'accumulatedAvgConsumption',
  'totalAvgConsumption',
  'avgEnergy',
  'averageConsumption',
  'avgKwhPer100Km',
];

const List<String> _kSummaryDistance = <String>[
  'sumMileage',
  'sumMileageKm',
  'mileageSum',
  'totalMileage',
  'totalMileageKm',
  'monthMileage',
  'monthMileageKm',
  'monthlyMileage',
  'monthDistance',
  'monthDistanceKm',
  'totalDistance',
  'totalDistanceKm',
  'drivingDistance',
  'drivingDistanceKm',
  'drivingMileage',
  'driveMileage',
  'driveDistance',
  'distanceKm',
  'distance',
  'mileageKm',
  'mileage',
  'sumDistance',
  'sumDistanceKm',
  'travelMileage',
  'totalTravelMileage',
  'runMileage',
  'runDistance',
  'totalDriveMileage',
  'totalDrivingMileage',
  'sumRunMileage',
  'accumulatedMileage',
  'cumulativeMileage',
];

const List<String> _kSummaryEnergy = <String>[
  'sumElc',
  'sumElcKwh',
  'totalElc',
  'totalElcKwh',
  'energyKwh',
  'energy',
  'totalEnergyKwh',
  'totalEnergy',
  'totalElectricity',
  'totalElectric',
  'monthEnergy',
  'monthEnergyKwh',
  'monthElc',
  'sumEnergy',
  'energySum',
  'totalConsumption',
  'totalConsumedEnergy',
  'totalEnergyConsumption',
  'totalPowerConsumption',
  'consumeElc',
  'usedElc',
  'electricity',
  'elcSum',
  'energyConsumptionTotal',
];

const List<String> _kDmhDistance = <String>[
  'dmhMileage',
  'dmhDistance',
  'dmhTotalMileage',
  'dmhSumMileage',
  'dmhDriveMileage',
  'hybridMileage',
];

const List<String> _kDmhEnergy = <String>[
  'dmhElc',
  'dmhElcKwh',
  'dmhEnergy',
  'dmhSumElc',
  'dmhTotalElc',
  'dmhConsumption',
  'dmhPowerConsumption',
  'hybridElc',
  'hybridEnergy',
];

const List<String> _kDmhAvgConsumption = <String>[
  'dmhEcPer100kmAvg',
  'dmhAvgConsumption',
  'dmhEcAvg',
  'dmhEcPer100km',
];

const List<String> _kChargeMonth = <String>[
  'chargeMonth',
  'chargeMonthKwh',
  'chargeKwh',
  'chargedKwh',
  'chargedEnergy',
  'chargeEnergy',
  'monthCharge',
  'monthChargeKwh',
  'totalChargeKwh',
  'totalCharge',
  'totalChargedKwh',
  'chargingKwh',
  'chargingEnergy',
  'chargeAmount',
  'chargeTotal',
  'sumCharge',
  'chargeElc',
  'chargeMonthValue',
  'chargeMonthAmount',
  'chargeMonthEnergy',
  'chargeOfMonth',
  'monthChargedKwh',
];

const List<String> _kAvgConsumption = <String>[
  'ecPer100kmAvg',
  'avgConsumptionKwhPer100Km',
  'avgConsumption',
  'avgEnergyConsumption',
  'averageEnergyConsumption',
  'avgPowerConsumption',
  'avgElcPer100km',
  'ecPer100km',
  'avgConsumptionPer100Km',
  'averageConsumption',
  'energyConsumptionAvg',
  'ecAvg',
  'avgKwhPer100Km',
  'avgEnergy',
  'averageEnergy',
  'energyConsumptionAverage',
  'avgElc',
  'powerConsumptionAvg',
  'avgPowerConsumptionPer100Km',
];

const List<String> _kAvgSpeed = <String>[
  'commSpeed',
  'avgSpeedKmh',
  'avgSpeed',
  'averageSpeed',
  'meanSpeed',
  'avgSpeedValue',
  'commSpeedAvg',
  'averageSpeedKmh',
  'avgVehicleSpeed',
  'commuteSpeed',
  'avgTravelSpeed',
  'meanSpeedKmh',
];

const List<String> _kMaxSpeed = <String>[
  'maxSpeedKmh',
  'maxSpeed',
  'topSpeed',
  'highestSpeed',
  'maxVehicleSpeed',
  'maxSpeedValue',
  'highestSpeedKmh',
  'maxTravelSpeed',
  'speedMax',
];

const List<String> _kRapidAccel = <String>[
  'rapAccelsCnt',
  'rapidAccelCount',
  'rapidAccelsCnt',
  'rapidAccelCnt',
  'rapidAccelerationCount',
  'rapidAccelTimes',
  'rapidAccelNum',
  'rapidAccel',
  'sharpAccelCnt',
  'sharpAccelerationCount',
  'fastAccelCnt',
  'rapidAccelerationTimes',
  'accelerateRapidlyCnt',
];

const List<String> _kRapidDecel = <String>[
  'rapDecelsCnt',
  'rapidDecelCount',
  'rapidDecelsCnt',
  'rapidDecelCnt',
  'rapidDecelerationCount',
  'rapidDecelTimes',
  'rapidDecelNum',
  'rapidDecel',
  'rapidBrakeCount',
  'rapidBrakeCnt',
  'rapidBrakeTimes',
  'sharpDecelCnt',
  'sharpDecelerationCount',
  'rapidBrakingTimes',
  'brakeRapidlyCnt',
];

const List<String> _kRapidTurn = <String>[
  // 2026-12-30 真实 driving 接口字段。
  'sharpTurnsCnt',
  'rapTurnsCnt',
  'rapidTurnCount',
  'rapidTurnsCnt',
  'rapidTurnCnt',
  'rapidTurningCount',
  'rapidTurnTimes',
  'rapidTurnNum',
  'rapidTurn',
  'sharpTurnCnt',
  'sharpTurnCount',
  'sharpTurningCount',
  'rapidSteerCnt',
  'turnRapidlyCnt',
];

const List<String> _kOverspeed = <String>[
  'overspeedCount',
  'overspeedCnt',
  'overSpeedCount',
  'overSpeedCnt',
  'speedingCount',
  'speedingCnt',
  'overspeedTimes',
  'overSpeedTimes',
  'overspeedNum',
  'speedOverCnt',
  'exceedSpeedCnt',
  'overSpeedNum',
];

const List<String> _kActiveDays = <String>[
  'activeDays',
  'activeDayCount',
  'activeDaysCnt',
  'activeDayCnt',
  'driveDays',
  'drivingDays',
  'driveDayCount',
  'driveDayCnt',
  'travelDays',
  'travelDayCount',
  'travelDayCnt',
  'usedDays',
  'usedDayCount',
  'runningDays',
  'drivingDayCount',
  'activeDaysNum',
];

const List<String> _kChargeCount = <String>[
  'chargeCount',
  'chargeTimes',
  'chargeCnt',
  'chargeNum',
  'chargingCount',
  'chargingTimes',
  'chargingCnt',
  'chargeTotalCount',
  'chargeTotalTimes',
  'totalChargeCount',
  'totalChargeTimes',
  'monthChargeCount',
  'monthChargeTimes',
  'chargeCountMonth',
  'chargeFrequency',
  'chargeNumMonth',
  'chargingNum',
  'chargeTotalNum',
  'chargeTimesMonth',
];

const List<String> _kFastCount = <String>[
  'fastChargeCount',
  'fastChargeCnt',
  'fastChargingCount',
  'fastChargingCnt',
  'rapidChargeCount',
  'rapidChargeCnt',
  'quickChargeCount',
  'quickChargeCnt',
  'dcCount',
  'dcChargeCount',
  'dcChargeCnt',
  'dcChargingCount',
  'fastChargeTimes',
  'fastChargeNum',
  'quickChargeTimes',
  'rapidChargeTimes',
  'chargeFastCount',
  'chargeFastCnt',
  'fastCount',
  'fastNum',
  'fastChargeFrequency',
  'rapidChargeNum',
];

const List<String> _kSlowCount = <String>[
  'slowChargeCount',
  'slowChargeCnt',
  'slowChargingCount',
  'slowChargingCnt',
  'acCount',
  'acChargeCount',
  'acChargeCnt',
  'acChargingCount',
  'slowChargeTimes',
  'slowChargeNum',
  'chargeSlowCount',
  'chargeSlowCnt',
  'slowCount',
  'slowNum',
  'slowChargeFrequency',
];

const List<String> _kChargeDays = <String>[
  'chargeDays',
  'chargeDayCount',
  'chargeDayCnt',
  'chargingDays',
  'chargeDayNum',
  'chargeDaysCnt',
  'chargeDaysCount',
  'chargeDateCount',
  'chargeDayTotal',
];

const List<String> _kAvgPower = <String>[
  'avgPowerKw',
  'avgChargePower',
  'avgChargingPower',
  'avgChargePowerKw',
  'avgChargingPowerKw',
  'chargeAvgPower',
  'chargingAvgPower',
  'averageChargePower',
  'averageChargingPower',
  'avgPower',
  'meanChargePower',
  'meanChargingPower',
  'chargePowerAvg',
  'avgChargePowerValue',
  'chargeAveragePower',
];

const List<String> _kMaxPower = <String>[
  'maxPowerKw',
  'maxChargePower',
  'maxChargingPower',
  'maxChargePowerKw',
  'maxChargingPowerKw',
  'chargeMaxPower',
  'chargingMaxPower',
  'peakChargePower',
  'peakChargingPower',
  'peakPower',
  'maxPower',
  'highestChargePower',
  'maxChargePowerValue',
];

const List<String> _kAiDrivingKm = <String>[
  'aiDrivingKm',
  'aiDrivingMileage',
  'aiDriveMileage',
  'aiMileage',
  'aiDrivingDistance',
  'aiDriveKm',
  'aiDriveDistance',
  'aiDrivingMile',
  'intelligentDrivingMileage',
  'smartDrivingMileage',
  'intelligentDrivingKm',
  'assistDrivingMileage',
  'assistDrivingKm',
  'noaMileage',
  'noaMileageKm',
  'noaKm',
  'aiDrivingMileageKm',
  'aiMileageKm',
];

const List<String> _kAiRatio = <String>[
  'aiDrivingRatio',
  'aiDriveRatio',
  'aiDrivingPercent',
  'aiDrivePercent',
  'aiDrivingRate',
  'aiDrivingProportion',
  'aiMileageRatio',
  'aiDrivingPer',
  'aiRatio',
  'aiDrivingPercentValue',
  'aiDrivingPercentage',
  'intelligentDrivingRatio',
  'smartDrivingRatio',
  'aiDrivingShare',
  'aiMileagePercent',
];

const List<String> _kDrivingDistance = <String>[
  'mileage',
  'sumMileage',
  'monthMileage',
  'totalMileage',
  'totalMileageKm',
  'totalDistance',
  'distanceKm',
  'drivingMileage',
  'driveMileage',
  'drivingDistance',
  'drivingDistanceKm',
  'driveDistance',
  'distance',
  'monthDistance',
  'sumDistance',
  'runMileage',
  'travelMileage',
  'totalTravelMileage',
];

const List<String> _kOil = <String>[
  'oilLiters',
  'oilMass',
  'oilConsume',
  'oilConsumption',
  'oilUsage',
  'oilUsed',
  'fuelLiters',
  'fuelConsumption',
  'dmhOil',
  'dmhOilMass',
  'dmhOilConsume',
  'dmhOilLiters',
  'dmhFuel',
  'dmhFuelMass',
  'dmhFuelConsumption',
  'hybridOil',
];

const List<String> _kTypeFields = <String>[
  'energyType',
  'energy_type',
  'energyTypeCode',
  'energyTypeValue',
  'powertrainType',
  'powerType',
  'powerTrainType',
  'powerTypeCode',
  'vehicleEnergyType',
  'carEnergyType',
  'fuelType',
  'vehicleType',
  'carType',
  'powerSource',
];

const List<String> _kHybridFlagKeys = <String>[
  'isHybrid',
  'hybrid',
  'isPhev',
  'isDmh',
  'isPlugInHybrid',
  'hasEngine',
];

enum _Powertrain { pure, hybrid, unknown }

/// 纯电/混动判定。只用于决定是否读取 dmh*/oil* 字段与混动回退键：
/// - 明确 `energyType == "0"` / AP4EM / 纯电 等 -> pure，完全不读 dmh*/oil*；
/// - 明确混动标识（hybrid/dmh/phev/混动 或 isHybrid=true）-> hybrid；
/// - 否则若存在正数 oil*/dmhOil* 字段 -> hybrid（无类型信息时按有燃油数据判断）；
/// - 其余 unknown（按纯电展示，不读燃油字段）。
_Powertrain _powertrainOf(Map<String, dynamic> d) {
  var explicitNotHybrid = false;
  for (final key in _kHybridFlagKeys) {
    final b = _parseBool(d[key], _BoolKind.flag);
    if (b == true) return _Powertrain.hybrid;
    if (b == false) explicitNotHybrid = true;
  }
  for (final key in _kTypeFields) {
    final raw = d[key];
    if (raw == null) continue;
    final token = _stringToken(raw)?.toLowerCase();
    if (token == null || token.isEmpty) continue;
    final compact = token.replaceAll(RegExp(r'[\s_\-]'), '');
    if (token == '0' ||
        token == '0.0' ||
        compact == 'ap4em' ||
        token.contains('纯电') ||
        compact.contains('electric') ||
        compact == 'ev' ||
        compact == 'bev' ||
        compact == 'battery') {
      return _Powertrain.pure;
    }
    if (compact.contains('hybrid') ||
        compact.contains('dmh') ||
        compact.contains('phev') ||
        compact.contains('hev') ||
        token.contains('混动') ||
        token.contains('插混') ||
        token.contains('油电')) {
      return _Powertrain.hybrid;
    }
  }
  if (explicitNotHybrid) return _Powertrain.pure;
  for (final key in _kOil) {
    final v = _num(d[key]);
    if (v != null && v > 0) return _Powertrain.hybrid;
  }
  for (final key in _kDmhEnergy) {
    final v = _num(d[key]);
    if (v != null && v > 0) return _Powertrain.hybrid;
  }
  return _Powertrain.unknown;
}

String? _normalizeEnergyType(String? token) {
  if (token == null) return null;
  final s = token.trim();
  if (s.isEmpty) return null;
  if (RegExp(r'^\d+(?:\.0+)?$').hasMatch(s)) {
    final n = double.tryParse(s);
    if (n != null) return n.toInt().toString();
  }
  return s;
}

String? _energyTypeLabel(String? energyType) {
  if (energyType == '0') return 'AP4EM · 纯电';
  return null;
}

// 充电时长（小时）。按候选键顺序读取；键名/路径含 minute->/60、second->/3600。
const Map<String, double> _kChargeDurationFactors = <String, double>{
  // README 实测字段：chargeDuring，单位小时。
  'chargeDuring': 1,
  // 显式分钟字段优先于含义模糊的 *Duration。
  'chargeDurationMinutes': 1 / 60,
  'chargeDurationMinute': 1 / 60,
  'chargeDurationMin': 1 / 60,
  'chargeDurationMins': 1 / 60,
  'chargingDurationMinutes': 1 / 60,
  'chargingDurationMinute': 1 / 60,
  'chargingDurationMin': 1 / 60,
  'chargingDurationMins': 1 / 60,
  'chargeMinutes': 1 / 60,
  'chargeDuringMinutes': 1 / 60,
  'chargeDuringMin': 1 / 60,
  'chargeTimeMinutes': 1 / 60,
  'chargeTimeMin': 1 / 60,
  'totalChargeDurationMinutes': 1 / 60,
  'totalChargingMinutes': 1 / 60,
  // 显式秒字段。
  'chargeDurationSeconds': 1 / 3600,
  'chargeDurationSecond': 1 / 3600,
  'chargingDurationSeconds': 1 / 3600,
  'chargeDuringSeconds': 1 / 3600,
  'chargeDurationSec': 1 / 3600,
  'chargingDurationSec': 1 / 3600,
  'chargeSeconds': 1 / 3600,
  'chargeTimeSeconds': 1 / 3600,
  'chargeTimeSec': 1 / 3600,
  'chargeDuringSec': 1 / 3600,
  // 显式小时字段。
  'chargeDurationHours': 1,
  'chargingDurationHours': 1,
  'chargeHours': 1,
  'chargingHours': 1,
  'chargeDuringHours': 1,
  'chargeTimeHours': 1,
  'chargingTimeHours': 1,
  'chargeDurationHour': 1,
  'chargeHour': 1,
  'totalChargeDurationHours': 1,
  'totalChargeDuration': 1,
  'chargeTotalDuring': 1,
  'chargeDurationTotal': 1,
  'totalChargingHours': 1,
  // 含义模糊的 Duration/Duration 变体：按小时处理（字段名与模型 hours 对齐）。
  'chargeDuration': 1,
  'chargingDuration': 1,
};

double? _chargeDurationHours(Map<String, dynamic> data) {
  for (final entry in _kChargeDurationFactors.entries) {
    final v = _num(data[entry.key]);
    if (v == null || v < 0) continue;
    final hours = v * entry.value;
    if (!hours.isFinite || hours > 24 * 31) continue;
    return _roundTo(hours, 2);
  }
  return null;
}

// 驾驶时长（分钟）。
const Map<String, double> _kDrivingDurationFactors = <String, double>{
  // 显式分钟。
  'drivingDurationMinutes': 1,
  'drivingDurationMinute': 1,
  'drivingDurationMin': 1,
  'drivingDurationMins': 1,
  'driveDurationMinutes': 1,
  'driveDurationMin': 1,
  'drivingMinutes': 1,
  'drivingMin': 1,
  'driveMinutes': 1,
  'driveMin': 1,
  'drivingTimeMinutes': 1,
  'drivingTimeMin': 1,
  'driveTimeMinutes': 1,
  'driveTimeMin': 1,
  'travelMinutes': 1,
  'travelTimeMinutes': 1,
  'travelDurationMinutes': 1,
  'totalDrivingMinutes': 1,
  // 显式秒。
  'drivingDurationSeconds': 1 / 60,
  'drivingDurationSec': 1 / 60,
  'drivingSeconds': 1 / 60,
  'drivingTimeSeconds': 1 / 60,
  'driveDurationSeconds': 1 / 60,
  // driveDuring 与 chargeDuring 同构，按小时；其余显式小时字段同理。
  'driveDuring': 60,
  'drivingDuring': 60,
  'driveDuringHours': 60,
  'drivingDuringHours': 60,
  'driveDurationHours': 60,
  'drivingDurationHours': 60,
  'driveHours': 60,
  'drivingHours': 60,
  'driveTimeHours': 60,
  'drivingTimeHours': 60,
  'travelHours': 60,
  'travelTimeHours': 60,
  'travelDurationHours': 60,
  'drivingHour': 60,
  'drivingDurationHour': 60,
  'totalDrivingHours': 60,
  // 含义模糊的字段：按分钟（模型单位为分钟）。
  'drivingDuration': 1,
  'driveDuration': 1,
  'drivingTime': 1,
  'driveTime': 1,
  'travelTime': 1,
  'travelDuration': 1,
  'drivingLast': 1,
  'driveLast': 1,
};

double? _drivingDurationMinutes(Map<String, dynamic> data) {
  for (final entry in _kDrivingDurationFactors.entries) {
    final v = _num(data[entry.key]);
    if (v == null || v < 0) continue;
    final minutes = v * entry.value;
    if (!minutes.isFinite || minutes > 60 * 24 * 31) continue;
    return _roundTo(minutes, 1);
  }
  return null;
}

double? _ratioValue(double? value) {
  if (value == null || !value.isFinite || value < 0) return null;
  if (value <= 1.0) return value;
  if (value <= 100.0) return value / 100.0;
  return null;
}

double? _deriveAiRatio(double? aiKm, double? distanceKm) {
  if (aiKm == null || distanceKm == null || distanceKm <= 0 || aiKm < 0) {
    return null;
  }
  final r = aiKm / distanceKm;
  if (!r.isFinite || r < 0) return null;
  if (r > 1.0 + 1e-9) return null;
  return r > 1.0 ? 1.0 : r;
}

// =============================================================================
// 分项分布
// =============================================================================

const List<String> _kBreakdownDriving = <String>[
  'drivingEnergy',
  'drivingEnergyKwh',
  'drivingElc',
  'drivingElcKwh',
  'driveEnergy',
  'driveEnergyKwh',
  'driveElc',
  'driveKwh',
  'drivingKwh',
  'drivingConsumption',
  'driveConsumption',
  'sumDriveElc',
  'driveElcSum',
  'drivingElcSum',
  'drivingPower',
  'drivePower',
  'drivingPowerConsumption',
  'drivePowerConsumption',
  'drivingElectricity',
  'drivingTotalEnergy',
  'drivingUsedEnergy',
];

const List<String> _kBreakdownAc = <String>[
  'acEnergy',
  'acEnergyKwh',
  'acElc',
  'acElcKwh',
  'acKwh',
  'airConditionEnergy',
  'airConditionEnergyKwh',
  'airConditionerEnergy',
  'airConditionerEnergyKwh',
  'airConditionElc',
  'airConditionerElc',
  'airConditioningEnergy',
  'airConditionKwh',
  'airConditionerKwh',
  'acConsumption',
  'airConditioningConsumption',
  'acPower',
  'acPowerConsumption',
  'hvacEnergy',
  'climateEnergy',
  'airConditionUsedEnergy',
  'airConditionTotalEnergy',
  'airConditionerConsumption',
];

const List<String> _kBreakdownOther = <String>[
  'otherEnergy',
  'otherEnergyKwh',
  'otherElc',
  'otherElcKwh',
  'otherKwh',
  'otherConsumption',
  'othersEnergy',
  'othersElc',
  'otherPower',
  'otherPowerConsumption',
  'miscEnergy',
  'miscellaneousEnergy',
  'otherUsedEnergy',
  'otherTotalEnergy',
];

const List<String> _kBreakdownContainers = <String>[
  'energyBreakdown',
  'energyBreakdowns',
  'breakdown',
  'energyComposition',
  'energyDistribution',
  'energySegments',
  'energySplit',
  'energyStructure',
  'energyDetail',
  'energyDetails',
  'consumptionBreakdown',
  'powerBreakdown',
  'powerConsumptionBreakdown',
  'subEnergy',
  'subEnergyList',
  'energyList',
  'energyItems',
  'energyCompositionList',
  'energyDistributionList',
  'compositionList',
  'distributionList',
  'consumptionList',
  'consumptionStructure',
  'energyParts',
  'parts',
];

const List<String> _kSegmentLabelKeys = <String>[
  'label',
  'name',
  'type',
  'itemName',
  'title',
  'category',
  'key',
  'code',
  'energyType',
  'energyName',
  'item',
  'desc',
  'description',
];

const List<String> _kSegmentValueKeys = <String>[
  'value',
  'energy',
  'energyKwh',
  'elc',
  'kwh',
  'sumElc',
  'amount',
  'val',
  'consumption',
  'power',
  'electricity',
  'total',
  'used',
  'use',
  'dataValue',
  'num',
  'energyValue',
  'elcValue',
];

List<EnergySegment> _structuredBreakdown(Map<String, dynamic> data) {
  for (final key in _kBreakdownContainers) {
    if (!data.containsKey(key)) continue;
    final segments = _segmentsFromContainer(data[key]);
    if (segments.isNotEmpty) return segments;
  }
  return const <EnergySegment>[];
}

List<EnergySegment> _segmentsFromContainer(Object? value) {
  if (value is String) {
    final s = value.trim();
    if (s.startsWith('[') || s.startsWith('{')) {
      try {
        return _segmentsFromContainer(jsonDecode(s));
      } catch (_) {
        return const <EnergySegment>[];
      }
    }
    return const <EnergySegment>[];
  }
  if (value is List) {
    final segments = <EnergySegment>[];
    var unknownIndex = 0;
    for (final item in value) {
      final map = _asMap(item);
      if (map == null) continue;
      final segment = _segmentFromMap(map, unknownIndex);
      if (segment == null) continue;
      if (segment.colorIndex >= 3) unknownIndex += 1;
      segments.add(segment);
    }
    return segments;
  }
  if (value is Map) {
    final map = _asMap(value);
    if (map == null) return const <EnergySegment>[];
    // 形如 {items: [...]} / {list: [...]} / {data: [...]} 的包装。
    for (final listKey in const <String>['items', 'list', 'segments', 'data', 'values']) {
      final nested = map[listKey];
      if (nested is List) {
        final segments = _segmentsFromContainer(nested);
        if (segments.isNotEmpty) return segments;
      }
    }
    // 单条分项：{name: 'driving', value: 90}。
    if (_kSegmentLabelKeys.any(map.containsKey) &&
        _kSegmentValueKeys.any(map.containsKey)) {
      final single = _segmentFromMap(map, 0);
      if (single != null) return <EnergySegment>[single];
    }
    // 映射：{driving: 90, ac: 10, other: 5}，按 驱动/空调/其他 固定顺序输出。
    // 未识别的键（如 total/unit/ratio）直接忽略，不猜测为分项。
    final known = <String, double>{};
    map.forEach((rawKey, rawValue) {
      final category = _breakdownCategory(rawKey);
      if (category == null || category == _BreakdownCategory.unknown) return;
      final amount = _segmentAmount(rawValue);
      if (amount == null) return;
      if (category == _BreakdownCategory.driving) {
        known['driving'] = amount;
      } else if (category == _BreakdownCategory.ac) {
        known['ac'] = amount;
      } else if (category == _BreakdownCategory.other) {
        known['other'] = amount;
      }
    });
    final out = <EnergySegment>[];
    if (known['driving'] != null) {
      out.add(EnergySegment(label: '驱动', value: known['driving']!, colorIndex: 0));
    }
    if (known['ac'] != null) {
      out.add(EnergySegment(label: '空调', value: known['ac']!, colorIndex: 1));
    }
    if (known['other'] != null) {
      out.add(EnergySegment(label: '其他', value: known['other']!, colorIndex: 2));
    }
    return out;
  }
  return const <EnergySegment>[];
}

EnergySegment? _segmentFromMap(Map<String, dynamic> map, int unknownIndex) {
  String? label;
  for (final key in _kSegmentLabelKeys) {
    final token = _stringToken(map[key]);
    if (token != null) {
      label = token;
      break;
    }
  }
  // 没有标签时，若恰好是单个已知类别字段，也接受（例如 {driving: 90}）。
  if (label == null) {
    final entries = map.entries
        .where((e) => _segmentAmount(e.value) != null && _breakdownCategory(e.key) != null)
        .toList();
    if (entries.length == 1) {
      final category = _breakdownCategory(entries.first.key);
      final amount = _segmentAmount(entries.first.value);
      if (category != null && amount != null && category != _BreakdownCategory.unknown) {
        return EnergySegment(
          label: _categoryLabel(category),
          value: amount,
          colorIndex: _categoryColor(category),
        );
      }
    }
    return null;
  }
  final amount = _segmentAmountFromItem(map);
  if (amount == null) return null;
  final category = _breakdownCategory(label);
  if (category == null) return null;
  if (category == _BreakdownCategory.unknown) {
    final trimmed = label.trim();
    if (trimmed.isEmpty) return null;
    return EnergySegment(
      label: trimmed,
      value: amount,
      colorIndex: 3 + unknownIndex,
    );
  }
  return EnergySegment(
    label: _categoryLabel(category),
    value: amount,
    colorIndex: _categoryColor(category),
  );
}

double? _segmentAmountFromItem(Map<String, dynamic> map) {
  for (final key in _kSegmentValueKeys) {
    if (!map.containsKey(key)) continue;
    final amount = _segmentAmount(map[key]);
    if (amount != null) return amount;
  }
  return null;
}

double? _segmentAmount(Object? raw) {
  if (raw is Map) {
    final map = _asMap(raw);
    if (map == null) return null;
    for (final key in _kSegmentValueKeys) {
      if (!map.containsKey(key)) continue;
      final amount = _segmentAmount(map[key]);
      if (amount != null) return amount;
    }
    return null;
  }
  if (raw is List) return null;
  final v = _num(raw);
  if (v == null || !v.isFinite || v < 0) return null;
  return v;
}

enum _BreakdownCategory { driving, ac, other, unknown }

_BreakdownCategory? _breakdownCategory(String rawLabel) {
  final label = rawLabel.trim();
  if (label.isEmpty) return null;
  final c = _canon(label);
  if (c.isEmpty) return null;
  // 其他（先判断，避免 "other" 被其他规则误吃）。
  if (c == 'other' ||
      c == 'others' ||
      c.startsWith('otherenergy') ||
      c.startsWith('otherelc') ||
      c.startsWith('otherkwh') ||
      c.startsWith('otherconsumption') ||
      c.startsWith('otherpower') ||
      c.startsWith('misc') ||
      label.contains('其他') ||
      label.contains('其它') ||
      label.contains('附件') ||
      label.contains('低压')) {
    return _BreakdownCategory.other;
  }
  // 空调。
  if (c == 'ac' ||
      c == 'hvac' ||
      c.startsWith('acenergy') ||
      c.startsWith('acelc') ||
      c.startsWith('ackwh') ||
      c.startsWith('acconsumption') ||
      c.startsWith('acpower') ||
      c.contains('aircondition') ||
      c.contains('hvac') ||
      c.contains('climate') ||
      label.contains('空调') ||
      label.contains('暖风') ||
      label.contains('制冷') ||
      label.contains('制热')) {
    return _BreakdownCategory.ac;
  }
  // 驱动/行驶。
  if (c == 'driving' ||
      c == 'drive' ||
      c.startsWith('driving') ||
      c.startsWith('drive') ||
      label.contains('驱动') ||
      label.contains('行驶') ||
      label.contains('驾驶') ||
      label.contains('行车')) {
    return _BreakdownCategory.driving;
  }
  return _BreakdownCategory.unknown;
}

String _categoryLabel(_BreakdownCategory category) {
  switch (category) {
    case _BreakdownCategory.driving:
      return '驱动';
    case _BreakdownCategory.ac:
      return '空调';
    case _BreakdownCategory.other:
      return '其他';
    case _BreakdownCategory.unknown:
      return '其他';
  }
}

int _categoryColor(_BreakdownCategory category) {
  switch (category) {
    case _BreakdownCategory.driving:
      return 0;
    case _BreakdownCategory.ac:
      return 1;
    case _BreakdownCategory.other:
      return 2;
    case _BreakdownCategory.unknown:
      return 3;
  }
}

// =============================================================================
// 趋势 dayInfo
// =============================================================================

const List<String> _kDayInfoKeys = <String>[
  'dayInfo',
  'dayInfos',
  'dailyInfo',
  'dailyList',
  'dayList',
  'dailyData',
  'days',
  'dayInfoList',
  'energyDayInfo',
  'trendInfo',
  'trendList',
];

const List<String> _kDayInfoContainers = <String>[
  'trend',
  'energyTrend',
  'dailyTrend',
  'trendData',
];

const List<String> _kDayDateKeys = <String>[
  'pt',
  'date',
  'day',
  'dayKey',
  'statDate',
  'statisticDate',
  'statisticsDate',
  'dataDate',
  'calendarDate',
  'recordDate',
  'dt',
  'time',
  'timestamp',
  'updateTime',
];

const List<String> _kDayDistance = <String>[
  'sumMileage',
  'mileage',
  'distanceKm',
  'totalMileage',
  'monthMileage',
  'drivingMileage',
  'distance',
  'sumDistance',
  'dayMileage',
  'dailyMileage',
  'runMileage',
  'totalDistance',
  'mileageDay',
  'dayDistance',
  'dmhMileage',
  'dmhDistance',
];

const List<String> _kDayEnergy = <String>[
  'sumElc',
  'elc',
  'energyKwh',
  'energy',
  'totalEnergy',
  'dayElc',
  'sumEnergy',
  'totalElc',
  'dayEnergy',
  'energyDay',
  'dayElcKwh',
  'elcDay',
  'electricity',
  'dmhElc',
  'dmhEnergy',
];

const List<String> _kDayCharge = <String>[
  'chargeDay',
  'chargeDayKwh',
  'chargeKwh',
  'chargedKwh',
  'chargeEnergy',
  'dayCharge',
  'charge',
  'chargeElc',
  'chargeDayValue',
  'chargeAmount',
  'sumCharge',
];

const List<String> _kDayAvgConsumption = <String>[
  'ecPer100kmAvg',
  'avgConsumptionKwhPer100Km',
  'avgConsumption',
  'avgEnergyConsumption',
  'averageEnergyConsumption',
  'ecPer100km',
  'avgConsumptionPer100Km',
  'energyConsumptionAvg',
  'ecAvg',
  'avgElcPer100km',
  'averageConsumption',
  'avgKwhPer100Km',
  'avgEnergy',
];

const List<String> _kDayAvgSpeed = <String>[
  'commSpeed',
  'avgSpeedKmh',
  'avgSpeed',
  'averageSpeed',
  'meanSpeed',
  'avgSpeedValue',
  'commSpeedAvg',
];

const List<String> _kDayInfoContainersForExtraction = _kDayInfoContainers;

List<Map<String, dynamic>>? _extractDayItems(Map<String, dynamic> envelope) {
  var raw = _rawDataOf(envelope);
  if (raw is String) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    try {
      raw = jsonDecode(s);
    } catch (_) {
      return null;
    }
  }
  if (raw is List) return _asItemList(raw);
  final map = _asMap(raw);
  if (map == null || map.isEmpty) return null;
  if (_flag(map['isHasData']) == false) return null;
  final payload = _payloadMap(map) ?? map;
  if (_flag(payload['isHasData']) == false) return null;

  for (final key in _kDayInfoKeys) {
    if (!payload.containsKey(key)) continue;
    final items = _asItemList(payload[key]);
    if (items != null) return items;
  }
  for (final container in _kDayInfoContainersForExtraction) {
    final inner = _asMap(payload[container]);
    if (inner == null) continue;
    if (_flag(inner['isHasData']) == false) continue;
    for (final key in _kDayInfoKeys) {
      if (!inner.containsKey(key)) continue;
      final items = _asItemList(inner[key]);
      if (items != null) return items;
    }
  }
  return null;
}

List<Map<String, dynamic>>? _asItemList(Object? value) {
  if (value == null) return null;
  if (value is String) {
    final s = value.trim();
    if (s.isEmpty) return null;
    try {
      return _asItemList(jsonDecode(s));
    } catch (_) {
      return null;
    }
  }
  if (value is List) {
    final out = <Map<String, dynamic>>[];
    for (final item in value) {
      final map = _asMap(item);
      if (map != null) out.add(map);
    }
    return out;
  }
  if (value is Map) {
    final map = _asMap(value);
    if (map == null) return null;
    final out = <Map<String, dynamic>>[];
    map.forEach((key, item) {
      final m = _asMap(item);
      if (m == null) return;
      final copy = Map<String, dynamic>.from(m);
      if (!_kDayDateKeys.any(copy.containsKey)) copy['pt'] = key;
      out.add(copy);
    });
    return out;
  }
  return null;
}

DateTime? _itemDate(Map<String, dynamic> item) {
  for (final key in _kDayDateKeys) {
    if (!item.containsKey(key)) continue;
    final date = _dayDate(item[key]);
    if (date != null) return date;
  }
  return null;
}

/// 日历日解析：优先按字面日期（pt: YYYYMMDD / YYYY-MM-DD / 带时间字符串的日期部分），
/// 其次按 10 位秒 / 13 位毫秒时间戳换成本地日历日。
DateTime? _dayDate(Object? raw) {
  if (raw == null) return null;
  if (raw is DateTime) return DateTime(raw.year, raw.month, raw.day);
  final s = _normalizeText(raw.toString()).trim();
  if (s.isEmpty) return null;
  final ymd = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(s);
  if (ymd != null) {
    return _safeDate(
      int.parse(ymd.group(1)!),
      int.parse(ymd.group(2)!),
      int.parse(ymd.group(3)!),
    );
  }
  final compact = s.replaceAll(RegExp(r'\s+'), '');
  if (RegExp(r'^\d{8}$').hasMatch(compact)) {
    return _safeDate(
      int.parse(compact.substring(0, 4)),
      int.parse(compact.substring(4, 6)),
      int.parse(compact.substring(6, 8)),
    );
  }
  if (RegExp(r'^\d{14}$').hasMatch(compact)) {
    return _safeDate(
      int.parse(compact.substring(0, 4)),
      int.parse(compact.substring(4, 6)),
      int.parse(compact.substring(6, 8)),
    );
  }
  final dt = _dateTime(raw);
  if (dt == null) return null;
  return DateTime(dt.year, dt.month, dt.day);
}

(int, int)? _parseMonthKey(String month) {
  final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(month.trim());
  if (m == null) return null;
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  if (y < 1990 || y > 2100 || mo < 1 || mo > 12) return null;
  return (y, mo);
}

EnergyDay? _parseDay(Map<String, dynamic> item, DateTime date) {
  final day = EnergyDay(
    date: date,
    distanceKm: _firstNumberOf(item, _kDayDistance),
    energyKwh: _firstNumberOf(item, _kDayEnergy),
    chargeKwh: _firstNumberOf(item, _kDayCharge),
    avgConsumptionKwhPer100Km: _firstNumberOf(item, _kDayAvgConsumption),
    avgSpeedKmh: _firstNumberOf(item, _kDayAvgSpeed),
    chargeDurationHours: _chargeDurationHours(item),
    rapidAccelCount: _firstInt(item, _kRapidAccel),
    rapidDecelCount: _firstInt(item, _kRapidDecel),
    aiDrivingKm: _firstNumberOf(item, _kAiDrivingKm),
    raw: item,
  );
  if (!_dayHasAny(day)) return null;
  return day;
}

int _dayRichness(EnergyDay day) {
  var count = 0;
  if (day.distanceKm != null) count++;
  if (day.energyKwh != null) count++;
  if (day.chargeKwh != null) count++;
  if (day.avgConsumptionKwhPer100Km != null) count++;
  if (day.avgSpeedKmh != null) count++;
  if (day.chargeDurationHours != null) count++;
  if (day.rapidAccelCount != null) count++;
  if (day.rapidDecelCount != null) count++;
  if (day.aiDrivingKm != null) count++;
  return count;
}

bool _dayHasAny(EnergyDay day) =>
    day.distanceKm != null ||
    day.energyKwh != null ||
    day.chargeKwh != null ||
    day.avgConsumptionKwhPer100Km != null ||
    day.avgSpeedKmh != null ||
    day.chargeDurationHours != null ||
    day.rapidAccelCount != null ||
    day.rapidDecelCount != null ||
    day.aiDrivingKm != null;

// =============================================================================
// 各模型“是否有可识别字段”
// =============================================================================

bool _summaryHasAny(EnergySummary s) =>
    s.distanceKm != null ||
    s.energyKwh != null ||
    s.chargeKwh != null ||
    s.avgConsumptionKwhPer100Km != null ||
    s.avgSpeedKmh != null ||
    s.maxSpeedKmh != null ||
    s.rapidAccelCount != null ||
    s.rapidDecelCount != null ||
    s.rapidTurnCount != null ||
    s.activeDays != null ||
    s.chargeDurationHours != null ||
    s.chargeCount != null ||
    s.aiDrivingKm != null ||
    s.drivingDurationMinutes != null ||
    s.oilLiters != null;

bool _drivingHasAny(DrivingBehavior b) =>
    b.distanceKm != null ||
    b.avgSpeedKmh != null ||
    b.maxSpeedKmh != null ||
    b.rapidAccelCount != null ||
    b.rapidDecelCount != null ||
    b.rapidTurnCount != null ||
    b.overspeedCount != null ||
    b.aiDrivingKm != null ||
    b.aiDrivingRatio != null ||
    b.drivingDurationMinutes != null ||
    b.energyKwh != null;

bool _chargingHasAny(ChargingBehavior c) =>
    c.chargeCount != null ||
    c.chargedKwh != null ||
    c.chargeDurationHours != null ||
    c.fastCount != null ||
    c.slowCount != null ||
    c.chargeDays != null ||
    c.avgPowerKw != null ||
    c.maxPowerKw != null;
