/// 单次车况快照。所有字段都可为空：接口缺失时保持 null，由界面显示「接口未提供」。
///
/// 2026-12-31 按 `docs/QUERY_MAPPING_DATA_FIELDS.md`（MG Live 2.3.1 反编译字段字典）
/// 补充真实字段：车锁 `vehLckSts`、尾门 `pwrLftgtSts/ldspcOpenSts`、空调 `rmtACSts`、
/// 充电目标/电流/预约窗口、挡位/电源模式、DR/GNSS 定位等。
class VehicleStatus {
  const VehicleStatus({
    this.batteryPercent,
    this.rangeKm,
    this.odometerKm,
    this.frontLeftTireBar,
    this.frontRightTireBar,
    this.rearLeftTireBar,
    this.rearRightTireBar,
    this.exteriorTempC,
    this.interiorTempC,
    this.isLocked,
    this.doorsClosed,
    this.windowsClosed,
    this.trunkClosed,
    this.isOnline,
    this.isCharging,
    this.acOn,
    this.chargingRemainingMinutes,
    this.chargingPowerKw,
    this.chargeStateRaw,
    this.powerModeRaw,
    this.chargeLimitPercent,
    this.chargeCurrentA,
    this.scheduledChargeStart,
    this.scheduledChargeEnd,
    this.scheduledChargeEnabled,
    this.reservationChargeStatusRaw,
    this.acTargetTempC,
    this.isDriving,
    this.gearRaw,
    this.latitude,
    this.longitude,
    this.positionSource,
    this.positionUpdatedAt,
    this.positionAvailable,
    this.paintColor,
    this.paintColorCode,
    this.saleModelName,
    this.shareBluetooth,
    this.shareNfc,
    this.updatedAt,
    this.raw = const <String, dynamic>{},
  });

  /// 动力电池电量百分比 0-100。
  final double? batteryPercent;

  /// 剩余续航 km。
  final double? rangeKm;

  /// 累计里程 km。
  final double? odometerKm;

  /// 四轮胎压（bar）。
  final double? frontLeftTireBar;
  final double? frontRightTireBar;
  final double? rearLeftTireBar;
  final double? rearRightTireBar;

  final double? exteriorTempC;
  final double? interiorTempC;

  /// 车锁：`vehLckSts` 0/1=解锁，其余（常见 3）=已锁。
  final bool? isLocked;
  final bool? doorsClosed;
  final bool? windowsClosed;

  /// 后备箱：`pwrLftgtSts`（0 关闭，1-6 开启/执行中）或 `ldspcOpenSts`（0 关/1 开）。
  final bool? trunkClosed;
  final bool? isOnline;

  /// 是否正在充电：`bmsChrgSts` 1/10=充电中、3=涓流充电；13/20=放电；12 不是充电。
  final bool? isCharging;
  final bool? acOn;

  final int? chargingRemainingMinutes;
  final double? chargingPowerKw;

  /// 未知状态码保留原始值，不硬猜含义。
  final String? chargeStateRaw;
  final String? powerModeRaw;

  /// 充电目标 SOC（%）：`chrgTrgtSOCVal`。
  final double? chargeLimitPercent;

  /// 交流充电电流请求/设定（A）：`altngChrgCrntReq`。
  final double? chargeCurrentA;

  /// 预约充电窗口（本地时间 HH:mm）：`reserStHour/reserStMinute` 与 `reserSpHour/reserSpMinute`（原始 UTC，+8 后展示）。
  final String? scheduledChargeStart;
  final String? scheduledChargeEnd;

  /// 预约充电是否开启（由 `reserChrgSts` 非 0 推断；官方未公开枚举文案）。
  final bool? scheduledChargeEnabled;

  /// 预约充电状态原始码（`reserChrgSts`，样本 3）。
  final int? reservationChargeStatusRaw;

  /// 空调设定温度（℃）：`acAPPDrvrTemDspCmd`。
  final double? acTargetTempC;

  /// 行驶状态：`sysPwrMd == 2` 且非 P/N 挡 → 行驶中；P 挡/下电 → 已驻车。
  final bool? isDriving;
  final String? gearRaw;

