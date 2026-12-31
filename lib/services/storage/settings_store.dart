import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/app_settings.dart';
import 'storage_keys.dart';

/// 本地设置存储（`shared_preferences`）。
///
/// 以单个 JSON 字符串保存 [AppSettings]，键为 `mg_go_settings_v1`。
/// 设置仅包含主题、隐私模式、数据源、引导状态与最近选择，不含任何凭据、
/// 令牌或账号密码；这些内容不得写入此处。
class SettingsStore {
  /// [preferences] 可注入 `SharedPreferences` 实例（测试用）；未注入时首次
  /// 读写通过 `SharedPreferences.getInstance()` 获取并缓存。
  SettingsStore({SharedPreferences? preferences}) : _preferences = preferences;

  SharedPreferences? _preferences;

  Future<SharedPreferences> _prefs() async {
    final existing = _preferences;
    if (existing != null) return existing;
    final prefs = await SharedPreferences.getInstance();
    _preferences = prefs;
    return prefs;
  }

  /// 读取设置。
  ///
  /// 未保存、JSON 损坏、顶层不是对象或字段解析失败时，返回 `const AppSettings()`；
  /// 缺失字段由 [AppSettings.fromJson] 的默认值补齐。损坏数据不会被自动删除，
  /// 下一次 [save] 会覆盖它。
  Future<AppSettings> load() async {
    final prefs = await _prefs();
    final raw = prefs.getString(StorageKeys.settings);
    if (raw == null || raw.trim().isEmpty) return const AppSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const AppSettings();
      return AppSettings.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return const AppSettings();
    }
  }

  /// 保存（覆盖）设置：`jsonEncode(settings.toJson())`。
  Future<void> save(AppSettings settings) async {
    final prefs = await _prefs();
    await prefs.setString(StorageKeys.settings, jsonEncode(settings.toJson()));
  }

  /// 移除已保存的设置，下次 [load] 返回默认值（可选便利方法）。
  Future<void> clear() async {
    final prefs = await _prefs();
    await prefs.remove(StorageKeys.settings);
  }
}
