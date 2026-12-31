# QA 报告 · MG Go 1.3.0+5

> 日期：2026-12-31（Asia/Shanghai）  
> 版本：**1.3.0+5**（versionCode 5 / versionName 1.3.0），包名 `com.mggo.assistant`，应用名 **MG Go**  
> 主题：按 LeapMore 0.2.5 的浅色视觉语言与交互重做；正式版首屏为 MG Live 登录，**移除全部“示例数据/演示/非官方客户端”UI 痕迹与 micar 引用**。  
> 上一版报告归档：[QA_REPORT_1.1.0.md](archive/QA_REPORT_1.1.0.md)、[QA_REPORT_1.0.1.md](archive/QA_REPORT_1.0.1.md)。

## 0. 本版结论摘要

| 项目 | 结果 | 证据 |
|---|---|---|
| Flutter 测试 | **250 passed / 0 failed** | `flutter test --no-pub` |
| 静态检查 | **0 error / 0 warning / 20 info** | `flutter analyze --no-pub --no-fatal-infos` |
| 协议测试 | **75 passed**（含车图接口 14 用例） | `flutter test test/mg` |
| 网页验证台测试 | **29 passed / 0 failed**（全部本地 mock） | `node --test web-verify/test.mjs` |
| Release APK | **57,671,043 bytes**；SHA-256 `d807860c83af246b5f12adf3cee0efabfab5a19603bcbe94e7e28eb736562252` | §3 |
| Debug APK | **188,349,784 bytes**；SHA-256 `57a9cdca187b33198cf403336c6adc6b10d45b4fe14784739a891f858b54caa7` | §3 |
| APK 元数据 | 包名 **`com.mggo.assistant`**、标签 **`MG Go`**、versionName **1.2.0** / versionCode **4**、minSdk 26 / targetSdk 36、仅 `INTERNET` + 库自带动态接收器权限 | `aapt2 dump badging` |
| 应用图标 | 用户提供的 **MG 徽标**（黑白八角 MG）；启动器 legacy / round / 自适应前景 + 应用内 `MgGoMark` 全部更新；桌面实拍见 `design/screenshots/16-app-icon.png` | §1、§5 |
| 车型图 | **MG 07 官方透明渲染图**（上汽 MG 官网公开素材，549×240 → 3× Lanczos 高清化为 1536×600；`assets/vehicle/mg_hero.png`） | §1 |
| 胎压显示 | 按 LeapMore Tires 重做：顶视车模 + 四轮浮标读数 + 引线/定位点 + 状态胶囊；旧版大胶囊布局已移除 | `design/screenshots/03-status-tire.png` |
| 截图 | **16 张 1080×2400、16 个唯一 MD5** | §5、`design/screenshots/` |
| 真实账号只读链路 | 2026-12-30 用户本人账号经 web-verify 实测全部 200（历史证据）；2026-12-31 再次 real 登录 → 交换 → 车辆成功 | §6 |
| App 内真实账号 UI E2E | **尚未验证**（真机复测待做） | §6 |
| 高德足迹行程 | **尚未实现**；用户已确认后续提供高德账号，由 MG Go 筛选导航类型生成行程记录 | README、§7 |

## 1. 本版改动

### 1.1 生产化 / 去演示化
- 正式版首屏 = **MG Live 登录**：欢迎页默认展开登录表单，删除「用示例数据预览」、`enter-demo-button`、示例徽标/示例 pill/演示脚注/“非官方客户端”页脚/“示意图·非官方素材”角标等全部演示痕迹；`AppController.init` 不再自动进入示例模式（仅在 `--dart-define=MG_PREVIEW_MODE=true` 构建的预览包中加载本机测试数据）。
- 登录页文案精简为正式版风险说明；保留默认不允许真实登录、显式开关、单次尝试、失败重置、密码不回显、错误内联。
- 「我的」移除示例账号/内置示例车/结束示例预览等分支与文案；退出统一「退出登录」；关于页去掉 micar 引用（全仓库已无 micar/米车 字样）。
- 记录/统计/车况/车辆切换页移除示例徽标与文案；测试数据仅用于自动化测试与本机预览，不再标注于 UI。

