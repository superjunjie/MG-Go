> **历史说明（2026-12-30）**：本文是实现启动时的团队契约，部分内容（包名 `com.mg07.assistant` / 界面名 MG07 助手 / 默认 Zone 预设 / “无真实账号”）已被后续真实账号验证与改名 MG Go 更新；最终事实以 `README.md`、`docs/PROTOCOL.md`、`docs/VERIFICATION.md`、`docs/QA_REPORT.md` 为准。

# MG Go · 团队实现契约（v1）

> 目标：以桌面 README 的 MG07 只读协议与 Flutter 交接说明为协议真源，做一个 **Flutter · Material 3 · 本地优先** 的 MG07 只读车况与能耗台账 App。

## 0. 不可越界的边界

- **只读**：不实现任何控车、门锁、空调、车窗、寻车、数字钥匙、充电控制。
- **不虚构数据**：没有的接口（逐次行程、GPS 轨迹、逐条充电账单、电费）不做功能、不放假占位数据；真实模式缺失的字段显示「接口未提供」或空态；示例模式数据必须始终标注「示例数据」。
- **不存真实凭据到仓库/日志/测试**：真实登录由用户本人操作；仓库中只出现演示账号与示例数据。
- **真实登录默认关闭**：每次启动都必须由用户显式勾选「本次允许真实登录」才可发起登录；登录只尝试一次，不自动重试。
- **参考项目仅作产品与架构参考**：不复制其代码、截图、图标、图片素材。界面采用自研的 MG07 视觉（见 §5）。

## 1. 产品信息

- 应用名：**MG Go**；副标题：**只读车况与能耗台账**
- Dart 包名：`mg_go`；Android applicationId：`com.mggo.assistant`
- 平台：Android 优先（Flutter 3.50.x / Dart 3.14.x）
- 底部 5 个 Tab：**总览 / 车况 / 能耗 / 记录 / 设置**
- 首屏：欢迎 + 登录（示例模式入口 + 真实账号登录入口）
- 能量页 5 个子页：**总览 / 趋势 / 分布 / 驾驶行为 / 充电行为** + 月份切换
- 记录页：本地原始 JSON 记录（脱敏显示）+ 同步步骤 + 数据管理入口
- 设置页：账号/数据来源、主题、隐私模式、示例数据说明、导出/导入备份、清空本地数据、关于与免责声明

## 2. 目录与所有权（写作用域，冲突前先消息沟通）

| 作用域 | 负责文件 |
|---|---|
| **lead（根）** | `pubspec.yaml`、`analysis_options.yaml`、`lib/main.dart`、`lib/app.dart`、`lib/core/**`、`lib/models/**`、`lib/state/app_controller.dart`、`android/**`、根 `README.md`、`docs/{ARCHITECTURE,DESIGN,VERIFICATION}.md`、`design/screenshots/**` |
| **protocol** | `lib/services/mg/**`、`test/mg/**`、`docs/PROTOCOL.md` |
| **data** | `lib/services/normalize/**`、`lib/services/demo/**`、`test/normalize/**`、`docs/DATA_MODEL.md` |
| **storage** | `lib/services/storage/**`、`test/storage/**`、`docs/STORAGE.md` |
| **ui-shell** | `lib/ui/pages/{welcome,login,shell,dashboard,status,settings,vehicle_picker}_page.dart`、`lib/ui/widgets/common.dart`、`lib/ui/widgets/status_widgets.dart`、`test/ui/shell_test.dart` |
| **ui-energy** | `lib/ui/pages/{energy,records}_page.dart`、`lib/ui/widgets/charts.dart`、`lib/ui/widgets/energy_widgets.dart`、`test/ui/energy_test.dart` |
| **build-qa** | `tool/**`、`assets/icon/**`、`design/icon/**`、`design/screenshots/**`、`docs/QA_REPORT.md`（不要改业务源码；发现问题写进 QA_REPORT 并消息 lead/对应 owner） |

> 根负责集成与最终修复。任何跨作用域的修改先消息 lead，不要直接改别人的文件。

## 3. 核心接口契约（已由 root 写入 models / core）

### 3.1 模型（`lib/models/`，root 所有）

