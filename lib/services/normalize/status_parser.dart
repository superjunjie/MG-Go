part of 'normalize.dart';

// 车况（VehicleStatus）宽容解析。
//
// README 只确认 Zone 车况 `data` 为 `VehicleMappingDateBean`，未给出完整字段名。
// 因此这里采用：
// 1) 多候选键（camelCase / snake_case / 常见别名 / 少量中文键）精确匹配；
// 2) 对嵌套对象做有限深度扁平化，支持 `battery.percent`、`temperature.outside`、
//    `tirePressure.frontLeft` 等路径；
// 3) 布尔值按字段语义解析（open/closed、locked/unlocked、充电中/未充电、在线/离线等），
//    未知状态码（如 "2"、"UNKNOWN"）返回 null，并继续尝试下一个候选键；
// 4) 无法判断时为 null，raw 原样保留解包后的载荷。
//
// 注意：`batteryPercent` 的 >100 千分比换算、胎压单位换算、功率 W->kW 等见
// docs/DATA_MODEL.md 的说明与已知不确定点。

class _FlatEntry {
  const _FlatEntry(this.path, this.key, this.value);

  /// 从根到当前键的归一化路径。
  final List<String> path;

  /// 当前键的归一化形式（_canon）。
  final String key;

  final Object? value;
}

List<_FlatEntry> _flattenStatusPayload(
  Map<String, dynamic> payload, {
  int maxDepth = 5,
}) {
  final out = <_FlatEntry>[];
  void walk(Map<String, dynamic> map, List<String> path, int depth) {
    map.forEach((rawKey, value) {
      final key = _canon(rawKey);
      if (key.isEmpty) return;
      final childPath = <String>[...path, key];
      out.add(_FlatEntry(childPath, key, value));
      if (value is Map && depth < maxDepth) {
        final child = _asMap(value);
        if (child != null) walk(child, childPath, depth + 1);
      }
    });
  }

  walk(payload, const <String>[], 0);
  return out;
}

List<String> _segmentsOf(String candidate) => candidate
    .split('.')
    .map(_canon)
    .where((s) => s.isNotEmpty)
    .toList(growable: false);

bool _pathEndsWith(List<String> path, List<String> suffix) {
  if (suffix.isEmpty || path.length < suffix.length) return false;
  final offset = path.length - suffix.length;
  for (var i = 0; i < suffix.length; i++) {
    if (path[offset + i] != suffix[i]) return false;
  }
  return true;
}

/// 在扁平表里按候选键（支持点分路径后缀）解析，返回首个可解析的非空值。
T? _firstParsed<T>(
  List<_FlatEntry> flat,
  List<String> keys,
  T? Function(Object? value, String hint) parse,
) {
  for (final rawKey in keys) {
    final segments = _segmentsOf(rawKey);
    if (segments.isEmpty) continue;
    for (final entry in flat) {
      if (entry.key != segments.last) continue;
      if (!_pathEndsWith(entry.path, segments)) continue;
      final parsed = parse(entry.value, entry.path.join('.'));
      if (parsed != null) return parsed;
    }
  }
  return null;
}

/// 在“容器 -> 子键”形式里解析（例如 `{temperature: {outside: 9}}`）。
T? _firstParsedInContainer<T>(
  List<_FlatEntry> flat,
  List<String> containers,
  List<String> itemKeys,
  T? Function(Object? value, String hint) parse,
) {
  final containerSet = containers.map(_canon).toSet();
  for (final rawItem in itemKeys) {
    final item = _canon(rawItem);
    if (item.isEmpty) continue;
    for (final entry in flat) {
      if (entry.key != item || entry.path.length < 2) continue;
      if (!containerSet.contains(entry.path[entry.path.length - 2])) continue;
      final parsed = parse(entry.value, entry.path.join('.'));
      if (parsed != null) return parsed;
    }
  }
  return null;
}

// -----------------------------------------------------------------------------
// 布尔/状态词解析
// -----------------------------------------------------------------------------

enum _BoolKind { lock, closed, online, charging, ac, flag }

const Set<String> _boolTrueUniversal = <String>{'true', 'yes', 'y', '是'};
const Set<String> _boolFalseUniversal = <String>{'false', 'no', 'n', '否'};

const Set<String> _lockTrue = <String>{
  'lock',
  'locked',
  'close',
  'closed',
  'shut',
  '已锁',
  '锁车',
  '上锁',
  '已锁定',
  '锁止',
  '关闭',
  '锁上',
};
const Set<String> _lockFalse = <String>{
  'unlock',
  'unlocked',
  'open',
  'opened',
  'ajar',
  '未锁',
  '解锁',
  '未锁定',
  '打开',
  '开启',
  '未上锁',
  '开锁',
  '未关',
};

const Set<String> _closedTrue = <String>{
  'closed',
  'close',
  'shut',
  '已关闭',
  '关闭',
  '关',
  '全关',
  '关好',
};
const Set<String> _closedFalse = <String>{
  'open',
  'opened',
  'ajar',
  '打开',
  '开启',
  '未关闭',
  '未关',
  '开',
  '开启状态',
};

const Set<String> _onlineTrue = <String>{
  'online',
  'connected',
  'connect',
  'on',
  'active',
  '在线',
  '已在线',
  '已连接',
  '连接',
  '在线状态',
};
const Set<String> _onlineFalse = <String>{
  'offline',
  'disconnected',
  'disconnect',
  'off',
  'inactive',
  '离线',
  '未在线',
  '断开',
  '未连接',
  '离线状态',
};

const Set<String> _chargingTrue = <String>{
  'charging',
  'charge',
  'ischarging',
  'incharging',
  'on',
  'started',
  'start',
  'active',
  '充电中',
  '充电',
  '正在充电',
};
const Set<String> _chargingFalse = <String>{
  'notcharging',
  'nocharging',
  'uncharged',
  'idle',
  'discharging',
  'off',
  'stopped',
  'stop',
  'finished',
  'complete',
  'completed',
  'full',
  'charged',
  'chargefull',
  '未充电',
  '停止充电',
  '充电完成',
  '已充满',
  '已结束',
  '放电中',
  '未在充电',
  '充电结束',
};

const Set<String> _acTrue = <String>{
  'on',
  'open',
  'opened',
  'started',
  'start',
  'running',
  'active',
  'enabled',
  'enable',
  '开启',
  '打开',
  '运行中',
  '运行',
  '已开启',
};
const Set<String> _acFalse = <String>{
  'off',
  'closed',
  'close',
  'stopped',
  'stop',
  'inactive',
  'disabled',
  'disable',
  '关闭',
  '停止',
  '未开启',
};

const Set<String> _flagTrue = <String>{
  'on',
  'started',
  'start',
  'running',
  'active',
  'enabled',
  'enable',
  '开启',
  '打开',
  '运行中',
  '已开启',
};
const Set<String> _flagFalse = <String>{
  'off',
  'stopped',
  'stop',
  'inactive',
  'disabled',
  'disable',
  '关闭',
  '停止',
  '未开启',
};

/// 按字段语义解析布尔值；无法判断返回 null（不猜）。
bool? _parseBool(Object? value, _BoolKind kind) {
  if (value == null) return null;
  if (value is bool) return value;
  if (value is num) {
    if (!value.isFinite) return null;
    if (value == 1) return true;
    if (value == 0) return false;
    return null;
  }
  if (value is! String) return null;
  final raw = _normalizeText(value).trim();
  if (raw.isEmpty) return null;
  final numeric = double.tryParse(raw);
  if (numeric != null) {
    if (numeric == 1) return true;
    if (numeric == 0) return false;
    return null;
  }
  final s = _canon(raw);
  if (s.isEmpty) return null;
  if (_boolTrueUniversal.contains(s)) return true;
  if (_boolFalseUniversal.contains(s)) return false;
  final Set<String>? trueSet;
  final Set<String>? falseSet;
  switch (kind) {
    case _BoolKind.lock:
      trueSet = _lockTrue;
      falseSet = _lockFalse;
    case _BoolKind.closed:
      trueSet = _closedTrue;
      falseSet = _closedFalse;
    case _BoolKind.online:
      trueSet = _onlineTrue;
      falseSet = _onlineFalse;
    case _BoolKind.charging:
      trueSet = _chargingTrue;
      falseSet = _chargingFalse;
    case _BoolKind.ac:
      trueSet = _acTrue;
      falseSet = _acFalse;
    case _BoolKind.flag:
      trueSet = _flagTrue;
      falseSet = _flagFalse;
  }
  if (trueSet.contains(s)) return true;
  if (falseSet.contains(s)) return false;
  return null;
}

