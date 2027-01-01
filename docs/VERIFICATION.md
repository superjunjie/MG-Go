# 验证记录（本机，2026-12-30）

> 开发者总指南见 [DEVELOPER_GUIDE.md](DEVELOPER_GUIDE.md)；本文记录真实账号验证与未验证边界。

> 本文件记录本次交付实际跑过的验证与**没有跑过**的验证。
>
> **2026-12-30 21:38 更新**：真实账号只读链路已通过本机 `web-verify` 验证成功（登录 → 令牌交换 → Zone 车辆 → 车况 → 六个能耗接口全部成功）；车况/能耗字段映射已按真实响应更新（新增真实字段映射测试，`flutter test` 236 passed）。**App 内真实账号 UI 端到端与 Android 真机仍待用户复测**；会话/凭据只存在于 web-verify 的 Node 内存，未写入仓库或文档。

## 1. 开发环境

| 项 | 版本 / 值 |
|---|---|
| 机器 | macOS 27.2.1（arm64，8 核 / 16 GB） |
| Flutter | 3.50.4 stable（arm64，镜像 `storage.flutter-io.cn`） |
| Dart | 3.14.4 |
| JDK | Temurin 17.0.21.1（`~/.toolchains/jdk17/Contents/Home`） |
| Android SDK | `~/Library/Android/sdk`；Platform 36、Build-Tools 36.0.0、Platform-Tools 37.0.3、Emulator 37.3.10、NDK 28.2.13676358 |
| 模拟器 | AVD `mg07_api36`（default Android 36 arm64，headless，1080×2400） |
| Gradle / AGP | Gradle 9.5.0 / AGP 9.3.1（Flutter 3.50.4 模板） |
| 依赖 | provider 6.x、http 1.x、sqflite 2.4.8、sqflite_common_ffi 2.3.7+1（sqlite3 2.9.4）、shared_preferences 2.5.6、path_provider 2.1.7、flutter_secure_storage 9.2.4 |

> 本机原先没有 Flutter / JDK / Android SDK，工具链为本次交付临时安装；不属于 App 运行时依赖。

## 2. 静态分析与自动化测试

| 检查 | 命令 | 结果 |
|---|---|---|
| 静态分析 | `flutter analyze` | **0 error / 0 warning**；20 条 info（全部为 Flutter 3.50 将 `package:flutter/material.dart` 等标记为 deprecated 的提示）；因存在 info，`flutter analyze` 退出码为 1（非 error） |
| 全量测试 | `flutter test` | **236 passed / 0 failed**（MG Go 改名后运行，exit 0） |
| 协议测试 | `flutter test test/mg` | 61 passed（签名向量、登录/令牌交换、车辆回退、车况、六个能耗接口、401 刷新一次、错误映射；全部 fake HTTP，无真实网络） |
| 归一化 + 示例数据 | `flutter test test/normalize` | 94 passed（字符串数值、单位、乱序 `dayInfo`、空态、混动分支、车况多形态、示例数据自洽/确定性/未来月空包；新增真实 MG07 字段名映射 7 例） |
| 存储 | `flutter test test/storage` | 55 passed（SQLite 内存库 + 文件库、raw 幂等 UPSERT、快照往返、清空、设置往返、损坏自愈、旧 SQLite 兼容分支） |
| UI | `flutter test test/ui/shell_test.dart test/ui/energy_test.dart` | 26 passed（Shell 11 + Energy/Records 15） |

> 说明：所有协议测试均使用 `http/testing.dart` 的 `MockClient` 或自写 fake；没有任何测试访问 MG 线上接口、消耗真实登录次数或使用真实账号/VIN。

## 3. 真实账号链路（已验证 + 仍未验证）

### 3.1 已通过本机 web-verify 完成的真实账号只读验证（2026-12-30）

使用用户本人授权账号，在仅监听 `127.0.0.1:8791` 的本机网页验证台中由用户手动完成登录，然后通过同一 Node 内存会话逐步调用只读接口（没有重试、没有写操作）：

| 步骤 | 结果 |
|---|---|
| `POST /app-mp/user/1.0/loginV2` | HTTP 200，登录成功；默认登录体（`mobile` + `password` + `brandCode/appType/deviceId/platformType/appVersion` + `nonce`）与风控头被接受 |
| `POST /app-mp/user/1.1/getOutSideServiceToken` | HTTP 200，取得 `swapToken`、`saicUserId`、`zoneAccessToken`、`zoneUserId` 等 |
| 旧版 `findBoundVehicleList` | 返回 `14102`（登录已失效）→ 按设计回退 Zone |
| `POST /car/api/app/currentVehicle` | HTTP 200，返回 1 辆授权 MG07（只保留在内存；文档不记录 VIN） |
| `POST /biz/cvl/digitalMapping/queryMappingData` | HTTP 200，`code=200` |
| 能耗 config / accumulate / summary / trend / driving / charging | 六个接口全部 HTTP 200，`code=200` |

