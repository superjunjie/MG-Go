import 'dart:convert';

import 'formatters.dart';

/// 隐私脱敏（仅展示层）。凭据类字段无论隐私模式是否开启都必须隐藏。
const Set<String> _alwaysSecretKeys = <String>{
  'token',
  'loginToken',
  'login_token',
  'swapToken',
  'swap_token',
  'zoneAccessToken',
  'zone_access_token',
  'accessToken',
  'access_token',
  'refreshToken',
  'refresh_token',
  'x-token',
  'xtoken',
  'x-sign',
  'xsign',
  'sign',
  'password',
  'passwd',
  'pwd',
  'secret',
  'appSecret',
  'app_secret',
  'cookie',
  'cookies',
  'authorization',
  'saicUserId',
  'saic_user_id',
  'zoneUserId',
  'zone_user_id',
  'userId',
  'user_id',
  'deviceId',
  'device_id',
  'uuid',
  'nonce',
};

const Set<String> _privacyKeys = <String>{
  'vin',
  'VIN',
  'vinCode',
  'plate',
  'plateNumber',
  'plate_number',
  'vehicleNo',
  'vehicle_no',
  'licensePlate',
  'license_plate',
  'phone',
  'mobile',
  'mobilePhone',
  'phoneNumber',
  'phone_number',
  'ownerMobile',
  'nickName',
  'nick_name',
  'address',
  'location',
  'latitude',
  'longitude',
  'lat',
  'lng',
  'lon',
  'coordinates',
  'parkingSpace',
  'position',
};

const Set<String> _secretKeysLower = <String>{
  'token',
  'password',
  'passwd',
  'pwd',
  'secret',
  'cookie',
  'cookies',
  'authorization',
  'sign',
  'nonce',
  'uuid',
  'deviceid',
  'userid',
  'saicuserid',
  'zoneuserid',
  'appkey',
  'appsecret',
};

/// 脱敏手机号：138****0707。
String maskPhone(String? phone) {
  final s = phone?.trim() ?? '';
  if (s.isEmpty) return '—';
  if (s.length <= 4) return '****';
  if (s.length <= 7) return '${s.substring(0, 2)}****';
  return '${s.substring(0, 3)}****${s.substring(s.length - 4)}';
}

/// 脱敏 VIN：保留前 3 位与后 4 位，中间固定 6 颗星。
String maskVin(String? vin, {bool privacy = true}) {
  final s = vin?.trim() ?? '';
  if (s.isEmpty) return '—';
  if (!privacy) return s;
  if (s.length <= 8) return '****';
  return '${s.substring(0, 3)}******${s.substring(s.length - 4)}';
}

/// 车牌脱敏：沪A******（保留省份简称 + 字母）。
String maskPlate(String? plate, {bool privacy = true}) {
  final s = plate?.trim() ?? '';
  if (s.isEmpty) return '—';
  if (!privacy) return s;
  final chars = s.replaceAll('·', '').replaceAll(' ', '').runes.toList();
  if (chars.length <= 2) return '****';
  return '${String.fromCharCodes(chars.take(2))}******';
}

/// 递归脱敏 JSON 对象（返回新对象，不修改原值）。
Object? redactJson(
  Object? value, {
  required bool privacy,
  String? key,
}) {
  final k = key?.trim() ?? '';
  final lower = k.toLowerCase();
  if (_alwaysSecretKeys.contains(k) || _secretKeysLower.contains(lower)) {
    return '[已隐藏]';
  }
  if (privacy && _privacyKeys.contains(k)) {
    if (k == 'vin' || k == 'VIN' || k == 'vinCode') return maskVin(value?.toString());
    if (k.contains('plate') || k == 'vehicleNo' || k == 'vehicle_no') {
      return maskPlate(value?.toString());
    }
    if (value is String && RegExp(r'^1[3-9]\d{9}$').hasMatch(value)) {
      return maskPhone(value);
    }
    return '****';
  }
  if (value is Map) {
    return value.map((dynamic mk, dynamic mv) => MapEntry(
          mk.toString(),
          redactJson(mv, privacy: privacy, key: mk.toString()),
        ));
  }
  if (value is List) {
    return value
        .map((e) => redactJson(e, privacy: privacy, key: k))
        .toList(growable: false);
  }
  if (value is String) {
    // 兜底：任何字符串里出现 VIN 形态时在隐私模式下遮盖。
    if (privacy) {
      return value.replaceAllMapped(
        RegExp(r'\b[A-HJ-NPR-Z0-9]{17}\b'),
        (m) => maskVin(m.group(0)),
      );
    }
  }
  return value;
}

/// 把原始 JSON 字符串格式化为可展示文本（含脱敏）。
/// - 凭据字段始终隐藏；
/// - [privacy] 为 true 时额外隐藏 VIN / 车牌 / 手机号 / 坐标等。
String sanitizePayloadForDisplay(String payload, {required bool privacy}) {
  try {
    final decoded = jsonDecode(payload);
    final redacted = redactJson(decoded, privacy: privacy);
    return const JsonEncoder.withIndent('  ').convert(redacted);
  } catch (_) {
    return privacy ? _maskLongTokens(payload) : _maskLongTokens(payload);
  }
}

String _maskLongTokens(String text) => text
    .replaceAllMapped(RegExp(r'\b[0-9a-fA-F]{32,}\b'), (_) => '****')
    .replaceAllMapped(
      RegExp(r'(token|sign|password|secret|authorization)\s*[:=]\s*[^,\s}]+', caseSensitive: false),
      (m) => '${m.group(1)}: [已隐藏]',
    );

/// 日志脱敏：去掉 token/密码/手机号/VIN 形态。
String redactForLog(String message) {
  var out = message
      .replaceAllMapped(RegExp(r'1[3-9]\d{9}'), (m) => maskPhone(m.group(0)))
      .replaceAllMapped(RegExp(r'\b[A-HJ-NPR-Z0-9]{17}\b'), (m) => maskVin(m.group(0)))
      .replaceAllMapped(
        RegExp(r'Bearer\s+[A-Za-z0-9._\-]+'),
        (_) => 'Bearer [已隐藏]',
      )
      .replaceAllMapped(
        RegExp(r'(password|passwd|token|secret|sign|x-token|x-sign)\s*[:=]\s*[^,;\s}]+', caseSensitive: false),
        (m) => '${m.group(1)}: [已隐藏]',
      );
  if (out.length > 400) out = '${out.substring(0, 400)}…';
  return out;
}

/// 基础手机号格式校验（中国大陆 11 位）。
bool isValidPhone(String phone) => RegExp(r'^1[3-9]\d{9}$').hasMatch(phone.trim());

/// 判断字符串是否看起来像被脱敏后的展示文本。
bool looksRedacted(String s) => s.contains('****') || s.contains('[已隐藏]');

/// 给 raw record 的展示标题用：截短业务键。
String shortenBizKey(String key, {int max = 32}) =>
    key.length <= max ? key : '${key.substring(0, max - 1)}…';

/// 时间兜底格式化。
String safeTime(DateTime? time) => time == null ? '—' : formatDateTime(time);
