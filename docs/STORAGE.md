# MG Go · 存储层说明（STORAGE）

> 作用域：`lib/services/storage/**`、`test/storage/**`、`docs/STORAGE.md`（storage owner）。
> 契约来源：`docs/TEAM_SPEC.md` §3.4（存储层接口）、§4（数据与缓存策略）、§6（备份格式）、§7（验收）。  
> 本文档只描述存储层已经实现并被测试覆盖的行为；控制器/UI/真机验证见 `docs/QA_REPORT.md` 与根 `README.md`。

## 1. 职责与不变量

存储层只做三件事：

| 组件 | 文件 | 介质 | 内容 |
|---|---|---|---|
| `DatabaseService` | `lib/services/storage/database_service.dart` | SQLite（`mg_go.db`） | 原始响应 `raw_records` + 模型 JSON 快照 `key_values` |
| `SecureSessionStore` | `lib/services/storage/secure_session_store.dart` | `flutter_secure_storage`（Keystore / Keychain） | **唯一**的会话存放处（`mg_go_session_v1`） |
| `SettingsStore` | `lib/services/storage/settings_store.dart` | `shared_preferences` | 非敏感设置（`mg_go_settings_v1`） |

键名/表名常量集中在 `lib/services/storage/storage_keys.dart`（`StorageKeys`）；`lib/services/storage/storage.dart` 为统一导出出口。

**硬边界（与 TEAM_SPEC §0/§3.4 一致）**

- **凭据不入普通库**：`DatabaseService` 的 `raw_records` / `key_values` 不保存 `loginToken`、`swapToken`、`zoneAccessToken`、密码、`x-sign`、`x-token` 等任何会话/签名凭据；不建「凭据表」「账号表」。
- **会话只在安全存储**：仅 `SecureSessionStore` 读写 `MgSession`（其 `toJson()` 含令牌）；不参与导出备份、不写设置、不进 SQLite。
- **不打印敏感字段**：存储层不调用 `print`/`debugPrint`/日志框架；异常只做控制流处理，不输出 session、payload、VIN 原文到日志。`SecureSessionStore` 的异常文本可能含平台细节，一律不记录。
- **不虚构数据**：快照/能耗/车辆只保存调用方传入的模型对象；读取缺失返回 `null`/空列表，不补占位值。
- **不接触真实账号**：测试只使用演示 VIN（`LSJDEM07A0A000001` / `…002`）与假令牌字符串；仓库无真实凭据。

## 2. 文件清单

```
lib/services/storage/
  storage.dart              统一导出出口
  storage_keys.dart         StorageKeys：数据库文件名、schema 版本、表名、键名、键构造函数
  database_service.dart     DatabaseService：SQLite 缓存（支持 inMemory / pathOverride）
  secure_session_store.dart SecureSessionStore：会话安全存储
  settings_store.dart       SettingsStore：设置读写
test/storage/
  support/fake_secure_storage.dart  内存版 FlutterSecureStorage（仅测试）
  database_service_test.dart        raw UPSERT/排序/过滤/删除、快照往返、clearAll、持久化、损坏自愈、旧 SQLite 兼容分支
  secure_session_store_test.dart    会话往返、键名、损坏/缺字段清理、读写/清理异常路径
  settings_store_test.dart          设置往返、默认值、损坏回退、覆盖写、不污染其他键
docs/STORAGE.md            本文档
```

## 3. SQLite（`DatabaseService`）

### 3.1 打开与生命周期