### 1.2 视觉对齐 LeapMore
- 浅色主题更亮：`pageFloor #F7F8FA`、卡片纯白、玻璃导航 `#F2FFFFFF`；保留深色第二套。
- 首页：MG 07 官方车图 + 天空渐变 + 大号续航/电量/车锁 + 四个只读圆入口（车锁/车窗/后备箱/空调，实时状态）+ 充电设置卡（100% / 32A / 每天 23:00 充至上限 / 未充电）+ 本月电耗卡 + 充电/胎压/车况/统计只读入口 + 页脚；无任何演示标签。
- 车况页全面重写为白卡 LeapMore 风格：白卡主视觉（电量环 + 续航 + 里程）、**新胎压组件**（`assets/vehicle/tire_top.png` 顶视车模 + 四轮浮标 + 引线/定位点 + 状态行）、**充电与预约**卡（上限/电流/预约/当前充电状态）、座舱温度、7 项车辆状态磁贴、数据说明；保留返回/刷新/隐私/设置与接口缺失文案。
- 统计页：近白底、纯白卡、37/w800 大标题、薄荷迷你柱图、pastel 图标块、三枚独立累计卡；保留五子页/月份切换/空态/partial/隐私/JSON。
- 记录页：近白底、白卡同步步骤、原始记录卡、脱敏 JSON 弹层；移除示例 pill/footer。
- 我的：新增 **充电与预约** 分组与底部编辑 sheet（上限 50–100 滑块 + 80/90/100 快捷；电流 8/10/13/16/32A；预约开关；时间 ±30 分钟；保存 `setChargingProfile`）；明确“仅本机记录，不会向车辆下发任何写操作”。

### 1.3 充电配置（本机记录）
MG 只读接口未提供充电上限/电流/预约设置；按用户提供的实车配置作为默认值并持久化：
- `chargeLimitPercent = 100`、`chargeCurrentA = 32`、`scheduledChargeEnabled = true`、`scheduledChargeTime = '23:00'`。
- 在首页「充电设置」卡、车况「充电与预约」卡、「我的 → 充电与预约」中展示；可在我的页修改（不发送到车辆）。
- 车况实际状态（来自 status）：车锁已锁、车门/车窗/后备箱已关闭、空调未开、未充电（与用户实车描述一致；预览/测试数据同样构造为这些状态）。

### 1.4 图标与素材
- **App 图标**：`design/icon/mg_logo_source.png`（用户提供）；生成 `assets/icon/app_icon.png`、`app_icon_foreground.png`、`design/icon/app_icon_1024/512/round`、`icon_preview.png`、Android 各密度 `ic_launcher*.png`，自适应背景 `#000000`；应用内 `MgGoMark` 改用该图标（圆角 + 阴影）。
- **MG 07 主车图**：来自上汽 MG 官网 MG 07 页面公开透明渲染图（`mg07v1.png`，549×240），Lanczos 3× 放大 + 轻锐化（1536×600）；源文件存 `design/vehicle/mg07_official_render_549x240.png`。仅本机个人使用、不对外分发。
- **顶视车模**：参考 LeapMore Tires 的顶视车形重新渲染为 `assets/vehicle/tire_top.png`（640×1200 透明）。
- 旧自绘侧视车源保留在 `design/vehicle/mg_hero.svg`（已不使用）。

## 2. 环境

| 项目 | 值 |
|---|---|
| 系统 | macOS（arm64） |
| Flutter | 3.50.4 stable |
| JDK | OpenJDK 17.0.21.1 |
| Node | v26.15.1 |
| Android SDK | Platform 36 / Build-Tools 36.0.0；minSdk 26 / targetSdk 36 |
| 模拟器 | `emulator-5554`，Android 16 / API 36，1080×2400 |
| 真实手机 | 华为 P60（LNA-AL00）USB 已连接，但未开启 ADB 调试 / 无 hdc，`adb devices` 不可见 |

## 3. 构建与 APK 校验

