# QA 报告 · MG Go 1.1.0+3

> 日期：2026-12-31（Asia/Shanghai）  
> 版本：**1.1.0+3**（versionCode 3 / versionName 1.1.0），包名 `com.mggo.assistant`，Dart 包 `mg_go`，应用名 **MG Go**  
> 主题：按 LeapMore 0.2.5 浅色视觉语言 clean-room 重做（B 路线、4 Tab、浅色优先 + 深色第二套、悬浮毛玻璃导航）  
> 上一版 1.0.1+2 的 QA 报告归档于 [docs/archive/QA_REPORT_1.0.1.md](archive/QA_REPORT_1.0.1.md)，旧截图在 [design/screenshots_legacy_1.0.1/](../design/screenshots_legacy_1.0.1/)。

## 0. 本版结论摘要

| 项目 | 结果 | 证据 |
|---|---|---|
| Flutter 测试 | **250 passed / 0 failed** | `flutter test --no-pub`；汇总见 `design/qa_logs/1.1.0/test_summary.txt` |
| 静态检查 | **0 error / 0 warning / 20 info** | `flutter analyze --no-pub --no-fatal-infos` |
| 协议测试 | **75 passed**（含车图资源 14 用例） | `flutter test test/mg` |
| 网页验证台测试 | **29 passed / 0 failed**（全部本地 mock） | `node --test web-verify/test.mjs` |
| Release APK | 构建成功，**56,121,372 bytes**；SHA-256 `bf4f2501f6262f75e06b6f285229c081b939f680eecb9265e9a99160e1fd7fbc` | §3 |
| Debug APK | 构建成功，**162,951,543 bytes**；SHA-256 `826b3ebb789617b9244e03161b63356b1001f75e512aa7e3ab92bdfe3c40fee4` | §3 |
| APK 元数据 | 包名 **`com.mggo.assistant`**、标签 **`MG Go`**、versionName **1.1.0** / versionCode **3**、minSdk 26 / targetSdk 36、权限仅 `INTERNET` + 库自带动态接收器权限 | `aapt2 dump badging`，§3 |
| 签名 | Android Debug 证书（`CN=Android Debug`，SHA-256 `276ec167…`）；仅本地侧载，不适合分发 | `apksigner verify --print-certs` |
| 模拟器安装与冒烟 | release APK 安装 Success；冷启动 `Status ok / TotalTime 744 ms`；logcat 无 FATAL/FlutterError | `design/qa_logs/1.1.0/release_smoke.txt` |
| 截图 | **19 张 1080×2400、19 个唯一 MD5**，均为 release APK 实拍（示例数据） | §5、`design/screenshots/`、`md5.txt` |
| 真实账号只读链路 | 2026-12-30 用户本人账号经 web-verify 实测：loginV2 / 令牌交换 / 车辆 / 车况 / 六能耗全部 200 | [docs/VERIFICATION.md](VERIFICATION.md)（待以最新 web-verify 复核） |
| 官方车图接口（真实账号） | **已实测，未取得车图**：HTTP 200 / `err_resp 14106`（无 `data.url`）；同会话旧版车辆接口 `14102`；疑似需 mp 网关登录 token。首页保留原创车图 | §6 |
| App 内真实账号 UI E2E | **尚未验证**（真机/真实账号） | §6 |

**一句话**：LeapMore 风格的 4 Tab 浅色 UI 已在模拟器上完整跑通并完成 250 项自动化测试；真实账号只读协议链历史实测通过，官方车图接口真实调用返回 14106（未取得车图，首页使用原创车图），App 内真实登录 UI 端到端仍待真机复测。

## 1. 本版改动范围