- 会话/token 仅保存在 web-verify 的 Node 进程内存中，重启已清空；未写入仓库、文档或日志；真实 VIN、手机号、token、原始响应未提交。
- 旧版车辆列表接口失败后的 Zone 回退、MG_APP + raw token、Banma/Zone 签名在真实账号下均按预期工作。

### 3.2 真实响应带来的字段修正（已落地并加回归测试）

真实 `queryMappingData` 与能耗响应的字段名与早期候选猜测不同；已按真实结构更新 `lib/services/normalize`：

- 车况：`bmsPackSOCDsp`（电量）、`vehElecRng`（续航）、`vehOdo`（总里程）、`flTirePrs/frTirePrs/rlTirePrs/rrTirePrs`（kPa → bar）、`acAmbtTem/acInCarTem`（车外/车内温度）、`flDoorOpenSts/...` 与 `flWndOpenSts/...`（全关判定）、`IsOnLine`、`bmsChrgSts`（0=未充电；1/3/10/12/13=充电中）、`chrgngRmnngTime`、`UpdateTime`。
- 能耗：summary 只有 `sumMileage/ecPer100kmAvg`；总耗电 `sumElc`、充电量 `chargeMonth` 从 trend 汇总补齐；趋势 `dayInfo` 只含逐日电耗（不虚构逐日电量）；分项用 `sumElcDriving`（行驶）与 `elcPark`（驻车）；驾驶行为 `sharpTurnsCnt`、最高车速取 `dayInfo[].speedMax`；充电次数由 `fastChargeCnt + slowChargeCnt` 推导、充电天数/时长来自 `dayInfo[].chargeDuring`。
- 未知语义字段（如 `vehLckSts` 锁车状态码、后备箱状态）不做猜测，保持 null，由界面显示「接口未提供」。

### 3.3 仍未验证 / 下一步

- **App 内真实账号的 UI 端到端**：web-verify 已证明协议与字段可通；App 使用相同登录体与解析器，但本次没有在 App 界面上用真实账号重新登录走完 8 步（改包名后仍需重新安装）。请在真机/模拟器上安装新 APK 后复测一次。
- **其它 MG 车型/年款**：只在 1 辆 MG07 上做了真实只读核对；其它车型字段、可用接口与混动字段可能不同；缺失字段会安全降级为空态。
- **Android 真机**：仍只有 API 36 arm64 模拟器（软件渲染）验证；未在真实手机/其它 Android 版本上测试。
- **Keystore 安全存储**：仅 fake 单测与模拟器启动，未在真实手机验证持久化与重启恢复。
- 微信/其它登录方式、短信登录、扫码登录均未实现；当前只使用手机号 + 密码。

## 4. 构建与运行

- **MG Go 最终构建（2026-12-30，v1.0.1+2，applicationId `com.mggo.assistant`）**：
  - debug：`build/app/outputs/flutter-apk/app-debug.apk`（162,633,757 bytes / 155.1 MiB），副本 `dist/app-debug.apk`；SHA-256 `6fbe0064e8553bc1fcfad661226ffb84b2b9cd512b0d0f551e8eee6fe84bad36`。
  - release：`build/app/outputs/flutter-apk/app-release.apk`（55,739,174 bytes / 53.2 MiB），副本 `dist/app-release.apk`；SHA-256 `95b75d414cdec3b9041ca298af87ca200db8127a9f4a50df629f947c7ba136c7`。
  - 首次完整构建耗时 323 秒（含 AGP 自动补装 Platform 34/35 与 CMake 3.22.1）；后续增量构建约 10–80 秒。R8 + 资源收缩 + 图标 tree-shake 生效；v2 签名验证通过，签名证书为 `CN=Android Debug`（仅本地侧载）。
- **APK 元数据**：包名 `com.mggo.assistant`、标签 `MG Go`、versionCode 2 / versionName 1.0.1、minSdk 26、targetSdk 36、compileSdk 36；权限：`android.permission.INTERNET` + `com.mggo.assistant.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`（AndroidX 库兼容权限）。与旧 `com.mg07.assistant` 包不互通，需卸载旧版重装。
- **模拟器**：AVD `mg07_api36`（Android 16/API 36，default arm64 image，headless，HVF 加速）启动约 28 秒；安装 debug APK 后完成欢迎 → 示例数据 → 总览/车况/能耗五子页 → 月份切换 → 记录 → 设置 → 浅色主题走查，`pm clear` 后重新走查全部通过。
- **截图**：`design/screenshots/` 下 17 张 1080×2400 真实模拟器截图，MD5 全部唯一（另见 `md5.txt`）；其中 `17-privacy-on-dashboard.png` 为隐私模式脱敏实证。详见 README 截图表与 `docs/QA_REPORT.md`。
- **QA 报告**：`docs/QA_REPORT.md`。

