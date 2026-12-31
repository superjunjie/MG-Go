import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/app_info.dart';
import '../core/formatters.dart';
import '../core/privacy.dart';
import '../models/app_exception.dart';
import '../models/app_settings.dart';
import '../models/energy_models.dart';
import '../models/raw_record.dart';
import '../models/sync_step.dart';
import '../models/vehicle.dart';
import '../models/vehicle_status.dart';
import '../services/demo/demo_data.dart';
import '../services/mg/mg_client.dart';
import '../services/mg/mg_exception.dart';
import '../services/mg/mg_session.dart';
import '../services/normalize/normalize.dart';
import '../services/storage/database_service.dart';
import '../services/storage/secure_session_store.dart';
import '../services/storage/settings_store.dart';

/// 全局状态与用例编排。UI 只通过本类读写，不直接依赖网络/数据库实现。
///
/// 安全不变量：
/// - 真实登录默认关闭（[allowLiveLogin] 只在内存中，每次启动都是 false）；
/// - 登录只尝试一次，不自动重试；
/// - 任何日志都不包含密码、token、x-sign、完整 VIN/手机号；
/// - 示例模式永远不触发网络请求。
class AppController extends ChangeNotifier {
  AppController({
    MgClient? client,
    DatabaseService? database,
    SecureSessionStore? secureStore,
    SettingsStore? settingsStore,
    DateTime Function()? clock,
  })  : _client = client ?? MgClient(),
        _db = database ?? DatabaseService(),
        _secure = secureStore ?? SecureSessionStore(),
        _settingsStore = settingsStore ?? SettingsStore(),
        _now = clock ?? DateTime.now,
        _selectedMonth = currentMonthKey((clock ?? DateTime.now)());

  AppController._forTest()
      : _client = null,
        _db = null,
        _secure = null,
        _settingsStore = null,
        _now = DateTime.now,
        _selectedMonth = currentMonthKey();

  /// 内存示例控制器：不依赖 sqflite / shared_preferences / secure storage，不联网。
  /// 仅用于 widget 测试与预览；与真实 app 的 [AppController] 行为在示例模式下一致。
  factory AppController.test({
    int initialTab = 0,
    String? initialMonth,
    bool privacyMode = false,
  }) {
    final c = AppController._forTest();
    final now = DateTime.now();
    final month = initialMonth ?? currentMonthKey(now);
    c._initialized = true;
    c._entered = true;
    final vin = DemoData.vehicles.first.vin;
    c._settings = AppSettings(
      theme: AppThemePreference.light,
      privacyMode: privacyMode,
      dataSource: AppDataSource.demo,
      onboardingSeen: true,
      selectedVin: vin,
      selectedMonth: month,
    );
    c._selectedMonth = month;
    c._selectedTab = initialTab.clamp(0, 3);
    c._vehicles = List<Vehicle>.of(DemoData.vehicles);
    c._status = DemoData.statusFor(vin, now: now);
    c._statusFetchedAt = c._status?.updatedAt ?? now;
    c._energy = DemoData.energyBundle(vin: vin, month: month, now: now);
    c._records = c._buildDemoRecords(now);
    c._syncSteps = c._demoStepsDone();
    c._logs.add('示例模式已启动（内存测试控制器，不联网）');
    return c;
  }

  static const String backupFormat = 'mg-go-backup';

  /// 兼容旧版 MG07 命名时期的备份格式；仅导入时接受，新导出统一用 [backupFormat]。
  static const Set<String> legacyBackupFormats = <String>{'mg07-assistant-backup'};
  static const List<String> energyStepIds = <String>[
    'energy_config',
    'energy_accumulate',
    'energy_summary',
    'energy_trend',
    'energy_driving',
    'energy_charging',
  ];

  final MgClient? _client;
  final DatabaseService? _db;
  final SecureSessionStore? _secure;
  final SettingsStore? _settingsStore;
  final DateTime Function() _now;

  bool _initialized = false;
  bool _entered = false;
  bool _busy = false;
  String? _busyLabel;
  bool _syncing = false;
  bool _energyLoading = false;
  bool _allowLiveLogin = false;
  bool _disposed = false;
  bool _canShowOfflineCache = false;
  bool _autoRefreshOnInit = false;

  AppSettings _settings = const AppSettings();
  MgSession? _session;
  List<Vehicle> _vehicles = <Vehicle>[];
  VehicleStatus? _status;
  DateTime? _statusFetchedAt;
  String _selectedMonth;
  EnergyMonthBundle? _energy;
  List<RawRecord> _records = <RawRecord>[];
  List<SyncStep> _syncSteps = initialSyncSteps();
  String? _errorMessage;
  String? _noticeMessage;
  final List<String> _logs = <String>[];
  int _selectedTab = 0;

  // ---------------------------------------------------------------------------
  // Getters
  // ---------------------------------------------------------------------------

  bool get initialized => _initialized;
  bool get busy => _busy;
  bool get syncing => _syncing;
  String? get busyLabel => _busyLabel;
  AppSettings get settings => _settings;
  AppDataSource get dataSource => _settings.dataSource;

  /// 已进入内容态（主壳）。Ctrl+Enter 兼容别名：[active]。
  bool get entered => _entered;
  bool get active => _entered;

  bool get isDemo => _entered && _settings.dataSource == AppDataSource.demo;
  bool get isLive => _entered && _settings.dataSource == AppDataSource.live;
  bool get hasSession => _session != null;
  bool get allowLiveLogin => _allowLiveLogin;
  bool get canShowOfflineCache => _canShowOfflineCache;

  List<Vehicle> get vehicles => List<Vehicle>.unmodifiable(_vehicles);
  String? get selectedVin => _settings.selectedVin;
  Vehicle? get vehicle {
    final vin = _settings.selectedVin;
    if (vin == null) return null;
    for (final v in _vehicles) {
      if (v.vin == vin) return v;
    }
    return null;
  }