- 文件名：`mg_go.db`，默认位于 `getApplicationDocumentsDirectory()`（`path_provider`）。
- 测试/特殊环境可注入：`DatabaseService(pathOverride: ..., factory: ...)`；`factory` 默认 `sqflite` 插件工厂，测试传 `databaseFactoryFfi`。
- 内存模式：`static Future<DatabaseService> inMemory()`，使用 `sqflite_common_ffi` 的 `databaseFactoryFfi` + `inMemoryDatabasePath`，返回**已初始化**的实例；每次调用是独立数据库（`singleInstance: false`），`close()` 后数据丢弃。
- `init()`：幂等；并发调用共享同一次打开。`init()` 未显式调用时，首个读写方法会按需打开。
- 打开选项：`version: 1`（`StorageKeys.schemaVersion`）、`onCreate` 建两张表、`singleInstance: false`（每个 `DatabaseService` 实例持有独立连接；同一文件多实例由 SQLite 文件锁协调，测试可重开/并行）。
- `close()`：幂等；若正在打开会先等待再关闭；关闭后再次读写会按需重新打开（文件库保留数据，`:memory:` 得到空库）。
- 打开/写入的 I/O 异常（磁盘、权限等）会向上抛出，由调用方（`AppController`）捕获并转为用户可读提示；**损坏的缓存内容**不会抛异常（见 3.6）。

### 3.2 表结构（schema v1）

```sql
CREATE TABLE IF NOT EXISTS raw_records (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  source TEXT NOT NULL,
  biz_key TEXT NOT NULL,
  vin TEXT,
  payload TEXT NOT NULL,
  fetched_at TEXT NOT NULL,
  UNIQUE(source, biz_key)
);

CREATE TABLE IF NOT EXISTS key_values (
  "key" TEXT PRIMARY KEY,
  "value" TEXT NOT NULL
);
```

- `raw_records`：`source` 例 `vehicles` / `status` / `energy.config` / `energy.summary` / `energy.trend` / `energy.driving` / `energy.charging`；`biz_key` 为幂等业务键（如 `<vin>:<month>`）；`vin` 可为 `NULL`（车辆列表等非单车记录）；`payload` 为上游 envelope 的 **JSON 字符串原文**（保留脱敏前内容，界面经隐私模式脱敏渲染）；`fetched_at` 为 ISO-8601 文本。
- `key_values`：`key` 为约定键，`value` 为模型 `toJson()` 的 JSON 字符串。
- `AUTOINCREMENT` 会额外生成 SQLite 内部表 `sqlite_sequence`，属于正常现象。

### 3.3 `key_values` 键约定

| 键 | 写入方法 | 读取方法 | 值 |
|---|---|---|---|
| `vehicles` | `saveVehicles(List<Vehicle>)` | `loadVehicles()` | `List<Vehicle.toJson()>` 的 JSON 数组（整表覆盖） |
| `status:<vin>` | `saveStatusSnapshot(vin, status)` | `loadStatusSnapshot(vin)` | `VehicleStatus.toJson()`（覆盖写） |
| `energy:<vin>:<month>`（month=`YYYY-MM`） | `saveEnergyBundle(bundle)`（取 `bundle.vin`/`bundle.month`） | `loadEnergyBundle(vin, month)` | `EnergyMonthBundle.toJson()`（按月独立覆盖写） |

键的生成统一走 `StorageKeys.vehicles` / `StorageKeys.statusSnapshot(vin)` / `StorageKeys.energyBundle(vin, month)`；测试直接查询数据库验证了落盘键名。

### 3.4 方法契约与语义