### 构建中实际遇到的问题（供复现参考）

1. 首次安装的 Flutter 是 x64 包（`flutter_macos_*.zip`），在 Apple Silicon 上 `dart Bad CPU type in executable`；必须使用 `flutter_macos_arm64_*.zip`。
2. Temurin macOS 压缩包解压后 `JAVA_HOME` 应为 `jdk17/Contents/Home`，不是 `jdk17`。
3. Flutter 3.50.4 的 Gradle 插件会强制确保 NDK 存在（`forceNdkDownload`）；sdkmanager 大批量下载在本机网络下出现 `Failed to download package!` / zip 损坏。最终用 curl 断点续传下载 NDK r28c（校验 size + sha1）解压到 SDK 的 `ndk/28.2.13676358` 解决；`app/build.gradle.kts` 保留 `ndkVersion = flutter.ndkVersion` 以固定版本。
4. Gradle wrapper zip 与 system image 首次下载也曾损坏/失败；使用 curl 断点续传与较小 AOSP default 镜像解决。
5. 以上均为本机环境/网络问题，不是 App 业务逻辑问题；CI 上应使用稳定的镜像/缓存。

## 5. 安全检查清单

- [x] `lib/` 中无 `requestLock / requestUnlock / chargeControl / /vp/ / cvcc` 等写接口；无控车 UI。
- [x] 仓库中无真实账号、真实 VIN、真实 token；示例 VIN 为 `LSJDEM07A0A000001/002`（自造，不是任何真实车辆），车牌为 `沪A·D0707/0708`，手机号为 `138****0707`。
- [x] 密码只从登录页输入到内存请求体；不写入 settings、DB、备份、日志、安全存储。
- [x] 会话只写入 `flutter_secure_storage`（`mg_go_session_v1`）；`MgSession.toString` 脱敏；日志不记录 token/x-sign/密码/完整 VIN/手机号。
- [x] 备份 JSON 仅含原始记录与主题/隐私/月份设置，不含会话。
- [x] 隐私模式遮盖 VIN/车牌/手机号/坐标；原始 JSON 详情的 token/password/sign/cookie 等字段**始终**隐藏。
- [x] 真实登录默认关闭，单次尝试，失败重置授权；`clearLocalData` 二次确认并清除会话。
- [x] 仅申请 `INTERNET` 权限；`allowBackup=false`，data extraction rules 排除云备份/设备迁移；无第三方统计/广告 SDK。
- [x] 仅 HTTPS；不关闭证书校验；无自建服务器；
- [ ] 真机 Keystore 实际读写路径（仅 fake 单测；模拟器可做初步验证）
- [ ] 真实账号 E2E（见 §3）

## 6. 未验证 / 已知限制

- 真实 MG Live 账号的登录、令牌交换、车辆/车况/能耗真实响应；相关字段可能因车型/月份/账号权限不同而缺失。
- 官方接口变化、签名常量变化或风控升级可能导致真实模式失效；需要按 `docs/PROTOCOL.md` 校准。
- 车况与能耗字段候选键解析基于公开资料与交接文档，真实字段名若有差异会退化为「接口未提供」。
- 备份导入只恢复原始记录与部分设置；完整快照需要联网刷新重建。
- 无刷新令牌；401 后需重新登录。
- 未适配 iOS/桌面/Web；仅 Android 构建。
- 未在 Android 8–10 真机验证旧 SQLite 兼容分支（ffi 强制分支已单测）。
- 示例数据为演示用途，不代表 MG07 真实能耗/里程；示例 `breakdown` 为示例层估算（`estimated=true`），真实 normalizer 不凭空拆分。


---

## 7. MG Go 1.1.0+3（2026-12-31）— LeapMore 风格 UI 重做后的验证

> 本节补充在 1.0.1+2 的历史验证之后；1.0.1 的协议/真实账号证据仍然有效（协议层未变，仅新增只读车图接口）。