```bash
export JAVA_HOME=/Users/yanjunjie/.toolchains/jdk17/Contents/Home
export ANDROID_HOME=/Users/yanjunjie/Library/Android/sdk
export PATH=/Users/yanjunjie/.toolchains/flutter/bin:$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH
cd mg_go
flutter test --no-pub
flutter build apk --release --no-pub
flutter build apk --debug --no-pub
```

- Release: `dist/app-release.apk`，57,671,043 bytes，SHA-256 `d807860c…`；Debug: `dist/app-debug.apk`，188,349,784 bytes，SHA-256 `57a9cdca…`。
- `aapt2`: `package: name='com.mggo.assistant' versionCode='4' versionName='1.2.0'`、`application-label:'MG Go'`、`targetSdkVersion:'36'`；权限仅 `INTERNET` + `com.mggo.assistant.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`。
- 签名：Android Debug 证书（仅本地侧载；不适合分发）。
- 预览构建：`flutter build apk --debug --dart-define=MG_PREVIEW_MODE=true` 用于本机界面截图（不联网、加载本机测试数据）；正式 release 不启用预览模式。
- 桌面图标实拍：release 安装后桌面显示 MG 标志「MG Go」；登录页/我的/关于页均显示 MG 标志。

## 4. 自动化验证

| 检查 | 结果 |
|---|---|
| `flutter test --no-pub` | **250 passed**（06s） |
| `flutter test test/mg` | 75 passed（车图 14） |
| `flutter analyze --no-pub --no-fatal-infos` | 0 error / 0 warning / 20 info |
| `node --test web-verify/test.mjs` | 29 passed |
| 更新测试 | shell_test 按 4 Tab/生产首页/新登录默认展开/充电配置/退出登录/缺失字段重写；energy_test 去除「示例数据」断言；storage 默认 key 集合加入充电 4 字段；demo 车型/续航更新为 MG 07 610 旗舰版 467 km / MG 07 845 旗舰版 392 km |

## 5. 截图清单（`design/screenshots/`，1080×2400）

| # | 文件 | 内容 |
|---|---|---|
| 1 | `01-login.png` | 正式登录首屏（release，MG 标志 + 登录表单 + 风险提示） |
| 2 | `02-dashboard.png` | 车辆首页：MG 07 官方车图、467 km / 78%、车锁/车窗/后备箱/空调状态、充电设置 100%/32A/23:00、本月电耗 |
| 3 | `03-status-tire.png` | 车况：电量环 + 新胎压（顶视车模 + 四轮浮标） |
| 4 | `04-status-charging.png` | 充电与预约 + 座舱 + 车辆状态（门锁/车门/车窗/后备箱/在线/充电/空调） |
| 5 | `05-energy-overview.png` | 统计总览（近白底、纯白卡、薄荷柱图、pastel 图标） |
| 6 | `06-energy-trend.png` | 统计趋势 |
| 7 | `07-records.png` | 记录（同步步骤 + 原始响应，无演示标记） |
| 8 | `08-settings-top.png` | 我的（MG 账号、外观、隐私、充电） |
| 9 | `09-settings-charge.png` | 我的 · 充电与预约行（100% / 32A / 每天 23:00 充至上限） |
| 10 | `10-charge-sheet.png` | 充电配置编辑 sheet |
| 11 | `11-settings-about.png` | 关于与声明（含 LeapMore 参考声明、无 micar） |
| 12 | `12-month-picker.png` | 选择月份 |
| 13 | `13-vehicle-picker.png` | 车辆切换 |
| 14 | `14-dashboard-dark.png` | 深色首页 |
| 15 | `15-status-dark.png` | 深色车况/胎压 |
| 16 | `16-app-icon.png` | 桌面 MG 图标实拍 |

校验：16 张，`md5.txt` 中 16 个唯一 MD5。旧截图：`design/screenshots_legacy_1.1.0/`、`design/screenshots_legacy_1.0.1/`。

## 6. 真实账号、车图与未验证项