/// 真实 MG07 Zone 车况把四个车门/车窗分别表示为 `*OpenSts`（0=关闭，1=打开）。
/// 只有这些键全部存在且可判定时才返回总体“是否全部关闭”，避免用单门状态误判。
bool? _allClosedByOpenFlags(List<_FlatEntry> flat, List<String> keys) {
  final wanted = keys.map(_canon).toSet();
  var any = false;
  for (final entry in flat) {
    if (!wanted.contains(entry.key)) continue;
    if (entry.value is Map || entry.value is List) continue;
    final open = _parseBool(entry.value, _BoolKind.ac);
    if (open == null) return null;
    any = true;
    if (open) return false;
  }
  return any ? true : null;
}

bool? _firstBoolFlat(
  List<_FlatEntry> flat,
  List<String> keys,
  _BoolKind kind, {
  bool invert = false,
}) {
  for (final rawKey in keys) {
    final segments = _segmentsOf(rawKey);
    if (segments.isEmpty) continue;
    for (final entry in flat) {
      if (entry.key != segments.last) continue;
      if (!_pathEndsWith(entry.path, segments)) continue;
      final parsed = _parseBool(entry.value, kind);
      if (parsed != null) return invert ? !parsed : parsed;
    }
  }
  return null;
}

bool? _firstBoolInContainer(
  List<_FlatEntry> flat,
  List<String> containers,
  List<String> itemKeys,
  _BoolKind kind, {
  bool invert = false,
}) {
  final containerSet = containers.map(_canon).toSet();
  for (final rawItem in itemKeys) {
    final item = _canon(rawItem);
    if (item.isEmpty) continue;
    for (final entry in flat) {
      if (entry.key != item || entry.path.length < 2) continue;
      if (!containerSet.contains(entry.path[entry.path.length - 2])) continue;
      final parsed = _parseBool(entry.value, kind);
      if (parsed != null) return invert ? !parsed : parsed;
    }
  }
  return null;
}

// -----------------------------------------------------------------------------
// 数值类字段的单位换算
// -----------------------------------------------------------------------------

/// 电量百分比：0..100 原样；>100 且 <=1000 视为千分比 /10；其余（>1000、负数、
/// 非数值）返回 null。字符串 `%` 后缀由 `_num` 处理。
double? _percentValue(Object? raw, String hint) {
  final v = _num(raw);
  if (v == null || !v.isFinite || v < 0) return null;
  var result = v;
  if (result > 100) {
    if (result > 1000) return null;
    result = result / 10;
  }
  if (result < 0 || result > 100) return null;
  return result;
}

double? _rangeKmValue(Object? raw, String hint) {
  final v = _num(raw);
  if (v == null || !v.isFinite || v < 0 || v > 3000) return null;
  return v;
}

double? _odometerKmValue(Object? raw, String hint) {
  final v = _num(raw);
  if (v == null || !v.isFinite || v < 0 || v > 3000000) return null;
  return v;
}

double? _temperatureC(Object? raw, String hint) {
  final v = _num(raw);
  if (v == null || !v.isFinite || v < -60 || v > 100) return null;
  return v;
}

/// 剩余充电时间（分钟）。键名/路径含 second -> /60，含 hour -> *60；含义模糊的键
/// 默认按分钟；若通用键数值 > 1440（24 小时）则按秒处理。超过 7 天判为无效。
int? _remainingMinutes(Object? raw, String hint) {
  var v = _num(raw);
  if (v == null || !v.isFinite || v < 0) return null;
  final k = hint.toLowerCase();
  final isSecond =
      k.contains('second') || k.endsWith('sec') || k.endsWith('secs');
  final isHour = k.contains('hour') || k.endsWith('hr') || k.endsWith('hrs');
  final isMinute =
      k.contains('minute') || k.endsWith('min') || k.endsWith('mins');
  if (isSecond) {
    v = v / 60;
  } else if (isHour) {
    v = v * 60;
  } else if (!isMinute && v > 24 * 60) {
    v = v / 60;
  }
  if (!v.isFinite || v < 0 || v > 60 * 24 * 7) return null;
  return v.round();
}

// -----------------------------------------------------------------------------
// 胎压
// -----------------------------------------------------------------------------

/// 胎压（bar）。单位判定：
/// - 值字符串或键路径含 kpa / bar 时按该单位；
/// - 否则 > 20 视为 kPa（/100），<= 10 视为 bar，10~20 之间无法判断返回 null；
/// - 换算后合理范围 0.5..8.0 bar，保留 2 位小数。
double? _tireBar(Object? raw, String hint) {
  final v = _num(raw);
  if (v == null || !v.isFinite || v <= 0) return null;
  String? unit;
  if (raw is String) {
    final s = _normalizeText(raw).toLowerCase();
    if (s.contains('kpa')) {
      unit = 'kpa';
    } else if (s.contains('bar')) {
      unit = 'bar';
    }
  }
  if (unit == null) {
    final h = hint.toLowerCase();
    if (h.contains('kpa')) {
      unit = 'kpa';
    } else if (h.contains('bar')) {
      unit = 'bar';
    }
  }
  double bar;
  if (unit == 'kpa') {
    bar = v / 100;
  } else if (unit == 'bar') {
    bar = v;
  } else if (v > 20) {
    bar = v / 100;
  } else if (v <= 10) {
    bar = v;
  } else {
    return null;
  }
  if (!bar.isFinite || bar < 0.5 || bar > 8.0) return null;
  return _roundTo(bar, 2);
}

class _TireSet {
  const _TireSet(this.frontLeft, this.frontRight, this.rearLeft, this.rearRight);

  final double? frontLeft;
  final double? frontRight;
  final double? rearLeft;
  final double? rearRight;
}

final Map<String, List<String>> _kTireCandidates = _buildTireCandidates();

Map<String, List<String>> _buildTireCandidates() {
  const positions = <String, List<String>>{
    'fl': <String>['frontLeft', 'leftFront', 'fl', '左前', '左前轮'],
    'fr': <String>['frontRight', 'rightFront', 'fr', '右前', '右前轮'],
    'rl': <String>['rearLeft', 'leftRear', 'rl', '左后', '左后轮'],
    'rr': <String>['rearRight', 'rightRear', 'rr', '右后', '右后轮'],
  };
  const suffixes = <String>[
    'TireBar',
    'TirePressure',
    'TyrePressure',
    'TirePressureBar',
    'TirePressureKpa',
    'TyrePressureBar',
    'TyrePressureKpa',
    'Tire',
    'Tyre',
    'WheelPressure',
    'Wheel',
    'Pressure',
    'TirePressureValue',
    'TyrePressureValue',
    'Bar',
    'Kpa',
    '胎压',
    '轮胎压',
    '轮压',
  ];
  const prefixes = <String>[
    'TirePressure',
    'TyrePressure',
    'Tire',
    'Tyre',
    'WheelPressure',
    'Wheel',
  ];
  final out = <String, List<String>>{};
  positions.forEach((wheel, aliases) {
    final seen = <String>{};
    final keys = <String>[];
    void add(String key) {
      final canonical = _canon(key);
      if (canonical.isEmpty) return;
      if (seen.add(canonical)) keys.add(key);
    }

    for (final alias in aliases) {
      for (final suffix in suffixes) {
        add('$alias$suffix');
      }
    }
    for (final alias in aliases) {
      for (final prefix in prefixes) {
        add('$prefix$alias');
      }
    }
    out[wheel] = keys;
  });
  // 2026-12-30 真实 queryMappingData 字段：flTirePrs/frTirePrs/rlTirePrs/rrTirePrs（kPa）。
  const realKeys = <String, String>{
    'fl': 'flTirePrs',
    'fr': 'frTirePrs',
    'rl': 'rlTirePrs',
    'rr': 'rrTirePrs',
  };
  realKeys.forEach((wheel, key) {
    out[wheel]!.insert(0, key);
  });
  return out;
}

const Set<String> _kTireContainers = <String>{
  'tirepressure',
  'tirepressures',
  'tyrepressure',
  'tyrepressures',
  'tire',
  'tires',
  'tyre',
  'tyres',
  'tireinfo',
  'tyreinfo',
  'tirepressureinfo',
  'tyrepressureinfo',
  'tirepressuredata',
  'tyrepressuredata',
  'tirepressurevalue',
  'tyrepressurevalue',
  'wheelpressure',
  'wheelpressures',
  'wheelpressureinfo',
  'wheelpressurevalue',
  'wheelinfo',
  'wheels',
  'wheel',
  'tpms',
  'tpmsinfo',
  'tpmsdata',
  'pressureinfo',
  'tirepressurelist',
  'tyrepressurelist',
  'tirelist',
  'tyrelist',
  'tirepressureslist',
  'tyrepressureslist',
  '胎压',
  '轮胎压力',
  '胎压信息',
  '胎压监测',
  '胎压数据',
  '轮胎胎压',
};