### 7.1 本轮已验证
- **UI**：B 路线 clean-room 重做完成；4 Tab（车辆/记录/统计/我的）、浅色优先 + 深色第二套、悬浮毛玻璃导航；首页使用原创车图 `assets/vehicle/mg_hero.png`；只读边界未变（无写接口/控车）。
- **自动化**：`flutter test --no-pub` → **250 passed**；`flutter analyze` → 0 error / 0 warning / 20 info；`node --test web-verify/test.mjs` → **29 passed**；`flutter test test/mg` → 75 passed（含车图资源 14 用例）。
- **构建**：v1.1.0+3 release（56,121,372 bytes，SHA-256 `bf4f2501…`）与 debug（162,951,543 bytes）均成功；aapt2：包名 `com.mggo.assistant`、标签 MG Go、1.1.0 (3)、target 36、仅 INTERNET；Debug 证书签名。
- **模拟器**：release APK 安装于 emulator-5554，冷启动 744ms，logcat 无异常；浅色/深色主要页面实拍 19 张（`design/screenshots/`）；示例模式全流程手测（欢迎 → 登录展开/收起 → 示例 → 首页 → 车况 → 记录/JSON → 统计五子页/选月 → 我的 → 车辆切换）。
- **文档**：README、docs/DESIGN.md、docs/QA_REPORT.md 更新；旧 QA 报告归档 `docs/archive/QA_REPORT_1.0.1.md`。

### 7.2 本轮未验证（待用户配合 / 后续）
- **官方车图接口真实账号（已实测，未成功）**：2026-12-31 用户本人在 web-verify 完成登录 → 令牌交换 → 车辆查询后，`POST /api/vehicle-image` 返回 HTTP 200，上游 `err_resp.code=14106 / msg=请求失败，请重试`，无 `data.url`；同一会话旧版 `findBoundVehicleList` 返回 `14102 登录已失效`（Zone 车辆/车况正常）。据此旧版 mp 接口很可能需要 mp 网关登录（如短信登录）取得的 token，而不是 `loginV2 + getOutSideServiceToken` 的 `swapToken`；当前 App 未实现该登录方式。**结论：官方车图未取得**，首页保留原创车图；接口代码与验证台入口保留为实验性能力。
- **App 内真实账号 UI E2E**：仍待真机复测；真实登录默认关闭/单次尝试等逻辑未变。
- **华为 P60 USB**：设备已连接但只枚举为 USB（LNA-AL00）；未开启 ADB 调试且未安装 hdc，`adb devices` 未见设备；USB 取图路线本轮不可用。
- **真机 / iOS / 鸿蒙 / 其它 MG 车型**：未验证。

### 7.3 已知非阻塞问题
- 旧版保存的深色主题偏好会保留（新装默认跟随系统）；可在「我的 → 界面外观」切换。
- 深色模式下 Android 系统导航区域仍是系统默认浅灰（应用未覆盖系统栏颜色）。
- 车况二级页与车辆切换弹层复用旧组件结构与新主题色，未与首页/统计同批重写；实拍视觉可接受。


---

## 8. MG Go 1.2.0+4（2026-12-31）— 正式版 UI 与 MG 标志

### 8.1 已验证
- **正式版入口**：release 安装后 `pm clear` 启动直接显示 MG Live 登录页（无示例入口、无演示文案）；`MG_PREVIEW_MODE` 仅用于本机预览/截图。
- **自动化**：`flutter test --no-pub` → **250 passed**；`flutter analyze` → 0 error / 0 warning / 20 info；`node --test web-verify/test.mjs` → 29 passed。
- **构建**：release 1.2.0 (4) 57,671,043 bytes，SHA-256 `d807860c83af246b5f12adf3cee0efabfab5a19603bcbe94e7e28eb736562252`；debug 188,349,784 bytes；aapt2 包名 `com.mggo.assistant`、标签 MG Go、target 36、仅 INTERNET。
- **图标**：用户提供 MG 徽标 → 生成启动器 legacy/round/foreground、自适应背景黑色、桌面实拍 `design/screenshots/16-app-icon.png`；应用内 `MgGoMark` 使用同一图标。
- **首页/车况/统计/我的**实拍 16 张（`design/screenshots/`）：MG 07 官方透明车图、467 km、车锁已锁/车窗已关/后备箱已关/空调未开/未充电、充电设置 100% / 32A / 每天 23:00、新胎压顶视车模、统计近白底。
- **充电配置**：`AppSettings` 新增 `chargeLimitPercent=100`、`chargeCurrentA=32`、`scheduledChargeEnabled=true`、`scheduledChargeTime='23:00'`；`AppController.setChargingProfile` 本机持久化；我的页可编辑；明确不下发车辆。
- **去 micar / 去演示**：全仓库无 micar/米车引用；UI 无示例数据/演示/非官方客户端文案。
- **MG 07 官方车图**：2026-12-31 用户 web-verify 真实验证登录 → 交换 → 车辆成功；车图接口真实调用 14106（见 §7.2 与 QA 报告 §6）。

### 8.2 仍未验证 / 后续
- App 内真实账号 UI 端到端（真机/华为 P60）。
- 高德足迹接入：用户确认后续提供高德账号登录，读取足迹筛选导航类型生成行程记录；MG Live 无历史轨迹接口，高德方案尚未实现。
- 车图接口成功响应、其它 MG 车型、iOS/鸿蒙、真机 Keystore 路径。