| 方法 | 语义 |
|---|---|
| `Future<void> init()` | 打开数据库并建表；幂等 |
| `Future<void> upsertRawRecord(RawRecord record)` | 按 `(source, bizKey)` 幂等写入：不存在则插入；已存在则更新 `vin`/`payload`/`fetched_at` 并**保留原 `id`**。`payload` 原样存储，不重新编码 |
| `Future<List<RawRecord>> listRawRecords({String? vin, String? source, int? limit})` | 精确过滤 `vin`/`source`（可同时给出，AND）；`ORDER BY fetched_at DESC, id DESC`；`limit == null` 不限，`limit <= 0` 返回空列表；无匹配返回空列表 |
| `Future<void> deleteRawRecords({String? source, String? vin})` | 只给 `source`/只给 `vin` 时按该字段删除；同时给出按 AND 删除；**两者都为 `null` 时清空整张 `raw_records`**。`vin = ?` 不会匹配 `vin IS NULL` 的记录。键/条件不存在时静默成功 |
| `Future<void> saveStatusSnapshot(String vin, VehicleStatus status)` | 写 `status:<vin>` |
| `Future<VehicleStatus?> loadStatusSnapshot(String vin)` | 读 `status:<vin>`；不存在或损坏返回 `null`（损坏键被清理） |
| `Future<void> saveEnergyBundle(EnergyMonthBundle bundle)` | 写 `energy:<bundle.vin>:<bundle.month>` |
| `Future<EnergyMonthBundle?> loadEnergyBundle(String vin, String month)` | 读 `energy:<vin>:<month>`；不存在、损坏或 JSON 内 `vin`/`month` 与键不一致时返回 `null` 并清理该键 |
| `Future<void> saveVehicles(List<Vehicle> vehicles)` | 写 `vehicles`（整表覆盖；空列表也会写入 `[]`） |
| `Future<List<Vehicle>> loadVehicles()` | 读 `vehicles`；未保存或整体损坏返回空列表（整体损坏时清理键）；单条损坏见 3.6 |
| `Future<void> clearAll()` | 在**同一事务**中 `DELETE` `raw_records` 与 `key_values`；不触碰安全存储与设置 |
| `Future<void> close()` | 关闭连接；幂等；关闭后按需重开 |
| `Future<DatabaseService> inMemory()`（static） | 已初始化的独立内存库，测试用 |
| `bool get usesNativeUpsert`（诊断） | 当前连接是否走 SQLite 原生 `ON CONFLICT ... DO UPDATE`（见 3.7） |

`upsertRawRecord` / `_putValue` 的 SQL 写法：

```sql
-- raw_records（SQLite >= 3.24）
INSERT INTO raw_records (source, biz_key, vin, payload, fetched_at)
VALUES (?, ?, ?, ?, ?)
ON CONFLICT(source, biz_key) DO UPDATE SET
  vin = excluded.vin,
  payload = excluded.payload,
  fetched_at = excluded.fetched_at;

-- key_values（SQLite >= 3.24）
INSERT INTO key_values ("key", "value") VALUES (?, ?)
ON CONFLICT("key") DO UPDATE SET "value" = excluded."value";
```

### 3.5 `fetched_at` 与排序

- `fetched_at` 存 `record.fetchedAt.toIso8601String()` **原文**，读取用 `RawRecord.fromJson`（`DateTime.tryParse`）还原：本地 `DateTime` 原样往返（`isUtc == false`），UTC `DateTime` 原样往返（`isUtc == true`），微秒精度保留。
- `listRawRecords` 按 `fetched_at` 文本降序，同一时间按 `id` 降序。应用内记录统一由 `DateTime.now()`（本地时间）生成，因此字符串序与时间序一致；**调用方应保持单一时间表示**——若混用本地时间字符串与带 `Z` 的 UTC 字符串，文本序不等价于时刻序。备份导入保留原字符串（我方导出的记录会保持原有表示）。
- 未显式要求时间范围过滤；记录页/备份导出使用 `limit` 控制条数（当前控制器：记录页 `limit: 300`，备份导出 `limit: 100000`）。

### 3.6 损坏缓存的自愈策略

加载类方法对「内容损坏」一律按**缓存未命中**处理，不把解析异常抛给 UI：

| 场景 | 行为 |
|---|---|
| 快照/能耗/车辆值为非法 JSON、顶层类型不对 | 返回 `null` / 空列表，并删除该键 |
| 车况快照为 `{}`（空对象） | 视为损坏：返回 `null` 并删除 |
| 能耗包 JSON 合法但 `vin`/`month` 与请求键不一致 | 视为损坏：返回 `null` 并删除该键 |
| `vehicles` 列表中夹杂非对象、缺非空 `vin` 或单条解析失败的项 | 跳过坏项，返回其余合法项；不清空整表 |
| 清理损坏键时数据库报错 | 吞掉清理错误，仍返回未命中；下次加载重试清理 |
| 数据库 I/O 本身失败（非内容损坏） | 向上抛出，由调用方处理 |

`SettingsStore` 的损坏回退见 §5（损坏设置不会被 `load` 删除，下一次 `save` 覆盖）。`SecureSessionStore` 的损坏会话**会**被立即删除（§4）。

