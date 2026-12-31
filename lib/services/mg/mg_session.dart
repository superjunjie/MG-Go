import 'dart:convert';

/// MG Live 会话（只读）。由 `MgClient.login()` 产生，供安全存储持久化。
///
/// 字段严格对齐 TEAM_SPEC §3.2：
/// `loginToken, userId, phoneMasked, swapToken, saicUserId, zoneAccessToken,
/// zoneUserId, nickname, expiresAt`。
///
/// 安全提示：
/// - [toJson] 会输出真实令牌，**仅可用于 Android Keystore / iOS Keychain 对应的安全存储**；
///   禁止用于日志、备份或界面展示。
/// - [toString] / [toRedactedJson] 已脱敏，可用于日志与诊断。
/// - 本文件只依赖 `dart:convert`，不依赖 http / flutter。
class MgSession {
  const MgSession({
    required this.loginToken,
    required this.userId,
    required this.phoneMasked,
    this.swapToken,
    this.saicUserId,
    this.zoneAccessToken,
    this.zoneUserId,
    this.nickname,
    this.expiresAt,
  });

  /// 账号登录令牌（Banma/capi 域；旧版接口用 [swapToken]）。
  final String loginToken;

  /// MG 账号用户 ID。
  final String userId;

  /// 已脱敏手机号，如 `138****0707`。
  final String phoneMasked;

  /// 令牌交换得到的 swapToken（旧版 mp 域；`findBoundVehicleList` 使用）。
  final String? swapToken;

  /// 令牌交换得到的 SAIC 用户 ID（旧版 mp 域 `userid` 头）。
  final String? saicUserId;

  /// 新版 Zone / 能耗接口的访问令牌（`x-token`）。
  final String? zoneAccessToken;

  /// Zone 用户 ID。
  final String? zoneUserId;

  final String? nickname;

  /// 会话过期时间（若上游返回）；可能为空。
  final DateTime? expiresAt;

  bool get hasLoginToken => loginToken.trim().isNotEmpty;
  bool get hasZoneToken =>
      zoneAccessToken != null && zoneAccessToken!.trim().isNotEmpty;
  bool get hasLegacyToken =>
      (swapToken != null && swapToken!.trim().isNotEmpty) ||
      (saicUserId != null && saicUserId!.trim().isNotEmpty);

  /// 在 [now] 时刻是否已过期；[expiresAt] 为空时无法判断，返回 false。
  bool isExpiredAt(DateTime now) {
    final expiry = expiresAt;
    return expiry != null && !expiry.isAfter(now);
  }

  /// 手机号脱敏：`13800000707` → `138****0707`。空值返回空串。
  static String maskPhone(String? phone) {
    final s = (phone ?? '').replaceAll(RegExp(r'\s+'), '');
    if (s.isEmpty) return '';
    if (s.length >= 8) {
      return '${s.substring(0, 3)}****${s.substring(s.length - 4)}';
    }
    if (s.length >= 4) {
      return '${s.substring(0, 1)}****${s.substring(s.length - 1)}';
    }
    if (s.length >= 2) return '${s.substring(0, 1)}****';
    return '****';
  }

  /// 用于安全存储的完整 JSON（含令牌，禁止输出到日志/备份）。
  Map<String, dynamic> toJson() => <String, dynamic>{
        'loginToken': loginToken,
        'userId': userId,
        'phoneMasked': phoneMasked,
        'swapToken': swapToken,
        'saicUserId': saicUserId,
        'zoneAccessToken': zoneAccessToken,
        'zoneUserId': zoneUserId,
        'nickname': nickname,
        'expiresAt': expiresAt?.toUtc().toIso8601String(),
      };