const Set<String> _kTireLeafKeys = <String>{
  'pressure',
  'value',
  'bar',
  'kpa',
  'tirepressure',
  'tyrepressure',
  'pressurevalue',
  'val',
  'tirebar',
  'tyrebar',
  'tirekpa',
  'tyrekpa',
  'pressurebar',
  'pressurekpa',
  'tirepressurevalue',
  'tyrepressurevalue',
};

const Set<String> _kTireListPositionKeys = <String>{
  'position',
  'name',
  'wheel',
  'location',
  'pos',
  'index',
  'tireposition',
  'tyreposition',
  'wheelposition',
  'tirename',
  'tyrename',
  'positionname',
  'desc',
  'description',
  'label',
  'key',
  'code',
  'no',
  'num',
  'id',
  'order',
  'type',
  'positiontype',
  'wheelname',
  'tireindex',
  'tyreindex',
  'positiondesc',
};

const Set<String> _kTireListValueKeys = <String>{
  'pressure',
  'tirepressure',
  'tyrepressure',
  'pressurevalue',
  'value',
  'bar',
  'kpa',
  'tirebar',
  'tyrebar',
  'tirekpa',
  'tyrekpa',
  'val',
  'press',
  'pressurebar',
  'pressurekpa',
  'p',
  'tirepressurevalue',
  'tyrepressurevalue',
};

/// 将位置 token（FL / frontLeft / 左前 / 1..4 等）映射为 'fl'/'fr'/'rl'/'rr'。
String? _wheelFromToken(String rawToken) {
  final token = _canon(rawToken);
  if (token.isEmpty) return null;
  final numeric = int.tryParse(token);
  if (numeric != null) {
    switch (numeric) {
      case 1:
        return 'fl';
      case 2:
        return 'fr';
      case 3:
        return 'rl';
      case 4:
        return 'rr';
      default:
        return null;
    }
  }
  const frontLeft = <String>{
    'fl',
    'lf',
    'frontleft',
    'leftfront',
    'frontlefttire',
    'frontlefttyre',
    'frontleftwheel',
    'leftfronttire',
    'leftfronttyre',
    'leftfrontwheel',
    '左前',
    '左前轮',
    '左前轮胎',
    '左前轮轮胎',
    '前左',
    '前左轮',
  };
  const frontRight = <String>{
    'fr',
    'rf',
    'frontright',
    'rightfront',
    'frontrighttire',
    'frontrighttyre',
    'frontrightwheel',
    'rightfronttire',
    'rightfronttyre',
    'rightfrontwheel',
    '右前',
    '右前轮',
    '右前轮胎',
    '右前轮轮胎',
    '前右',
    '前右轮',
  };
  const rearLeft = <String>{
    'rl',
    'lr',
    'rearleft',
    'leftrear',
    'rearlefttire',
    'rearlefttyre',
    'rearleftwheel',
    'leftreartire',
    'leftreartyre',
    'leftrearwheel',
    '左后',
    '左后轮',
    '左后轮胎',
    '左后轮轮胎',
    '后左',
    '后左轮',
  };
  const rearRight = <String>{
    'rr',
    'rb',
    'rearright',
    'rightrear',
    'rearrighttire',
    'rearrighttyre',
    'rearrightwheel',
    'rightreartire',
    'rightreartyre',
    'rightrearwheel',
    '右后',
    '右后轮',
    '右后轮胎',
    '右后轮轮胎',
    '后右',
    '后右轮',
  };
  if (frontLeft.contains(token)) return 'fl';
  if (frontRight.contains(token)) return 'fr';
  if (rearLeft.contains(token)) return 'rl';
  if (rearRight.contains(token)) return 'rr';
  return null;
}

double? _firstTireFromFlat(
  List<_FlatEntry> flat,
  List<String> candidates,
) {
  for (final rawKey in candidates) {
    final segments = _segmentsOf(rawKey);
    if (segments.isEmpty) continue;
    for (final entry in flat) {
      if (entry.key != segments.last) continue;
      if (!_pathEndsWith(entry.path, segments)) continue;
      final reading = _tireBar(entry.value, entry.path.join('.'));
      if (reading != null) return reading;
    }
  }
  return null;
}

_TireSet _parseTires(List<_FlatEntry> flat) {
  final readings = <String, double?>{'fl': null, 'fr': null, 'rl': null, 'rr': null};

  // 1) 平铺候选键（frontLeftTirePressure / tirePressureFrontLeft / 左前胎压 ...）。
  for (final wheel in readings.keys) {
    readings[wheel] = _firstTireFromFlat(flat, _kTireCandidates[wheel]!);
  }

  // 2) 容器映射：
  //    A. {tirePressure: {frontLeft: 240}}
  //    B. {tirePressure: {frontLeft: {pressure: 240}}}
  for (final entry in flat) {
    if (entry.path.length < 2) continue;
    final parent = entry.path[entry.path.length - 2];
    if (_kTireContainers.contains(parent)) {
      final wheel = _wheelFromToken(entry.key);
      if (wheel != null && readings[wheel] == null) {
        final reading = _tireBar(entry.value, entry.path.join('.'));
        if (reading != null) readings[wheel] = reading;
      }
    }
    if (entry.path.length >= 3) {
      final container = entry.path[entry.path.length - 3];
      if (_kTireContainers.contains(container) &&
          _kTireLeafKeys.contains(entry.key)) {
        final wheel = _wheelFromToken(entry.path[entry.path.length - 2]);
        if (wheel != null && readings[wheel] == null) {
          final reading = _tireBar(entry.value, entry.path.join('.'));
          if (reading != null) readings[wheel] = reading;
        }
      }
    }
  }

  // 3) 列表形式：tireList / tyres / tpms 等为 List<Map>。
  for (final entry in flat) {
    if (!_kTireContainers.contains(entry.key)) continue;
    final value = entry.value;
    if (value is! List) continue;
    for (final item in value) {
      final map = _asMap(item);
      if (map == null) continue;
      String? wheel;
      for (final itemEntry in map.entries) {
        if (!_kTireListPositionKeys.contains(_canon(itemEntry.key))) continue;
        final token = _stringToken(itemEntry.value);
        if (token == null) continue;
        final candidate = _wheelFromToken(token);
        if (candidate != null) {
          wheel = candidate;
          break;
        }
      }
      if (wheel == null || readings[wheel] != null) continue;
      for (final itemEntry in map.entries) {
        if (!_kTireListValueKeys.contains(_canon(itemEntry.key))) continue;
        final reading = _tireBar(
          itemEntry.value,
          '${_canon(itemEntry.key)} ${_canon(entry.key)}',
        );
        if (reading != null) {
          readings[wheel] = reading;
          break;
        }
      }
    }
  }

  return _TireSet(readings['fl'], readings['fr'], readings['rl'], readings['rr']);
}

// -----------------------------------------------------------------------------
// 门/窗/后备箱的“全部关闭”判定（容器为 Map 或 List 时）
// -----------------------------------------------------------------------------

const Set<String> _closedOpenKeys = <String>{
  'open',
  'isopen',
  'opened',
  'ajar',
  'dooropen',
  'windowopen',
  'trunkopen',
  'isdooropen',
  'iswindowopen',
  'istrunkopen',
  'openstatus',
  'dooropenstatus',
  'windowopenstatus',
  'trunkopenstatus',
  'isopened',
};

const Set<String> _closedDirectKeys = <String>{
  'closed',
  'isclosed',
  'close',
  'shut',
  'status',
  'state',
  'value',
  'flag',
  'closedstate',
  'closedstatus',
  'statusdesc',
  'doorstatus',
  'doorsstatus',
  'windowstatus',
  'windowsstatus',
  'trunkstatus',
  'doorstate',
  'windowstate',
  'trunkstate',
  'doorclosed',
  'doorsclosed',
  'windowclosed',
  'windowsclosed',
  'trunkclosed',
  'doorclose',
  'windowclose',
  'trunkclose',
  'closestatus',
  'closestate',
  '关闭状态',
  '状态',
};

bool _isClosedPositionKey(String key) {
  const tokens = <String>[
    'frontleft',
    'frontright',
    'rearleft',
    'rearright',
    'leftfront',
    'rightfront',
    'leftrear',
    'rightrear',
    'front',
    'rear',
    'left',
    'right',
    'fl',
    'fr',
    'rl',
    'rr',
    'lf',
    'rf',
    'lr',
    'rb',
    'door',
    'doors',
    'window',
    'windows',
    'trunk',
    'tailgate',
    '左前',
    '右前',
    '左后',
    '右后',
    '前门',
    '后门',
    '车门',
    '车窗',
    '后备箱',
    '尾门',
    '行李箱',
    '左',
    '右',
  ];
  if (tokens.contains(key)) return true;
  for (final token in tokens) {
    if (token.length >= 3 && key.contains(token)) return true;
  }
  return false;
}