### 3.7 SQLite 版本兼容（UPSERT）

- 原生 `ON CONFLICT ... DO UPDATE` 需要 SQLite **>= 3.24.0**（Android 11 / API 30 及以上系统自带版本满足；Android 8–10 系统 SQLite 较旧）。
- 当前 Android `minSdk = 26`。为兼容旧系统，`DatabaseService` 在打开连接后执行 `SELECT sqlite_version()`：
  - `>= 3.24`：走原生 UPSERT（上节 SQL）；
  - `< 3.24`（或探测失败）：同一事务内 `UPDATE ... WHERE 主键/唯一键`，`changes == 0` 时再 `INSERT`，语义与 UPSERT 等价（保留原 `id`、不产生重复行）。
- 该兼容分支由 `forceLegacyUpsert: true`（仅测试用构造参数）强制覆盖测试；默认连接在测试宿主上验证 `usesNativeUpsert == true`。
- 说明：这是对「`ON CONFLICT(source,biz_key) DO UPDATE`」契约的旧系统兜底；新系统始终使用原生 UPSERT。

### 3.8 `inMemory()` 与测试环境

- `flutter test` 中 `sqflite` 平台插件不可用（`getApplicationDocumentsDirectory` / 插件方法通道无实现），因此 storage 测试全部使用：
  - `DatabaseService.inMemory()`（内存库）；或
  - `DatabaseService(pathOverride: <临时目录文件>, factory: databaseFactoryFfi)`（文件库，用于验证真实落盘、重开持久化、直接查表校验 schema/键名、注入损坏数据）。
- 空的 `pathOverride` 默认路径（`path_provider`）仅在真机/模拟器运行时使用，未在本地单测覆盖（见 §8）。
- `test/storage/support/fake_secure_storage.dart` 是内存版 `FlutterSecureStorage` 子类，按当前锁定版本 `flutter_secure_storage 9.2.4` 的 `read`/`write`/`delete` 签名实现；只测试存储层逻辑，不测试平台 Keystore。

## 4. `SecureSessionStore`（会话安全存储）

- 介质：`flutter_secure_storage`；默认 `const FlutterSecureStorage()`（Android 侧由插件使用 Keystore 加密；`AndroidManifest.xml` 已配置 `allowBackup="false"`、`fullBackupContent="false"`、`dataExtractionRules`，避免安全存储/应用数据进入系统备份——manifest 由 lead/qa 维护）。
- 键：`mg_go_session_v1`（`StorageKeys.session`）。
- 值：`jsonEncode(session.toJson())`；读取 `jsonDecode` 后 `MgSession.fromJson`。`MgSession` 来自 `lib/services/mg/mg_session.dart`（protocol owner），字段与 TEAM_SPEC §3.2 一致。
- 接口：

| 方法 | 行为 |
|---|---|
| `Future<MgSession?> read()` | 未保存/空串 → `null`；合法会话 → `MgSession`；损坏/不完整 → 删除损坏数据并返回 `null`；底层 `read` 抛异常 → 返回 `null`（**不删除**现有数据，不打印异常） |
| `Future<void> write(MgSession session)` | 覆盖写入 `mg_go_session_v1`；序列化/平台写入异常向上抛出，由调用方处理（不会写入半截数据） |
| `Future<void> clear()` | 删除 `mg_go_session_v1`；平台删除异常向上抛出（调用方决定是否继续内存登出）；可重复调用 |
| `SecureSessionStore({FlutterSecureStorage? storage})` | 注入 fake 便于测试；默认 `const FlutterSecureStorage()` |

- **损坏判定**（任一命中即按 §4 清理）：
  1. 内容不是合法 JSON 或顶层不是对象（`{...}`）；
  2. `MgSession.fromJson` 抛异常；
  3. `loginToken` 或 `userId` 去空白后为空（`MgSession.fromJson` 对缺失字段宽容返回空串，本层负责拒绝不完整会话，避免「已登录」假象）。