  VehicleStatus? get status => _status;
  DateTime? get statusFetchedAt => _statusFetchedAt;
  String get selectedMonth => _selectedMonth;
  EnergyMonthBundle? get energy => _energy;
  bool get energyLoading => _energyLoading;
  List<RawRecord> get records => List<RawRecord>.unmodifiable(_records);
  List<SyncStep> get syncSteps => List<SyncStep>.unmodifiable(_syncSteps);
  String? get errorMessage => _errorMessage;
  String? get noticeMessage => _noticeMessage;
  List<String> get logs => List<String>.unmodifiable(_logs);
  int get selectedTab => _selectedTab;

  /// 实时模式显示脱敏手机号；示例模式显示演示账号；离线缓存/退出后为 null。
  String? get accountPhoneMasked {
    if (isDemo) return DemoData.demoAccountPhoneMasked;
    final raw = _session?.phoneMasked;
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    return trimmed.contains('*') ? trimmed : maskPhone(trimmed);
  }

  String get lastSyncLabel {
    final t = _statusFetchedAt ?? _energy?.fetchedAt;
    return t == null ? '尚未同步' : '最后同步 ${relativeSince(t, now: _now())}';
  }

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  Future<void> init() async {
    if (_initialized) return;
    try {
      final db = _db;
      if (db != null) await db.init();
      final loaded = await _settingsStore?.load();
      if (loaded != null) _settings = loaded;
      _selectedMonth = _settings.selectedMonth ?? currentMonthKey(_now());

      // 正式版首屏始终是登录 / 离线缓存入口；不再自动进入示例模式。
      // 需要预览 UI 时用 --dart-define=MG_PREVIEW_MODE=true 构建预览包。
      if (const bool.fromEnvironment('MG_PREVIEW_MODE')) {
        _vehicles = List<Vehicle>.of(DemoData.vehicles);
        final vin = _resolveSelectedVin() ?? _vehicles.first.vin;
        _settings = _settings.copyWith(
          dataSource: AppDataSource.demo,
          onboardingSeen: true,
          selectedVin: vin,
          selectedMonth: _selectedMonth,
        );
        _entered = true;
        _applyDemoContent();
        _syncSteps = _demoStepsDone();
        _log('预览模式已载入');
      } else if (_settings.onboardingSeen &&
          _settings.dataSource == AppDataSource.live) {
        await _restoreLive();
      } else {
        await _loadCachedVehicles();
      }
      await _reloadRecordsInternal();
    } catch (e) {
      _setError('初始化失败：${_friendlyError(e)}');
    }
    _initialized = true;
    _notify();
    if (_autoRefreshOnInit && _session != null && _entered) {
      _autoRefreshOnInit = false;
      unawaited(refreshAll(force: false));
    }
  }

  Future<void> _restoreLive() async {
    await _loadCachedVehicles();
    MgSession? session;
    try {
      session = await _secure?.read();
    } catch (_) {
      session = null;
    }
    _session = session;
    if (session == null) {
      _entered = false;
      _canShowOfflineCache = _vehicles.isNotEmpty;
      return;
    }
    final vin = _resolveSelectedVin();
    if (vin != null) _settings = _settings.copyWith(selectedVin: vin);
    _selectedTab = 0;
    _entered = true;
    _canShowOfflineCache = _vehicles.isNotEmpty;
    if (vin != null) await _loadLiveCache(vin);
    _autoRefreshOnInit = true;
  }