### 1.1 视觉与信息架构（B 路线，clean-room）
- **主题**（`lib/core/theme.dart`）：浅色雾蓝底、无边框白卡、单蓝强调 `#286BB5` / 导航选中 `#096BD7`、墨色数字 `#192632`；深色夜底 `#13191F` / 卡 `#202831` / 强调 `#8AC0FA`；旧字段 `teal`→accent、`orange`→ink 保持兼容。
- **默认主题**：`AppSettings` 默认改为 `system`（跟随系统）；`AppController.test` 默认 `light`；旧版保存的深色偏好会保留（需在「我的 → 界面外观」切换）。
- **4 Tab**：`车辆`(0) / `记录`(1) / `统计`(2) / `我的`(3)；`selectTab` clamp 0..3；旧「车况」改为从车辆首页 push 的二级页（带返回）。
- **主壳**（`lib/ui/pages/shell_page.dart`）：`extendBody: true` + 悬浮毛玻璃胶囊导航（左右 18、底部 16+safe、高 64、blur 18、浅蓝选中镜片）。
- **车辆首页**（`dashboard_page.dart`）：天空渐变、车辆名切换、驻车状态与大号续航、电量/车锁、**原创 MG 车图**（`assets/vehicle/mg_hero.png`，源 `design/vehicle/mg_hero.svg`）、四个只读圆形入口、本月电耗/车辆状态两张玻璃卡、四个只读状态入口、示例页脚；**无任何控车**。
- **车况**（`status_page.dart`）：保留全部只读车况与胎压车形图；新增返回按钮；补 `Scaffold` 以在 push 后正确渲染 Material 表面。
- **统计**（`energy_page.dart` + `charts.dart` + `energy_widgets.dart`）：大标题「统计」、月份胶囊 + 底部选月弹层、五子页白胶囊 Tab、本月汇总大卡（含逐日迷你柱）、指标网格、累计/月度摘要/趋势/分布/驾驶/充电白卡；纯 CustomPainter 自绘图表改为蓝/绿/橙褐配色与柔和网格。
- **记录**（`records_page.dart`）：白卡同步步骤（8/8）、原始记录卡、脱敏 JSON 底部弹层、刷新/隐私/设置（设置 → Tab 3）。
- **我的**（`settings_page.dart`）：账号/车辆白卡 + iOS 分组列表（外观、隐私、车辆与数据、关于）；保留主题切换、隐私开关、导出/导入备份、清空二次确认、结束示例/退出确认与全部声明。
- **欢迎/登录**（`welcome_page.dart`、`login_page.dart`）：雾蓝渐变 + GO 品牌标 + 卖点卡；真实账号登录默认关闭、风险提示、显式允许开关、单次尝试、密码不回显、内联错误与键盘滚动。
- **公共组件**（`common.dart`）：`PageHeader` 增加可选 `leading`；`GlassIconButton` 改圆形；`TopStatusIcons` 设置入口改 Tab 3；旧页面保持公开 API 兼容。
- **车图**：`assets/vehicle/mg_hero.png`（1355×607，自绘侧面车形，透明底）；`pubspec.yaml` 注册；页面 `errorBuilder` 兜底。

### 1.2 协议与网页验证台
- **Dart**：`MgClient.fetchVehicleImageResource(session, vin)`（旧版 mp `GET vehicle/2.0/getImgResourceByVinWithOstype?data=…`，返回 `data.url`）；`zone_config.dart` 新增 LegacyMp 常量与路径；测试 `test/mg/mg_client_vehicle_image_test.dart`（14 用例，含 saicUserId 缺失边界）。
- **web-verify**：`lib/config.mjs` / `protocol.mjs` / `parse.mjs` / `upstream.mjs` 增加车图常量、Payload 构造、URL 解析与 `vehicleImage` 上游调用（`encodeRfc3986`、displayUrl 隐藏 data）；`server.mjs` 新增 `POST /api/vehicle-image`、`state.steps.vehicleImage`、诊断摘要；`public/` 增加「读取车图资源」按钮、链接展示/复制、样式；测试 22→**29**；文档同步（`web-verify/README.md`、`docs/PROTOCOL.md` §4.6、`docs/WEB_VERIFY.md` §2.1/§7）。
- **安全**：车图 URL 仅由服务端生成并在本机页面展示，请求摘要隐藏 token；不下载、不解压、不落盘；HTTP 401/业务码 14101 不自动刷新。

### 1.3 测试更新
- `test/ui/shell_test.dart` 按 4 Tab / 新首页 / 新文案重写，覆盖：首页只读元素、车图资产、隐私脱敏往返、全局提示、车辆切换、4 Tab IndexedStack、车况二级页与返回、外观切换、隐私开关、备份导出/导入、清空确认、结束示例、真实登录安全流程、缺失字段空态。
- `test/ui/energy_test.dart`：标题断言「能耗」→「统计」；其余 14 项继续通过。
- `test/storage/settings_store_test.dart`：默认主题断言 `dark`→`system`（含未知枚举回退）。
- 新增/保留：协议、数据、存储、车图等共 250 项全绿。