- 清理损坏数据失败时 `read()` 仍返回 `null`，不抛异常、不记录内容。
- 本类无日志、无 `toString` 覆盖、不读其他键、不触碰 `shared_preferences`/SQLite/备份。
- 实测覆盖（fake）：键名与 JSON 编码、完整/仅必填会话往返、覆盖写、clear 重复调用、损坏 JSON/非对象/缺 `loginToken`/缺 `userId` 清理、读取异常不删数据、清理失败仍返回 `null`、write/clear 异常向上抛出、空串按未保存处理、不读写其他键。

## 5. `SettingsStore`（设置）

- 介质：`shared_preferences`；键 `mg_go_settings_v1`（`StorageKeys.settings`）。
- 值：`jsonEncode(settings.toJson())`，即 `AppSettings` 的 `theme / privacyMode / dataSource / onboardingSeen / selectedVin / selectedMonth`；**不含**会话、令牌、密码、账号。
- 接口：

| 方法 | 行为 |
|---|---|
| `Future<AppSettings> load()` | 未保存、空串、非法 JSON、顶层非对象 → `const AppSettings()`；合法对象交给 `AppSettings.fromJson`（缺失字段用默认值；未知枚举回退默认值；未知字段忽略）。损坏数据不会在 `load` 时被删除，下一次 `save` 覆盖 |
| `Future<void> save(AppSettings settings)` | 覆盖写 `mg_go_settings_v1` |
| `Future<void> clear()` | 可选便利方法：移除该键，`load` 回到默认值；不动其他键 |
| `SettingsStore({SharedPreferences? preferences})` | 可注入实例；未注入时首次读写调用 `SharedPreferences.getInstance()` 并缓存 |

- 默认值（`const AppSettings()`）：`theme = dark`、`privacyMode = false`、`dataSource = demo`、`onboardingSeen = false`、`selectedVin = null`、`selectedMonth = null`。
- 实测覆盖：默认值、完整/枚举/可空字段往返、覆盖写、跨实例共享、无注入构造、7 类损坏输入回退、部分字段/未知枚举/未知字段、`clear` 不影响其他键、落盘 JSON 仅含 6 个非敏感字段。

## 6. 缓存策略（与 TEAM_SPEC §4 对应）

存储层提供能力，写入/读取时机由 `AppController` 决定；当前接线方式如下（以 `lib/state/app_controller.dart` 为准）：

| 场景 | 存储层动作 |
|---|---|
| 启动 `init()` | `db.init()`；`settingsStore.load()` 恢复主题/隐私/数据源/最近选择；`secureStore.read()` 恢复会话（无会话按未登录） |
| 实时模式同步（8 步） | 每个成功步骤：`upsertRawRecord` 写原始 envelope（`source` 如 `vehicles`/`status`/`energy.*`，`bizKey` 幂等）+ 对应模型快照：`saveVehicles` / `saveStatusSnapshot` / `saveEnergyBundle`；单步失败保留旧缓存 |
| 再次进入 / 离线缓存 | 优先 `loadVehicles` / `loadStatusSnapshot` / `loadEnergyBundle` 读缓存展示；刷新由用户触发或进入页面一次（不做后台轮询） |
| `loadMonth(month)` | 实时模式先读 `energy:<vin>:<month>` 缓存；`force` 或缺失时联网拉取并 `saveEnergyBundle` |
| 月度切换 | 每月独立键，互不覆盖；跨月/跨车隔离（已测） |
| 示例模式 | 使用 `DemoData`，不写 SQLite（由控制器决定；存储层不感知示例数据） |
| 登录失效（401） | 控制器清理会话（`secureStore.clear()`）并保留 SQLite 缓存，便于离线查看 |
| 记录页 `reloadRecords()` | `listRawRecords(limit: 300)`，按 `fetched_at DESC` |
| 导出备份 | 控制器用 `listRawRecords(limit: 100000)` + `settings` 组装备份 JSON；**不含会话/密码/token**。备份保留原始响应与 VIN，仅由用户主动导出到本地，UI 应提示妥善保管（由 UI/controller 实现） |
| 导入备份 | 控制器校验 `format`/`version`，把记录转 `RawRecord` 后逐条 `upsertRawRecord`（按 `(source,bizKey)` 合并去重）；坏记录跳过 |
| 退出登录 | 清 `SecureSessionStore`；本地缓存默认保留（由控制器决定是否清） |
| 清空本地数据 `clearLocalData()` | 控制器调用 `db.clearAll()`（清空两表）+ `secureStore.clear()` + `settingsStore.save(const AppSettings())`；存储层 `clearAll` 本身只管两张表 |