  @override
  void dispose() {
    _disposed = true;
    try {
      _client?.close();
    } catch (_) {}
    final db = _db;
    if (db != null) {
      unawaited(db.close().catchError((Object _) {}));
    }
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Messages / logs
  // ---------------------------------------------------------------------------

  void _log(String message) {
    final line = '${hm(_now())} ${redactForLog(message)}';
    _logs.add(line);
    if (_logs.length > 80) _logs.removeRange(0, _logs.length - 80);
  }

  void _setError(String message) {
    _errorMessage = message;
    _noticeMessage = null;
    _log('错误：$message');
    _notify();
  }

  void _setNotice(String message) {
    _noticeMessage = message;
    _errorMessage = null;
    _notify();
  }

  void clearMessages() {
    if (_errorMessage == null && _noticeMessage == null) return;
    _errorMessage = null;
    _noticeMessage = null;
    _notify();
  }

  String _friendlyError(Object error) {
    if (error is MgApiException) return error.userMessage;
    if (error is AppException) return error.userMessage;
    return '操作失败，请稍后重试';
  }

  // ---------------------------------------------------------------------------
  // Mode entry / auth
  // ---------------------------------------------------------------------------

  void setAllowLiveLogin(bool value) {
    if (_allowLiveLogin == value) return;
    _allowLiveLogin = value;
    _log(value ? '本次允许真实登录（仅内存生效）' : '已关闭本次真实登录');
    _notify();
  }

  Future<void> enterDemo() async {
    if (_busy) return;
    _busy = true;
    _busyLabel = '正在准备示例数据';
    _errorMessage = null;
    _notify();
    try {
      _session = null;
      _vehicles = List<Vehicle>.of(DemoData.vehicles);
      _selectedMonth = currentMonthKey(_now());
      _settings = _settings.copyWith(
        dataSource: AppDataSource.demo,
        onboardingSeen: true,
        selectedVin: _vehicles.first.vin,
        selectedMonth: _selectedMonth,
      );
      await _saveSettings();
      _entered = true;
      _selectedTab = 0;
      _allowLiveLogin = false;
      _energyLoading = false;
      _syncing = false;
      _applyDemoContent();
      _syncSteps = _demoStepsDone();
      _log('进入示例模式（示例数据，不联网）');
      await _reloadRecordsInternal();
      _notify();
    } catch (e) {
      _setError('无法进入示例模式：${_friendlyError(e)}');
    } finally {
      _busy = false;
      _busyLabel = null;
      _notify();
    }
  }

  Future<bool> loginLive({
    required String phone,
    required String password,
  }) async {
    if (!_allowLiveLogin) {
      _setError('真实登录默认关闭。请先勾选「本次允许真实登录」并了解风险。');
      return false;
    }
    final trimmedPhone = phone.trim();
    if (!isValidPhone(trimmedPhone)) {
      _setError('请输入正确的 11 位手机号。');
      return false;
    }
    if (password.isEmpty) {
      _setError('请输入密码。');
      return false;
    }
    final client = _client;
    if (client == null) {
      _setError('当前控制器未配置网络客户端。');
      return false;
    }
    if (_busy || _syncing) return false;
    _busy = true;
    _busyLabel = '正在登录 MG Live…';
    _errorMessage = null;
    _noticeMessage = null;
    _notify();
    MgSession? session;
    try {
      session = await client.login(phone: trimmedPhone, password: password);
      _session = session;
      try {
        await _secure?.write(session);
      } catch (_) {
        _log('安全存储写入失败，会话仅保留在内存中');
      }
      _settings = _settings.copyWith(
        dataSource: AppDataSource.live,
        onboardingSeen: true,
        selectedMonth: currentMonthKey(_now()),
      );
      _selectedMonth = _settings.selectedMonth!;
      _allowLiveLogin = false; // 单次尝试，无论成功失败都重置
      _entered = true;
      _selectedTab = 0;
      _vehicles = <Vehicle>[];
      _status = null;
      _statusFetchedAt = null;
      _energy = null;
      _syncSteps = initialSyncSteps();
      await _saveSettings();
      _busyLabel = '正在读取车辆列表…';
      _notify();

      final vehicles = await client.fetchVehicles(session);
      if (vehicles.isEmpty) {
        throw const AppException(
          '登录成功，但账号下没有可用车辆。请确认车主已授权该账号查看车辆。',
          kind: AppErrorKind.business,
        );
      }
      _vehicles = vehicles;
      try {
        await _db?.saveVehicles(vehicles);
      } catch (_) {
        _log('车辆列表缓存写入失败');
      }
      final previousVin = _settings.selectedVin;
      String vin = vehicles.first.vin;
      for (final v in vehicles) {
        if (v.vin == previousVin) vin = v.vin;
      }
      _settings = _settings.copyWith(selectedVin: vin);
      await _saveSettings();
      await _loadLiveCache(vin);
      // 释放 busy 才能进入 refreshAll。
      _busy = false;
      _busyLabel = null;
      _notify();
      await refreshAll(force: true);
      return _session != null && _entered;
    } on MgApiException catch (e) {
      _allowLiveLogin = false;
      if (e.kind == MgErrorKind.auth) {
        await _handleSessionExpired(message: e.userMessage);
      } else {
        _discardHalfLogin();
        _setError(e.userMessage);
      }
      return false;
    } on AppException catch (e) {
      _allowLiveLogin = false;
      _discardHalfLogin();
      _setError(e.userMessage);
      return false;
    } catch (e) {
      _allowLiveLogin = false;
      _discardHalfLogin();
      _setError('登录失败：请检查网络后重试（不会自动重试）。如果手机 MG Live 被挤下线，请重新登录手机端。');
      _log('登录异常类型：${e.runtimeType}');
      return false;
    } finally {
      _busy = false;
      _busyLabel = null;
      _notify();
    }
  }

  void _discardHalfLogin() {
    _session = null;
    _entered = false;
    _vehicles = <Vehicle>[];
    _status = null;
    _statusFetchedAt = null;
    _energy = null;
    try {
      unawaited(_secure?.clear().catchError((Object _) {}));
    } catch (_) {}
    _settings = _settings.copyWith(
      dataSource: AppDataSource.live,
      onboardingSeen: true,
      clearSelectedVin: true,
    );
  }

  /// 结束示例 / 退出登录并回到欢迎页；不清除本地台账缓存。
  Future<void> logout() async {
    if (_busy) return;
    _allowLiveLogin = false;
    _syncing = false;
    _energyLoading = false;
    _selectedTab = 0;
    if (isDemo) {
      _entered = false;
      _session = null;
      _settings = _settings.copyWith(dataSource: AppDataSource.live);
      await _saveSettings();
      _setNotice('已退出登录');
      return;
    }
    try {
      await _secure?.clear();
    } catch (_) {
      _log('安全存储清理失败');
    }
    _session = null;
    _entered = false;
    _canShowOfflineCache = _vehicles.isNotEmpty;
    _settings = _settings.copyWith(
      dataSource: AppDataSource.live,
      onboardingSeen: true,
    );
    await _saveSettings();
    _setNotice('已退出登录，本地缓存仍保留在设备上');
  }

  Future<void> _handleSessionExpired({String? message}) async {
    _session = null;
    _allowLiveLogin = false;
    _syncing = false;
    _energyLoading = false;
    _entered = false;
    _canShowOfflineCache = _vehicles.isNotEmpty;
    try {
      await _secure?.clear();
    } catch (_) {}
    _settings = _settings.copyWith(
      dataSource: AppDataSource.live,
      onboardingSeen: true,
    );
    await _saveSettings();
    _setError(message ?? '登录已失效，请重新登录。本地缓存仍可离线查看。');
  }

  Future<void> enterOfflineCache() async {
    if (_vehicles.isEmpty) {
      _setError('没有可用的本地缓存。');
      return;
    }
    _session = null;
    _entered = true;
    _selectedTab = 0;
    _settings = _settings.copyWith(
      dataSource: AppDataSource.live,
      onboardingSeen: true,
    );
    final vin = _resolveSelectedVin();
    if (vin != null) {
      _settings = _settings.copyWith(selectedVin: vin);
      await _loadLiveCache(vin);
    }
    _syncSteps = initialSyncSteps()
        .map((s) => s.copyWith(state: SyncStepState.skipped, detail: '离线缓存'))
        .toList(growable: false);
    await _reloadRecordsInternal();
    _setNotice('当前离线，仅显示本地缓存；重新登录后可刷新。');
  }

  // ---------------------------------------------------------------------------
  // Refresh / sync
  // ---------------------------------------------------------------------------

  Future<void> refreshAll({bool force = true}) async {
    if (!_initialized) return;
    if (_busy || _syncing) return;

    if (isDemo) {
      _syncing = true;
      _syncSteps = initialSyncSteps();
      _notify();
      _applyDemoContent();
      _syncSteps = _demoStepsDone();
      _syncing = false;
      _energyLoading = false;
      _setNotice('车辆数据已刷新');
      return;
    }
    if (!isLive) return;
    final session = _session;
    if (session == null) {
      _setError('当前离线，重新登录后才能刷新。');
      return;
    }
    final client = _client;
    final db = _db;
    if (client == null) {
      _setError('当前控制器未配置网络客户端。');
      return;
    }

    _syncing = true;
    _energyLoading = false;
    _errorMessage = null;
    _noticeMessage = null;
    _syncSteps = initialSyncSteps();
    _notify();
    final warnings = <String>[];
    try {
      // 1. vehicles
      _setStep('vehicles', SyncStepState.running);
      try {
        final vehicles = await client.fetchVehicles(session);
        if (vehicles.isEmpty) {
          throw const AppException(
            '账号下没有可用车辆。请确认车主已授权该账号查看车辆。',
            kind: AppErrorKind.business,
          );
        }
        _vehicles = vehicles;
        try {
          await db?.saveVehicles(vehicles);
        } catch (_) {
          _log('车辆列表缓存写入失败');
        }
        final vin = _resolveSelectedVin() ?? vehicles.first.vin;
        _settings = _settings.copyWith(selectedVin: vin);
        _setStep('vehicles', SyncStepState.done, detail: '${vehicles.length} 辆');
      } on MgApiException catch (e) {
        if (e.kind == MgErrorKind.auth) rethrow;
        _setStep('vehicles', SyncStepState.failed, detail: e.userMessage);
        warnings.add('车辆列表：${e.userMessage}');
        if (_vehicles.isEmpty) rethrow;
      }

      final vin = _resolveSelectedVin();
      if (vin == null) {
        throw const AppException(
          '尚未选择车辆。',
          kind: AppErrorKind.business,
        );
      }

      // 2. status
      _setStep('status', SyncStepState.running);
      try {
        final raw = await client.fetchVehicleStatus(session, vin);
        final status = Normalize.vehicleStatus(raw);
        if (status.hasAnyData) {
          _status = status;
          _statusFetchedAt = _now();
          try {
            await db?.saveStatusSnapshot(vin, status);
          } catch (_) {
            _log('车况缓存写入失败');
          }
        }
        await _persistRaw(
          source: 'status',
          bizKey: 'status:$vin',
          vin: vin,
          envelope: raw,
        );
        _setStep(
          'status',
          SyncStepState.done,
          detail: status.hasAnyData ? '已更新' : '接口返回空数据',
        );
      } on MgApiException catch (e) {
        if (e.kind == MgErrorKind.auth) rethrow;
        _setStep('status', SyncStepState.failed, detail: e.userMessage);
        warnings.add('车况：${e.userMessage}');
      } catch (e) {
        final msg = _friendlyError(e);
        _setStep('status', SyncStepState.failed, detail: msg);
        warnings.add('车况：$msg');
      }

      // 3-8. energy month bundle
      EnergyMonthBundle? cached;
      try {
        cached = await db?.loadEnergyBundle(vin, _selectedMonth);
      } catch (_) {
        cached = null;
      }
      final bundle = await _fetchEnergyMonth(
        vin: vin,
        month: _selectedMonth,
        session: session,
        cached: cached,
        warnings: warnings,
      );
      _energy = bundle;
      _energyLoading = false;
      await _reloadRecordsInternal();
      _log(
        '刷新完成：vehicles=${_vehicles.length}，energy.hasData=${bundle.hasData}，warnings=${warnings.length}',
      );
      if (warnings.isEmpty) {
        _noticeMessage = '已同步最新只读数据';
      } else {
        _noticeMessage = '已同步，${warnings.length} 项未更新：${warnings.first}';
      }
    } on MgApiException catch (e) {
      if (e.kind == MgErrorKind.auth) {
        await _handleSessionExpired(message: '登录已失效，请重新登录。本地缓存仍可离线查看。');
      } else {
        _setError(e.userMessage);
      }
    } on AppException catch (e) {
      _setError(e.userMessage);
    } catch (e) {
      _setError('刷新失败：${_friendlyError(e)}');
      _log('刷新异常类型：${e.runtimeType}');
    } finally {
      _syncing = false;
      _notify();
    }
  }

  Future<void> refreshStatus() async {
    if (!_initialized || _busy || _syncing) return;
    if (isDemo) {
      _applyDemoContent();
      _setNotice('示例车况已更新');
      return;
    }
    if (!isLive) return;
    final session = _session;
    final client = _client;
    final vin = _resolveSelectedVin();
    if (session == null || client == null || vin == null) {
      _setError('当前离线或尚未选择车辆，无法刷新车况。');
      return;
    }
    _syncing = true;
    _setStep('status', SyncStepState.running);
    try {
      final raw = await client.fetchVehicleStatus(session, vin);
      final status = Normalize.vehicleStatus(raw);
      if (status.hasAnyData) {
        _status = status;
        _statusFetchedAt = _now();
        try {
          await _db?.saveStatusSnapshot(vin, status);
        } catch (_) {}
      }
      await _persistRaw(
        source: 'status',
        bizKey: 'status:$vin',
        vin: vin,
        envelope: raw,
      );
      _setStep(
        'status',
        SyncStepState.done,
        detail: status.hasAnyData ? '已更新' : '接口返回空数据',
      );
      await _reloadRecordsInternal();
      _setNotice('车况已更新');
    } on MgApiException catch (e) {
      if (e.kind == MgErrorKind.auth) {
        await _handleSessionExpired();
      } else {
        _setStep('status', SyncStepState.failed, detail: e.userMessage);
        _setError(e.userMessage);
      }
    } catch (e) {
      final msg = _friendlyError(e);
      _setStep('status', SyncStepState.failed, detail: msg);
      _setError('车况刷新失败：$msg');
    } finally {
      _syncing = false;
      _notify();
    }
  }

  Future<EnergyMonthBundle> _fetchEnergyMonth({
    required String vin,
    required String month,
    required MgSession session,
    EnergyMonthBundle? cached,
    required List<String> warnings,
  }) async {
    final client = _client;
    if (client == null) {
      throw const AppException('当前控制器未配置网络客户端。');
    }
    final db = _db;
    _resetSteps(energyStepIds);

    final now = _now();
    final parts = month.split('-');
    final y = int.tryParse(parts[0]) ?? now.year;
    final mo = int.tryParse(parts.length > 1 ? parts[1] : '') ?? now.month;
    final isCurrent = month == currentMonthKey(now);
    final end = isCurrent ? now : DateTime(y, mo + 1, 0, 23, 59, 59);
    final pt = '${ymd(end)}T${two(end.hour)}:${two(end.minute)}:${two(end.second)}';

    final configResult = await _runStep<
        (Map<String, dynamic>, EnergyConfig)>(
      id: 'energy_config',
      label: '能耗配置',
      warnings: warnings,
      action: () async {
        final env = await client.fetchEnergyConfig(session, vin);
        return (env, Normalize.energyConfig(env));
      },
      detailBuilder: (r) => r.$2.hasData ? '已读取' : '接口返回空数据',
    );
    await _persistRaw(
      source: 'energy.config',
      bizKey: 'energy.config:$vin:NHSJ',
      vin: vin,
      envelope: configResult?.$1,
    );

    final accResult = await _runStep<
        (Map<String, dynamic>, EnergyAccumulate)>(
      id: 'energy_accumulate',
      label: '累计数据',
      warnings: warnings,
      action: () async {
        final env = await client.fetchEnergyAccumulate(session, vin);
        return (env, Normalize.energyAccumulate(env));
      },
      detailBuilder: (r) => r.$2.hasData ? '已读取' : '接口返回空数据',
    );
    await _persistRaw(
      source: 'energy.accumulate',
      bizKey: 'energy.accumulate:$vin',
      vin: vin,
      envelope: accResult?.$1,
    );

    final summaryResult = await _runStep<
        (Map<String, dynamic>, EnergySummary?, EnergyBreakdown)>(
      id: 'energy_summary',
      label: '月度总览',
      warnings: warnings,
      action: () async {
        final env = await client.fetchEnergySummary(
          session,
          vin,
          month: month,
          pt: pt,
        );
        final summary = Normalize.energySummary(env, month: month);
        final breakdown = Normalize.energyBreakdown(env, month: month);
        return (env, summary, breakdown);
      },
      detailBuilder: (r) =>
          r.$2 == null && !r.$3.hasData ? '本月无数据' : monthLabel(month),
    );
    await _persistRaw(
      source: 'energy.summary',
      bizKey: 'energy.summary:$vin:$month',
      vin: vin,
      envelope: summaryResult?.$1,
    );

    final trendResult = await _runStep<(Map<String, dynamic>, EnergyTrend)>(
      id: 'energy_trend',
      label: '能耗趋势',
      warnings: warnings,
      action: () async {
        final env = await client.fetchEnergyTrend(
          session,
          vin,
          month: month,
          pt: pt,
        );
        return (env, Normalize.energyTrend(env, month: month));
      },
      detailBuilder: (r) =>
          r.$2.isEmpty ? '本月无逐日数据' : '${r.$2.days.length} 天',
    );
    await _persistRaw(
      source: 'energy.trend',
      bizKey: 'energy.trend:$vin:$month',
      vin: vin,
      envelope: trendResult?.$1,
    );

    final drivingResult = await _runStep<(Map<String, dynamic>, DrivingBehavior?)>(
      id: 'energy_driving',
      label: '驾驶行为',
      warnings: warnings,
      action: () async {
        final env = await client.fetchDrivingBehavior(
          session,
          vin,
          month: month,
          pt: pt,
        );
        return (env, Normalize.drivingBehavior(env, month: month));
      },
      detailBuilder: (r) => r.$2 == null ? '本月无数据' : '已读取',
    );
    await _persistRaw(
      source: 'energy.driving',
      bizKey: 'energy.driving:$vin:$month',
      vin: vin,
      envelope: drivingResult?.$1,
    );

    final chargingResult = await _runStep<(Map<String, dynamic>, ChargingBehavior?)>(
      id: 'energy_charging',
      label: '充电行为',
      warnings: warnings,
      action: () async {
        final env = await client.fetchChargingBehavior(
          session,
          vin,
          month: month,
          pt: pt,
        );
        return (env, Normalize.chargingBehavior(env, month: month));
      },
      detailBuilder: (r) => r.$2 == null ? '本月无数据' : '已读取',
    );
    await _persistRaw(
      source: 'energy.charging',
      bizKey: 'energy.charging:$vin:$month',
      vin: vin,
      envelope: chargingResult?.$1,
    );

    final rawResponses = <String, Map<String, dynamic>>{
      ...?cached?.rawResponses,
    };
    if (configResult != null) rawResponses['config'] = configResult.$1;
    if (accResult != null) rawResponses['accumulate'] = accResult.$1;
    if (summaryResult != null) rawResponses['summary'] = summaryResult.$1;
    if (trendResult != null) rawResponses['trend'] = trendResult.$1;
    if (drivingResult != null) rawResponses['driving'] = drivingResult.$1;
    if (chargingResult != null) rawResponses['charging'] = chargingResult.$1;

    // 真实接口字段补充（2026-12-30 真机响应核对）：
    // - summary 只有里程/平均电耗；总耗电 sumElc、充电量 chargeMonth 在 trend 里；
    // - 充电次数 fastChargeCnt+slowChargeCnt、充电时长在 charging 里；
    // - 分项分布（行驶/驻车）在 trend 里，summary 无分项字段。
    final trendSummary = trendResult == null
        ? null
        : Normalize.energySummary(trendResult.$1, month: month);
    final drivingValue = drivingResult?.$2 ?? cached?.driving;
    final chargingValue = chargingResult?.$2 ?? cached?.charging;
    final energyFallback = trendSummary?.energyKwh;
    final chargeFallback =
        chargingValue?.chargedKwh ?? trendSummary?.chargeKwh;
    final chargeCountFallback =
        (chargingValue?.fastCount != null || chargingValue?.slowCount != null)
            ? (chargingValue!.fastCount ?? 0) + (chargingValue.slowCount ?? 0)
            : null;
    var mergedSummary = summaryResult?.$2 ?? cached?.summary;
    if (mergedSummary == null &&
        (energyFallback != null || chargeFallback != null)) {
      mergedSummary = EnergySummary(
        month: month,
        energyKwh: energyFallback,
        chargeKwh: chargeFallback,
        chargeCount: chargeCountFallback,
        chargeDurationHours: chargingValue?.chargeDurationHours,
      );
    } else if (mergedSummary != null) {
      mergedSummary = mergedSummary.copyWith(
        energyKwh: mergedSummary.energyKwh ?? energyFallback,
        chargeKwh: mergedSummary.chargeKwh ?? chargeFallback,
        chargeCount: mergedSummary.chargeCount ?? chargeCountFallback,
        chargeDurationHours: mergedSummary.chargeDurationHours ??
            chargingValue?.chargeDurationHours,
        maxSpeedKmh: mergedSummary.maxSpeedKmh ?? drivingValue?.maxSpeedKmh,
        avgSpeedKmh: mergedSummary.avgSpeedKmh ?? drivingValue?.avgSpeedKmh,
        rapidAccelCount:
            mergedSummary.rapidAccelCount ?? drivingValue?.rapidAccelCount,
        rapidDecelCount:
            mergedSummary.rapidDecelCount ?? drivingValue?.rapidDecelCount,
        rapidTurnCount:
            mergedSummary.rapidTurnCount ?? drivingValue?.rapidTurnCount,
      );
    }
    var mergedBreakdown = (summaryResult?.$3.hasData ?? false)
        ? summaryResult!.$3
        : const EnergyBreakdown();
    if (!mergedBreakdown.hasData && trendResult != null) {
      mergedBreakdown = Normalize.energyBreakdown(trendResult.$1, month: month);
    }
    if (!mergedBreakdown.hasData && cached != null) {
      mergedBreakdown = cached.breakdown;
    }

    final bundle = EnergyMonthBundle(
      vin: vin,
      month: month,
      config: configResult?.$2 ?? cached?.config ?? const EnergyConfig(),
      accumulate:
          accResult?.$2 ?? cached?.accumulate ?? const EnergyAccumulate(),
      summary: mergedSummary,
      trend: trendResult?.$2 ?? cached?.trend ?? const EnergyTrend(),
      breakdown: mergedBreakdown,
      driving: drivingValue,
      charging: chargingValue,
      rawResponses: rawResponses,
      fetchedAt: now,
      partial: warnings.isNotEmpty,
      warnings: List<String>.unmodifiable(warnings),
    );
    if (db != null) {
      try {
        await db.saveEnergyBundle(bundle);
      } catch (_) {
        _log('能耗缓存写入失败');
      }
    }
    return bundle;
  }

  Future<T?> _runStep<T>({
    required String id,
    required String label,
    required Future<T> Function() action,
    required List<String> warnings,
    String Function(T result)? detailBuilder,
  }) async {
    _setStep(id, SyncStepState.running);
    try {
      final result = await action();
      _setStep(
        id,
        SyncStepState.done,
        detail: detailBuilder?.call(result) ?? '已更新',
      );
      return result;
    } on MgApiException catch (e) {
      if (e.kind == MgErrorKind.auth) {
        _setStep(id, SyncStepState.failed, detail: '登录已失效');
        rethrow;
      }
      _setStep(id, SyncStepState.failed, detail: e.userMessage);
      warnings.add('$label：${e.userMessage}');
      return null;
    } catch (e) {
      final msg = _friendlyError(e);
      _setStep(id, SyncStepState.failed, detail: msg);
      warnings.add('$label：$msg');
      return null;
    }
  }

  Future<void> loadMonth(String month, {bool force = false}) async {
    if (!_initialized) return;
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(month)) return;
    if (_syncing || _busy) return;

    _selectedMonth = month;
    _settings = _settings.copyWith(selectedMonth: month);
    unawaited(_saveSettings());

    if (isDemo) {
      _applyDemoContent();
      _notify();
      return;
    }
    if (!isLive) {
      _notify();
      return;
    }
    final vin = _resolveSelectedVin();
    if (vin == null) {
      _notify();
      return;
    }
    _energyLoading = true;
    _energy = null;
    _notify();

    EnergyMonthBundle? cached;
    try {
      cached = await _db?.loadEnergyBundle(vin, month);
      if (cached != null && !force) {
        _energy = cached;
        _energyLoading = false;
        await _reloadRecordsInternal();
        _setNotice('已显示本地缓存（${monthLabel(month)}）');
        return;
      }
      final session = _session;
      final client = _client;
      if (session == null || client == null) {
        _energy = cached;
        _energyLoading = false;
        _setError('当前离线，无法读取该月数据；已显示本地缓存（如有）。');
        return;
      }
      _syncing = true;
      final warnings = <String>[];
      final bundle = await _fetchEnergyMonth(
        vin: vin,
        month: month,
        session: session,
        cached: cached,
        warnings: warnings,
      );
      _energy = bundle;
      _energyLoading = false;
      await _reloadRecordsInternal();
      _log('月份 ${monthLabel(month)} 读取完成，warnings=${warnings.length}');
      if (warnings.isEmpty) {
        _noticeMessage = '${monthLabel(month)}数据已更新';
      } else {
        _noticeMessage = '${monthLabel(month)}：${warnings.length} 项未更新';
      }
    } on MgApiException catch (e) {
      _energy = cached;
      _energyLoading = false;
      if (e.kind == MgErrorKind.auth) {
        await _handleSessionExpired();
      } else {
        _setError(e.userMessage);
      }
    } catch (e) {
      _energy = cached;
      _energyLoading = false;
      _setError('读取能耗数据失败：${_friendlyError(e)}');
    } finally {
      _energyLoading = false;
      _syncing = false;
      _notify();
    }
  }

