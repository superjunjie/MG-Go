import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import '../../models/energy_models.dart';
import '../../models/raw_record.dart';
import '../../models/vehicle.dart';
import '../../models/vehicle_status.dart';
import 'storage_keys.dart';

/// 本地 SQLite 缓存服务（`mg_go.db`）。
///
/// 只保存非凭据的业务缓存：
/// - `raw_records`：脱敏前的原始响应（按 `(source, biz_key)` 幂等 UPSERT）；
/// - `key_values`：车辆列表、车况快照、月度能耗包的模型 JSON 快照。
///
/// 令牌、密码等会话凭据只允许存放在 `SecureSessionStore`（系统安全存储）；
/// 本服务不读写、不打印任何会话或凭据字段。
class DatabaseService {
  /// 创建服务实例；真正打开数据库发生在 [init] 或首个读写方法。
  ///
  /// - [pathOverride]：覆盖数据库文件路径，便于测试注入临时路径。
  /// - [factory]：覆盖 sqflite 工厂，测试可传 `databaseFactoryFfi`。
  /// - [forceLegacyUpsert]：仅用于测试旧版 SQLite 兼容分支（UPDATE + INSERT）；
  ///   生产环境不要设置，服务会自动探测 SQLite 版本。
  DatabaseService({
    String? pathOverride,
    sqflite.DatabaseFactory? factory,
    bool forceLegacyUpsert = false,
  })  : _pathOverride = pathOverride,
        _factory = factory,
        _forceLegacyUpsert = forceLegacyUpsert;

  /// 创建一个已初始化的内存数据库服务（`sqflite_common_ffi`），仅用于测试。
  ///
  /// 每次调用都会打开独立的 `:memory:` 数据库（`singleInstance: false`），
  /// 实例之间互不共享；[close] 后数据丢弃。
  static Future<DatabaseService> inMemory() async {
    ffi.sqfliteFfiInit();
    final service = DatabaseService(
      pathOverride: sqflite.inMemoryDatabasePath,
      factory: ffi.databaseFactoryFfi,
    );
    await service.init();
    return service;
  }

  final String? _pathOverride;
  final sqflite.DatabaseFactory? _factory;
  final bool _forceLegacyUpsert;

  sqflite.Database? _db;
  Future<sqflite.Database>? _opening;
  bool _usesNativeUpsert = false;

  /// 当前连接是否使用 SQLite 原生 `ON CONFLICT ... DO UPDATE`（SQLite >= 3.24）。
  ///
  /// 旧版 SQLite（如 Android 8–10 系统自带）自动退化为 `UPDATE` + `INSERT`，
  /// 语义一致（保留原 `id`）。打开数据库后该值才有效。
  bool get usesNativeUpsert => _usesNativeUpsert;

  // ---------------------------------------------------------------------------
  // 生命周期
  // ---------------------------------------------------------------------------

  /// 打开数据库并建表；可重复调用（幂等）。
  Future<void> init() async {
    await _ensureOpen();
  }