**幂等与覆盖**：`raw_records` 按 `(source, biz_key)` 唯一；`vehicles` 与 `status:<vin>`、`energy:<vin>:<month>` 均覆盖写，重试同一同步步骤不会产生重复数据。

## 7. 凭据与隐私边界（汇总）

| 数据 | 位置 | 是否进备份 | 是否进日志 |
|---|---|---|---|
| 登录会话（`loginToken` / `zoneAccessToken` / `swapToken` 等） | 仅 `flutter_secure_storage`（`mg_go_session_v1`） | 否 | 否 |
| 密码 | 不落盘（仅登录请求内存中使用，协议层负责） | 否 | 否 |
| 原始响应（可能含 VIN、手机号脱敏串等） | SQLite `raw_records.payload` | 用户主动导出时包含（并提示） | 否（控制器日志为固定中文摘要，不打印 payload/VIN 原文） |
| 车辆/车况/能耗模型快照 | SQLite `key_values` | 否（备份只含 `records` + 部分 settings） | 否 |
| 设置（主题/隐私/数据源/最近选择） | `shared_preferences`（`mg_go_settings_v1`） | 备份只含 `theme`/`privacyMode`/`selectedMonth` 子集 | 否 |
| 签名常量 | `lib/services/mg/zone_config.dart`（protocol owner） | 否 | 否（存储层不接触） |

- 隐私模式影响界面显示（VIN/车牌/手机号/原始 JSON 脱敏），不改变本地原始数据与用户主动导出的备份；存储层保留原文，脱敏渲染由 `lib/core/privacy.dart` 与 UI 负责。
- 数据库位于应用私有文档目录，依赖 Android 应用沙箱与系统全盘加密；存储层**不做** SQLite 字段级加密（无凭据数据；原始响应含 VIN，属本地敏感数据，用户导出备份需自行妥善保管）。
- 无真实账号/真实凭据进入仓库或测试；`MgSession` 的 `toString()`/`toRedactedJson()` 由 protocol 提供脱敏输出，存储层不打印。

## 8. 验证记录与已知限制

### 8.1 本次验证（2026-12-30，macOS arm64 开发机）

环境：Flutter 3.50.4（stable，Dart 3.14.4）；锁定依赖 `sqflite 2.4.8`、`sqflite_common_ffi 2.3.7+1`、`sqlite3 2.9.4`、`flutter_secure_storage 9.2.4`、`shared_preferences 2.5.6`、`path_provider 2.1.7`、`path 1.9.1`、`flutter_lints 5.0.0`。

| 命令 | 结果 |
|---|---|
| `flutter test test/storage` | **55 passed**（`database_service_test.dart` 30、`settings_store_test.dart` 10、`secure_session_store_test.dart` 15） |
| `flutter analyze lib/services/storage test/storage` | **No issues found** |

`database_service_test.dart` 覆盖点：

- 内存模式：`inMemory()` 幂等、未 `init` 按需打开、raw 往返/幂等 UPSERT（id 保留）/不同键共存/降序/`vin`+`source`+`limit`（含 0、负数）/按 source、vin、组合、全部删除（不误删 `vin IS NULL`）、UTC 与微秒时间往返；车况完整与 null 字段往返、覆盖写与 vin 隔离；能耗完整/最小包往返、vin+month 隔离与覆盖；车辆往返/空列表/覆盖；`clearAll`；多实例隔离；`close` 幂等与内存库重开为空。
- 旧 SQLite 兼容分支：`forceLegacyUpsert` 下 raw UPSERT 等价语义（更新、保留 id、不重复）、`key_values` 覆盖/插入/往返、`clearAll`；同时断言默认连接 `usesNativeUpsert == true`。
- 文件模式（`pathOverride` + `databaseFactoryFfi`）：建表、列名/非空约束、`UNIQUE(source, biz_key)` 生效、落盘键名（`status:<vin>`、`energy:<vin>:<month>`、`vehicles`）与 JSON 内容、关闭重开持久化、注入损坏数据后的自愈清理、车辆单条损坏跳过、`clearAll` 落盘。