void _collectClosed(Object? value, List<bool> out, int depth) {
  if (depth > 4) return;
  if (value is List) {
    for (final item in value) {
      if (item is Map || item is List) {
        _collectClosed(item, out, depth + 1);
      } else {
        final parsed = _parseBool(item, _BoolKind.closed);
        if (parsed != null) out.add(parsed);
      }
    }
    return;
  }
  if (value is! Map) return;
  final map = _asMap(value);
  if (map == null) return;
  map.forEach((rawKey, child) {
    final key = _canon(rawKey);
    if (key.isEmpty) return;
    if (child is Map || child is List) {
      _collectClosed(child, out, depth + 1);
      return;
    }
    if (_closedOpenKeys.contains(key)) {
      final open = _parseBool(child, _BoolKind.ac);
      if (open != null) out.add(!open);
      return;
    }
    if (_closedDirectKeys.contains(key) || _isClosedPositionKey(key)) {
      final parsed = _parseBool(child, _BoolKind.closed);
      if (parsed != null) out.add(parsed);
    }
  });
}

bool? _closedFromContainers(
  List<_FlatEntry> flat,
  Set<String> containers,
) {
  final values = <bool>[];
  for (final entry in flat) {
    if (!containers.contains(entry.key)) continue;
    final value = entry.value;
    if (value is Map || value is List) {
      _collectClosed(value, values, 0);
    } else {
      final parsed = _parseBool(value, _BoolKind.closed);
      if (parsed != null) values.add(parsed);
    }
  }
  if (values.isEmpty) return null;
  return values.every((v) => v);
}

const Set<String> _kDoorContainers = <String>{
  'door',
  'doors',
  'doorinfo',
  'doorsinfo',
  'doorstatus',
  'doorstate',
  'doorstates',
  'doorsstate',
  'doorsstates',
  'doorlist',
  'doorslist',
  'cardoor',
  'cardoors',
  'vehicledoor',
  'vehicledoors',
};

const Set<String> _kWindowContainers = <String>{
  'window',
  'windows',
  'windowinfo',
  'windowsinfo',
  'windowstatus',
  'windowstate',
  'windowstates',
  'windowsstate',
  'windowsstates',
  'windowlist',
  'windowslist',
  'carwindow',
  'carwindows',
  'vehiclewindow',
  'vehiclewindows',
};

const Set<String> _kTrunkContainers = <String>{
  'trunk',
  'trunkinfo',
  'trunkstatus',
  'trunkstate',
  'trunkdoor',
  'trunkdoorinfo',
  'trunkdoorstatus',
  'trunkdoorstate',
  'tailgate',
  'tailgateinfo',
  'tailgatestatus',
  'tailgatestate',
  'backdoor',
  'backdoorinfo',
  'backdoorstatus',
  'luggage',
  'luggagecompartment',
  '后备箱',
  '尾门',
  '行李箱',
  '后备箱信息',
  '尾门信息',
};

// -----------------------------------------------------------------------------
// 车况候选键
// -----------------------------------------------------------------------------

const List<String> _kBatteryPercent = <String>[
  // 2026-12-30 真实 queryMappingData 字段（bmsPackSOCDsp 实测 90.7，已是百分比）。
  'bmsPackSOCDsp',
  'soc',
  'socPercent',
  'socValue',
  'batterySoc',
  'batterySOC',
  'batteryPercent',
  'batteryPercentage',
  'batteryLevel',
  'batteryLevelPercent',
  'batteryPercentValue',
  'batteryChargePercent',
  'batteryCapacityPercent',
  'batteryRemain',
  'batteryRemaining',
  'batteryRemainingPercent',
  'remainingBattery',
  'remainingBatteryPercent',
  'remainingPower',
  'powerPercent',
  'powerPercentage',
  'powerBatteryPercent',
  'powerBatterySoc',
  'electricityPercent',
  'electricPercent',
  'elecPercent',
  'chargePercent',
  'batteryEnergyPercent',
  'batteryPowerPercent',
  'batteryValue',
  'batteryRatio',
  'socRate',
  'battery',
  'battery.percent',
  'battery.percentage',
  'battery.level',
  'battery.value',
  'battery.soc',
  'battery.remaining',
  'batteryInfo.percent',
  'batteryInfo.percentage',
  'batteryInfo.level',
  'batteryInfo.value',
  'batteryInfo.soc',
  'batteryData.percent',
  'batteryData.level',
  'batteryData.soc',
  'batteryData.value',
  'batteryManagement.soc',
  'batteryManagement.percent',
  'powerBattery.percent',
  'powerBattery.level',
  'powerBattery.soc',
  'powerBatteryInfo.soc',
  'bms.soc',
  'bms.percent',
  'bms.level',
  'ev.battery.percent',
  'ev.battery.soc',
  'vehicle.battery.percent',
  'vehicle.battery.soc',
  'vehicle.battery.level',
  'status.batteryPercent',
  'status.batteryLevel',
  'status.soc',
  'status.battery.percent',
  'status.battery.soc',
  'power.batteryPercent',
  'power.batteryLevel',
  'power.battery.percent',
  'power.battery.soc',
  'electrical.soc',
  'electrical.percent',
  'electric.soc',
  'electric.percent',
  'energy.batteryPercent',
  'energy.soc',
];

const List<String> _kRangeKm = <String>[
  // 2026-12-30 真实 queryMappingData 字段（vehElecRng 实测 467 km）。
  'vehElecRng',
  'vehActuElecRng',
  'vehCltcElecRng',
  'vehWltcElecRng',
  'rmnDrvngDist',
  'cltcRmnDrvngDist',
  'wltcRmnDrvngDist',
  'rangeKm',
  'remainingRange',
  'enduranceMileage',
  'rangeMileage',
  'batteryRange',
  'batteryRangeKm',
  'electricRange',
  'pureElectricRange',
  'remainingMileage',
  'remainRange',
  'remainMileage',
  'residualRange',
  'availableRange',
  'drivingRange',
  'cruisingRange',
  'batteryEndurance',
  'endurance',
  'remainEndurance',
  'remainingEndurance',
  'continueMileage',
  'continueRange',
  'mileageRange',
  'evRange',
  'electricMileage',
  'remainElectricMileage',
  'displayRange',
  'rangeDisplay',
  'batteryRemainingMileage',
  'powerRange',
  'rangeValue',
  'rangeKmValue',
  'range',
  'totalRange',
  'battery.range',
  'battery.remainingRange',
  'battery.endurance',
  'battery.mileage',
  'batteryInfo.range',
  'batteryInfo.remainingRange',
  'batteryInfo.endurance',
  'batteryData.range',
  'batteryData.endurance',
  'rangeInfo.range',
  'rangeInfo.remainingRange',
  'rangeInfo.value',
  'rangeInfo.endurance',
  'endurance.range',
  'endurance.value',
  'vehicle.range',
  'vehicle.remainingRange',
  'vehicle.endurance',
  'status.range',
  'ev.range',
  'power.range',
];

const List<String> _kOdometerKm = <String>[
  // 2026-12-30 真实 queryMappingData 字段（vehOdo 实测 996 km）。
  'vehOdo',
  'odometerKm',
  'odometer',
  'odometerMileage',
  'totalMileage',
  'totalMileageKm',
  'totalOdometer',
  'totalOdometerKm',
  'mileage',
  'totalDistance',
  'totalTravelMileage',
  'totalDrivingMileage',
  'accumulatedMileage',
  'accumMileage',
  'accumulatedDistance',
  'totalKm',
  'vehicleMileage',
  'mileageTotal',
  'odo',
  'odoKm',
  'odometerValue',
  'mileageValue',
  'totalMileageValue',
  'sumMileage',
  'vehicleOdometer',
  'mileageOdometer',
  'totalMileageNum',
  'odometerTotal',
  'drivingMileageTotal',
  'odometer.value',
  'odometer.totalMileage',
  'odometer.mileage',
  'mileage.total',
  'mileage.totalMileage',
  'mileage.value',
  'mileageInfo.totalMileage',
  'mileageInfo.total',
  'mileageInfo.value',
  'mileageInfo.mileage',
  'odometerInfo.value',
  'odometerInfo.totalMileage',
  'odometerInfo.mileage',
  'vehicle.odometer',
  'vehicle.totalMileage',
  'vehicle.mileage',
  'vehicle.mileage.total',
  'vehicle.odometer.value',
  'status.odometer',
  'status.totalMileage',
  'vehicleStatus.odometer',
  'vehicleStatus.totalMileage',
  'vehicleData.totalMileage',
  'vehicleData.mileage',
  'vehicleData.odometer',
];