- **真实账号只读链路**：2026-12-30 用户本人账号经 web-verify：loginV2 → 令牌交换 → Zone 车辆 → queryMappingData → 六个能耗接口全部 200/code=200。2026-12-31 再次登录 → 交换 → 车辆成功；车图接口真实调用返回 `14106`（同会话旧版车辆接口 `14102`），推断旧版 mp 接口需 mp 网关登录 token；**官方车图未取得**，改用官网公开渲染图。
- **未验证**：App 内真实账号 UI 端到端（真机/模拟器）；其它 MG 车型/年款；真实 P60 安装运行；车图接口成功响应；高德足迹接入（未实现）。
- **高德行程规划**：MG Live 无历史行程/GPS 轨迹接口；`vp/1.2/getVehicleStatus` 仅可能提供当前车辆位置快照（未接入）。高德车机/账号足迹需由用户提供登录后，在仅本机的临时登录页获取，筛选导航类型后落库行程记录；当前代码尚未实现，等待用户提供登录方式。

## 7. 已知限制

- 首页使用 MG 07 官网**莫雷洛紫**渲染图（官方发布色）；用户实车为白色，如需白色车图可后续替换官方白色素材或从 MG Live 获取。
- 充电上限/电流/预约时间来自本机记录，不是实时车端读数，也不会下发车辆；修改仅影响 MG Go 展示。
- 深色模式下 Android 系统导航条区域仍为系统默认浅灰。
- 预览构建使用 `MG_PREVIEW_MODE` 加载测试数据；正式 release 首屏为登录，不自动进入任何测试/示例数据。
- 记录 JSON 中预览数据仍可能包含 `"demo": true` 字段（仅预览/测试数据；正式账号数据不含）。

## 8. 验收对照（本轮用户要求）

| 要求 | 结果 |
|---|---|
| 完全按 LeapMore UI 复刻、提亮、更精致 | ✅ 首页/统计/我的/车况重做；详见截图 |
| 不要参考 micar | ✅ App/文档/README 中已全部移除 micar/米车 |
| 不要“示例数据/演示”UI，正式 App | ✅ 正式首屏登录；UI 无示例/演示/非官方客户端文案；自动进入示例模式已移除（仅预览构建开关） |
| MG 07 车型图；没有就用 LeapMore 模型图 | ✅ 使用上汽 MG 官网公开透明 MG 07 渲染图 |
| 胎压显示重做 | ✅ 顶视车模 + 浮标读数（LeapMore Tires 风格） |
| 后备箱/车窗/车锁关闭、未充电、上限 100%、32A、预约 23:00、空调未开 | ✅ 首页/车况/我的均展示；默认配置 100/32A/23:00；状态快照为已锁/已关/未开/未充电 |
| App logo 用提供的 MG 标志 | ✅ 启动器自适应图标 + 应用内 MgGoMark + 截图 01/08/11/16 |
| 后续接高德足迹筛导航做行程 | ⏳ 已确认方向，尚未实现；等待用户提供高德登录 |


---

## 10. v1.3.0+5 更新（2026-12-31）

### 10.1 真实字段接入（按用户补充的 docs/QUERY_MAPPING_DATA_FIELDS.md）
- `VehicleStatus` 新增并解析：`vehLckSts`→isLocked（0/1 解锁，其余已锁）、`pwrLftgtSts/ldspcOpenSts`→trunkClosed、`rmtACSts`→acOn、`acAPPDrvrTemDspCmd`→acTargetTempC、`chrgTrgtSOCVal`→chargeLimitPercent、`altngChrgCrntReq`→chargeCurrentA、`reserStHour/reserStMinute/reserSpHour/reserSpMinute`（UTC+8）→scheduledChargeStart/End、`reserChrgSts`→预约开启/原始码、`trShftLvrPos/sysPwrMd`→isDriving、`latitude1/longitude1`（DR）或 `latitude/longitude`（GNSS，WGS84→GCJ-02）、`privateSwSts/posAuthSts/drStatus/gnssSts/coOdntSysFmt*`、`IsOnLine`、`paintColor/paintColorCode/saleModelName/shareBluetooth/shareNfc`（接口有则优先，否则回退本机档案）。
- `bmsChrgSts` 按官方枚举修正：1/10/3 充电中（3=涓流），13/20 放电不算充电，12 不再当作充电；`chrgngRmnngTime` 仅在充电中展示。
- 测试：新增/更新 `test/normalize/real_field_mapping_test.dart`（真实字段字典、车锁 0/1 解锁、尾门执行中不算关闭、行驶中判定、预约窗口 23:00–次日 07:00、DR/GNSS 位置与授权、WGS84→GCJ02）；`demo_data_test` 预览数据对齐真实 MG07 样本（90.7%、467 km、996 km、胎压 2.54/2.56/2.52/2.55、15/16.5℃、100%/32A/23:00–07:00、位置 28.295/112.925、米莉亚粉/5KRW）；`flutter test` → **253 passed**；`flutter analyze` → 0 error / 0 warning / 20 info。