  Future<void> selectVehicle(String vin) async {
    if (!_vehicles.any((v) => v.vin == vin)) return;
    if (_settings.selectedVin == vin) return;
    _settings = _settings.copyWith(selectedVin: vin);
    await _saveSettings();
    _status = null;
    _statusFetchedAt = null;
    _energy = null;
    if (isDemo) {
      _applyDemoContent();
      _notify();
      return;
    }
    if (!isLive) {
      _notify();
      return;
    }
    await _loadLiveCache(vin);
    _notify();
    if (_session != null) {
      await refreshAll(force: true);
    } else {
      _setNotice('已切换到离线缓存车辆');
    }
  }

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  Future<void> setTheme(AppThemePreference theme) async {
    if (_settings.theme == theme) return;
    _settings = _settings.copyWith(theme: theme);
    await _saveSettings();
    _notify();
  }

  Future<void> togglePrivacy() async {
    _settings = _settings.copyWith(privacyMode: !_settings.privacyMode);
    await _saveSettings();
    _notify();
  }

  /// 更新本机记录的充电配置（不会向车辆下发任何写操作）。
  Future<void> setChargingProfile({
    int? limitPercent,
    int? currentA,
    bool? scheduledEnabled,
    String? scheduledTime,
  }) async {
    final limit = limitPercent?.clamp(50, 100) ?? _settings.chargeLimitPercent;
    final current = currentA ?? _settings.chargeCurrentA;
    final time = scheduledTime ?? _settings.scheduledChargeTime;
    final validCurrent = const <int>{8, 10, 13, 16, 32}.contains(current);
    final validTime = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(time);
    _settings = _settings.copyWith(
      chargeLimitPercent: limit,
      chargeCurrentA: validCurrent ? current : _settings.chargeCurrentA,
      scheduledChargeEnabled:
          scheduledEnabled ?? _settings.scheduledChargeEnabled,
      scheduledChargeTime: validTime ? time : _settings.scheduledChargeTime,
    );
    await _saveSettings();
    _notify();
  }

