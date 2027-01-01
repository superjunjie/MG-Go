# MG-Go

> 面向名爵 MG 07 车主的 **只读车况与能耗台账**。Flutter · Material 3 · 本地优先。  
> 项目名称：**MG-Go**；应用显示名：**MG Go**。当前版本 **1.3.0+5**（Android `com.mggo.assistant`）。  
> 界面按 **LeapMore 0.2.5** 的浅色视觉语言与交互方式重做：雾蓝天空渐变 + 单车大图 + 4 Tab 悬浮毛玻璃胶囊导航 + 纯白圆角卡片 + 蓝色强调。正式版首屏为 **MG Live 账号登录**，不再提供示例模式入口。

> 本项目依据桌面交接文档的协议契约实现，仅做车况、能耗与已知车辆配置的只读展示。界面视觉参考开源项目 [MiRaToo/LeapMore](https://github.com/MiRaToo/LeapMore)（GPL-3.0-only）；MG 07 主车图与顶视车模来源于公开车型素材，仅作本机个人使用，**不对外分发**。MG Go 与 LeapMore 作者、上汽集团 / 名爵品牌均无关联或背书。

## 界面截图（Android 模拟器实拍，v1.3.0）

> 截图为 `emulator-5554`（Android 16 / API 36）1080×2400 实拍：登录页来自 release 包；车况/统计/我的来自 `MG_PREVIEW_MODE` 预览构建（本机测试数据，用于展示界面）。完整 18 张见 [design/screenshots/](design/screenshots/)（含 `md5.txt`）。

<table>
  <tr>
    <td align="center"><img src="design/screenshots/01-login.png" width="250" alt="登录"><br><sub>正式首屏：MG Live 账号登录（默认展开）</sub></td>
    <td align="center"><img src="design/screenshots/02-dashboard.png" width="250" alt="车辆首页"><br><sub>车辆首页：MG 07 官方车图、467 km、车锁/车窗/后备箱/空调状态、充电设置</sub></td>
    <td align="center"><img src="design/screenshots/03-status-tire.png" width="250" alt="车况与胎压"><br><sub>车况：电量环 + 顶视车模胎压（LeapMore 风格）</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="design/screenshots/04-status-charging.png" width="250" alt="充电与预约"><br><sub>充电与预约：100% / 32A / 每天 23:00 充至上限 / 未充电</sub></td>
    <td align="center"><img src="design/screenshots/05-energy-overview.png" width="250" alt="统计"><br><sub>统计：近白底、纯白卡、薄荷迷你柱图与 pastel 图标</sub></td>
    <td align="center"><img src="design/screenshots/06-energy-trend.png" width="250" alt="统计趋势"><br><sub>趋势：蓝色折线/柱状与最近 7 天表</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="design/screenshots/07-records.png" width="250" alt="记录"><br><sub>记录：同步步骤 + 原始响应（无演示标记）</sub></td>
    <td align="center"><img src="design/screenshots/08-settings-top.png" width="250" alt="我的"><br><sub>我的：MG 账号、外观、隐私、充电与数据</sub></td>
    <td align="center"><img src="design/screenshots/09-settings-charge.png" width="250" alt="充电与预约设置"><br><sub>我的 · 充电与预约：100% / 32A / 每天 23:00 充至上限</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="design/screenshots/10-charge-sheet.png" width="250" alt="充电配置编辑"><br><sub>充电配置编辑（本机记录，不下发车辆）</sub></td>
    <td align="center"><img src="design/screenshots/14-dashboard-dark.png" width="250" alt="深色首页"><br><sub>深色主题车辆首页</sub></td>
    <td align="center"><img src="design/screenshots/15-status-dark.png" width="250" alt="深色车况"><br><sub>深色车况与胎压</sub></td>
  </tr>
</table>

其余：`11-settings-about.png`（关于与声明）、`12-month-picker.png`（选择月份）、`13-vehicle-picker.png`（车辆切换）、`16-app-icon.png`（桌面 MG 图标实拍）、`17-status-archive-location.png`（车辆档案与位置）、`18-amap-verify-logged-in.png`（高德验证台登录成功）。旧版截图归档在 `design/screenshots_legacy_1.1.0/` 与 `design/screenshots_legacy_1.0.1/`。

## 车辆与充电配置（2026-12-31 实车状态）

当前 MG 07 的车辆状态与配置在界面中呈现为：

- 车锁 **已锁**、车门/车窗 **已关闭**、后备箱 **已关闭**、空调 **未开**；
- 车辆 **未充电**（`未插枪`）；
- 充电上限 **100%**、充电电流 **32A**、预约充电 **已开启 · 每天 23:00 充至上限**。

按 `docs/QUERY_MAPPING_DATA_FIELDS.md`（MG Live 2.3.1 反编译字段字典）已从 `queryMappingData` 直接解析：
- 车锁 `vehLckSts`（0/1=解锁，其余=已锁）、尾门 `pwrLftgtSts/ldspcOpenSts`、空调 `rmtACSts`；
- 充电上限 `chrgTrgtSOCVal=100`、交流电流 `altngChrgCrntReq=32`、预约窗口 `reserStHour/reserSpHour`（原始 UTC，+8 → 23:00–次日 07:00）、当前充电 `bmsChrgSts`（按官方枚举修正：1/10/3 充电，13/20 放电，12 非充电）；
- 挡位/电源 `trShftLvrPos/sysPwrMd` → 行驶中/已驻车；位置 DR `latitude1/longitude1`（GCJ-02）优先，GNSS 需有效并 WGS84→GCJ-02，且受 `privateSwSts/posAuthSts` 授权控制；
- 车漆/车型/钥匙分享：`paintColor=粉`、`paintColorCode=5KRW`、`saleModelName=MG 07`、`shareBluetooth/shareNfc=false`（接口未下发时回退到本机档案默认值）。

“我的 → 充电与预约”仍可编辑本机记录作为接口缺失时的回退，但明确提示“不会向车辆下发任何写操作”。主车图已按 **米莉亚粉**（Mille Miglia Pink）重着色；车况页新增「车辆档案与位置」卡（车漆、蓝牙/NFC 分享、当前位置与复制高德坐标）。

## 先看边界

- **只读**：不包含任何控车、门锁、空调、车窗、寻车、数字钥匙、充电控制，也没有写接口；首页四个圆入口（车锁/车窗/后备箱/空调）点击后只进入车况详情。
- **适用车型**：界面按 MG 07 制作；车况/能耗解析兼容纯电、混动与多候选字段。真实账号核对只在一辆 MG 07 上完成，其它车型/年款可能不同，缺失显示「接口未提供 / —」。
- **不做假功能**：MG Live 只读接口只提供车况与月/日聚合能耗；不提供逐次行程、GPS 轨迹、逐条充电账单或电费估算；不提供 LeapMore 的远程控车、3D 车模/车衣、地图寻车、小组件等控制能力。
- **真实登录**：正式首屏直接展示登录表单；默认不允许真实登录，需要显式打开「本次允许真实登录」，一次尝试、失败后重新授权；密码不回显、不保存。
- **协议与合规**：MG Live 接口为非公开协议；本项目仅供车主本人只读研究与个人使用，**不要公开分发 APK/IPA，不要上架应用商店**。
- **真实只读链路**：用户本人账号经本机 `web-verify` 已实测 `loginV2` → 令牌交换 → Zone 车辆 → `queryMappingData` → 六个能耗接口全部 HTTP 200 / `code=200`（2026-12-30）。**App 内真实账号 UI 端到端仍待真机复测。**
- **官方车图接口**：`vehicle/2.0/getImgResourceByVinWithOstype` 代码与网页验证台入口保留为实验性能力；2026-12-31 真实调用返回 HTTP 200 / `err_resp 14106`（无 `data.url`），同会话旧版车辆接口 14102，未能取得官方车图。首页主车图改用上汽 MG 官网公开的 **MG 07** 官方渲染图（逆透明底高清化，`assets/vehicle/mg_hero.png`，源 `design/vehicle/mg07_official_render_549x240.png`）。

## 功能

- **登录**：MG Live 手机号 + 密码；风险提示、显式授权、单次尝试、密码显隐/不回显、错误内联。
- **车辆**：MG 07 官方车图、大号续航、电量与车锁、四个只读圆入口（车锁/车窗/后备箱/空调实时状态）、充电设置卡（100% / 32A / 每天 23:00）、本月电耗卡、充电/胎压/车况/统计只读入口。
- **车况**：电量环、续航、累计里程；**LeapMore 风格顶视车模 + 四轮浮标胎压**；充电与预约、座舱温度、7 项车辆状态（门锁/车门/车窗/后备箱/在线/充电/空调）；数据说明。
- **统计**：月份切换 + 总览 / 趋势 / 分布 / 驾驶行为 / 充电行为；近白底大标题、纯白卡片、薄荷迷你柱图、pastel 图标块、自绘折线/柱状/环形图。
- **记录**：8 步只读同步进度、原始响应列表、脱敏 JSON 弹层、VIN/手机号隐私脱敏。
- **我的**：MG 账号卡、当前车辆与切换、外观（跟随系统/浅色/深色）、隐私模式、**充电与预约**（可编辑本机记录）、数据刷新/导出/导入/清空、关于与免责声明。
- **本地优先**：SQLite 缓存车辆、车况、能耗月包与原始响应；退出登录/断网后离线可查。
- **隐私**：会话保存在 Android Keystore 支持的 `flutter_secure_storage`；界面与日志不输出 token/x-sign/密码；备份不含登录凭据。

## 快速开始

要求：Flutter 3.50.x、JDK 17、Android SDK Platform 36 / Build-Tools 36.0.0。

```bash
cd mg_go
flutter pub get
flutter test                 # 253 passed（协议/数据/存储/UI）
flutter analyze              # 0 error / 0 warning / 20 info
flutter run                  # 真实登录版
flutter run --dart-define=MG_PREVIEW_MODE=true   # 本机预览（不联网，仅用于界面/截图）
```

构建 APK（本次交付已构建并放在 `dist/`）：

```bash
flutter build apk --release --no-pub   # → dist/app-release.apk（57,724,735 bytes，R8）
flutter build apk --debug --no-pub     # → dist/app-debug.apk
adb install -r dist/app-release.apk
```

- `dist/app-release.apk`：包名 `com.mggo.assistant`、标签「MG Go」、版本 **1.2.0 (4)**、minSdk 26 / targetSdk 36、仅 `INTERNET` 权限；Debug 证书签名，仅本地侧载验证。
- SHA-256：release `67291102f86631e721ae70ea1a00bffe014bbac2e81da9a68401e23831706824`；debug `290627032a7e12106eb46c867cf385e4fb9114d014abc69c9357cd20bc909fe6`。
- 应用图标已改用用户提供的 **MG 标志**（黑白八角 MG 徽标）：启动器自适应图标、`assets/icon/app_icon.png` 与应用内 `MgGoMark` 同步更新。
- 从 1.1.0 / 1.0.1 升级：同包名同签名，`adb install -r` 可直接覆盖；旧版保存的深色偏好会保留，可在「我的 → 界面外观」改回；新安装默认跟随系统。

### 真实账号（可选，自行承担风险）

1. 在手机 MG Live 退出该账号并彻底关闭 App（避免同账号互踢）；
2. 打开 MG Go → 阅读登录风险 → 打开「本次允许真实登录」→ 输入 MG Live 手机号与密码 → 点一次「登录并同步」；
3. 登录 → 令牌交换 → Zone 车辆 → 车况 → 六个能耗接口，8 步只读同步；成功后会话进入安全存储；
4. 验证后可「退出登录」；本地缓存保留，欢迎页可离线查看。

> `loginV2` 的账号字段为 `mobile`（不是 `mobilePhone`）；Zone 默认 `MG_APP` 预设（`raw` token）。详见 [docs/VERIFICATION.md](docs/VERIFICATION.md)、[docs/PROTOCOL.md](docs/PROTOCOL.md)。

### 本机网页验证台（web-verify）

```bash
cd mg_go
node web-verify/server.mjs        # Node 20+，零 npm 依赖，仅监听 127.0.0.1:8791
node --test web-verify/test.mjs   # 29 passed（全部本地 mock）
```

- 逐步验证：登录 → 令牌交换 → 车辆（含「读取车图资源」实验入口）→ 车况 → 六个能耗接口；
- 每次启动服务最多 1 次真实 loginV2；会话只存 Node 内存；密码/token 不落盘、不写日志；
- 当前运行在 <http://127.0.0.1:8791>（重启后登录机会重置为 1/1）。详见 [web-verify/README.md](web-verify/README.md)、[docs/WEB_VERIFY.md](docs/WEB_VERIFY.md)。

### 构建时可覆盖的协议参数

```bash
flutter run \
  --dart-define=MG_ZONE_PRESET=mg_app \
  --dart-define=MG_ZONE_APP_KEY=... \
  --dart-define=MG_ZONE_APP_SECRET=... \
  --dart-define=MG_ZONE_TOKEN_STYLE=raw
```

## 项目结构

```text
lib/
├── main.dart / app.dart          # 入口、主题、本地化、Provider
├── core/                         # theme.dart（浅/深双套主题）、格式化、隐私脱敏、AppInfo
├── models/                       # 车辆、车况、能耗、设置（含充电配置）、原始记录、同步步骤
├── services/
│   ├── mg/                       # 只读协议：签名、登录+令牌交换、车辆/车况/六能耗/车图资源
│   ├── normalize/                # 原始 envelope → 领域模型（缺失即 null）
│   ├── demo/                     # 预览/测试数据（正式版不自动进入）
│   └── storage/                  # SQLite 缓存、安全会话、设置
├── state/app_controller.dart     # 状态机：初始化 → 登录/离线 → 同步 → 缓存/备份/退出
└── ui/
    ├── pages/                    # shell、dashboard、status、energy、records、settings、welcome、login、vehicle_picker
    └── widgets/                  # common、energy_widgets、status_widgets、charts（纯自绘）
assets/vehicle/mg_hero.png        # 米莉亚粉 MG 07 车图（上汽 MG 官网公开素材重着色，个人本机使用）
assets/vehicle/tire_top.png       # 顶视车模（LeapMore Tires 风格渲染）
design/screenshots/               # 18 张 v1.3.0 实拍 + md5.txt
design/screenshots_legacy_1.1.0/  # v1.1.0 截图归档
web-verify/                       # 本地网页验证台
```

## 开发者文档

**准备继续开发或二次实现 MG 行车助手，请从这里开始：**

- **[docs/DEVELOPER_GUIDE.md](docs/DEVELOPER_GUIDE.md)** — 开发者总指南：密码登录、令牌交换、Banma/Zone 签名、车辆与车况、六个能耗接口的入参/响应、`queryMappingData` 响应参数详解、错误码与刷新重试、实测边界、高德研究结论、验证台与常见坑。
- **[docs/README.md](docs/README.md)** — 全部文档索引与推荐阅读顺序。
- [docs/QUERY_MAPPING_DATA_FIELDS.md](docs/QUERY_MAPPING_DATA_FIELDS.md) — 149 个车况字段逐项字典与官方枚举。
- [docs/PROTOCOL.md](docs/PROTOCOL.md) — 完整协议契约。

其余文档：[docs/QA_REPORT.md](docs/QA_REPORT.md)、[docs/DESIGN.md](docs/DESIGN.md)、[docs/VERIFICATION.md](docs/VERIFICATION.md)、[docs/AMAP_FOOTPRINT_RESEARCH.md](docs/AMAP_FOOTPRINT_RESEARCH.md)、[docs/WEB_VERIFY.md](docs/WEB_VERIFY.md)、[docs/DATA_MODEL.md](docs/DATA_MODEL.md)、[docs/STORAGE.md](docs/STORAGE.md)、[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

## 高德足迹行程（验证中）

高德本机验证台 `amap-verify/`（<http://127.0.0.1:8792>）已实现并完成真实扫码验证：用户扫码登录高德成功；`checklogin status=1`；网页搜索历史 60 条、路线规划历史（驾车/公交/步行各 20 条）可读。**但高德网页端不暴露「足迹人生」历史导航列表接口**；高德 APP 的“足迹分享图”二维码只是 `amapuri://footprint/locusDetail?navi_id=…` 深链，只能在 APP 内打开，不返回轨迹 JSON，且该版本 APP 没有“复制链接/行程报告”分享入口。
后续可选：① 通过高德 APP「我的→设置→关于高德地图」下载个人资料，或联系客服申请“行程信息副本/导航记录及历史轨迹副本”（官方渠道，15 日内回复），拿到导出包后由 MG Go 本地解析筛选导航类型；② 用网页可读的“路线规划历史”（含时间、起终点、坐标）作为路线规划记录，并可用高德 Web 服务 API 重建路线（非当时真实轨迹）；③ 截图 OCR 仅能得到元数据，无法精确还原轨迹。MG Live 本身没有历史行程/轨迹接口，现有「记录」页仍是只读原始响应，不含行程。详见 [docs/AMAP_FOOTPRINT_RESEARCH.md](docs/AMAP_FOOTPRINT_RESEARCH.md)。

## 免责声明

本项目是非官方个人只读工具，与上汽集团 / 名爵品牌、LeapMore 作者均无关联或背书。MG Live 及其接口为非公开协议；使用第三方客户端可能导致账号安全限制或让手机 MG Live 退出登录。高德账号与足迹数据仅在用户本人授权下用于本机个人行程记录；高德接口若为非公开接口，同样存在变更或失效风险。使用前请确认当地法律与相关用户协议，风险由使用者自行承担。