  /// 车辆位置（优先 DR 的 `latitude1/longitude1`；已按规则选择并处理坐标系）。
  final double? latitude;
  final double? longitude;

  /// `DR`（已是高德/GCJ-02）或 `GNSS`（已转 GCJ-02）。
  final String? positionSource;
  final DateTime? positionUpdatedAt;

  /// `privateSwSts != 0 && posAuthSts not in {0,3}` 才允许展示位置。
  final bool? positionAvailable;

  /// 车漆/车型/钥匙分享（来源接口字段，如 `paintColor`、`paintColorCode`、`saleModelName`、`shareBluetooth`、`shareNfc`）。
  final String? paintColor;
  final String? paintColorCode;
  final String? saleModelName;
  final bool? shareBluetooth;
  final bool? shareNfc;

  final DateTime? updatedAt;
  final Map<String, dynamic> raw;

  bool get hasAnyData =>
      batteryPercent != null ||
      rangeKm != null ||
      odometerKm != null ||
      frontLeftTireBar != null ||
      isLocked != null ||
      isCharging != null ||
      chargeLimitPercent != null ||
      latitude != null ||
      paintedColorLabel != null ||
      updatedAt != null;

  List<double?> get tireBars => <double?>[
        frontLeftTireBar,
        frontRightTireBar,
        rearLeftTireBar,
        rearRightTireBar,
      ];

  /// 车漆显示名：把接口短值（如「粉」）映射为 MG 07 官方车色名。
  String? get paintedColorLabel {
    final raw = (paintColor ?? '').trim();
    if (raw.isEmpty) return null;
    final normalized = raw.replaceAll('色', '');
    switch (normalized) {
      case '粉':
      case '粉色':
      case '米莉亚粉':
        return '米莉亚粉';
      case '紫':
      case '紫色':
      case '莫雷洛紫':
        return '莫雷洛紫';
      case '白':
      case '白色':
      case '盐湖白':
        return '盐湖白';
      case '灰':
      case '灰色':
      case '诺丁灰':
        return '诺丁灰';
      case '蓝':
      case '蓝色':
      case '牛津蓝':
      case '加州蓝':
        return raw; // 蓝色系无法只凭「蓝」区分牛津蓝/加州蓝，保留原值
      default:
        return raw;
    }
  }

  /// 行驶/驻车状态标签。
  String? get drivingStateLabel {
    if (isDriving == true) return '行驶中';
    if (isDriving == false) return '已驻车';
    return null;
  }

  /// 预约充电窗口标签（跨午夜显示「次日」）。
  String? get scheduledChargeLabel {
    if (scheduledChargeEnabled == false) return '预约充电 已关闭';
    final start = scheduledChargeStart;
    final end = scheduledChargeEnd;
    if (start == null && end == null) return null;
    if (start != null && end != null) {
      final crossMidnight = start.compareTo(end) > 0;
      return crossMidnight ? '$start–次日 $end' : '$start–$end';
    }
    return start != null ? '$start 开始' : '$end 结束';
  }