  void selectTab(int index) {
    final next = index.clamp(0, 3);
    if (_selectedTab == next) return;
    _selectedTab = next;
    _notify();
  }

  Future<void> _saveSettings() async {
    final store = _settingsStore;
    if (store == null) return;
    try {
      await store.save(_settings);
    } catch (_) {
      _log('设置写入失败');
    }
  }

  // ---------------------------------------------------------------------------
  // Records / backup / clear
  // ---------------------------------------------------------------------------

  Future<void> reloadRecords() async {
    await _reloadRecordsInternal();
    _notify();
  }

  Future<void> _reloadRecordsInternal() async {
    if (isDemo) {
      _records = _buildDemoRecords(_now());
      return;
    }
    final db = _db;
    if (db == null) return;
    try {
      _records = await db.listRawRecords(limit: 300);
    } catch (_) {
      _log('读取本地原始记录失败');
    }
  }

  Future<void> _persistRaw({
    required String source,
    required String bizKey,
    String? vin,
    required Map<String, dynamic>? envelope,
  }) async {
    if (envelope == null) return;
    final db = _db;
    if (db == null) return;
    try {
      await db.upsertRawRecord(
        RawRecord(
          source: source,
          bizKey: bizKey,
          vin: vin,
          payload: jsonEncode(envelope),
          fetchedAt: _now(),
        ),
      );
    } catch (_) {
      _log('原始响应写入失败（$source）');
    }
  }