- `Vehicle`：`vin, modelName, seriesName, plateNumber, relation, source, raw`；`displayName`, `relationLabel`；`fromZone/json/fromJson`。
- `VehicleStatus`：`batteryPercent, rangeKm, odometerKm, frontLeftTireBar/frontRightTireBar/rearLeftTireBar/rearRightTireBar, exteriorTempC, interiorTempC, isLocked, doorsClosed, windowsClosed, trunkClosed, isOnline, isCharging, acOn, chargingRemainingMinutes, chargingPowerKw, chargeStateRaw, powerModeRaw, updatedAt, raw`；`hasAnyData`；`toJson/fromJson`。
- `EnergyConfig / EnergyAccumulate / EnergySummary / EnergyDay / EnergyTrend / EnergyBreakdown / EnergySegment / DrivingBehavior / ChargingBehavior / EnergyMonthBundle`：见 `lib/models/energy_models.dart`。
- `RawRecord`：`source, bizKey, vin, payload(JSON 字符串), fetchedAt`。
- `AppSettings`：`theme, privacyMode, dataSource(demo/live), onboardingSeen, selectedVin, selectedMonth`。
- `SyncStep` / `SyncStepState`：同步进度步骤。
- `AppException` / `AppErrorKind`：统一用户可读错误（协议层 `MgApiException` 可转换为它）。

### 3.2 协议层（protocol 实现，`lib/services/mg/`）

```dart
class MgSession {
  final String loginToken, userId, phoneMasked;
  final String? swapToken, saicUserId, zoneAccessToken, zoneUserId, nickname;
  final DateTime? expiresAt;
  Map<String, dynamic> toJson();
  factory MgSession.fromJson(Map<String, dynamic> json);
}

class MgClient {
  MgClient({http.Client? httpClient, Duration timeout = const Duration(seconds: 20), String? deviceId, DateTime Function()? clock});
  Future<MgSession> login({required String phone, required String password}); // loginV2 + 令牌交换，失败抛 MgApiException，不重试
  Future<MgSession> refreshZoneToken(MgSession session); // 刷新 zoneAccessToken（401 时调用一次）
  Future<List<Vehicle>> fetchVehicles(MgSession session);
  Future<Map<String, dynamic>> fetchVehicleStatus(MgSession session, String vin);
  Future<Map<String, dynamic>> fetchEnergyConfig(MgSession session, String vin, {String code = 'NHSJ'});
  Future<Map<String, dynamic>> fetchEnergyAccumulate(MgSession session, String vin);
  Future<Map<String, dynamic>> fetchEnergySummary(MgSession session, String vin, {required String month, required String pt});
  Future<Map<String, dynamic>> fetchEnergyTrend(MgSession session, String vin, {required String month, required String pt});
  Future<Map<String, dynamic>> fetchDrivingBehavior(MgSession session, String vin, {required String month, required String pt});
  Future<Map<String, dynamic>> fetchChargingBehavior(MgSession session, String vin, {required String month, required String pt});
  void close();
}
```

- 所有返回 `Map` 的方法返回**完整上游 envelope**（通常 `{code, data}` 或 `{resultCode, resultMsg, data}`），由 normalizer 解包；`fetchVehicles` 返回已解析的 `List<Vehicle>`。
- `LoginResult` 直接在 `login()` 内完成：`POST /app-mp/user/1.0/loginV2` → `POST /app-mp/user/1.1/getOutSideServiceToken`；必须得到 `loginToken, userId, zoneAccessToken`。响应字段容错（`data.result.token` / `data.token` / `data.loginData.token` 等）。
- `MgApiException {kind, code, userMessage, httpStatus}`，`MgErrorKind {network, timeout, auth, business, protocol, unknown}`。
- 签名：
  - Banma 登录/旧版：`msg = sort([data, path, timestamp, appType]).join('')`；`HMAC-SHA256(key=93721c4cc37640a29a1abf4e)`；**Base64URL 无填充**（按桌面 README 的 `signAppRequest`）；`path` 为不含 `/app-mp` 的接口相对路径；headers：`timestamp, app-type: mgapp, sign, brandCode: 2, appId: MG, Content-Type: application/json;charset=UTF-8`。
  - Zone/能耗：`material = nonce + "\n" + timestamp + "\n" + METHOD + "\n" + path + "\n" + appKey`；`x-sign = Base64(HMAC-SHA256(appSecret, material))`；`x-token` 为 zoneAccessToken；headers：`x-timestamp, x-nonce, x-appKey, x-sign, x-token, x-v: 4.0.0, t-devicetype: 2, t-devicename: 1, x-source: app, Content-Type: application/json; charset=UTF-8`（Zone 车辆/车况另加 `t-brand: MG`, `t-tenantcode: R_Tenant`, `t-channel: APP`, `sdk-version-name: 1.0.0`, `sdk-version-code: 1382`, `t-usertype: 2`, `t-platform: Android`, `t-deviceid`, `path` 等，可参考公开实现，多带无害）。
  - 签名常量**只写在** `lib/services/mg/zone_config.dart`（或同目录）里，不写进 README 的公开示例、不在日志中打印。默认采用参考抓包验证的 `MG Live` Zone 常量（`a253…` / `6a09…`）；同时在 `zone_config.dart` 里提供 `MgApp` 预设（`f093…` / `4ab6…`）并支持环境变量/`--dart-define` 覆盖（`MG_ZONE_APP_KEY`, `MG_ZONE_APP_SECRET`, `MG_ZONE_TOKEN_STYLE`）。默认 token 拼接规则：`zoneAccessToken` 若已以 `Bearer ` 开头则原样，否则加 `Bearer ` 前缀（可在常量处切换 raw/bearer）。文档必须如实写明：真实登录/Zone 链路沿用 README 验证过的契约与公开抓包常量，但**本机无真实账号，未做真车复测**。