const List<String> _kExteriorTemp = <String>[
  // 2026-12-30 真实 queryMappingData 字段（acAmbtTem 实测 15℃）。
  'acAmbtTem',
  'exteriorTempC',
  'exteriorTemperature',
  'exteriorTemp',
  'outsideTemperature',
  'outsideTemp',
  'outdoorTemperature',
  'outdoorTemp',
  'externalTemperature',
  'externalTemp',
  'ambientTemperature',
  'ambientTemp',
  'envTemperature',
  'envTemp',
  'environmentTemperature',
  'environmentTemp',
  'enviromentTemperature',
  'outTemp',
  'outsideTempC',
  'outsideTemperatureC',
  'exteriorTemperatureC',
  'ambientTempC',
  'ambientTemperatureC',
  'carExteriorTemperature',
  '车外温度',
  '外部温度',
  '室外温度',
  '环境温度',
  'temperature.exterior',
  'temperature.outside',
  'temperature.outdoor',
  'temperature.external',
  'temperature.ambient',
  'temperatures.exterior',
  'temperatures.outside',
  'temp.exterior',
  'temp.outside',
  'temperatureInfo.exterior',
  'temperatureInfo.outside',
  'temperatureInfo.outsideTemp',
  'tempInfo.exterior',
  'tempInfo.outside',
  'climate.outsideTemp',
  'climate.exteriorTemp',
  'environment.temperature',
  'environment.outside',
  'ambient.temperature',
];

const List<String> _kInteriorTemp = <String>[
  // 2026-12-30 真实 queryMappingData 字段（acInCarTem 实测 16.5℃）。
  'acInCarTem',
  'interiorTempC',
  'interiorTemperature',
  'interiorTemp',
  'insideTemperature',
  'insideTemp',
  'indoorTemperature',
  'indoorTemp',
  'inTemperature',
  'inTemp',
  'innerTemperature',
  'innerTemp',
  'cabinTemperature',
  'cabinTemp',
  'cabTemperature',
  'cabTemp',
  'vehicleInteriorTemperature',
  'interiorTemperatureC',
  'insideTempC',
  '车内温度',
  '内部温度',
  '车厢温度',
  '座舱温度',
  'temperature.interior',
  'temperature.inside',
  'temperature.indoor',
  'temperature.cabin',
  'temperature.in',
  'temperatures.interior',
  'temperatures.inside',
  'temp.interior',
  'temp.inside',
  'temperatureInfo.interior',
  'temperatureInfo.inside',
  'temperatureInfo.insideTemp',
  'temperatureInfo.cabin',
  'tempInfo.interior',
  'tempInfo.inside',
  'climate.insideTemp',
  'climate.interiorTemp',
  'cabin.temperature',
  'cabin.temp',
];

const List<String> _kTempContainers = <String>[
  'temperature',
  'temperatures',
  'temp',
  'temperatureinfo',
  'tempinfo',
  'temperaturedata',
  'tempdata',
  'temperaturevalues',
  'environment',
  'environmentinfo',
  'ambient',
  'ambientinfo',
  'climate',
  'climateinfo',
  'cabin',
  'cabinininfo',
  'cabininfo',
  'vehicleenvironment',
  'env',
  'envinfo',
  'weather',
  'outsideinfo',
  'interiorinfo',
  'exteriorinfo',
];

const List<String> _kExteriorTempItems = <String>[
  'exterior',
  'outside',
  'outdoor',
  'external',
  'ambient',
  'out',
  'env',
  'environment',
  'exteriorTemp',
  'exteriorTemperature',
  'outsideTemp',
  'outsideTemperature',
  'outdoorTemp',
  'outdoorTemperature',
  'externalTemp',
  'externalTemperature',
  'ambientTemp',
  'ambientTemperature',
  'envTemp',
  'envTemperature',
  '车外温度',
  '室外温度',
  '外部温度',
  '环境温度',
];

const List<String> _kInteriorTempItems = <String>[
  'interior',
  'inside',
  'indoor',
  'in',
  'inner',
  'cabin',
  'cab',
  'interiorTemp',
  'interiorTemperature',
  'insideTemp',
  'insideTemperature',
  'indoorTemp',
  'indoorTemperature',
  'innerTemp',
  'innerTemperature',
  'cabinTemp',
  'cabinTemperature',
  'inTemp',
  'inTemperature',
  '车内温度',
  '座舱温度',
  '内部温度',
  '车厢温度',
];

const List<String> _kLocked = <String>[
  'isLocked',
  'locked',
  'lockStatus',
  'lockState',
  'doorLockStatus',
  'doorLockState',
  'centralLock',
  'centralLockStatus',
  'centralLockState',
  'carLockStatus',
  'carLockState',
  'vehicleLockStatus',
  'vehicleLockState',
  'lockStatusValue',
  'lockSts',
  'lockFlag',
  'doorLock',
  'doorLockFlag',
  'isDoorLocked',
  'isCarLocked',
  'carLocked',
  'vehicleLocked',
  'lock',
  '车门锁状态',
  '车锁状态',
  '锁车状态',
  '门锁状态',
  '中控锁状态',
  '是否锁车',
  '车辆锁状态',
  '门锁',
];

const List<String> _kLockContainers = <String>[
  'lock',
  'lockinfo',
  'lockstatus',
  'lockstate',
  'doorlock',
  'doorlockinfo',
  'doorlockstatus',
  'centrallock',
  'centrallockinfo',
  'carlock',
  'vehiclelock',
  'lockdata',
  'lockdetail',
  'lockmodule',
];

const List<String> _kLockItems = <String>[
  'status',
  'state',
  'value',
  'locked',
  'isLocked',
  'lockStatus',
  'lockState',
  'flag',
  'closed',
  'sts',
];

const List<String> _kDoorClosed = <String>[
  'doorsClosed',
  'doorClosed',
  'isDoorsClosed',
  'allDoorsClosed',
  'doorsClose',
  'doorClose',
  'doorClosedState',
  'doorsClosedState',
  'doorClosedStatus',
  'doorsClosedStatus',
  'doorCloseStatus',
  'isDoorClosed',
  'doorClosedFlag',
  'allDoorClosed',
  'allDoorsClose',
  'doorClosedStatusValue',
  'doorsClosedFlag',
  'doorsState',
  'doorState',
  'doorsStatus',
  'doorStatus',
  'doorStates',
  'doorsStates',
  '车门状态',
  '车门关闭状态',
  '车门是否关闭',
  '四门状态',
  '车门',
  '四门',
];

const List<String> _kDoorOpen = <String>[
  'doorsOpen',
  'doorOpen',
  'isDoorsOpen',
  'isDoorOpen',
  'anyDoorOpen',
  'doorOpened',
  'doorsOpened',
  'doorOpenStatus',
  'doorsOpenStatus',
  'anyDoorOpened',
  '车门是否打开',
  '车门打开状态',
];

const List<String> _kWindowClosed = <String>[
  'windowsClosed',
  'windowClosed',
  'isWindowsClosed',
  'allWindowsClosed',
  'windowClose',
  'windowsClose',
  'windowClosedState',
  'windowsClosedState',
  'windowClosedStatus',
  'windowsClosedStatus',
  'windowCloseStatus',
  'isWindowClosed',
  'windowClosedFlag',
  'allWindowClosed',
  'allWindowsClose',
  'windowClosedStatusValue',
  'windowsClosedFlag',
  'windowsState',
  'windowState',
  'windowsStatus',
  'windowStatus',
  'windowStates',
  'windowsStates',
  '车窗状态',
  '车窗关闭状态',
  '车窗是否关闭',
  '四窗状态',
  '车窗',
  '窗户状态',
];

const List<String> _kWindowOpen = <String>[
  'windowsOpen',
  'windowOpen',
  'isWindowsOpen',
  'isWindowOpen',
  'anyWindowOpen',
  'windowOpened',
  'windowsOpened',
  'windowOpenStatus',
  'windowsOpenStatus',
  'anyWindowOpened',
  '车窗是否打开',
  '车窗打开状态',
];

const List<String> _kTrunkClosed = <String>[
  'trunkClosed',
  'trunkClose',
  'isTrunkClosed',
  'trunkClosedState',
  'trunkCloseStatus',
  'trunkClosedStatus',
  'trunkClosedFlag',
  'trunkClosedStatusValue',
  'trunkState',
  'trunkStatus',
  'trunkDoorClosed',
  'trunkDoorState',
  'trunkDoorStatus',
  'tailgateClosed',
  'tailgateClose',
  'isTailgateClosed',
  'tailgateState',
  'tailgateStatus',
  'backDoorClosed',
  'backDoorStatus',
  '后备箱状态',
  '后备箱关闭状态',
  '尾门状态',
  '行李箱状态',
  '后备箱',
  '尾门',
];

const List<String> _kTrunkOpen = <String>[
  'trunkOpen',
  'isTrunkOpen',
  'trunkOpened',
  'trunkOpenStatus',
  'tailgateOpen',
  'isTailgateOpen',
  'tailgateOpened',
  'trunkDoorOpen',
  '后备箱打开状态',
  '尾门打开状态',
];