## 2. 环境

| 项目 | 值 |
|---|---|
| 系统 | macOS（arm64） |
| Flutter | 3.50.4 stable（framework `fd84ba6db8`） |
| JDK | OpenJDK 17.0.21.1（`/Users/yanjunjie/.toolchains/jdk17/Contents/Home`） |
| Node | v26.15.1（web-verify 零 npm 依赖） |
| Android SDK | Platform 36 / Build-Tools 36.0.0；minSdk 26 / targetSdk 36 |
| 模拟器 | `emulator-5554`，Android 16 / API 36，1080×2400 |
| 真实手机 | 华为 P60（LNA-AL00）已插 USB，但仅枚举为 USB 设备（`ioreg` 可见），未开启 ADB 调试 / 无 hdc，`adb devices` 不出现 → USB 取图路线本轮不可用 |

## 3. 构建与 APK 校验

构建命令（已验证成功）：

```bash
export JAVA_HOME=/Users/yanjunjie/.toolchains/jdk17/Contents/Home
export ANDROID_HOME=/Users/yanjunjie/Library/Android/sdk
export PATH=/Users/yanjunjie/.toolchains/flutter/bin:$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH
cd mg_go
flutter pub get --offline
flutter build apk --release --no-pub   # 30.6s，56.1MB
flutter build apk --debug --no-pub     # 12.5s
cp build/app/outputs/flutter-apk/app-release.apk dist/app-release.apk
cp build/app/outputs/flutter-apk/app-debug.apk dist/app-debug.apk
```

| 产物 | 大小（bytes） | SHA-256 |
|---|---:|---|
| `dist/app-release.apk` | 56,121,372 | `bf4f2501f6262f75e06b6f285229c081b939f680eecb9265e9a99160e1fd7fbc` |
| `dist/app-debug.apk` | 162,951,543 | `826b3ebb789617b9244e03161b63356b1001f75e512aa7e3ab92bdfe3c40fee4` |

`aapt2 dump badging`：`package: name='com.mggo.assistant' versionCode='3' versionName='1.1.0'`；`application-label:'MG Go'`；`targetSdkVersion:'36'`；`uses-permission: android.permission.INTERNET` + `com.mggo.assistant.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`。  
`apksigner verify --print-certs`：`Signer #1 certificate DN: C=US, O=Android, CN=Android Debug`（SHA-256 `276ec16783e4f82a99a7953c06c6bb8b1a00a2cccd1916a2b657e35e067092f7`）。  
`adb install -r dist/app-release.apk` → Success；`dumpsys package` → versionCode=3 / versionName=1.1.0。  
冷启动：`am start -W` → `Status: ok`、`TotalTime: 744 ms`、`WaitTime: 754 ms`；logcat 最近 300 行无 `FATAL EXCEPTION` / `AndroidRuntime com.mggo` / `FlutterError`。证据见 `design/qa_logs/1.1.0/`。

## 4. 自动化与交互验证

| 检查 | 命令 | 结果 |
|---|---|---|
| 全量测试 | `flutter test --no-pub` | **250 passed**（06s） |
| 协议层 | `flutter test --no-pub test/mg` | **75 passed**（车图 14） |
| 静态分析 | `flutter analyze --no-pub --no-fatal-infos` | **0 error / 0 warning / 20 info** |
| 网页验证台 | `node --test web-verify/test.mjs` | **29 passed / 0 failed** |
| JS 语法 | `node --check web-verify/server.mjs` 等 | 全部 OK |
| 模拟器手测（release） | 见 §5 | 浅色/深色主要页面均实拍核对，无 overflow/异常 |

模拟器 release 手测覆盖：
- 全新安装（`pm clear`）→ 欢迎页 → 展开/收起真实账号登录（默认关闭、按钮禁用、风险文案完整）→ 示例预览；
- 车辆首页：续航 486 km / 78% / 已驻车 / 已锁车 / 本月电耗 14.3 / 1,344 km / 充电 127.8 kWh（2026-12-31 示例数据）；四个圆形入口；四张只读卡；
- 点击车辆名 → 车辆切换弹层 → 第二辆示例车可切换（自动化测试覆盖切换后续航 392 km）；
- 车况二级页 → 返回；
- 记录 → 查看 JSON 弹层 → 关闭；
- 统计：总览/趋势/分布/驾驶行为/充电行为、切上月、月份选择弹层；
- 我的：顶部账号卡、外观切换（自动化测试覆盖）、隐私开关（自动化测试覆盖）、底部关于/免责声明/版本 1.1.0；
- 深色：系统切换夜间模式后，车辆首页/统计/我的自动切到深色第二套，无异常。