  /// 关闭数据库连接；可重复调用。关闭后再次读写会按需重新打开。
  Future<void> close() async {
    final pending = _opening;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {
        // 打开失败的连接无需关闭；错误已交给原调用方处理。
      }
    }
    final db = _db;
    _db = null;
    if (db != null) {
      await db.close();
    }
  }

  Future<sqflite.Database> _ensureOpen() {
    final db = _db;
    if (db != null) return Future<sqflite.Database>.value(db);
    final pending = _opening;
    if (pending != null) return pending;
    final future = _openInternal();
    _opening = future;
    return future;
  }

  Future<sqflite.Database> _openInternal() async {
    try {
      final path = await _resolvePath();
      final factory = _factory ?? sqflite.databaseFactory;
      final db = await factory.openDatabase(
        path,
        options: sqflite.OpenDatabaseOptions(
          version: StorageKeys.schemaVersion,
          onCreate: _createSchema,
          // 每个服务实例持有独立连接：内存库互不共享，文件库重开/测试也可控。
          singleInstance: false,
        ),
      );
      _usesNativeUpsert = !_forceLegacyUpsert && await _detectUpsertSupport(db);
      _db = db;
      return db;
    } finally {
      _opening = null;
    }
  }

  Future<bool> _detectUpsertSupport(sqflite.Database db) async {
    try {
      final rows = await db.rawQuery('SELECT sqlite_version() AS version');
      if (rows.isEmpty) return false;
      final parts = (rows.first['version']?.toString() ?? '').split('.');
      if (parts.length < 2) return false;
      final major = int.tryParse(parts[0]);
      final minor = int.tryParse(parts[1]);
      if (major == null || minor == null) return false;
      // UPSERT 自 SQLite 3.24.0（2018-06）起支持。
      return major > 3 || (major == 3 && minor >= 24);
    } catch (_) {
      // 探测失败时选择兼容性更好的 UPDATE + INSERT 分支。
      return false;
    }
  }

  Future<String> _resolvePath() async {
    final override = _pathOverride;
    if (override != null) return override;
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, StorageKeys.databaseFileName);
  }

  Future<void> _createSchema(sqflite.Database db, int version) async {
    await db.execute('''
CREATE TABLE IF NOT EXISTS ${StorageKeys.rawRecordsTable} (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  source TEXT NOT NULL,
  biz_key TEXT NOT NULL,
  vin TEXT,
  payload TEXT NOT NULL,
  fetched_at TEXT NOT NULL,
  UNIQUE(source, biz_key)
)
''');
    await db.execute('''
CREATE TABLE IF NOT EXISTS ${StorageKeys.keyValuesTable} (
  "key" TEXT PRIMARY KEY,
  "value" TEXT NOT NULL
)
''');
  }

  // ---------------------------------------------------------------------------
  // raw_records：原始响应
  // ---------------------------------------------------------------------------

  static const String _rawColumns =
      'id, source, biz_key, vin, payload, fetched_at';

  /// 写入或覆盖一条原始记录；`(source, biz_key)` 相同则更新
  /// `vin` / `payload` / `fetched_at`（保留原 `id`）。
  ///
  /// `fetched_at` 以 `DateTime.toIso8601String()` 原样存储，读取时按
  /// `DateTime.tryParse` 还原。
  Future<void> upsertRawRecord(RawRecord record) async {
    final db = await _ensureOpen();
    final fetchedAt = record.fetchedAt.toIso8601String();
    if (_usesNativeUpsert) {
      await db.rawInsert(
        'INSERT INTO ${StorageKeys.rawRecordsTable} '
        '(source, biz_key, vin, payload, fetched_at) VALUES (?, ?, ?, ?, ?) '
        'ON CONFLICT(source, biz_key) DO UPDATE SET '
        'vin = excluded.vin, payload = excluded.payload, '
        'fetched_at = excluded.fetched_at',
        <Object?>[
          record.source,
          record.bizKey,
          record.vin,
          record.payload,
          fetchedAt,
        ],
      );
      return;
    }
    // 旧版 SQLite 兼容路径：等价于 ON CONFLICT(source, biz_key) DO UPDATE。
    await db.transaction((txn) async {
      final updated = await txn.rawUpdate(
        'UPDATE ${StorageKeys.rawRecordsTable} SET '
        'vin = ?, payload = ?, fetched_at = ? '
        'WHERE source = ? AND biz_key = ?',
        <Object?>[
          record.vin,
          record.payload,
          fetchedAt,
          record.source,
          record.bizKey,
        ],
      );
      if (updated == 0) {
        await txn.rawInsert(
          'INSERT INTO ${StorageKeys.rawRecordsTable} '
          '(source, biz_key, vin, payload, fetched_at) VALUES (?, ?, ?, ?, ?)',
          <Object?>[
            record.source,
            record.bizKey,
            record.vin,
            record.payload,
            fetchedAt,
          ],
        );
      }
    });
  }

  /// 列出原始记录，按 `fetched_at` 降序（同一时间按 `id` 降序）。
  ///
  /// [vin] / [source] 为精确过滤；[limit] 为 null 时不限制，`<= 0` 返回空列表。
  Future<List<RawRecord>> listRawRecords({
    String? vin,
    String? source,
    int? limit,
  }) async {
    if (limit != null && limit <= 0) return <RawRecord>[];
    final db = await _ensureOpen();
    final where = <String>[];
    final args = <Object?>[];
    if (vin != null) {
      where.add('vin = ?');
      args.add(vin);
    }
    if (source != null) {
      where.add('source = ?');
      args.add(source);
    }
    final sql = StringBuffer(
      'SELECT $_rawColumns FROM ${StorageKeys.rawRecordsTable}',
    );
    if (where.isNotEmpty) {
      sql.write(' WHERE ${where.join(' AND ')}');
    }
    sql.write(' ORDER BY fetched_at DESC, id DESC');
    if (limit != null) {
      sql.write(' LIMIT ?');
      args.add(limit);
    }
    final rows = await db.rawQuery(sql.toString(), args);
    return rows.map(_rowToRawRecord).toList();
  }

  /// 删除原始记录；[source] 与 [vin] 都为 null 时清空整张 `raw_records` 表。
  ///
  /// 同时给出时按 `source = ? AND vin = ?` 删除；只给一个时按该字段过滤。
  Future<void> deleteRawRecords({String? source, String? vin}) async {
    final db = await _ensureOpen();
    final where = <String>[];
    final args = <Object?>[];
    if (source != null) {
      where.add('source = ?');
      args.add(source);
    }
    if (vin != null) {
      where.add('vin = ?');
      args.add(vin);
    }
    await db.delete(
      StorageKeys.rawRecordsTable,
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
    );
  }

  RawRecord _rowToRawRecord(Map<String, Object?> row) =>
      RawRecord.fromJson(<String, dynamic>{
        'id': row['id'],
        'source': row['source'],
        'bizKey': row['biz_key'],
        'vin': row['vin'],
        'payload': row['payload'],
        'fetchedAt': row['fetched_at'],
      });

  // ---------------------------------------------------------------------------
  // key_values：模型 JSON 快照
  // ---------------------------------------------------------------------------

  /// 保存车况快照，键为 `status:<vin>`（覆盖写）。
  Future<void> saveStatusSnapshot(String vin, VehicleStatus status) async {
    await _putValue(
      StorageKeys.statusSnapshot(vin),
      jsonEncode(status.toJson()),
    );
  }

  /// 读取车况快照；不存在、损坏或结构为空时返回 null，损坏的键会被清理。
  Future<VehicleStatus?> loadStatusSnapshot(String vin) async {
    final key = StorageKeys.statusSnapshot(vin);
    final map = await _readJsonMap(key);
    if (map == null) return null;
    if (map.isEmpty) {
      await _deleteValueQuietly(key);
      return null;
    }
    try {
      return VehicleStatus.fromJson(map);
    } catch (_) {
      // 缓存反序列化失败按未命中处理，并删除损坏数据。
      await _deleteValueQuietly(key);
      return null;
    }
  }

  /// 保存月度能耗包，键为 `energy:<vin>:<month>`（覆盖写）。
  Future<void> saveEnergyBundle(EnergyMonthBundle bundle) async {
    await _putValue(
      StorageKeys.energyBundle(bundle.vin, bundle.month),
      jsonEncode(bundle.toJson()),
    );
  }

  /// 读取月度能耗包；不存在、损坏或 `vin`/`month` 与键不匹配时返回 null，
  /// 损坏的键会被清理。
  Future<EnergyMonthBundle?> loadEnergyBundle(String vin, String month) async {
    final key = StorageKeys.energyBundle(vin, month);
    final map = await _readJsonMap(key);
    if (map == null) return null;
    try {
      final bundle = EnergyMonthBundle.fromJson(map);
      if (bundle.vin != vin || bundle.month != month) {
        await _deleteValueQuietly(key);
        return null;
      }
      return bundle;
    } catch (_) {
      // 缓存反序列化失败按未命中处理，并删除损坏数据。
      await _deleteValueQuietly(key);
      return null;
    }
  }

  /// 保存车辆列表，键为 `vehicles`（整表覆盖写）。
  Future<void> saveVehicles(List<Vehicle> vehicles) async {
    final payload = jsonEncode(
      vehicles.map((v) => v.toJson()).toList(growable: false),
    );
    await _putValue(StorageKeys.vehicles, payload);
  }

  /// 读取车辆列表；不存在或整体损坏时返回空列表（损坏数据会被清理）。
  ///
  /// 列表中的非对象项、缺少非空 `vin` 的项或单条解析失败的项会被跳过，
  /// 其余合法项仍返回。
  Future<List<Vehicle>> loadVehicles() async {
    final raw = await _getValue(StorageKeys.vehicles);
    if (raw == null) return <Vehicle>[];
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      await _deleteValueQuietly(StorageKeys.vehicles);
      return <Vehicle>[];
    }
    if (decoded is! List) {
      await _deleteValueQuietly(StorageKeys.vehicles);
      return <Vehicle>[];
    }
    final vehicles = <Vehicle>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final vin = map['vin'];
      if (vin is! String || vin.trim().isEmpty) continue;
      try {
        vehicles.add(Vehicle.fromJson(map));
      } catch (_) {
        // 跳过单条无法解析的记录，其余可用缓存继续返回。
      }
    }
    return vehicles;
  }

  // ---------------------------------------------------------------------------
  // 数据管理
  // ---------------------------------------------------------------------------

  /// 清空 `raw_records` 与 `key_values` 两张表（同一事务）。
  ///
  /// 不触碰 `SecureSessionStore` 中的会话与 `SettingsStore` 中的设置；
  /// 退出登录 / 清空本地数据时的会话与设置处理由控制器决定。
  Future<void> clearAll() async {
    final db = await _ensureOpen();
    await db.transaction((txn) async {
      await txn.delete(StorageKeys.rawRecordsTable);
      await txn.delete(StorageKeys.keyValuesTable);
    });
  }

  // ---------------------------------------------------------------------------
  // 内部键值读写
  // ---------------------------------------------------------------------------

  Future<void> _putValue(String key, String value) async {
    final db = await _ensureOpen();
    if (_usesNativeUpsert) {
      await db.rawInsert(
        'INSERT INTO ${StorageKeys.keyValuesTable} '
        '("key", "value") VALUES (?, ?) '
        'ON CONFLICT("key") DO UPDATE SET "value" = excluded."value"',
        <Object?>[key, value],
      );
      return;
    }
    // 旧版 SQLite 兼容路径：等价于 ON CONFLICT("key") DO UPDATE。
    await db.transaction((txn) async {
      final updated = await txn.rawUpdate(
        'UPDATE ${StorageKeys.keyValuesTable} SET "value" = ? WHERE "key" = ?',
        <Object?>[value, key],
      );
      if (updated == 0) {
        await txn.rawInsert(
          'INSERT INTO ${StorageKeys.keyValuesTable} ("key", "value") VALUES (?, ?)',
          <Object?>[key, value],
        );
      }
    });
  }

  Future<String?> _getValue(String key) async {
    final db = await _ensureOpen();
    final rows = await db.rawQuery(
      'SELECT "value" FROM ${StorageKeys.keyValuesTable} '
      'WHERE "key" = ? LIMIT 1',
      <Object?>[key],
    );
    if (rows.isEmpty) return null;
    final value = rows.first['value'];
    return value is String ? value : null;
  }

  /// 读取并解析 JSON 对象；不存在返回 null；损坏时清理该键并返回 null。
  Future<Map<String, dynamic>?> _readJsonMap(String key) async {
    final raw = await _getValue(key);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      // 损坏的缓存按未命中处理，避免把解析异常泄漏给 UI。
    }
    await _deleteValueQuietly(key);
    return null;
  }

  Future<void> _deleteValueQuietly(String key) async {
    try {
      final db = await _ensureOpen();
      await db.delete(
        StorageKeys.keyValuesTable,
        where: '"key" = ?',
        whereArgs: <Object?>[key],
      );
    } catch (_) {
      // 自愈清理失败不阻塞读取；下次加载仍会按未命中处理。
    }
  }
}
