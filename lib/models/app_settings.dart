enum AppThemePreference { system, dark, light }

enum AppDataSource { demo, live }

class AppSettings {
  const AppSettings({
    this.theme = AppThemePreference.system,
    this.privacyMode = false,
    this.dataSource = AppDataSource.demo,
    this.onboardingSeen = false,
    this.selectedVin,
    this.selectedMonth,
    this.chargeLimitPercent = 100,
    this.chargeCurrentA = 32,
    this.scheduledChargeEnabled = true,
    this.scheduledChargeTime = '23:00',
    this.paintColorName = '米莉亚粉',
    this.paintColorCode = '5KRW',
    this.shareBluetooth = false,
    this.shareNfc = false,
  });

  final AppThemePreference theme;
  final bool privacyMode;
  final AppDataSource dataSource;
  final bool onboardingSeen;
  final String? selectedVin;

  /// YYYY-MM
  final String? selectedMonth;

  /// 车辆充电配置（本机记录，只读展示；MG 只读接口未提供这些设置）。
  /// 默认值对应 MG 07 当前车辆配置：上限 100%、电流 32A、每天 23:00 预约充至上限。
  final int chargeLimitPercent;
  final int chargeCurrentA;
  final bool scheduledChargeEnabled;

  /// HH:mm
  final String scheduledChargeTime;

  /// 本机记录的车辆外观/钥匙分享信息（真实字段若从接口下发则优先用接口值）。
  final String paintColorName;
  final String paintColorCode;
  final bool shareBluetooth;
  final bool shareNfc;

  AppSettings copyWith({
    AppThemePreference? theme,
    bool? privacyMode,
    AppDataSource? dataSource,
    bool? onboardingSeen,
    String? selectedVin,
    bool clearSelectedVin = false,
    String? selectedMonth,
    int? chargeLimitPercent,
    int? chargeCurrentA,
    bool? scheduledChargeEnabled,
    String? scheduledChargeTime,
    String? paintColorName,
    String? paintColorCode,
    bool? shareBluetooth,
    bool? shareNfc,
  }) =>
      AppSettings(
        theme: theme ?? this.theme,
        privacyMode: privacyMode ?? this.privacyMode,
        dataSource: dataSource ?? this.dataSource,
        onboardingSeen: onboardingSeen ?? this.onboardingSeen,
        selectedVin: clearSelectedVin ? null : (selectedVin ?? this.selectedVin),
        selectedMonth: selectedMonth ?? this.selectedMonth,
        chargeLimitPercent: chargeLimitPercent ?? this.chargeLimitPercent,
        chargeCurrentA: chargeCurrentA ?? this.chargeCurrentA,
        scheduledChargeEnabled:
            scheduledChargeEnabled ?? this.scheduledChargeEnabled,
        scheduledChargeTime: scheduledChargeTime ?? this.scheduledChargeTime,
        paintColorName: paintColorName ?? this.paintColorName,
        paintColorCode: paintColorCode ?? this.paintColorCode,
        shareBluetooth: shareBluetooth ?? this.shareBluetooth,
        shareNfc: shareNfc ?? this.shareNfc,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'theme': theme.name,
        'privacyMode': privacyMode,
        'dataSource': dataSource.name,
        'onboardingSeen': onboardingSeen,
        'selectedVin': selectedVin,
        'selectedMonth': selectedMonth,
        'chargeLimitPercent': chargeLimitPercent,
        'chargeCurrentA': chargeCurrentA,
        'scheduledChargeEnabled': scheduledChargeEnabled,
        'scheduledChargeTime': scheduledChargeTime,
        'paintColorName': paintColorName,
        'paintColorCode': paintColorCode,
        'shareBluetooth': shareBluetooth,
        'shareNfc': shareNfc,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        theme: AppThemePreference.values.firstWhere(
          (e) => e.name == json['theme'],
          orElse: () => AppThemePreference.system,
        ),
        privacyMode: json['privacyMode'] == true,
        dataSource: AppDataSource.values.firstWhere(
          (e) => e.name == json['dataSource'],
          orElse: () => AppDataSource.demo,
        ),
        onboardingSeen: json['onboardingSeen'] == true,
        selectedVin: json['selectedVin'] is String
            ? json['selectedVin'] as String
            : null,
        selectedMonth: json['selectedMonth'] is String
            ? json['selectedMonth'] as String
            : null,
        chargeLimitPercent: _intInRange(json['chargeLimitPercent'], 50, 100) ?? 100,
        chargeCurrentA: _validCurrent(json['chargeCurrentA']) ?? 32,
        scheduledChargeEnabled: json['scheduledChargeEnabled'] is bool
            ? json['scheduledChargeEnabled'] as bool
            : true,
        scheduledChargeTime: _validTime(json['scheduledChargeTime']) ?? '23:00',
        paintColorName: json['paintColorName'] is String &&
                (json['paintColorName'] as String).trim().isNotEmpty
            ? (json['paintColorName'] as String).trim()
            : '米莉亚粉',
        paintColorCode: json['paintColorCode'] is String &&
                (json['paintColorCode'] as String).trim().isNotEmpty
            ? (json['paintColorCode'] as String).trim()
            : '5KRW',
        shareBluetooth: json['shareBluetooth'] is bool
            ? json['shareBluetooth'] as bool
            : false,
        shareNfc: json['shareNfc'] is bool ? json['shareNfc'] as bool : false,
      );

  static int? _intInRange(Object? value, int min, int max) {
    int? parsed;
    if (value is int) parsed = value;
    if (value is num) parsed = value.round();
    if (value is String) parsed = int.tryParse(value.trim());
    if (parsed == null || parsed < min || parsed > max) return null;
    return parsed;
  }

  static int? _validCurrent(Object? value) {
    final parsed = _intInRange(value, 6, 32);
    if (parsed == null) return null;
    const allowed = <int>{8, 10, 13, 16, 32};
    return allowed.contains(parsed) ? parsed : null;
  }

  static String? _validTime(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    final m = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(text);
    return m == null ? null : text;
  }
}
