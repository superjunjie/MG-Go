# 架构说明

## 1. 定位与原则

MG Go是一个 **Flutter 独立客户端 + 直连官方只读接口 + 本地 SQLite 台账** 的个人工具。它不依赖自建后端，不启动常驻服务，不做账号云端同步。

设计优先级：**安全边界 > 数据诚实 > 离线可用 > 视觉体验 > 功能数量**。

- 只读：协议层没有 `PUT/PATCH/DELETE` 业务写接口，也没有 `lock / unlock / ac / window / find / chargeControl` 等路径；不存在“隐藏的控车按钮”。
- 默认安全：真实登录默认关闭；每次启动需要显式开关确认；一次登录只发一次。
- 本地优先：实时模式先读本地缓存，再按用户操作刷新；示例模式完全不联网。
- 不编数据：真实模式的模型字段一律可空；缺失值界面显示「接口未提供 / —」；仅示例模式使用确定性生成数据，并且全界面标注「示例数据」。
- 可替换：协议层、归一化层、存储层、UI 层通过 `lib/models` 与 `AppController` 解耦，便于官方接口变化时只改协议层与归一化层。

## 2. 分层

```text
┌────────────────────────────────────────────────────────────────┐
│ UI（lib/ui）                                                   │
│  WelcomePage / LoginPage / ShellPage（4 Tab IndexedStack）      │
│  DashboardPage / EnergyPage / RecordsPage / SettingsPage /       │
│  StatusPage（二级页）/ VehiclePicker                             │
│  自绘图表（charts.dart）、公共组件（common.dart）                 │
└───────────────────────────▲────────────────────────────────────┘
                            │ context.watch / read
┌───────────────────────────┴────────────────────────────────────┐
│ AppController（lib/state/app_controller.dart，ChangeNotifier）  │
│  状态机：初始化 → 欢迎 → 示例 / 实时 → 同步 / 缓存 / 备份 / 退出    │
│  安全不变量：allowLiveLogin 仅内存、单次登录、日志脱敏             │
└───────┬──────────────────────┬──────────────────────┬──────────┘
        │                      │                      │
┌───────▼─────────┐   ┌────────▼────────┐    ┌────────▼─────────┐
│ MgClient        │   │ Normalize       │    │ Storage          │
│ 签名 / 登录 /   │   │ envelope → 模型  │    │ DatabaseService  │
│ 车辆 / 车况 /   │   │ DemoData        │    │ SecureSessionStore│
│ 六个能耗接口     │   │                 │    │ SettingsStore    │
└───────┬─────────┘   └────────┬────────┘    └────────┬─────────┘
        │                      │                      │
   HTTPS（只读）         纯函数                   应用私有目录
   capi-pv / mp.ebanma   （无网络）              SQLite / secure storage / prefs
   / app-vc.z-onesoft
```

依赖方向单向向下：`ui → state → services → models/core`。UI 不直接 new `MgClient` 或数据库；`AppController` 是唯一编排点。

## 3. 状态机

```mermaid
stateDiagram-v2
    [*] --> Splash
    Splash --> Welcome: init 完成，无有效会话/未选择示例
    Splash --> Demo: 上次是示例模式且 onboardingSeen
    Splash --> Live: 上次是实时模式且安全存储有会话
    Welcome --> Demo: 用示例数据预览
    Welcome --> OfflineCache: 查看本地缓存（有 vehicles 缓存）
    Welcome --> Live: 真实登录成功（需显式允许）
    Welcome --> Welcome: 真实登录失败
    Live --> Live: 刷新/切换车辆/切换月份
    Live --> Welcome: 退出登录 / 401 失效（保留本地缓存）
    Demo --> Welcome: 结束示例预览
    Live --> Live: 进入离线缓存（无会话、有缓存）
    OfflineCache --> Welcome: 重新登录
    Live --> Splash: clearLocalData() → Welcome
```

进入态由 `AppController.entered` 表示；`ShellPage` 在 `initialized == false` 时显示启动页，`entered == false` 时显示欢迎页，否则显示 4 Tab 主壳（车辆 / 记录 / 统计 / 我的）；旧「车况」为从车辆首页 push 的二级页。

### 3.1 初始化

1. 打开 SQLite（默认路径：应用支持目录 `mg_go.db`；测试可 `DatabaseService.inMemory()`）。
2. 读取 `SettingsStore`（`mg_go_settings_v1`）。
3. 如果上次为示例模式 → 直接进入示例（不读取安全存储、不联网）。
4. 如果上次为实时模式 → 读 `SecureSessionStore`；有会话则进入并读缓存，随后在微任务里刷新一次（`refreshAll(force:false)`）；无会话则停留在欢迎页，可展示离线缓存入口。
5. 首次启动 → 欢迎页。

### 3.2 真实登录（单次）

`loginLive(phone, password)`：

1. 检查 `allowLiveLogin == true`（默认 false；仅内存；调用结束后重置为 false）、手机号格式、密码非空、无并发请求。
2. `MgClient.login`：`loginV2` → 解析登录令牌 → `getOutSideServiceToken` → 解析 `swapToken / saicUserId / zoneAccessToken / zoneUserId`，返回 `MgSession`。
3. 会话写入 `SecureSessionStore`（Keystore 支持的加密存储）；`AppSettings.dataSource = live`。
4. `fetchVehicles`（旧版车辆列表为空时回退 Zone `currentVehicle`）；保存车辆列表与选中车辆。
5. `refreshAll(force: true)`：8 步只读同步（车辆 → 车况 → 能耗配置 → 累计 → 月度总览 → 趋势 → 驾驶 → 充电）。
6. 任何失败：不自动重试；清理半登录态；设置可读错误；若为 auth 失效则清空会话。绝不会把真实登录状态伪装成成功。