- HTTP 超时 20s；只允许 HTTPS；不关闭证书校验；不记录 token/password/x-sign/VIN 原文到日志。日志一律经 `redactForLog`。
- 401/业务登录失效 → `MgErrorKind.auth`；业务失败解析 `err_resp.code/msg`、`resultCode/resultMsg`、`code`（能耗成功码为 `code == 200`）。

### 3.3 归一化层（data 实现，`lib/services/normalize/`）

```dart
abstract final class Normalize {
  static VehicleStatus vehicleStatus(Map<String, dynamic> envelope);
  static EnergyConfig energyConfig(Map<String, dynamic> envelope);
  static EnergyAccumulate energyAccumulate(Map<String, dynamic> envelope);
  static EnergySummary? energySummary(Map<String, dynamic> envelope, {required String month});
  static EnergyTrend energyTrend(Map<String, dynamic> envelope, {required String month});
  static EnergyBreakdown energyBreakdown(Map<String, dynamic> summaryEnvelope, {required String month});
  static DrivingBehavior? drivingBehavior(Map<String, dynamic> envelope, {required String month});
  static ChargingBehavior? chargingBehavior(Map<String, dynamic> envelope, {required String month});
}
```
- 规则来自 README：字符串数值转 num；`dayInfo[].pt` 是 `YYYYMMDD` 且无序，需排序；`energyType="0"`（AP4EM）；`chargeDuring` 小时；`chargeDay/chargeMonth` kWh；纯电不使用 `dmh*/oil*` 判车型；缺失字段为 `null`，不硬造；`data.isHasData == 0` / `data == null` → 空数据。
- 字段候选键要宽容（见 `lib/models/energy_models.dart` 注释）；保留 `raw`。
- `DemoData`（`lib/services/demo/demo_data.dart`）：固定演示车辆 2 辆（假 VIN `LSJDEM07A0A000001` / `...002`，车牌 `沪A·D0707` / `沪A·D0708`，车型 `MG07 620 长续航版` / `MG07 540 标准版`）、演示账号 `138****0707`；`DemoData.vehicles`, `DemoData.statusFor(vin)`, `DemoData.energyBundle({required vin, required month, DateTime? now})`（按月份确定性生成 6 个月以上数据，当前月到当天截止；含 config/accumulate/summary/trend/breakdown/driving/charging 和 rawResponses（可为示例占位原始 JSON））。演示数值自洽（距离×电耗≈电量、充电量≤总量等），避免真实 VIN/真实车主数据。
- `test/normalize/**` 覆盖：字符串数值、乱序 `dayInfo`、空数据、hybrid 分支、日期窗口、演示数据自洽。

### 3.4 存储层（storage 实现，`lib/services/storage/`）

```dart
class DatabaseService { // sqflite, 文件名 mg_go.db
  Future<void> init();
  Future<void> upsertRawRecord(RawRecord record); // unique(source, bizKey)
  Future<List<RawRecord>> listRawRecords({String? vin, String? source, int? limit});
  Future<void> deleteRawRecords({String? source, String? vin});
  Future<void> saveStatusSnapshot(String vin, VehicleStatus status);
  Future<VehicleStatus?> loadStatusSnapshot(String vin);
  Future<void> saveEnergyBundle(EnergyMonthBundle bundle);
  Future<EnergyMonthBundle?> loadEnergyBundle(String vin, String month);
  Future<void> saveVehicles(List<Vehicle> vehicles);
  Future<List<Vehicle>> loadVehicles();
  Future<void> clearAll();
  Future<void> close();
}
class SecureSessionStore { // flutter_secure_storage
  Future<MgSession?> read();
  Future<void> write(MgSession session);
  Future<void> clear();
}
class SettingsStore { // shared_preferences
  Future<AppSettings> load();
  Future<void> save(AppSettings settings);
}
```
- DB 表：`raw_records(id, source, biz_key, vin, payload, fetched_at, UNIQUE(source, biz_key))`、`key_values(key, value)`（存 vehicles JSON、status_<vin>、energy_<vin>_<month> 的模型 JSON）。模型均自带 `toJson/fromJson`。`payload` 只存脱敏前原始响应，但界面经脱敏渲染；不存 token。
- `backup` 由 controller 用 `listRawRecords` + settings 完成，不存凭据。
- 数据库需支持内存/测试模式（`DatabaseService.inMemory()` 或 `pathOverride` 可选）。