### 10.2 UI 更新
- 主车图换成 **米莉亚粉 MG 07**（官方透明渲染图重着色；源 `design/vehicle/mg07_pink_render_1536x600.png`）；首页 footer 显示米莉亚粉。
- 首页充电卡与车况「充电与预约」：优先显示车况快照真实值（100% / 32A / 预约 23:00–次日 07:00 / 未充电）；接口无值时回退本机记录配置。
- 车况页新增「车辆档案与位置」卡：车型 MG 07、车漆 米莉亚粉 · 5KRW、蓝牙/NFC 钥匙分享=未分享、当前位置（DR · 高德坐标 GCJ-02）28.295000,112.925000 + 复制坐标按钮；隐私模式隐藏位置；注明仅当前位置、非历史轨迹；位置受 `privateSwSts/posAuthSts` 控制。
- 首页状态行支持 `行驶中`（`sysPwrMd=2` 且非 P/N 挡），其余仍为充电中/已驻车/离线/已在线；纯电车锁/尾门/空调状态由真实字段驱动。
- 截图更新：`02-dashboard.png`、`03-status-tire.png`、`04-status-charging.png`、新增 `17-status-archive-location.png`、`18-amap-verify-logged-in.png`；现共 **18 张**唯一 MD5。
- 构建：release **57,724,735 bytes**，SHA-256 `67291102f86631e721ae70ea1a00bffe014bbac2e81da9a68401e23831706824`，versionCode 5 / versionName 1.3.0；debug 188,897,146 bytes，SHA-256 `290627032a7e12106eb46c867cf385e4fb9114d014abc69c9357cd20bc909fe6`。

### 10.3 高德验证台（amap-verify/）
- 新增 `amap-verify/`（端口 8792，零 npm 依赖，无头 Chrome + CDP）：扫码登录、登录态检查、网页搜索/路线规划历史、自定义高德 GET 探测、行程报告分享链接还原、足迹分享图链接诊断；`node --test amap-verify/test.mjs` → **11 passed**。
- 真实扫码验证成功：`POST /api/amap/checklogin` → `status=1`（账号昵称脱敏 `账***`）；网页搜索历史 **60 条**；路线规划历史 **驾车 20 / 公交 20 / 步行 20**；这些是网页版规划历史，不是“足迹人生”导航轨迹。
- 用户提供的足迹分享图二维码解码为 `https://surl.amap.com/…（已脱敏）` → `static8.autonavi.com/...schema=amapuri://footprint/locusDetail?navi_id=…`；仅能唤醒高德 APP，不返回网页轨迹 JSON；用户确认其高德 APP 没有复制链接/行程报告入口。候选足迹接口（restapi.amap.com/ws/mapapi/...）返回 INVALID_USER_KEY，m5 猜测路径 404；**真实导航轨迹接口尚未取得**。
- 结论/后续：真实逐点轨迹建议走官方个人数据副本/客服导出（下载个人资料或申请行程信息副本/历史轨迹副本）；网页可读的路线规划历史可作为“规划记录”（非真实导航）。详见 `docs/AMAP_FOOTPRINT_RESEARCH.md` §6。