  /// 宽容解析：缺失字段按空/null 处理；同时兼容少量 snake_case / 旧键名。
  factory MgSession.fromJson(Map<String, dynamic> json) {
    final rawPhone = _firstText(json, const <String>[
      'phoneMasked',
      'phone_masked',
    ]);
    final rawPhoneOrMobile = rawPhone ??
        _firstText(json, const <String>['phone', 'mobile', 'mobilePhone']);
    final rawUserId = _firstText(json, const <String>[
      'userId',
      'user_id',
      'userid',
    ]);
    return MgSession(
      loginToken: _firstText(json, const <String>[
            'loginToken',
            'login_token',
            'token',
          ]) ??
          '',
      userId: rawUserId ?? '',
      // 已是脱敏字段则原样保留；只对原始手机号字段做脱敏。
      phoneMasked: rawPhone ?? maskPhone(rawPhoneOrMobile),
      swapToken: _firstText(json, const <String>['swapToken', 'swap_token']),
      saicUserId: _firstText(json, const <String>[
        'saicUserId',
        'saic_user_id',
        'saicUserid',
      ]),
      zoneAccessToken: _firstText(json, const <String>[
        'zoneAccessToken',
        'zone_access_token',
        'zoneToken',
      ]),
      zoneUserId: _firstText(json, const <String>[
        'zoneUserId',
        'zone_user_id',
        'zoneUserid',
      ]),
      nickname: _firstText(json, const <String>[
        'nickname',
        'nickName',
        'nick_name',
      ]),
      expiresAt: _parseDate(json['expiresAt'] ?? json['expires_at']),
    );
  }

  /// 脱敏 JSON（用于诊断/日志展示；令牌、用户 ID、昵称一律隐藏）。
  Map<String, dynamic> toRedactedJson() => <String, dynamic>{
        'loginToken': hasLoginToken ? '[已隐藏]' : null,
        'userId': userId.trim().isEmpty ? null : '[已隐藏]',
        'phoneMasked': phoneMasked,
        'swapToken': (swapToken ?? '').trim().isEmpty ? null : '[已隐藏]',
        'saicUserId': (saicUserId ?? '').trim().isEmpty ? null : '[已隐藏]',
        'zoneAccessToken': hasZoneToken ? '[已隐藏]' : null,
        'zoneUserId':
            (zoneUserId ?? '').trim().isEmpty ? null : '[已隐藏]',
        'nickname': (nickname ?? '').trim().isEmpty ? null : '[已隐藏]',
        'expiresAt': expiresAt?.toUtc().toIso8601String(),
      };

  /// 单行诊断摘要（不含任何令牌）。
  String get debugLabel {
    final expiry = expiresAt == null
        ? 'expires=未知'
        : 'expires=${expiresAt!.toUtc().toIso8601String()}';
    return 'phone=$phoneMasked '
        'login=${hasLoginToken ? '已获取' : '无'} '
        'zone=${hasZoneToken ? '已获取' : '无'} '
        'legacy=${hasLegacyToken ? '已获取' : '无'} $expiry';
  }

  /// 不输出令牌；只输出摘要。
  @override
  String toString() => 'MgSession($debugLabel)';

  static String? _firstText(Map<String, dynamic> json, List<String> keys) {
    for (final key in keys) {
      final value = json[key];
      if (value == null) continue;
      if (value is String) {
        final trimmed = value.trim();
        if (trimmed.isNotEmpty) return trimmed;
      } else if (value is num || value is bool) {
        final text = value.toString().trim();
        if (text.isNotEmpty) return text;
      }
    }
    return null;
  }

  static DateTime? _parseDate(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is num) return _fromEpoch(value);
    if (value is String) {
      final s = value.trim();
      if (s.isEmpty) return null;
      final n = num.tryParse(s);
      if (n != null) return _fromEpoch(n);
      return DateTime.tryParse(s);
    }
    return null;
  }

  static DateTime? _fromEpoch(num value) {
    if (value <= 0) return null;
    final ms = value > 100000000000 ? value.round() : (value * 1000).round();
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
}

/// 便于日志输出：把 MgSession 序列化为脱敏 JSON 字符串。
String sessionRedactedJson(MgSession? session) =>
    jsonEncode(session?.toRedactedJson() ?? const <String, dynamic>{});