用户名/密码只在本次请求体内使用，不写入设置、数据库、日志或备份。

## 4. 同步引擎（8 阶段）

固定顺序（`kSyncStepDefinitions`）：

| # | id | 调用 | 缓存/原始记录 |
|---|---|---|---|
| 1 | vehicles | `findBoundVehicleList` → 空则 Zone `currentVehicle` | 车辆列表 JSON |
| 2 | status | Zone `digitalMapping/queryMappingData` | 车况快照 + raw |
| 3 | energy_config | `GET /cid/.../find-config-By-function-code-vin/NHSJ/{vin}` | config raw |
| 4 | energy_accumulate | `GET /cid/.../find-accumulate-data/{vin}` | accumulate raw |
| 5 | energy_summary | `POST /cid/comprehensive-data/query` | summary raw |
| 6 | energy_trend | `POST /cid/comprehensive-data/find-energy-consumption` | trend raw |
| 7 | energy_driving | `POST /cid/driving-behavior/find-performance` | driving raw |
| 8 | energy_charging | `POST /cid/charging-behavior/query` | charging raw |

- 第 3–8 步按月份（`mm` + `pt`）读取；`pt` 为当前月时取当前时间，历史月取当月最后一天 23:59:59。
- 每个步骤独立捕获业务/网络错误：该步 `failed`，其他步骤继续；`EnergyMonthBundle.partial = true` 并带 `warnings`。**auth 失效是唯一的全局中断**（清会话、回欢迎页、保留缓存）。
- 单步失败时优先复用同月缓存（`EnergyMonthBundle` 的各字段），不会用其他月份的数据冒充；该月无缓存时缺失字段保持 null。
- 步骤状态（`SyncStep`）在记录页展示；不做事后重试轮询，不做高频轮询/后台定时任务（数据为月/日聚合）。
- 刷新由用户触发：进入页面、切月（若缓存缺失）、点刷新。示例模式刷新只重新生成当地示例数据。

### 缓存

- `raw_records`：`source + biz_key` 唯一；保存上游 envelope 原始 JSON（不含请求头、token、Cookie），按 `fetched_at` 倒序取最近 300 条用于展示。
- `key_values`：
  - `vehicles`
  - `status:<vin>`（`VehicleStatus.toJson`）
  - `energy:<vin>:<month>`（`EnergyMonthBundle.toJson`）
- 真实模式退出登录或 401 后保留上述缓存；欢迎页可通过 `enterOfflineCache()` 进入只读离线视图（同步步骤显示 skipped / 离线缓存）。重新登录后恢复刷新。
- 隐私模式是展示层开关，不改变数据库；原始记录详情经 `sanitizePayloadForDisplay` 默认脱敏（`token/password/secret/sign/...` 永远隐藏；隐私模式额外遮 VIN/车牌/手机号/坐标）。

## 5. 备份与清空

- 导出：`AppController.exportBackupJson()` 生成 `mg-go-backup` v1，包含 `settings`（主题、隐私模式、所选月份）与 `records[]`（source、bizKey、vin、payload、fetchedAt）。**不包含** `MgSession`、密码、token、Cookie。车辆/车况/能耗快照可由下次在线刷新重建；仅靠原始记录导入后可浏览原始记录，但不会假装已恢复全部仪表盘快照（导入提示会说明）。
- 导入：校验 format/version，逐条跳过坏记录，按 `(source, bizKey)` 幂等 UPSERT；应用备份里的主题/隐私/月份；返回成功数量。
- 清空：`clearLocalData()` 清空数据库两张表、安全存储会话、共享偏好设置并重置内存状态与 `allowLiveLogin`；回到欢迎页。UI 使用二次确认，文案明确不可恢复。

## 6. 错误与日志

- 协议层抛出 `MgApiException`（network / timeout / auth / business / protocol / unknown），带已脱敏中文 `userMessage`。
- 控制器统一转换为 `errorMessage` / `noticeMessage`，由 Shell 的 SnackBar 展示；欢迎/登录页内联展示。
- 内存日志 `logs` 仅保留最近 80 条，写入前经 `redactForLog`（手机号、17 位 VIN、Bearer、password/token/sign 等形态）；不落盘。
- 不记录请求头 `x-sign / x-token / Authorization`、密码、原始手机号、完整 VIN。

## 7. 与参考项目的关系

本地优先、只读台账的产品原则：

- “本地数据台账 / 离线可查 / 只读边界 / 隐私模式 / 备份迁移 / 同步进度”；
- 深色卡片式数据界面、底部导航、指标网格、按月份和类别的统计。

未采用/未移植的部分（因为 MG07 协议不提供或超出只读边界）：

- 扫码登录（MG Live 使用手机号 + 密码）；
- 行程列表 / GPS 轨迹 / 地图 / 区域足迹；
- 逐条充电记录、电费估算、分时电价设置；
- 控车/数字钥匙/桌面小组件/后台定时同步；
- 全部参考项目代码、图标、截图素材（本仓库均为独立实现与自绘图标）。

## 8. 已知限制

- 真实账号链路未在本机复测；`loginV2` 请求字段与登录风控头、Zone AppKey/Token 形态存在不确定性（见 `docs/PROTOCOL.md`）。
- Zone `queryMappingData` 的字段映射采用多候选键宽容解析；真实响应若字段名变化，部分车况字段会显示「接口未提供」，不会崩。
- 能耗字段名按交接 README 的已确认字段 + 多候选别名解析；不同车型/月份可能返回不同字段或空数据。
- 备份导入只恢复原始记录与部分设置；完整快照需要联网刷新。
- 不做刷新令牌自动续期；401 后要求重新登录。
- 仅面向 Android 构建验证；未适配 iOS、桌面、Web。