`settings_store_test.dart` 覆盖点见 §5；`secure_session_store_test.dart` 覆盖点见 §4。

### 8.2 依赖说明（供集成/构建参考）

- `sqflite_common_ffi` 当前放在 **`dependencies`**（而非仅 `dev_dependencies`）：`DatabaseService.inMemory()` 位于 `lib/`，运行时 import 该包；`flutter test` 可解析 dev 依赖，但 `flutter analyze` 会报 `depend_on_referenced_packages`，release 构建也不保证 dev 依赖可用。
- 版本固定为 **`sqflite_common_ffi: 2.3.7+1`**（依赖 `sqlite3 ^2.9.4`）：最新 `2.4.x` 会解析到 `sqlite3 3.x`，带 build hooks / native assets（`native_toolchain_c`），在 `flutter test` 与 debug APK 构建时需要编译原生库；`2.3.7+1` 在 macOS 测试宿主直接使用系统 `libsqlite3`，无 native assets 步骤。如未来升级 `sqflite_common_ffi`，需重新验证构建与 `inMemory()`。
- `DatabaseService.inMemory()` 不会在生产路径被调用；APK 中该分支不会打开 FFI 数据库。

### 8.3 已知限制 / 未验证项

- **真机安全存储未由 storage owner 复测**：`flutter_secure_storage 9.2.4` 的 Android Keystore 路径（加密 SharedPreferences、设备解锁/备份恢复等）只在 fake 上验证了存储层逻辑；真机/模拟器由 QA 验证（见 `docs/QA_REPORT.md`）。
- **默认文件路径未在单测覆盖**：`getApplicationDocumentsDirectory()` 依赖平台插件，`flutter test` 中不可用；路径拼装逻辑简单（目录 + `mg_go.db`），由真机/模拟器运行验证。
- **旧版 SQLite 兼容分支**：`forceLegacyUpsert` 在 ffi（现代 SQLite）上验证语义，未在真实 Android 8–10 设备上跑过；若后续把 `minSdk` 提到 30+，可移除该分支。
- **`fetched_at` 排序**：依赖调用方统一时间表示（应用内 `DateTime.now()` 本地时间）；混合 UTC/本地字符串的排序见 §3.5。
- **无 SQLite 加密**：见 §7；不存凭据，原始响应含 VIN，依赖应用沙箱与用户导出备份时的妥善保管。
- **未做 schema 迁移**：当前 `schemaVersion = 1` 仅有 `onCreate`；若未来改表结构，需提升 `StorageKeys.schemaVersion` 并在 `_openInternal` 增加 `onUpgrade`（同步更新本文档与测试）。
- **Web/桌面未验证**：项目目标为 Android；`sqflite` 插件在非 Android/iOS/macOS 平台不工作，不在本次验收范围。
- **备份导出/导入、清空数据、隐私脱敏的端到端行为**由 controller/UI 实现，不属于存储层单测；本层只保证 `listRawRecords`/`upsertRawRecord`/`clearAll`/设置/会话等原语符合契约。

## 9. 维护约定

1. 改表名/键名：只改 `StorageKeys`，同步 `docs/STORAGE.md` 与测试（测试直接断言 `status:<vin>`、`energy:<vin>:<month>`、`vehicles`、`mg_go_session_v1`、`mg_go_settings_v1`）。
2. 改模型 `toJson/fromJson`：存储层不复制字段，直接透传；若字段类型/嵌套变化，跑 `test/storage` 确认往返深比较。
3. 新增缓存类型：优先复用 `key_values` + 明确键前缀，遵守「非凭据」边界；非敏感设置走 `SettingsStore`；任何令牌只走 `SecureSessionStore`。
4. 不增加日志输出；若必须诊断，使用固定中文摘要，不拼接 payload/VIN/token。