const List<String> _kOnline = <String>[
  'isOnline',
  'online',
  'onlineStatus',
  'onlineState',
  'onlineFlag',
  'onlineSts',
  'vehicleOnline',
  'vehicleOnlineStatus',
  'vehicleOnlineState',
  'carOnline',
  'isVehicleOnline',
  'tboxOnline',
  'tBoxOnline',
  'terminalOnline',
  'deviceOnline',
  'isConnected',
  'connected',
  'connectStatus',
  'connectionStatus',
  'networkStatus',
  'netStatus',
  'linkStatus',
  'onlineDesc',
  '在线状态',
  '是否在线',
  '车辆在线状态',
];

const List<String> _kOnlineContainers = <String>[
  'online',
  'onlineinfo',
  'network',
  'networkinfo',
  'networkstate',
  'connect',
  'connection',
  'connectinfo',
  'tbox',
  'tboxinfo',
  'vehicleonline',
];

const List<String> _kOnlineItems = <String>[
  'status',
  'state',
  'value',
  'online',
  'isOnline',
  'flag',
  'connected',
  'netStatus',
  'onlineStatus',
  'isConnected',
];

const List<String> _kCharging = <String>[
  'isCharging',
  'charging',
  'isCharge',
  'chargeFlag',
  'chargingFlag',
  'chargeStatus',
  'chargingStatus',
  'chargeState',
  'chargingState',
  'chargingSts',
  'chargeSts',
  'carCharging',
  'vehicleCharging',
  'isChargingStatus',
  'chargeStatusValue',
  'chargeStateValue',
  'chargingStatusValue',
  '充电状态',
  '是否充电',
  '充电中',
  '正在充电',
];

const List<String> _kChargingContainers = <String>[
  'charging',
  'charge',
  'charginginfo',
  'chargeinfo',
  'chargedata',
  'chargingdata',
  'chargestatus',
  'chargingstatus',
  'chargestate',
  'chargingstate',
];

const List<String> _kChargingItems = <String>[
  'status',
  'state',
  'value',
  'charging',
  'isCharging',
  'chargeStatus',
  'chargingStatus',
  'flag',
  'chargingFlag',
  'chargeState',
  'chargingState',
];

const List<String> _kBatteryChargingContainers = <String>[
  'battery',
  'batteryinfo',
  'bms',
  'batterystatus',
  'ev',
  'evinfo',
  'powerbattery',
];

const List<String> _kBatteryChargingItems = <String>[
  'charging',
  'isCharging',
  'chargeStatus',
  'chargingStatus',
  'chargingState',
  'chargeState',
  'chargeFlag',
  'chargingFlag',
];

const List<String> _kAcOn = <String>[
  'isAcOn',
  'acOn',
  'acStatus',
  'acState',
  'acFlag',
  'acSwitch',
  'acSwitchStatus',
  'acPowerStatus',
  'acPower',
  'airConditioningStatus',
  'airConditioningOn',
  'airConditionerStatus',
  'airConditionerOn',
  'airConditionStatus',
  'airConditionOn',
  'climateStatus',
  'hvacStatus',
  'isAcOnStatus',
  'acWorkingStatus',
  'acRunStatus',
  '空调状态',
  '空调开关',
  '空调是否开启',
  'ac',
];

const List<String> _kAcContainers = <String>[
  'ac',
  'acinfo',
  'acstatus',
  'acstate',
  'aircondition',
  'airconditioner',
  'airconditioning',
  'airconditioninfo',
  'climate',
  'climateinfo',
  'hvac',
  'hvacinfo',
  'acdata',
  'airconditiondata',
  'climatecontrol',
  'climatecontrolinfo',
];

const List<String> _kAcItems = <String>[
  'status',
  'state',
  'value',
  'on',
  'isOn',
  'isAcOn',
  'acOn',
  'power',
  'powerStatus',
  'switch',
  'switchStatus',
  'flag',
  'running',
  'open',
  'isRunning',
  'acStatus',
  'acState',
  'workingStatus',
];

const List<String> _kChargingRemaining = <String>[
  // 2026-12-30 真实 queryMappingData 字段（chrgngRmnngTime）。
  'chrgngRmnngTime',
  'chargingRemainingMinutes',
  'remainingChargingMinutes',
  'chargeRemainingMinutes',
  'chargingRemainMinutes',
  'remainingChargeMinutes',
  'chargeRemainMinutes',
  'chargingRemainingMin',
  'chargeRemainingMin',
  'remainingChargingMin',
  'remainChargingMinutes',
  'chargeRemainMin',
  'chargingTimeRemainingMinutes',
  'remainingTimeMinutes',
  'chargeTimeRemainingMinutes',
  'chargingRemainingHours',
  'remainingChargingHours',
  'chargeRemainingHours',
  'chargingRemainHours',
  'remainingChargeHours',
  'chargingRemainingSeconds',
  'remainingChargingSeconds',
  'chargeRemainingSeconds',
  'chargingRemainSeconds',
  'remainingChargeSeconds',
  'chargingRemainingTime',
  'remainingChargingTime',
  'chargeRemainingTime',
  'remainingChargeTime',
  'chargingTimeRemaining',
  'chargeTimeRemaining',
  'chargingRemainTime',
  'chargeRemainTime',
  'remainChargingTime',
  'remainChargeTime',
  'chargeRemain',
  'chargingRemain',
  'timeToFullCharge',
  'timeToFull',
  'remainingFullChargeTime',
  'chargeTimeLeft',
  'chargingTimeLeft',
  'remainingTime',
  'remainTime',
  'timeRemaining',
];

const List<String> _kChargingRemainingContainers = <String>[
  'charging',
  'charge',
  'charginginfo',
  'chargeinfo',
  'chargedata',
  'chargingdata',
  'chargestatus',
  'chargingstatus',
];

const List<String> _kChargingRemainingItems = <String>[
  'remainingTime',
  'remainingMinutes',
  'timeRemaining',
  'remainTime',
  'timeToFull',
  'timeToFullCharge',
  'remaining',
  'duration',
  'remainingHours',
  'remainingSeconds',
];

const List<String> _kChargingPower = <String>[
  'chargingPowerKw',
  'chargingPower',
  'chargePowerKw',
  'chargePower',
  'chargingKw',
  'chargeKw',
  'chargingPowerValue',
  'chargePowerValue',
  'chargingRateKw',
  'chargeRateKw',
  'chargingRate',
  'chargeRate',
  'chargingPowerNow',
  'chargePowerNow',
  'currentChargingPower',
  'acChargingPower',
  'dcChargingPower',
  'chargingWatt',
  'chargingPowerW',
  'chargePowerW',
  'chargeWatt',
  'chargingPowers',
  'chargingPowerOutput',
  'chargePowerOutput',
  'charging.power',
  'charge.power',
  'chargingInfo.power',
  'chargeInfo.power',
  'charging.powerKw',
  'charge.powerKw',
  'chargingData.power',
  'chargeData.power',
  'charging.powerValue',
  'charge.powerValue',
];

const List<String> _kChargingPowerContainers = <String>[
  'charging',
  'charge',
  'charginginfo',
  'chargeinfo',
  'chargedata',
  'chargingdata',
  'chargestatus',
  'chargingstatus',
  'charger',
  'chargerinfo',
];

const List<String> _kChargingPowerItems = <String>[
  'power',
  'powerKw',
  'powerValue',
  'kw',
  'watt',
  'chargingPower',
  'chargePower',
  'powerW',
  'rate',
  'chargingRate',
];

const List<String> _kChargeStateRaw = <String>[
  // 2026-12-30 真实 queryMappingData 字段（bmsChrgSts；0=未充电）。
  'bmsChrgSts',
  'chargeState',
  'chargeStateRaw',
  'chargeStatus',
  'chargingState',
  'chargingStatus',
  'chargeSts',
  'chargingSts',
  'chargeStateCode',
  'chargeStateName',
  'chargeStateDesc',
  'chargeStatusName',
  'chargeStatusDesc',
  'chargeStateValue',
  '充电状态',
  '充电状态值',
];

const List<String> _kPowerModeRaw = <String>[
  'sysPwrMd',
  'powerMode',
  'powerModeRaw',
  'powerModeCode',
  'powerModeName',
  'powerModeDesc',
  'powerModeStatus',
  'powerModeSts',
  'powerState',
  'powerStatus',
  'powerStateRaw',
  'powerSts',
  'vehiclePowerMode',
  'vehiclePowerState',
  'vehiclePowerStatus',
  'carPowerMode',
  'carPowerState',
  'ignitionState',
  'ignitionStatus',
  'accStatus',
  'runningState',
  'startState',
  '电源模式',
  '车辆电源模式',
  '电源状态',
  '车辆电源状态',
  '上电状态',
];