### 3.5 控制器（root 实现，`lib/state/app_controller.dart`）

```dart
enum AppDataSource { demo, live } // 在 app_settings.dart
class AppController extends ChangeNotifier {
  bool get initialized;
  bool get busy;
  bool get syncing;
  String? get busyLabel;
  AppSettings get settings;
  AppDataSource get dataSource;
  bool get isDemo;
  bool get isLive;
  bool get hasSession;
  bool get allowLiveLogin; // 内存，每次启动 false
  List<Vehicle> get vehicles;
  Vehicle? get vehicle;
  String? get selectedVin;
  VehicleStatus? get status;
  DateTime? get statusFetchedAt;
  String get selectedMonth; // YYYY-MM
  EnergyMonthBundle? get energy;
  bool get energyLoading;
  List<RawRecord> get records;
  List<SyncStep> get syncSteps;
  String? get errorMessage;
  String? get noticeMessage;
  List<String> get logs;
  bool get canShowOfflineCache;
  Future<void> init();
  Future<void> enterDemo();
  Future<void> enterOfflineCache();
  void setAllowLiveLogin(bool value);
  Future<bool> loginLive({required String phone, required String password});
  Future<void> logout();
  Future<void> refreshAll({bool force = true});
  Future<void> refreshStatus();
  Future<void> loadMonth(String month, {bool force = false});
  Future<void> selectVehicle(String vin);
  Future<void> setTheme(AppThemePreference theme);
  Future<void> togglePrivacy();
  Future<void> reloadRecords();
  Future<String> exportBackupJson();
  Future<bool> importBackupJson(String json);
  Future<void> clearLocalData();
  void clearMessages();
  void dispose();
}
```
- UI 只依赖以上 getter/方法，不直接 new 服务。
- 所有 UI 文案中文；错误用 `AppException.userMessage`；`errorMessage` 以 SnackBar/Banner 展示。
- 主题通过 `AppTheme`（`lib/core/theme.dart`）与 `settings.theme` 驱动；`privacyMode` 影响所有 VIN/车牌/手机号显示与原始 JSON。
- `AppController` 构造时可注入 `MgClient`, `DatabaseService`, `SecureSessionStore`, `SettingsStore`, `DemoData` 以便测试；`createDefault()` 用真实依赖（root 在 app.dart 中创建）。

## 4. 数据与缓存策略

- 进入示例模式：使用 `DemoData`，不联网；所有示例页面显示「示例数据」徽标。
- 实时模式：登录 → `fetchVehicles` → 选车（默认第一辆）→ 进入总览；进入/刷新时执行 8 步同步：车辆列表 → 车况 → 能耗配置 → 累计数据 → 月度总览 → 能耗趋势 → 驾驶行为 → 充电行为。每步有 `SyncStep` 状态；单步失败不阻塞其他步骤（登录失效除外），记录 warning。成功后写入 DB 与 raw_records；再次进入优先读缓存（离线可查），刷新用网络。
- `loadMonth(month)`：示例模式生成该月；实时模式读缓存（若存在且非 force 直接返回），否则拉 6 个能耗只读接口并写缓存。
- `fetchVehicles` 后若旧版为空自动走 Zone（protocol 内部处理）；只保留 Zone 车辆。
- 网络失败展示可读错误 + 保留缓存；401 清理会话并回欢迎页/登录（保留本地缓存）。
- 备份 JSON 格式见 §6；不含会话、密码、token、VIN 以外的敏感？VIN 可以包含在 raw record 中（本地数据），导出时提示可能包含敏感信息；默认导出**脱敏**？参考项目备份保留原始记录；README 说示例数据外不要把真实响应写进仓库。用户主动导出备份到本地是允许的。文档提示备份含原始响应与 VIN，请妥善保管；导出前 UI 可提示。界面默认隐私模式脱敏显示，但备份保留原始记录以便离线使用。导入合并去重。
- 请求频率：登录仅一次；页面刷新由用户触发或进入页面一次；不做高频轮询、不后台轮询。