  Future<String> exportBackupJson() async {
    try {
      final db = _db;
      final recs = isDemo || db == null
          ? List<RawRecord>.of(_records)
          : await db.listRawRecords(limit: 100000);
      final backup = <String, dynamic>{
        'format': backupFormat,
        'version': 1,
        'app': AppInfo.name,
        'exportedAt': _now().toUtc().toIso8601String(),
        'settings': <String, dynamic>{
          'theme': _settings.theme.name,
          'privacyMode': _settings.privacyMode,
          'selectedMonth': _settings.selectedMonth,
        },
        'records': recs.map((r) => r.toJson()).toList(growable: false),
      };
      return const JsonEncoder.withIndent('  ').convert(backup);
    } catch (e) {
      final ex = AppException('导出备份失败：${_friendlyError(e)}');
      _setError(ex.userMessage);
      throw ex;
    }
  }

  Future<bool> importBackupJson(String raw) async {
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const AppException('备份内容不是有效的 JSON 对象。', kind: AppErrorKind.storage);
      }
      final map = Map<String, dynamic>.from(decoded);
      final format = map['format'];
      if (format != backupFormat &&
          !legacyBackupFormats.contains(format)) {
        throw const AppException(
          '不是 MG Go 的备份文件（format 不匹配）。',
          kind: AppErrorKind.storage,
        );
      }
      final version = map['version'];
      if (version is! int || version < 1 || version > 1) {
        throw const AppException('备份版本不受支持。', kind: AppErrorKind.storage);
      }
      final recs = <RawRecord>[];
      final rawRecords = map['records'];
      if (rawRecords is List) {
        for (final item in rawRecords) {
          if (item is! Map) continue;
          try {
            final r = RawRecord.fromJson(Map<String, dynamic>.from(item));
            if (r.source.isNotEmpty && r.bizKey.isNotEmpty) recs.add(r);
          } catch (_) {
            // 跳过坏记录
          }
        }
      }
      final db = _db;
      var imported = 0;
      for (final r in recs) {
        try {
          if (db != null) {
            await db.upsertRawRecord(r);
          }
          imported++;
        } catch (_) {
          // 跳过坏记录
        }
      }
      final importedRecords = <RawRecord>[];
      if (db == null || isDemo) {
        importedRecords.addAll(recs);
      }
      if (importedRecords.isNotEmpty) {
        _records = <RawRecord>[...importedRecords, ..._records];
      }
      final s = map['settings'];
      if (s is Map) {
        final sm = Map<String, dynamic>.from(s);
        AppThemePreference? theme;
        for (final t in AppThemePreference.values) {
          if (t.name == sm['theme']) theme = t;
        }
        final month = sm['selectedMonth'];
        _settings = _settings.copyWith(
          theme: theme,
          privacyMode: sm['privacyMode'] is bool ? sm['privacyMode'] as bool : null,
          selectedMonth: month is String && RegExp(r'^\d{4}-\d{2}$').hasMatch(month)
              ? month
              : null,
        );
        await _saveSettings();
      }
      if (!isDemo) await _reloadRecordsInternal();
      _setNotice('已导入 $imported 条原始记录；车辆与快照将在下次同步后重建。');
      return true;
    } on AppException catch (e) {
      _setError(e.userMessage);
      return false;
    } catch (e) {
      _setError('导入备份失败：${_friendlyError(e)}');
      return false;
    }
  }

  Future<void> clearLocalData() async {
    if (_busy) return;
    _busy = true;
    _busyLabel = '正在清空本地数据';
    _notify();
    try {
      final db = _db;
      if (db != null) await db.clearAll();
      try {
        await _secure?.clear();
      } catch (_) {}
      try {
        await _settingsStore?.save(const AppSettings());
      } catch (_) {}
      _session = null;
      _allowLiveLogin = false;
      _entered = false;
      _canShowOfflineCache = false;
      _autoRefreshOnInit = false;
      _vehicles = <Vehicle>[];
      _status = null;
      _statusFetchedAt = null;
      _energy = null;
      _energyLoading = false;
      _records = <RawRecord>[];
      _syncSteps = initialSyncSteps();
      _selectedTab = 0;
      _selectedMonth = currentMonthKey(_now());
      _settings = const AppSettings();
      _logs.clear();
      _loggerClear();
      _noticeMessage = '本地数据已清空';
      _errorMessage = null;
      _notify();
    } catch (e) {
      _setError('清空失败：${_friendlyError(e)}');
    } finally {
      _busy = false;
      _busyLabel = null;
      _notify();
    }
  }

  void _loggerClear() {
    _logs.clear();
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  String? _resolveSelectedVin() {
    if (_vehicles.isEmpty) return null;
    final vin = _settings.selectedVin;
    if (vin != null && _vehicles.any((v) => v.vin == vin)) return vin;
    return _vehicles.first.vin;
  }

  Future<void> _loadCachedVehicles() async {
    final db = _db;
    if (db == null) return;
    try {
      final cached = await db.loadVehicles();
      _vehicles = cached;
      _canShowOfflineCache = cached.isNotEmpty;
    } catch (_) {
      _log('读取车辆缓存失败');
    }
  }

  Future<void> _loadLiveCache(String vin) async {
    final db = _db;
    if (db == null) return;
    try {
      final s = await db.loadStatusSnapshot(vin);
      _status = s;
      _statusFetchedAt = s?.updatedAt;
      final bundle = await db.loadEnergyBundle(vin, _selectedMonth);
      _energy = bundle;
      _energyLoading = false;
    } catch (_) {
      _log('读取本地快照失败');
    }
  }

  void _applyDemoContent() {
    final now = _now();
    final vin = _resolveSelectedVin() ?? DemoData.vehicles.first.vin;
    _settings = _settings.copyWith(
      selectedVin: vin,
      selectedMonth: _selectedMonth,
    );
    _status = DemoData.statusFor(vin, now: now);
    _statusFetchedAt = _status?.updatedAt ?? now;
    _energy = DemoData.energyBundle(vin: vin, month: _selectedMonth, now: now);
    _energyLoading = false;
    _records = _buildDemoRecords(now);
  }

  List<RawRecord> _buildDemoRecords(DateTime now) {
    final list = <RawRecord>[];
    final vin = _resolveSelectedVin();
    final status = _status;
    final energy = _energy;
    if (vin != null) {
      list.add(
        RawRecord(
          source: 'demo.vehicles',
          bizKey: 'vehicles',
          payload: jsonEncode(<String, dynamic>{
            'demo': true,
            'note': '示例数据，非真实车辆',
            'data': _vehicles.map((v) => v.toJson()).toList(growable: false),
          }),
          fetchedAt: now,
        ),
      );
    }
    if (vin != null && status != null) {
      list.add(
        RawRecord(
          source: 'demo.status',
          bizKey: 'status:$vin',
          vin: vin,
          payload: jsonEncode(<String, dynamic>{
            'demo': true,
            'data': status.toJson(),
          }),
          fetchedAt: now,
        ),
      );
    }
    if (vin != null && energy != null) {
      for (final entry in energy.rawResponses.entries) {
        list.add(
          RawRecord(
            source: 'demo.energy.${entry.key}',
            bizKey: 'energy.${entry.key}:$vin:${energy.month}',
            vin: vin,
            payload: jsonEncode(<String, dynamic>{
              'demo': true,
              ...entry.value,
            }),
            fetchedAt: energy.fetchedAt,
          ),
        );
      }
    }
    return list;
  }

  List<SyncStep> _demoStepsDone() => initialSyncSteps()
      .map((s) => s.copyWith(state: SyncStepState.done, detail: '示例数据'))
      .toList(growable: false);

  void _setStep(String id, SyncStepState state, {String? detail}) {
    final idx = _syncSteps.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    final next = List<SyncStep>.of(_syncSteps);
    next[idx] = next[idx].copyWith(state: state, detail: detail);
    _syncSteps = next;
    _notify();
  }

  void _resetSteps(List<String> ids) {
    _syncSteps = _syncSteps
        .map((s) => ids.contains(s.id) ? SyncStep(id: s.id, label: s.label) : s)
        .toList(growable: false);
    _notify();
  }
}