字体相关布局风险：widget 测试使用 Ahem 字体，已修复首页续航行在 390dp 宽度下的 3.1px 溢出；其余测试无 overflow。

## 5. 截图清单（`design/screenshots/`，全部 1080×2400，release APK 实拍）

| # | 文件 | 内容 |
|---|---|---|
| 1 | `01-welcome.png` | 欢迎页（浅色）：雾蓝渐变、GO 标、三点卖点、示例预览、真实登录默认关闭、v1.1.0 |
| 2 | `02-welcome-login.png` | 展开真实账号登录：风险提示、手机号/密码、允许开关关闭、按钮禁用 |
| 3 | `03-dashboard.png` | 车辆首页：天空渐变 + 原创车图 + 486 km + 78% + 只读入口 + 两张玻璃卡 + 浮动玻璃导航 |
| 4 | `04-status.png` | 车况二级页：返回按钮、电量环、胎压车形图、车况卡 |
| 5–9 | `05-energy-overview.png` … `09-energy-charging.png` | 统计五子页：总览/趋势/分布/驾驶行为/充电行为 |
| 10 | `10-energy-prev-month.png` | 切换到上月（2026年11月） |
| 11 | `11-records.png` | 记录：同步步骤 8/8 + 原始记录列表 |
| 12 | `12-record-detail.png` | 原始 JSON 弹层：隐私模式关闭提示、凭据字段始终隐藏 |
| 13 | `13-settings-top.png` | 我的：账号/车辆卡、外观分段、隐私开关 |
| 14 | `14-settings-bottom.png` | 我的底部：只读/非官方/隐私/LeapMore 参考声明、版本 1.1.0 |
| 15 | `15-dashboard-dark.png` | 深色车辆首页 |
| 16 | `16-energy-dark.png` | 深色统计（分布子页） |
| 17 | `17-month-picker.png` | 月份选择弹层（最近 12 个月） |
| 18 | `18-vehicle-picker.png` | 车辆切换弹层 |
| 19 | `19-settings-dark.png` | 深色我的（底部声明） |

校验：19 张均为 1080×2400，`md5.txt` 中 19 个唯一 MD5。旧版 1.0.1 的 17 张截图保存在 `design/screenshots_legacy_1.0.1/`。

## 6. 真实账号、车图与未验证项

### 已实测（2026-12-30，用户本人账号 + 本机 web-verify）
- `loginV2`（`mobile` + `password` + 风控头）→ HTTP 200；`getOutSideServiceToken` → HTTP 200；
- 旧版车辆列表 14102 → 自动回退 Zone `currentVehicle` → 200（1 辆）；
- `queryMappingData` → 200 / `code=200`；config / accumulate / summary / trend / driving / charging 六个接口全部 200 / `code=200`；
- 详见 [docs/VERIFICATION.md](VERIFICATION.md) 与 [docs/WEB_VERIFY.md](WEB_VERIFY.md)。该次验证会话只存在于 Node 内存，未写入仓库。

### 尚未验证
1. **官方车图接口真实响应**：`fetchVehicleImageResource` 与 `/api/vehicle-image` 仅通过 mock 测试；真实网关的 `data.url` 形态、资源是否存在、链接有效期、非车主失败码未知。验证步骤：打开 <http://127.0.0.1:8791>（当前进程登录机会 1/1）→ 登录 → 令牌交换 → 查询车辆 → 选车 → 点「读取车图资源」。验证后不要把完整链接/token/VIN 写入文档。
2. **App 内真实账号 UI 端到端**：未在真机/模拟器上用真实账号走完登录→同步→各页面（示例模式已完整手测）。
3. **华为 P60 USB 取图**：手机连接后仅作为 USB 设备出现（`ioreg`: `USB Product Name = LNA-AL00`，`USB Vendor Name = HUAWEI`），`adb devices` 无该机；需要在手机上开启开发者选项/USB 调试并授权，或安装 hdc。即使可 ADB，非 root 设备也通常无法读取 MG Live 私有数据；截屏取图仅作备用。
4. **真实 Android 真机**：仅在 Android 16 模拟器验证；未在华为 P60 上安装运行。
5. **其它 MG 车型/年款、MG Live Zone 预设**：仅 MG07 一辆纯电车的真实响应核对；其它车型字段可能缺失。`MG Live` 预设未做真实 E2E。
6. **iOS / 鸿蒙 / 小组件 / 3D 车模 / 远程控车**：明确不在范围（只读 + 个人使用）。