## 5. 视觉规范（自研 MG07 风格，参考 not copy）

- 深色优先：背景 `#070D12`，面板 `#0E171F`，卡片 `#111C25`，描边 `#1E2E3A`，主文字 `#F2F7F9`，次文字 `#8FA3B0`；强调青绿 `#3FE0B5`（能量/正向），暖橙 `#FF9455`（关键数字），警示 `#FFB454`，危险 `#FF6B6B`。
- 浅色：背景 `#F3F7F5`，面板 `#FFFFFF`，卡片 `#FFFFFF`，描边 `#DCE7E1`，主文字 `#10201B`，强调青绿 `#0F9C82`，暖橙 `#D96B2B`。
- 圆角：大卡片 24，内部卡片 16，胶囊 999；间距 8 的倍数；页面水平 padding 20。
- 字体：系统字体（中文优先），数值用 `FontFeature.tabularFigures()` 等宽数字；标题 28-32 bold，卡片标题 16-18 w600，指标数字 30-36 bold。
- 顶栏：左标题 + 状态副标题（最后同步/示例数据），右侧图标（刷新、隐私、设置）；设置页也有同样顶栏。
- 底部导航：5 Tab（总览/车况/能耗/记录/设置），当前项有 teal 胶囊高亮，参考“总览/车况/行程/统计/充电”的节奏但图标和配色自研。
- 卡片：细边框 + 轻渐变，避免纯黑；区块标题左侧 + 右侧说明。
- 图表：纯 Flutter `CustomPainter` 自绘（折线/柱状/环形），teal 主色、橙色强调，带网格与数值标签；无第三方图表依赖。
- 空态/加载态/错误态/示例徽标都要设计；不要出现“Lorem ipsum”。
- 关键页面结构：
  - 欢迎/登录：品牌标识（自绘 MG07 字标/图形）、标题“MG Go”、副标题“只读车况与能耗台账”、特性三点（只读安全 / 本地优先 / 月度能耗）、主按钮“用示例数据预览”、次按钮“真实账号登录”展开手机号/密码表单（需勾选风险确认；默认关闭）；底部免责声明与版本。
  - 总览：顶栏；车辆卡（车型、车牌脱敏、示例徽标）；核心指标网格（电量、续航、总里程、当前状态：锁车/在线/充电）；快捷入口（能耗、车况、记录）；最近同步信息。
  - 车况：胎压四轮卡片、座舱温度、门锁/车窗/后备箱/在线状态、更新时间和数据来源；未知字段显示“接口未提供 / 暂无数据”。
  - 能耗：月份选择器（‹ 月份 ›，点击弹出月份选择）、5 个子 Tab；总览指标（行驶里程、总耗电、平均电耗、充电量/次数）、趋势折线/柱状、分布环形图、驾驶行为事件、充电行为；底部注明“数据为月/日聚合，不含逐次行程”。
  - 记录：同步步骤列表（可重试）、原始记录列表（脱敏 JSON，点击查看）、数据来源与时间。
  - 设置：账号卡（示例/真实、手机号脱敏、退出/切换）；外观（跟随系统/深色/浅色）；隐私模式开关；数据管理（导出订阅? 导出备份、导入备份、清空本地数据）；关于（版本 1.0.0、只读声明、协议风险、隐私说明）。

## 6. 备份格式

```json
{
  "format": "mg-go-backup",
  "version": 1,
  "app": "MG Go",
  "exportedAt": "2026-12-30T12:00:00.000Z",
  "settings": { "theme": "dark", "privacyMode": true, "selectedMonth": "2026-12" },
  "records": [
    { "source": "energy.summary", "bizKey": "…", "vin": "…", "payload": "{…}", "fetchedAt": "…" }
  ]
}
```
不包含会话、密码、token。导入校验 `format`，按 `(source,bizKey)` 合并；坏记录跳过并报告。

## 7. 验收

- `flutter analyze` 0 error（warning 尽量 0）；`flutter test` 全绿。
- `flutter build apk --debug` 成功，`flutter build apk --release` 成功（未签名也可，文档说明签名方式）。
- Android 模拟器/真机可运行：欢迎 → 示例预览 → 5 Tab；月份切换；记录/设置/备份；深色/浅色；隐私模式；至少 1 张真实运行截图。
- 真实登录默认关闭；勾选后才可请求；协议层不被演示路径调用；无真实凭据/真实 VIN 入库。
- 无控车/写接口；无逐次行程/GPS/账单占位。
- README 写清：构建方式、运行方式、示例/真实模式、已验证 vs 未验证（真实账号链路未在本机复测）、合规与隐私边界、与参考项目的关系。