const List<String> _kStatusUpdatedAt = <String>[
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
  'update.value',
  'update.time',
  'update.timestamp',
  'updateInfo.time',
  'updateInfo.updateTime',
  'updateInfo.value',
  'time.value',
  'timestamp.value',
  'statusTime.value',
  'statusTime.time',
  'vehicleStatus.updateTime',
  'vehicleStatus.updatedAt',
  'status.updateTime',
  'status.updatedAt',
  'dataTime.value',
  'baseInfo.updateTime',
  'vehicle.updateTime',
  'report.time',
  'report.updateTime',
];

const List<String> _kStatusUpdatedAtContainers = <String>[
  'update',
  'updateinfo',
  'time',
  'timestamp',
  'timestamps',
  'statustime',
  'updatetime',
  'updatetimeinfo',
  'reporttime',
  'datatime',
  'timeinfo',
];

const List<String> _kStatusUpdatedAtItems = <String>[
  'time',
  'value',
  'timestamp',
  'updateTime',
  'updatedAt',
  'date',
  'ts',
];

// -----------------------------------------------------------------------------
// 入口
// -----------------------------------------------------------------------------

VehicleStatus _parseVehicleStatus(Map<String, dynamic> envelope) {
  final env = _decodeEnvelope(envelope);
  if (!env.hasData) {
    // isHasData == 0 / data == null / 空载荷：保留解包后的 raw（如有），所有业务字段为 null。
    return VehicleStatus(raw: env.raw);
  }
  final data = env.raw;
  final flat = _flattenStatusPayload(data);
  final tires = _parseTires(flat);
  final doorsClosedFromFlags = _allClosedByOpenFlags(
    flat,
    const <String>[
      'flDoorOpenSts',
      'frDoorOpenSts',
      'rlDoorOpenSts',
      'rrDoorOpenSts',
    ],
  );
  final windowsClosedFromFlags = _allClosedByOpenFlags(
    flat,
    const <String>[
      'flWndOpenSts',
      'frWndOpenSts',
      'rlWndOpenSts',
      'rrWndOpenSts',
    ],
  );

  // 2026-12-31 真实字段字典（docs/QUERY_MAPPING_DATA_FIELDS.md）：
  // 这些平台字段名是确定值，优先于通用候选键解析。
  int? intField(String key) => _firstParsed<int>(
        flat,
        <String>[key],
        (Object? raw, String hint) {
          final n = _num(raw);
          return n == null || !n.isFinite ? null : n.round();
        },
      );
  double? doubleField(String key) => _firstParsed<double>(
        flat,
        <String>[key],
        (Object? raw, String hint) => _num(raw),
      );
  String? stringField(String key) =>
      _firstParsed<String>(flat, <String>[key], _stateToken);

  final batteryPercent =
      _firstParsed<double>(flat, _kBatteryPercent, _percentValue);
  final rangeKm = _firstParsed<double>(flat, _kRangeKm, _rangeKmValue);
  final odometerKm =
      _firstParsed<double>(flat, _kOdometerKm, _odometerKmValue);

  final exteriorTempC =
      _firstParsed<double>(flat, _kExteriorTemp, _temperatureC) ??
          _firstParsedInContainer<double>(
            flat,
            _kTempContainers,
            _kExteriorTempItems,
            _temperatureC,
          );
  final interiorTempC =
      _firstParsed<double>(flat, _kInteriorTemp, _temperatureC) ??
          _firstParsedInContainer<double>(
            flat,
            _kTempContainers,
            _kInteriorTempItems,
            _temperatureC,
          );

  // vehLckSts：0/1=已解锁，其余（常见 3）=已锁；官方小组件反向判断有误，不照抄。
  final vehLckSts = intField('vehLckSts');
  final isLocked = (vehLckSts == null
          ? null
          : !(vehLckSts == 0 || vehLckSts == 1)) ??
      _firstBoolFlat(flat, _kLocked, _BoolKind.lock) ??
      _firstBoolInContainer(
        flat,
        _kLockContainers,
        _kLockItems,
        _BoolKind.lock,
      );

  final doorsClosed =
      doorsClosedFromFlags ??
          _firstBoolFlat(flat, _kDoorClosed, _BoolKind.closed) ??
          _firstBoolFlat(flat, _kDoorOpen, _BoolKind.ac, invert: true) ??
          _closedFromContainers(flat, _kDoorContainers);
  final windowsClosed =
      windowsClosedFromFlags ??
          _firstBoolFlat(flat, _kWindowClosed, _BoolKind.closed) ??
          _firstBoolFlat(flat, _kWindowOpen, _BoolKind.ac, invert: true) ??
          _closedFromContainers(flat, _kWindowContainers);
  // pwrLftgtSts：0 关闭，1/4/5/6 开启，2/3 为关闭/开启执行中（都算未关闭）；
  // ldspcOpenSts：0 关、1 开（行李舱盖补充字段）。
  final pwrLftgtSts = intField('pwrLftgtSts');
  final ldspcOpenSts = intField('ldspcOpenSts');
  final bool? trunkFromPlatform = pwrLftgtSts != null
      ? pwrLftgtSts == 0
      : (ldspcOpenSts != null ? ldspcOpenSts == 0 : null);
  final trunkClosed = trunkFromPlatform ??
      _firstBoolFlat(flat, _kTrunkClosed, _BoolKind.closed) ??
      _firstBoolFlat(flat, _kTrunkOpen, _BoolKind.ac, invert: true) ??
      _closedFromContainers(flat, _kTrunkContainers);

  final isOnline =
      _firstBoolFlat(flat, _kOnline, _BoolKind.online) ??
          _firstBoolInContainer(
            flat,
            _kOnlineContainers,
            _kOnlineItems,
            _BoolKind.online,
          );

  // bmsChrgSts（官方 VehicleElectricStateView 枚举，docs/QUERY_MAPPING_DATA_FIELDS.md §3.2）：
  // 1/10=充电中、3=涓流充电中；13/20=放电中、12=非充电、2=已完成、7=插枪未充、9=预约、
  // 4/8=中止、11=放电枪已连接、14=放电中止、15=放电结束、17=电池预热、18=校准、19=桩端供电。
  final bmsChrgSts = intField('bmsChrgSts');
  bool? chargingFromBms;
  if (bmsChrgSts != null) {
    if (const <int>{1, 3, 10}.contains(bmsChrgSts)) {
      chargingFromBms = true;
    } else if (const <int>{
      0, 2, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20,
    }.contains(bmsChrgSts)) {
      chargingFromBms = false;
    }
  }
  final isCharging =
      chargingFromBms ??
          _firstBoolFlat(flat, _kCharging, _BoolKind.charging) ??
          _firstBoolInContainer(
            flat,
            _kChargingContainers,
            _kChargingItems,
            _BoolKind.charging,
          ) ??
          _firstBoolInContainer(
            flat,
            _kBatteryChargingContainers,
            _kBatteryChargingItems,
            _BoolKind.charging,
          );

  // rmtACSts：0 关闭；1/2 普通开启；3 极速降温；4 极速升温；5 除霜。
  final rmtACSts = intField('rmtACSts');
  final bool? acFromPlatform =
      rmtACSts == null ? null : (rmtACSts != 0 && rmtACSts >= 1 && rmtACSts <= 5);
  final acOn = acFromPlatform ??
      _firstBoolFlat(flat, _kAcOn, _BoolKind.ac) ??
      _firstBoolInContainer(
        flat,
        _kAcContainers,
        _kAcItems,
        _BoolKind.ac,
      );

  final chargingRemainingMinutes =
      _firstParsed<int>(flat, _kChargingRemaining, _remainingMinutes) ??
          _firstParsedInContainer<int>(
            flat,
            _kChargingRemainingContainers,
            _kChargingRemainingItems,
            _remainingMinutes,
          );

  final chargingPowerKw =
      _firstParsed<double>(flat, _kChargingPower, _powerKw) ??
          _firstParsedInContainer<double>(
            flat,
            _kChargingPowerContainers,
            _kChargingPowerItems,
            _powerKw,
          );

  final chargeStateRaw =
      _firstParsed<String>(flat, _kChargeStateRaw, _stateToken);
  final powerModeRaw =
      _firstParsed<String>(flat, _kPowerModeRaw, _stateToken);

  final updatedAt =
      _firstParsed<DateTime>(flat, _kStatusUpdatedAt, _parseDateTimeValue) ??
          _firstParsedInContainer<DateTime>(
            flat,
            _kStatusUpdatedAtContainers,
            _kStatusUpdatedAtItems,
            _parseDateTimeValue,
          );

  // ---- 充电配置（chrgTrgtSOCVal / altngChrgCrntReq / 预约时间窗）----
  final chargeLimitPercent = doubleField('chrgTrgtSOCVal');
  final chargeCurrentA = doubleField('altngChrgCrntReq');
  final reservationChargeStatusRaw = intField('reserChrgSts');
  bool? scheduledChargeEnabled;
  if (reservationChargeStatusRaw != null) {
    // 样本 3=开启；官方未公开完整枚举，仅用 0/非 0 粗分并保留原始码。
    scheduledChargeEnabled = reservationChargeStatusRaw != 0;
  }
  String? localHm(int? rawHour, int? rawMinute) {
    if (rawHour == null) return null;
    final hour = (rawHour + 8) % 24;
    final minute = rawMinute ?? 0;
    return '${two(hour)}:${two(minute.clamp(0, 59))}';
  }

  final scheduledChargeStart =
      localHm(intField('reserStHour'), intField('reserStMinute'));
  final scheduledChargeEnd =
      localHm(intField('reserSpHour'), intField('reserSpMinute'));
  final acTargetTempC = doubleField('acAPPDrvrTemDspCmd');

  // ---- 挡位 / 电源模式 → 行驶中 / 已驻车 ----
  final sysPwrMd = intField('sysPwrMd');
  final gearPos = intField('trShftLvrPos');
  bool? isDriving;
  if (sysPwrMd == 2 && gearPos != null && gearPos != 1 && gearPos != 3) {
    isDriving = true;
  } else if (gearPos == 1 || sysPwrMd == 0) {
    isDriving = false;
  } else if (sysPwrMd != null && sysPwrMd != 2 && gearPos == null) {
    isDriving = false;
  }

  // ---- 位置（DR 优先，GNSS 需有效且转为 GCJ-02）----
  final privateSwSts = intField('privateSwSts');
  final posAuthSts = intField('posAuthSts');
  final drStatus = intField('drStatus');
  final gnssSts = intField('gnssSts');
  bool? positionAvailable;
  if (privateSwSts != null && posAuthSts != null) {
    positionAvailable = privateSwSts != 0 && posAuthSts != 0 && posAuthSts != 3;
  }
  double? latitude;
  double? longitude;
  String? positionSource;
  DateTime? positionUpdatedAt;
  if (positionAvailable != false) {
    if (drStatus == 0) {
      latitude = doubleField('latitude1');
      longitude = doubleField('longitude1');
      if (latitude != null && longitude != null) {
        positionSource = 'DR';
        if ((intField('coOdntSysFmt1') ?? 1) == 0) {
          final converted = _wgs84ToGcj02(latitude, longitude);
          latitude = converted.$1;
          longitude = converted.$2;
        }
        positionUpdatedAt = _firstParsed<DateTime>(
              flat,
              const <String>['latitude1_updateTime'],
              _parseDateTimeValue,
            ) ??
            _firstParsed<DateTime>(
              flat,
              const <String>['longitude1_updateTime'],
              _parseDateTimeValue,
            );
      }
    } else if (drStatus == 1 &&
        gnssSts != null &&
        const <int>{3, 4, 5}.contains(gnssSts)) {
      latitude = doubleField('latitude');
      longitude = doubleField('longitude');
      if (latitude != null && longitude != null) {
        positionSource = 'GNSS';
        if ((intField('coOdntSysFmt') ?? 0) == 0) {
          final converted = _wgs84ToGcj02(latitude, longitude);
          latitude = converted.$1;
          longitude = converted.$2;
        }
        positionUpdatedAt = _firstParsed<DateTime>(
              flat,
              const <String>['latitude_updateTime'],
              _parseDateTimeValue,
            ) ??
            _firstParsed<DateTime>(
              flat,
              const <String>['longitude_updateTime'],
              _parseDateTimeValue,
            );
      }
    }
  }

  // ---- 车型/车漆/钥匙分享（若接口下发）----
  final paintColor = stringField('paintColor') ??
      _firstParsed<String>(
        flat,
        const <String>['paint_color', 'vehicleColor', 'colorName'],
        _stateToken,
      );
  final paintColorCode = stringField('paintColorCode') ??
      _firstParsed<String>(
        flat,
        const <String>['paint_color_code', 'colorCode'],
        _stateToken,
      );
  final saleModelName = stringField('saleModelName') ??
      _firstParsed<String>(
        flat,
        const <String>['sale_model_name'],
        _stateToken,
      );
  final shareBluetooth =
      _firstBoolFlat(flat, const <String>['shareBluetooth', 'share_bluetooth'], _BoolKind.flag);
  final shareNfc =
      _firstBoolFlat(flat, const <String>['shareNfc', 'share_nfc'], _BoolKind.flag);

  return VehicleStatus(
    batteryPercent: batteryPercent,
    rangeKm: rangeKm,
    odometerKm: odometerKm,
    frontLeftTireBar: tires.frontLeft,
    frontRightTireBar: tires.frontRight,
    rearLeftTireBar: tires.rearLeft,
    rearRightTireBar: tires.rearRight,
    exteriorTempC: exteriorTempC,
    interiorTempC: interiorTempC,
    isLocked: isLocked,
    doorsClosed: doorsClosed,
    windowsClosed: windowsClosed,
    trunkClosed: trunkClosed,
    isOnline: isOnline,
    isCharging: isCharging,
    acOn: acOn,
    chargingRemainingMinutes:
        isCharging == false ? null : chargingRemainingMinutes,
    chargingPowerKw: chargingPowerKw,
    chargeStateRaw: chargeStateRaw,
    powerModeRaw: powerModeRaw,
    chargeLimitPercent: chargeLimitPercent,
    chargeCurrentA: chargeCurrentA,
    scheduledChargeStart: scheduledChargeStart,
    scheduledChargeEnd: scheduledChargeEnd,
    scheduledChargeEnabled: scheduledChargeEnabled,
    reservationChargeStatusRaw: reservationChargeStatusRaw,
    acTargetTempC: acTargetTempC,
    isDriving: isDriving,
    gearRaw: gearPos?.toString(),
    latitude: latitude,
    longitude: longitude,
    positionSource: positionSource,
    positionUpdatedAt: positionUpdatedAt,
    positionAvailable: positionAvailable,
    paintColor: paintColor,
    paintColorCode: paintColorCode,
    saleModelName: saleModelName,
    shareBluetooth: shareBluetooth,
    shareNfc: shareNfc,
    updatedAt: updatedAt,
    raw: data,
  );
}