  VehicleStatus copyWith({
    double? batteryPercent,
    double? rangeKm,
    double? odometerKm,
    double? frontLeftTireBar,
    double? frontRightTireBar,
    double? rearLeftTireBar,
    double? rearRightTireBar,
    double? exteriorTempC,
    double? interiorTempC,
    bool? isLocked,
    bool? doorsClosed,
    bool? windowsClosed,
    bool? trunkClosed,
    bool? isOnline,
    bool? isCharging,
    bool? acOn,
    int? chargingRemainingMinutes,
    double? chargingPowerKw,
    String? chargeStateRaw,
    String? powerModeRaw,
    double? chargeLimitPercent,
    double? chargeCurrentA,
    String? scheduledChargeStart,
    String? scheduledChargeEnd,
    bool? scheduledChargeEnabled,
    int? reservationChargeStatusRaw,
    double? acTargetTempC,
    bool? isDriving,
    String? gearRaw,
    double? latitude,
    double? longitude,
    String? positionSource,
    DateTime? positionUpdatedAt,
    bool? positionAvailable,
    String? paintColor,
    String? paintColorCode,
    String? saleModelName,
    bool? shareBluetooth,
    bool? shareNfc,
    DateTime? updatedAt,
    Map<String, dynamic>? raw,
  }) =>
      VehicleStatus(
        batteryPercent: batteryPercent ?? this.batteryPercent,
        rangeKm: rangeKm ?? this.rangeKm,
        odometerKm: odometerKm ?? this.odometerKm,
        frontLeftTireBar: frontLeftTireBar ?? this.frontLeftTireBar,
        frontRightTireBar: frontRightTireBar ?? this.frontRightTireBar,
        rearLeftTireBar: rearLeftTireBar ?? this.rearLeftTireBar,
        rearRightTireBar: rearRightTireBar ?? this.rearRightTireBar,
        exteriorTempC: exteriorTempC ?? this.exteriorTempC,
        interiorTempC: interiorTempC ?? this.interiorTempC,
        isLocked: isLocked ?? this.isLocked,
        doorsClosed: doorsClosed ?? this.doorsClosed,
        windowsClosed: windowsClosed ?? this.windowsClosed,
        trunkClosed: trunkClosed ?? this.trunkClosed,
        isOnline: isOnline ?? this.isOnline,
        isCharging: isCharging ?? this.isCharging,
        acOn: acOn ?? this.acOn,
        chargingRemainingMinutes:
            chargingRemainingMinutes ?? this.chargingRemainingMinutes,
        chargingPowerKw: chargingPowerKw ?? this.chargingPowerKw,
        chargeStateRaw: chargeStateRaw ?? this.chargeStateRaw,
        powerModeRaw: powerModeRaw ?? this.powerModeRaw,
        chargeLimitPercent: chargeLimitPercent ?? this.chargeLimitPercent,
        chargeCurrentA: chargeCurrentA ?? this.chargeCurrentA,
        scheduledChargeStart:
            scheduledChargeStart ?? this.scheduledChargeStart,
        scheduledChargeEnd: scheduledChargeEnd ?? this.scheduledChargeEnd,
        scheduledChargeEnabled:
            scheduledChargeEnabled ?? this.scheduledChargeEnabled,
        reservationChargeStatusRaw:
            reservationChargeStatusRaw ?? this.reservationChargeStatusRaw,
        acTargetTempC: acTargetTempC ?? this.acTargetTempC,
        isDriving: isDriving ?? this.isDriving,
        gearRaw: gearRaw ?? this.gearRaw,
        latitude: latitude ?? this.latitude,
        longitude: longitude ?? this.longitude,
        positionSource: positionSource ?? this.positionSource,
        positionUpdatedAt: positionUpdatedAt ?? this.positionUpdatedAt,
        positionAvailable: positionAvailable ?? this.positionAvailable,
        paintColor: paintColor ?? this.paintColor,
        paintColorCode: paintColorCode ?? this.paintColorCode,
        saleModelName: saleModelName ?? this.saleModelName,
        shareBluetooth: shareBluetooth ?? this.shareBluetooth,
        shareNfc: shareNfc ?? this.shareNfc,
        updatedAt: updatedAt ?? this.updatedAt,
        raw: raw ?? this.raw,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'batteryPercent': batteryPercent,
        'rangeKm': rangeKm,
        'odometerKm': odometerKm,
        'frontLeftTireBar': frontLeftTireBar,
        'frontRightTireBar': frontRightTireBar,
        'rearLeftTireBar': rearLeftTireBar,
        'rearRightTireBar': rearRightTireBar,
        'exteriorTempC': exteriorTempC,
        'interiorTempC': interiorTempC,
        'isLocked': isLocked,
        'doorsClosed': doorsClosed,
        'windowsClosed': windowsClosed,
        'trunkClosed': trunkClosed,
        'isOnline': isOnline,
        'isCharging': isCharging,
        'acOn': acOn,
        'chargingRemainingMinutes': chargingRemainingMinutes,
        'chargingPowerKw': chargingPowerKw,
        'chargeStateRaw': chargeStateRaw,
        'powerModeRaw': powerModeRaw,
        'chargeLimitPercent': chargeLimitPercent,
        'chargeCurrentA': chargeCurrentA,
        'scheduledChargeStart': scheduledChargeStart,
        'scheduledChargeEnd': scheduledChargeEnd,
        'scheduledChargeEnabled': scheduledChargeEnabled,
        'reservationChargeStatusRaw': reservationChargeStatusRaw,
        'acTargetTempC': acTargetTempC,
        'isDriving': isDriving,
        'gearRaw': gearRaw,
        'latitude': latitude,
        'longitude': longitude,
        'positionSource': positionSource,
        'positionUpdatedAt': positionUpdatedAt?.toIso8601String(),
        'positionAvailable': positionAvailable,
        'paintColor': paintColor,
        'paintColorCode': paintColorCode,
        'saleModelName': saleModelName,
        'shareBluetooth': shareBluetooth,
        'shareNfc': shareNfc,
        'updatedAt': updatedAt?.toIso8601String(),
        'raw': raw,
      };