## 7. 已知限制与说明

- **只读边界**：首页圆形入口与四条快捷均为只读跳转/展示，无任何控车；不提供 LeapMore 的远程控车、空调、行程 GPS、逐条充电、3D 车模/车衣、地图寻车、小组件等。
- **旧车况/车辆选择页**：`status_page.dart`、`vehicle_picker_page.dart` 复用公共组件与主题色，已随新主题变为浅色/深色一致，但组件结构与新版首页/统计并非同一批重写；视觉已实拍核对可接受。
- **旧深色偏好**：升级自 1.0.1 的安装会保留原保存的 `dark`；新装默认跟随系统。可在「我的 → 界面外观」切换。
- **系统导航条区域**：深色模式下 Android 系统三键导航区域仍为系统默认浅灰（系统栏颜色未在原生侧覆盖），页面内容本身为深色。
- **车图资产**：首页目前使用自绘原创车图（示意图），页面上标注「示意图 · 非官方素材」；官方车图验证成功后，可将其替换到 `assets/vehicle/mg_hero.png` 并重新构建（替换前需确认品牌/素材使用边界）。
- **记录列表渲染**：改为非懒加载 Column（记录通常 8 条），若长期累积数百条建议改回懒加载。
- **Web 验证台自测**：全部自动测试为本地 mock；2026-12-31 真实账号重跑过一次登录 → 交换 → 车辆（成功）并调用车图接口（14106）；会话随服务重启清空，未写入仓库。

## 8. 复现与交付物

- 交付 APK：[dist/app-release.apk](../dist/app-release.apk)（1.1.0+3，56.1 MB）、[dist/app-debug.apk](../dist/app-debug.apk)（155 MB）。
- 源码归档：`/Users/yanjunjie/codespace/awesome-project/mg-go-source-1.1.0.zip`（见交付消息）。
- 研究文档：[LEAPMORE_REPLICA_STUDY.md](LEAPMORE_REPLICA_STUDY.md)、[leapmore-ui-spec.md](leapmore-ui-spec.md)、[leapmore-arch-license.md](leapmore-arch-license.md)。
- 网页验证台：`web-verify/server.mjs --port 8791`（本机 <http://127.0.0.1:8791>）。
- 证据目录：[design/qa_logs/1.1.0/](../design/qa_logs/1.1.0/)、[design/screenshots/](../design/screenshots/)、[design/screenshots_legacy_1.0.1/](../design/screenshots_legacy_1.0.1/)。

## 9. 验收对照（对应用户要求）

| 要求 | 结果 | 证据 |
|---|---|---|
| 路线 B：保留 Flutter/协议/数据层，clean-room 重做 LeapMore 风格 | ✅ | §1；无 LeapMore 源码/CSS/图标/车图复制 |
| 4 Tab：车辆 / 记录 / 统计 / 我的 | ✅ | 截图 03/11/05/13；shell_test 4 Tab 测试 |
| 浅色优先 + 深色完整第二套 | ✅ | 截图 01–14（浅色）、15/16/19（深色） |
| 悬浮玻璃胶囊导航 | ✅ | 截图 03/11/05/13；`shell_page.dart` |
| 只读协议与本地数据能力保留 | ✅ | 250 测试；只读入口；无写接口 |
| 车辆首页车图（自有或官方获取） | ✅ 自有原创车图（官方接口未能取得车图） | 截图 03；`assets/vehicle/mg_hero.png` + `design/vehicle/mg_hero.svg`；§6 |
| 官方 MG Live 车型图获取 | ❌ 未取得：真实调用返回 14106；已接入并保留实验入口 | §6；web-verify 29 tests；疑似需 mp 网关登录 token |
| 不对外分发 | ✅ | 仅本地侧载；Debug 证书；文档声明 |
| 测试/分析/构建/截图/文档更新 | ✅ | §3–§5；README 更新；旧报告归档 |