/// WGS84 → GCJ-02（火星坐标）标准近似转换；仅在 GNSS 坐标 `coOdntSysFmt==0` 时使用。
(double, double) _wgs84ToGcj02(double lat, double lng) {
  const a = 6378245.0;
  const ee = 0.00669342162296594323;
  bool outOfChina(double lat, double lng) =>
      lng < 72.004 || lng > 137.8347 || lat < 0.8293 || lat > 55.8271;
  if (outOfChina(lat, lng)) return (lat, lng);
  double transformLat(double x, double y) {
    var ret = -100.0 +
        2.0 * x +
        3.0 * y +
        0.2 * y * y +
        0.1 * x * y +
        0.2 * math.sqrt(x.abs());
    ret += (20.0 * math.sin(6.0 * x * math.pi) +
            20.0 * math.sin(2.0 * x * math.pi)) *
        2.0 /
        3.0;
    ret += (20.0 * math.sin(y * math.pi) +
            40.0 * math.sin(y / 3.0 * math.pi)) *
        2.0 /
        3.0;
    ret += (160.0 * math.sin(y / 12.0 * math.pi) +
            320.0 * math.sin(y * math.pi / 30.0)) *
        2.0 /
        3.0;
    return ret;
  }

  double transformLng(double x, double y) {
    var ret = 300.0 +
        x +
        2.0 * y +
        0.1 * x * x +
        0.1 * x * y +
        0.1 * math.sqrt(x.abs());
    ret += (20.0 * math.sin(6.0 * x * math.pi) +
            20.0 * math.sin(2.0 * x * math.pi)) *
        2.0 /
        3.0;
    ret += (20.0 * math.sin(x * math.pi) +
            40.0 * math.sin(x / 3.0 * math.pi)) *
        2.0 /
        3.0;
    ret += (150.0 * math.sin(x / 12.0 * math.pi) +
            300.0 * math.sin(x / 30.0 * math.pi)) *
        2.0 /
        3.0;
    return ret;
  }

  var dLat = transformLat(lng - 105.0, lat - 35.0);
  var dLng = transformLng(lng - 105.0, lat - 35.0);
  final radLat = lat / 180.0 * math.pi;
  var magic = math.sin(radLat);
  magic = 1 - ee * magic * magic;
  final sqrtMagic = math.sqrt(magic);
  dLat = (dLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * math.pi);
  dLng = (dLng * 180.0) / (a / sqrtMagic * math.cos(radLat) * math.pi);
  return (lat + dLat, lng + dLng);
}

/// 状态码原值保留为字符串；Map/List 不视为状态码（返回 null 继续尝试下一个候选键）。
String? _stateToken(Object? raw, String hint) {
  if (raw is Map || raw is List) return null;
  return _stringToken(raw);
}