  factory VehicleStatus.fromJson(Map<String, dynamic> json) => VehicleStatus(
        batteryPercent: _double(json['batteryPercent']),
        rangeKm: _double(json['rangeKm']),
        odometerKm: _double(json['odometerKm']),
        frontLeftTireBar: _double(json['frontLeftTireBar']),
        frontRightTireBar: _double(json['frontRightTireBar']),
        rearLeftTireBar: _double(json['rearLeftTireBar']),
        rearRightTireBar: _double(json['rearRightTireBar']),
        exteriorTempC: _double(json['exteriorTempC']),
        interiorTempC: _double(json['interiorTempC']),
        isLocked: json['isLocked'] is bool ? json['isLocked'] as bool : null,
        doorsClosed:
            json['doorsClosed'] is bool ? json['doorsClosed'] as bool : null,
        windowsClosed:
            json['windowsClosed'] is bool ? json['windowsClosed'] as bool : null,
        trunkClosed:
            json['trunkClosed'] is bool ? json['trunkClosed'] as bool : null,
        isOnline: json['isOnline'] is bool ? json['isOnline'] as bool : null,
        isCharging:
            json['isCharging'] is bool ? json['isCharging'] as bool : null,
        acOn: json['acOn'] is bool ? json['acOn'] as bool : null,
        chargingRemainingMinutes: _int(json['chargingRemainingMinutes']),
        chargingPowerKw: _double(json['chargingPowerKw']),
        chargeStateRaw: _string(json['chargeStateRaw']),
        powerModeRaw: _string(json['powerModeRaw']),
        chargeLimitPercent: _double(json['chargeLimitPercent']),
        chargeCurrentA: _double(json['chargeCurrentA']),
        scheduledChargeStart: _string(json['scheduledChargeStart']),
        scheduledChargeEnd: _string(json['scheduledChargeEnd']),
        scheduledChargeEnabled: json['scheduledChargeEnabled'] is bool
            ? json['scheduledChargeEnabled'] as bool
            : null,
        reservationChargeStatusRaw: _int(json['reservationChargeStatusRaw']),
        acTargetTempC: _double(json['acTargetTempC']),
        isDriving:
            json['isDriving'] is bool ? json['isDriving'] as bool : null,
        gearRaw: _string(json['gearRaw']),
        latitude: _double(json['latitude']),
        longitude: _double(json['longitude']),
        positionSource: _string(json['positionSource']),
        positionUpdatedAt:
            DateTime.tryParse(_string(json['positionUpdatedAt']) ?? ''),
        positionAvailable: json['positionAvailable'] is bool
            ? json['positionAvailable'] as bool
            : null,
        paintColor: _string(json['paintColor']),
        paintColorCode: _string(json['paintColorCode']),
        saleModelName: _string(json['saleModelName']),
        shareBluetooth: json['shareBluetooth'] is bool
            ? json['shareBluetooth'] as bool
            : null,
        shareNfc: json['shareNfc'] is bool ? json['shareNfc'] as bool : null,
        updatedAt: DateTime.tryParse(_string(json['updatedAt']) ?? ''),
        raw: json['raw'] is Map
            ? Map<String, dynamic>.from(json['raw'] as Map)
            : const <String, dynamic>{},
      );
}

double? _double(Object? v) {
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

String? _string(Object? v) {
  if (v == null) return null;
  if (v is String) return v;
  return v.toString();
}
