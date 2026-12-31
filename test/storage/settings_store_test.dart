import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mg_go/models/app_settings.dart';
import 'package:mg_go/services/storage/settings_store.dart';
import 'package:mg_go/services/storage/storage_keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

const AppSettings _fullSettings = AppSettings(
  theme: AppThemePreference.light,
  privacyMode: true,
  dataSource: AppDataSource.live,
  onboardingSeen: true,
  selectedVin: 'LSJDEM07A0A000001',
  selectedMonth: '2026-12',
);

Future<SharedPreferences> _mockPrefs([
  Map<String, Object> initial = const <String, Object>{},
]) async {
  SharedPreferences.setMockInitialValues(initial);
  return SharedPreferences.getInstance();
}

void _expectDefaults(AppSettings settings) {
  expect(settings.toJson(), equals(const AppSettings().toJson()));
  expect(settings.theme, AppThemePreference.system);
  expect(settings.privacyMode, isFalse);
  expect(settings.dataSource, AppDataSource.demo);
  expect(settings.onboardingSeen, isFalse);
  expect(settings.selectedVin, isNull);
  expect(settings.selectedMonth, isNull);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('未保存时返回 const AppSettings() 默认值', () async {
    final prefs = await _mockPrefs();
    final store = SettingsStore(preferences: prefs);
    _expectDefaults(await store.load());
    expect(StorageKeys.settings, 'mg_go_settings_v1');
    expect(prefs.getString(StorageKeys.settings), isNull);
  });

  test('save 写入单个 JSON 键，load 完整往返', () async {
    final prefs = await _mockPrefs();
    final store = SettingsStore(preferences: prefs);
    await store.save(_fullSettings);

    final raw = prefs.getString(StorageKeys.settings);
    expect(raw, isNotNull);
    final decoded = jsonDecode(raw!);
    expect(decoded, isA<Map<String, dynamic>>());
    expect(decoded, equals(_fullSettings.toJson()));
    expect((decoded as Map<String, dynamic>)['theme'], 'light');
    expect(decoded['dataSource'], 'live');

    final loaded = await store.load();
    expect(loaded.toJson(), equals(_fullSettings.toJson()));
    expect(loaded.theme, AppThemePreference.light);
    expect(loaded.privacyMode, isTrue);
    expect(loaded.dataSource, AppDataSource.live);
    expect(loaded.onboardingSeen, isTrue);
    expect(loaded.selectedVin, 'LSJDEM07A0A000001');
    expect(loaded.selectedMonth, '2026-12');
  });

  test('枚举与可空字段往返（system 主题 / 默认数据源 / 空选择）', () async {
    final prefs = await _mockPrefs();
    final store = SettingsStore(preferences: prefs);
    const settings = AppSettings(
      theme: AppThemePreference.system,
      dataSource: AppDataSource.demo,
      privacyMode: false,
      onboardingSeen: true,
    );
    await store.save(settings);
    final loaded = await store.load();
    expect(loaded.toJson(), equals(settings.toJson()));
    expect(loaded.theme, AppThemePreference.system);
    expect(loaded.dataSource, AppDataSource.demo);
    expect(loaded.privacyMode, isFalse);
    expect(loaded.onboardingSeen, isTrue);
    expect(loaded.selectedVin, isNull);
    expect(loaded.selectedMonth, isNull);
  });

  test('再次 save 覆盖旧设置', () async {
    final prefs = await _mockPrefs();
    final store = SettingsStore(preferences: prefs);
    await store.save(_fullSettings);
    await store.save(
      const AppSettings(
        theme: AppThemePreference.dark,
        privacyMode: false,
        dataSource: AppDataSource.demo,
        selectedMonth: '2026-11',
      ),
    );
    final loaded = await store.load();
    expect(loaded.theme, AppThemePreference.dark);
    expect(loaded.privacyMode, isFalse);
    expect(loaded.dataSource, AppDataSource.demo);
    expect(loaded.selectedVin, isNull);
    expect(loaded.selectedMonth, '2026-11');
    expect(
        prefs.getKeys().where((k) => k == StorageKeys.settings), hasLength(1));
  });

  test('不同 SettingsStore 实例共享同一 SharedPreferences 存储', () async {
    final prefs = await _mockPrefs();
    await SettingsStore(preferences: prefs).save(_fullSettings);
    final loaded = await SettingsStore(preferences: prefs).load();
    expect(loaded.toJson(), equals(_fullSettings.toJson()));
  });

  test('不注入实例时默认通过 SharedPreferences.getInstance() 读写', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = SettingsStore();
    _expectDefaults(await store.load());
    await store.save(_fullSettings);
    final loaded = await SettingsStore().load();
    expect(loaded.toJson(), equals(_fullSettings.toJson()));
  });

  test('无值/空串/损坏 JSON/非对象 JSON 均回退默认值且不抛异常', () async {
    for (final bad in <String>[
      '',
      '   ',
      '{oops',
      '[1,2,3]',
      '"just a string"',
      '123',
      'null',
    ]) {
      final prefs = await _mockPrefs(<String, Object>{
        StorageKeys.settings: bad,
      });
      final store = SettingsStore(preferences: prefs);
      _expectDefaults(await store.load());
      // 损坏数据不会在 load 时被删除；下一次 save 会覆盖。
      expect(prefs.getString(StorageKeys.settings), bad);
    }
  });

  test('部分字段/未知枚举/未知字段：缺失用默认值补齐，未知字段忽略', () async {
    final partialPrefs = await _mockPrefs(<String, Object>{
      StorageKeys.settings: '{"theme":"light","privacyMode":true}',
    });
    final partial = await SettingsStore(preferences: partialPrefs).load();
    expect(partial.theme, AppThemePreference.light);
    expect(partial.privacyMode, isTrue);
    expect(partial.dataSource, AppDataSource.demo);
    expect(partial.onboardingSeen, isFalse);
    expect(partial.selectedVin, isNull);
    expect(partial.selectedMonth, isNull);

    final unknownPrefs = await _mockPrefs(<String, Object>{
      StorageKeys.settings:
          '{"theme":"neon","dataSource":"mystery","privacyMode":"yes",'
              '"onboardingSeen":1,"futureField":{"a":1}}',
    });
    final unknown = await SettingsStore(preferences: unknownPrefs).load();
    expect(unknown.theme, AppThemePreference.system);
    expect(unknown.dataSource, AppDataSource.demo);
    expect(unknown.privacyMode, isFalse);
    expect(unknown.onboardingSeen, isFalse);
    expect(unknown.selectedVin, isNull);
    expect(unknown.selectedMonth, isNull);
  });

  test('clear 移除设置回到默认值，且不影响其他 shared_preferences 键', () async {
    final prefs = await _mockPrefs(<String, Object>{
      'unrelated_key': 'keep-me',
    });
    final store = SettingsStore(preferences: prefs);
    await store.save(_fullSettings);
    expect((await store.load()).theme, AppThemePreference.light);

    await store.clear();
    _expectDefaults(await store.load());
    expect(prefs.getString(StorageKeys.settings), isNull);
    expect(prefs.getString('unrelated_key'), 'keep-me');

    // 重复 clear 不抛错。
    await store.clear();
    expect(prefs.getString('unrelated_key'), 'keep-me');

    // clear 后可重新保存。
    await store.save(_fullSettings);
    expect((await store.load()).toJson(), equals(_fullSettings.toJson()));
  });

  test('设置 JSON 不包含任何会话/令牌字段', () async {
    final prefs = await _mockPrefs();
    final store = SettingsStore(preferences: prefs);
    await store.save(_fullSettings);
    final decoded = jsonDecode(prefs.getString(StorageKeys.settings)!)
        as Map<String, dynamic>;
    expect(
      decoded.keys.toSet(),
      <String>{
        'theme',
        'privacyMode',
        'dataSource',
        'onboardingSeen',
        'selectedVin',
        'selectedMonth',
        'chargeLimitPercent',
        'chargeCurrentA',
        'scheduledChargeEnabled',
        'scheduledChargeTime',
        'paintColorName',
        'paintColorCode',
        'shareBluetooth',
        'shareNfc',
      },
    );
    for (final forbidden in <String>[
      'loginToken',
      'zoneAccessToken',
      'swapToken',
      'password',
      'token',
      'session',
    ]) {
      expect(decoded.containsKey(forbidden), isFalse);
    }
  });
}
