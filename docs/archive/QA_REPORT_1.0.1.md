# QA 报告 · MG Go 1.0.1+2（构建、测试、模拟器运行与截图）

> **当前有效版本：MG Go 1.0.1+2（versionCode 2）**，包名 `com.mggo.assistant`，Dart 包名 `mg_go`，仓库目录 `mg_go/`。
> 角色：build-qa（构建与质量） · 本版 QA 完成时间：2026-12-30 22:00–22:10（CST）。
> 旧版「MG07 助手 1.0.0+1」（`com.mg07.assistant`、Dart 包 `mg07_assistant`、目录 `mg07_assistant/`）**已废弃**：应用已改名并从旧目录迁出，旧包已从模拟器卸载；旧版 QA 历史完整保留在 [附录 A](#附录-a旧版-mg07-助手-1001-qa-历史归档已废弃)，其证据文件已归档至 `design/qa_logs/legacy_mg07_1.0.0/`。
> 约束：build-qa **未修改任何业务源码**（`lib/**`、`test/**`、`pubspec.yaml`、`README.md`、其他 `docs/*.md`）；本版仅写入/更新 `tool/**`、`assets/icon/**`、`design/**`（图标、截图、QA 证据）、`docs/QA_REPORT.md`、`dist/**` 与 Android 图标资源。

## 0. 本版结论摘要（MG Go 1.0.1+2）

| 验证项 | 结果 | 证据 |
|---|---|---|
| `flutter pub get`（改名后重新解析） | ✅ `Got dependencies!`；`.dart_tool` / `pubspec.lock` 已按 `mg_go` 包名更新 | 本轮执行记录 |
| `flutter analyze --no-pub --no-fatal-infos` | **0 error / 0 warning / 20 info**（全部为 Flutter 3.50 `material.dart` 等弃用提示） | `design/qa_logs/analyze.log` |
| `flutter test --no-pub` | **236 passed / 0 failed**（exit 0；含新增真实字段映射 7 例） | `design/qa_logs/test.log` |
| debug APK | **构建成功**：162,633,757 B（155.1 MiB），23.6s | `dist/app-debug.apk`、`design/qa_logs/build_debug.log` |
| release APK | **构建成功**：55,739,174 B（53.16 MiB），36.9s；v2 签名（Android Debug 证书） | `dist/app-release.apk`、`design/qa_logs/build_release.log` |
| APK 元数据（aapt2） | 包名 **`com.mggo.assistant`**、标签 **`MG Go`**、versionName **1.0.1** / versionCode **2**、minSdk 26 / targetSdk 36 / compileSdk 36；权限仅 `INTERNET` + 自用 `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` | §4 |
| 新图标（去 07） | **青绿 G + 暖橙 O（环内闪电）** 自研「GO」能量字标，已写入 `assets/icon`、`design/icon` 与 Android 各密度/自适应资源；SVG 中无 `07`、无官方 MG 商标；应用抽屉实拍正常 | §2、`design/qa_logs/launcher_icon.png` |
| 模拟器运行 | `emulator-5554`（Android 16 / API 36，arm64，headless）；旧包已卸载，新包 debug/release 均安装运行成功；release 冷启动 **406ms** | §7 |
| 17 张截图（重抓） | **17 张 1080×2400、17 个唯一 MD5、0 failures、PASS**；欢迎/登录/总览/车况/能耗五子页/上月/记录/详情/设置/浅色/隐私；页面品牌为 **MG Go / MG GO / v1.0.1**、GO 徽标；无「MG07 助手」旧品牌 | §7、`design/screenshots/` |
| 真实账号只读链路 | **用户本人账号经本机 `web-verify` 实测成功**：loginV2、令牌交换、Zone 车辆、`queryMappingData`、六个能耗接口全部 HTTP 200（能耗 `code=200`）；账号字段确认为 `mobile`；字段映射已按真实响应更新 | §6、`docs/VERIFICATION.md` §3、`docs/WEB_VERIFY.md` |
| App 内真实账号端到端 | **仍待真机/模拟器复测**（web-verify 已证明协议与字段可通；App 使用同一登录体与解析器，但本轮未在 App 界面用真实账号重新登录走完 8 步） | §6、§9 |

> 一句话：**MG Go 1.0.1+2 已完成改名、换图标、重新构建与重新截图，自动化测试 236/236 全绿；真实只读链路已由用户本人账号经本机 web-verify 实测通过，App 内真实账号 E2E 与真机验证仍待补。**

## 1. 本次改名与版本变化（MG07 助手 → MG Go）

| 项 | 旧版（已废弃） | 新版（当前） |
|---|---|---|
| 仓库目录 | `awesome-project/mg07_assistant/` | `awesome-project/mg_go/` |
| App 显示名 / 桌面标签 | MG07 助手 | **MG Go** |
| Android applicationId / namespace | `com.mg07.assistant` | **`com.mggo.assistant`** |
| 启动 Activity | `com.mg07.assistant.MainActivity` | **`com.mggo.assistant.MainActivity`**（`android/app/src/main/kotlin/com/mggo/assistant/MainActivity.kt`） |
| Dart 包名 | `mg07_assistant` | **`mg_go`** |
| 版本 | 1.0.0+1（versionCode 1） | **1.0.1+2（versionCode 2 / versionName 1.0.1）** |
| 品牌标识 | 青绿圆角方块 + 深色「07」+ 闪电徽章 | 青绿圆角方块 + 深色「GO」+ 闪电徽章（`MgGoMark`）；启动器图标改为「GO」能量字标（§2） |
| 本地数据 | 旧 DB / 会话 / 设置键 | 新 DB / 会话 / 设置键；**旧备份 JSON 格式仍兼容导入**（见 README「改名与包名」与备份测试） |
| 兼容性 | — | **与旧包 `com.mg07.assistant` 不互通**，需卸载旧版后重装；本机已执行 `adb uninstall com.mg07.assistant` → Success |
| 示例数据 | MG07 示例车 | 仍为 MG07 示例车（`MG07 620 长续航版` / `MG07 540 标准版`），**属示例数据允许保留**；页面标题、欢迎页、设置、页脚均为 MG Go |

- 本轮开始时 `mg07_assistant/` 已不存在（迁移完成），旧包 `com.mg07.assistant` 仍装在模拟器上 → 已卸载；随后完成新包全流程。
- 旧版构建产物/日志/截图证据：`design/qa_logs/legacy_mg07_1.0.0/`（18 个文件）；旧版 17 张截图已被本轮新截图覆盖（旧版历史描述见附录 A）。

## 2. 应用图标（MG Go · GO 能量字标，无 07）

- **设计**：深夜石墨底 + 青绿渐变几何「G」（圆弧 + 横杠，代表电量/续航）+ 暖橙渐变能量环「O」（环内暖橙闪电，代表电驱/能量）+ 四芒星火花 + 青绿→暖橙能量基线；延续原深色 / 青绿 `#3FE0B5` / 暖橙 `#FF9455` 视觉与「双色字标 + 能量基线」语言。
- **合规**：自研图形，**不出现「07」**、**不使用官方 MG 商标/素材**；与 App 内 `MgGoMark`（青绿圆角方块 + 深色 GO + 橙色闪电徽章）共享 GO 字标、闪电与配色，形成统一品牌。
- **交付文件**：

| 文件 | 大小 | 说明 |
|---|---|---|
| `assets/icon/app_icon.png` | 645,054 B（1024×1024） | 满幅方形主图标（md5 `ebfe40bccc7e640b84720c5e81abad5f`） |
| `assets/icon/app_icon_foreground.png` | 204,715 B（1024×1024，透明） | 自适应前景层，图形位于中心安全区（缩放 0.70） |
| `design/icon/icon_preview.png` | 517,877 B（1680×1180） | 预览：深/浅底、48/72/96/144/192、圆形遮罩、透明前景、设计要点 |
| `design/icon/icon_source.svg`、`icon_foreground_source.svg` | 5,357 / 3,269 B | SVG 源文件（`grep 07` = 0 命中） |
| `design/icon/app_icon_1024.png`、`app_icon_512.png` | 576,533 / 153,821 B | 备用位图 |
| `tool/generate_icon.py` | — | 生成器（SVG + Chrome headless 渲染 + Pillow 预览/切图；`--android-res` 写 Android 资源） |

- **Android 资源**（已写入 `android/app/src/main/res/`；`AndroidManifest.xml` 仍引用 `@mipmap/ic_launcher`）：
  - 覆盖：`mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png`（48/72/96/144/192）与 `ic_launcher_round.png`
  - 新增/更新：同目录 `ic_launcher_foreground.png`（108/162/216/324/432）；`mipmap-anydpi-v26/ic_launcher.xml`、`ic_launcher_round.xml`；`values/ic_launcher_background.xml`（`#070D12`）
- **验证**：
  - release APK：`application-icon-480/640 = res/BW.xml`（自适应图标，资源名经收缩混淆）；`aapt2 dump xmltree` 确认 `<adaptive-icon>` 含 background + foreground；APK 内 `assets/flutter_assets/assets/icon/app_icon.png` 为 645,054 B（与 `assets/icon/app_icon.png` 一致，新 GO 图标）。
  - 模拟器应用抽屉实拍：`design/qa_logs/launcher_icon.png` —— 新 GO 图标正常渲染，应用名 **MG Go**。
- 备注：Manifest 未设置 `android:roundIcon`，`ic_launcher_round.*` 目前仅作备用（不影响自适应图标显示）。

## 3. 环境与工具链

| 项 | 值 |
|---|---|
| 主机 | Apple M2（arm64），8 核 / 16 GB，macOS 27.2.1（26B131） |
| Flutter / Dart | **3.50.4 stable**（arm64）/ Dart 3.14.4（DevTools 2.61.0） |
| JDK | Temurin 17.0.21.1+2，`JAVA_HOME=~/.toolchains/jdk17/Contents/Home` |
| Android SDK | `~/Library/Android/sdk`；platform-tools 37.0.3、build-tools 36.0.0、platforms android-36/35/34、emulator 37.3.10.0、system-images;android-36;default;arm64-v8a、NDK 28.2.13676358（上一轮手动安装，sha1 校验）、CMake 3.22.1 |
| Gradle / AGP / Kotlin | Gradle 9.5.0 / AGP 9.3.1 / Kotlin 2.4.20 |
| AVD / 设备 | `mg07_api36`（**历史设备配置名沿用**，仅模拟器本机名称，不代表 App 品牌）；Pixel 6 轮廓 1080×2400 @420dpi，4096 MB / 4 vCPU，Android 16（API 36）arm64 default 镜像；headless（`-no-window -gpu swiftshader_indirect`），HVF 加速，开机约 28s |
| 模拟器状态 | `emulator-5554` 在线；旧包 `com.mg07.assistant` 已卸载；git 工作区根 `mg_go/` |

- 工具链/网络排障（x64 Flutter、JDK 路径、google_apis 镜像损坏、NDK `forceNdkDownload` 与 sdkmanager 大包失败、手工安装 NDK）与上一轮相同，完整记录见附录 A §1.4 与 `docs/VERIFICATION.md`；本轮工具链未再安装任何新组件。
- 环境快照：`design/qa_logs/env_info.txt`（本轮新生成）。
- 脚本变量已随改名更新：`tool/env.sh` 中 `MG07_*` → `MG_GO_*`；`tool/capture_screens.py` 的 `PKG/ACTIVITY` 改为 `com.mggo.assistant`；脚本内品牌文案改为 MG Go。AVD 名 `mg07_api36` 有意保留（与 README 一致）。

## 4. 构建与 APK 校验

### 4.1 命令与结果

```bash
cd /Users/yanjunjie/codespace/awesome-project/mg_go
source tool/env.sh
flutter pub get                          # 改名后重新解析依赖：Got dependencies!
tool/qa_pipeline.sh analyze              # = flutter analyze --no-pub --no-fatal-infos
flutter test --no-pub --reporter compact # 236 passed
tool/qa_pipeline.sh debug                # = flutter build apk --debug --no-pub
tool/qa_pipeline.sh release              # = flutter build apk --release --no-pub
```

| 产物 | 路径 | 大小 | MD5 | SHA-256 | 构建耗时 |
|---|---|---|---|---|---|
| debug APK | `build/app/outputs/flutter-apk/app-debug.apk` → `dist/app-debug.apk` | **162,633,757 B**（155.1 MiB / 162.6 MB） | `d5b9361b3e97da2b29a45b7fba2a3d77` | `6fbe0064e8553bc1fcfad661226ffb84b2b9cd512b0d0f551e8eee6fe84bad36` | **23.6s** |
| release APK | `build/app/outputs/flutter-apk/app-release.apk` → `dist/app-release.apk` | **55,739,174 B**（53.16 MiB / 55.74 MB） | `3b3a5adc36d1748197e42a9191b14831` | `95b75d414cdec3b9041ca298af87ca200db8127a9f4a50df629f947c7ba136c7` | **36.9s** |

- `dist/` 仅包含上述两个 APK（旧版 APK 已被覆盖）；日志：`design/qa_logs/build_debug.log`、`build_release.log`。
- 本轮为增量构建（Gradle/依赖缓存与 NDK 已就绪），故明显快于上一轮首次 323s；release 启用 R8、资源收缩与图标 tree-shake（`MaterialIcons-Regular.otf` 1,645,184 → 17,832 B，-98.9%）。
- 构建环境前置：`android/app/build.gradle.kts` 保留 `ndkVersion = flutter.ndkVersion`（= 28.2.13676358，NDK 已就绪，本轮未再触发 sdkmanager）。

### 4.2 APK 元数据（`aapt2 dump badging` + `apksigner`）

| 项 | release（`dist/app-release.apk`） | debug（`dist/app-debug.apk`） |
|---|---|---|
| package | **`com.mggo.assistant`** | `com.mggo.assistant` |
| versionCode / versionName | **2 / 1.0.1** | 2 / 1.0.1 |
| application-label | **`MG Go`** | `MG Go` |
| minSdk / targetSdk / compileSdk | 26 / 36 / 36 | 26 / 36 / 36 |
| 权限 | `android.permission.INTERNET`；`com.mggo.assistant.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`（AndroidX 自用权限） | 同 release |
| launchable-activity | `com.mggo.assistant.MainActivity` | 同 release |
| native-code（ABI） | `arm64-v8a`、`armeabi-v7a`、`x86_64` | 同 release |
| 图标 | `res/BW.xml`（adaptive icon，含 background + foreground） | — |
| 签名 | **v2 方案通过**（v1 false / v3 false / v4 false），1 个签名者，证书 `C=US, O=Android, CN=Android Debug` | Android Debug 证书 |

- 说明：release 仍使用模板默认的 **Android Debug 证书**（仅适合本地侧载/验收；正式分发前须替换自有 release keystore，与 README 声明一致）。
- 包内资产：`assets/flutter_assets/assets/icon/app_icon.png` 645,054 B（新 GO 图标）；`lib/{arm64-v8a,armeabi-v7a,x86_64}/libapp.so` 等为 AOT 产物。
- 旧包 `com.mg07.assistant` 无残留安装；新包 `dumpsys package com.mggo.assistant` 显示 versionName=1.0.1 / versionCode=2（`design/qa_logs/release_install_info.txt`）。

## 5. 静态分析与自动化测试

### 5.1 `flutter analyze`

- 命令：`flutter analyze --no-pub --no-fatal-infos` → **0 error / 0 warning / 20 info**，`rc=0`（`design/qa_logs/analyze.log`）。
- 20 条 info 全部为 `deprecated_member_use`（Flutter 3.50 将 `package:flutter/material.dart`、`GlobalMaterialLocalizations`、`GlobalCupertinoLocalizations` 标记为 deprecated，建议 `material_ui`/`cupertino_ui`）；分布在 `lib/` 16 个文件 + `test/ui/{energy,shell}_test.dart`。
- 注意：不带 `--no-fatal-infos` 时 `flutter analyze` 因 info 返回 exit 1（非 error）；验收口径「0 error、warning 0」满足。
- `test/` 下无临时探针、无 goldens/failures 残留。

### 5.2 `flutter test`

- 命令：`flutter test --no-pub --reporter compact` → **`+236: All tests passed!`**，exit 0（日志 `design/qa_logs/test.log`）。
- 分组（与 `docs/VERIFICATION.md` §2 一致）：

| 范围 | 通过数 | 覆盖要点 |
|---|---|---|
| `test/mg` | 61 | 签名固定向量、登录/令牌交换、车辆回退、车况、六个能耗接口、401 刷新一次、错误映射（fake HTTP） |
| `test/normalize` | 94 | 字符串数值、单位、乱序 `dayInfo`、空态、混动分支、车况多形态、示例数据自洽/确定性；**新增 `real_field_mapping_test.dart` 7 例真实字段映射** |
| `test/storage` | 55 | SQLite 内存/文件库、raw 幂等 UPSERT、快照往返、清空、设置往返、损坏自愈、旧 SQLite 兼容 |
| `test/ui` | 26 | Shell 11 + Energy/Records 15：五 Tab、欢迎/登录默认关闭、隐私脱敏、备份导入导出、清空二次确认、能耗五子页、记录/JSON 详情 |
| **合计** | **236** | 相比旧版 229 新增 7 个真实字段映射测试 |

## 6. 真实账号只读链路验证（事实更新）

> 依据：`docs/VERIFICATION.md` §3.1/§3.2、`docs/WEB_VERIFY.md`、`docs/LOGIN_FIX.md` 与 lead 的本轮说明。

### 6.1 用户本人账号经本机 `web-verify` 实测成功（2026-12-30）

在仅监听 `127.0.0.1:8791` 的本机网页验证台（`web-verify/`，Node.js、零 npm 依赖、只读）中，由用户本人使用自己的账号手动登录，并通过同一 Node 内存会话逐步调用只读接口（无重试、无写操作）：

| 步骤 | 结果 |
|---|---|
| `POST /app-mp/user/1.0/loginV2` | **HTTP 200，登录成功**；默认登录体 `{ mobile, password, brandCode:"2", appType:"MG", deviceId, platformType:"android", appVersion:"2.3.1", nonce }` 与风控头被接受 |
| `POST /app-mp/user/1.1/getOutSideServiceToken` | **HTTP 200**，取得 `swapToken`、`saicUserId`、`zoneAccessToken`、`zoneUserId` 等 |
| 旧版 `findBoundVehicleList` | 返回 `14102`（登录已失效）→ 按设计回退 Zone |
| `POST /car/api/app/currentVehicle` | **HTTP 200**，返回 1 辆授权 MG07（VIN 仅保留在内存；文档不记录） |
| `POST /biz/cvl/digitalMapping/queryMappingData` | **HTTP 200，`code=200`** |
| 能耗 config / accumulate / summary / trend / driving / charging | **六个接口全部 HTTP 200，`code=200`** |

- 关键结论：**账号字段确认为 `mobile`**（`mobilePhone` 旧默认被上游报 `14034 手机号为空`；改 `mobile` 后进入账号校验并成功登录）；App 的 `defaultLoginPayload` 已同步为 `mobile`；MG_APP + raw token、Banma/Zone 签名、旧版失败后 Zone 回退在真实账号下均按预期工作。
- 安全边界：会话/token 仅保存在 `web-verify` 的 Node 进程内存，重启已清空；真实 VIN、手机号、token、原始响应未写入仓库、文档或日志；仓库内示例仍为假 VIN（`LSJDEM07A0A000001/2`）。真实登录仍默认关闭、单次尝试。

### 6.2 真实响应带来的字段映射更新（已落地 + 回归测试）

- **车况**：`bmsPackSOCDsp`（电量）、`vehElecRng`（续航）、`vehOdo`（总里程）、`flTirePrs/frTirePrs/rlTirePrs/rrTirePrs`（kPa→bar）、`acAmbtTem/acInCarTem`（车外/车内温度）、`flDoorOpenSts/...` 与 `flWndOpenSts/...`（全关判定）、`IsOnLine`、`bmsChrgSts`（0=未充电；1/3/10/12/13=充电中）、`chrgngRmnngTime`、`UpdateTime`；语义未知字段（如 `vehLckSts` 锁车状态码、后备箱）不猜测，保持 `null` → 界面显示「接口未提供」。
- **能耗**：summary 仅 `sumMileage/ecPer100kmAvg`；总耗电 `sumElc`、充电量 `chargeMonth` 由 trend 汇总补齐；趋势 `dayInfo` 仅逐日电耗（不虚构逐日电量）；分项用 `sumElcDriving`（行驶）与 `elcPark`（驻车）；驾驶行为 `sharpTurnsCnt`、最高车速取 `dayInfo[].speedMax`；充电次数由 `fastChargeCnt + slowChargeCnt` 推导、充电天数/时长来自 `dayInfo[].chargeDuring`。
- 对应新增 `test/normalize/real_field_mapping_test.dart` 7 例 → 全量 **236 passed**。

### 6.3 验证边界（重要）

- **已验证**：用户本人账号经本机 `web-verify` 的协议级真实只读链路（登录 → 令牌交换 → Zone 车辆 → 车况 → 六个能耗接口），以及据真实响应修正的字段映射与回归测试。
- **仍未验证**：**App 内真实账号的 UI 端到端** —— web-verify 已证明协议与字段可通，App 使用相同登录体与解析器，但本轮未在 App 界面用真实账号重新登录走完 8 步同步（改包名后需重新安装；且真实登录会挤掉手机官方 App）；此外仅 1 辆 MG07、其它车型/年款、Android 真机、Keystore 持久化仍未验证。**请在真机/模拟器安装新 APK 后用受控账号复测一次。**

## 7. 模拟器运行与截图（MG Go 新品牌，重抓 17 张）

### 7.1 运行与冒烟

| 场景 | 结果 |
|---|---|
| 卸载旧包 | `adb uninstall com.mg07.assistant` → Success；`pm list packages` 无旧包 |
| debug APK | `adb install -r -t dist/app-debug.apk` → Success；`am start -W` 冷启动 TotalTime 1895ms（采集流程第 1 次） |
| release APK 冒烟（22:07） | 安装 Success；`am start -W` → Status ok，**TotalTime 406ms**；欢迎页（MG GO / MG Go / v1.0.1）→ 点击「用示例数据预览」→ 总览；UI dump 核对示例徽标、MG07 示例车、电量 78% / 续航 486 km / 累计 12,486 km / 平均电耗 14.2、五 Tab 均正常。截图：`design/qa_logs/release_smoke_01_welcome.png`、`release_smoke_02_dashboard.png`；记录：`release_smoke.txt` |
| release logcat | 仅 1 条 Impeller OpenGLES 初始化；`FATAL|Exception|RenderFlex|overflow` 命中 **0**（`release_smoke_logcat.txt`） |
| 应用抽屉 | `design/qa_logs/launcher_icon.png`：新「GO」图标 + 标签 **MG Go**（系统 UI 中文：搜索应用、设置等） |
| 采集 logcat | 整轮 17 张采集期间（`capture_logcat.txt`）：`FATAL|Exception|RenderFlex|overflow` 命中 **0**（仅 Impeller 初始化与 debug VM service 日志） |

### 7.2 截图采集方式与结果

- 方式：`tool/capture_screens.py --apk dist/app-debug.apk`（`tool/capture_screens.sh` 包装）——`adb install` + `pm clear` 冷启动 → uiautomator 语义定位点击 → `adb exec-out screencap -p` 截图；输出 `design/screenshots/`、日志 `tool/logs/capture_run.log`。
- 结果：**17 张 / 0 failures / exit=0**（`design/qa_logs/capture_run.log`，22:04:20–22:07:00）；`design/screenshots/md5.txt` 为新 MD5 清单。
- 校验：`python3 tool/verify_screenshots.py` → **PASS**：17 张、17 个唯一 MD5、关键页 14/14 齐全；全部 1080×2400、非空/非纯色/颜色数与亮度合理（`design/qa_logs/screenshots_verify.txt`）。
- 品牌核对（逐张目检 + 关键页 uiautomator 文本）：欢迎页显示 `MG GO` / `MG Go` / `v1.0.1` / GO 徽标；展开登录页页脚 `MG Go · 版本 1.0.1 · 本地优先`、免责声明「MG Go 与上汽 MG / 斑马智行无关联或背书」；设置页头像为 GO 徽标；**全部页面无「MG07 助手」旧品牌**。截图中出现的 `MG07 620 长续航版` / `MG07 540 标准版` 是**示例车型名称**（示例数据，允许保留），不是 App 品牌。
- 说明：`17-privacy-on-dashboard.png` 为隐私模式开启的总览页：车牌 `沪A******`、VIN `LSJ******0001` 脱敏、顶栏眼睛图标切换为关闭态；截图 15/16/17 为 2026 年 11 月数据（因第 10 步切换了月份且跨页保持，属预期）；顶部状态栏与底部灰色三键导航栏为 Android 模拟器系统 UI，不属于 App。

| # | 文件 | 字节数 | MD5 前 12 位 | 内容核对 |
|---|---|---|---|---|
| 1 | `01-welcome.png` | 396,639 | `488882a3abcf` | 欢迎页（深色）：MG GO 品牌、GO 徽标、三点特性、用示例数据预览、真实账号登录默认关闭、v1.0.1 |
| 2 | `02-welcome-login.png` | 384,063 | `8f195758f2fd` | 展开真实账号登录：风险提示、本次允许真实登录开关默认关闭、登录按钮禁用；页脚 MG Go · 版本 1.0.1 |
| 3 | `03-dashboard.png` | 326,239 | `53d114f88cc9` | 总览（示例数据）：示例徽标、MG07 620 长续航版示例车、电量 78% / 续航 486 km、核心指标、五 Tab |
| 4 | `04-status.png` | 272,979 | `892c396e3479` | 车况：四轮胎压车形图（2.4/2.5/2.4/2.4 bar）、座舱温度、门锁/车窗/后备箱/在线/充电/空调、数据来源 |
| 5 | `05-energy-overview.png` | 246,873 | `649c640ed243` | 能耗 · 总览：月份选择器（2026 年 12 月）、本月概览 6 指标、累计数据 |
| 6 | `06-energy-trend.png` | 230,180 | `ce5315491149` | 能耗 · 趋势：每日能耗折线图（能耗/电耗、折线/柱状切换）、最近 7 天明细 |
| 7 | `07-energy-distribution.png` | 249,333 | `95a2af932609` | 能耗 · 分布：分项能耗环形图（驱动 82% / 空调 12% / 其他 6%）、按日汇总估算口径说明 |
| 8 | `08-energy-driving.png` | 249,293 | `d562991af65d` | 能耗 · 驾驶行为：里程与车速、AI 辅助驾驶占比、驾驶事件 |
| 9 | `09-energy-charging.png` | 254,273 | `6226712549e0` | 能耗 · 充电行为：充电概览（次数/电量/时长/快慢充）、聚合口径说明 |
| 10 | `10-energy-prev-month.png` | 247,226 | `b5b84bce33dc` | 能耗 · 上一个月：2026 年 11 月数据（1,126 km / 159.1 kWh / 6 次充电），月份切换生效 |
| 11 | `11-records.png` | 255,305 | `4cb6fa5d56c0` | 记录：8 步同步进度全部完成（8/8）、原始记录列表（脱敏 VIN）、查看 JSON 入口 |
| 12 | `12-record-detail.png` | 253,362 | `56b1f2987419` | 记录 · 原始 JSON 详情弹层：凭据字段始终隐藏提示、复制 JSON、关闭按钮 |
| 13 | `13-settings.png` | 327,968 | `395213fe7b67` | 设置（深色）：示例账号（GO 徽标）、数据来源、外观分段（深色选中）、隐私入口 |
| 14 | `14-settings-light.png` | 330,355 | `b1f33beb7503` | 设置（浅色）：浅色分段选中、说明「当前固定为浅色台账外观」、整页浅色主题 |
| 15 | `15-dashboard-light.png` | 333,663 | `5c132f6ca639` | 总览 · 浅色主题；月份保持 2026 年 11 月（预期） |
| 16 | `16-energy-light.png` | 257,132 | `a993da660ac4` | 能耗 · 总览 · 浅色主题（2026 年 11 月） |
| 17 | `17-privacy-on-dashboard.png` | 332,848 | `8ee312234649` | 总览 · 隐私模式开启：车牌 `沪A******`、VIN `LSJ******0001` 脱敏 |

> 完整 MD5 见 `design/screenshots/md5.txt`。本轮 17 张截图 MD5 全部与旧版不同（新品牌/新图标/新版本），无重复、无旧版残留。

### 7.3 非截图覆盖的功能（由 widget 测试覆盖）

- 备份导出/导入（含非法 JSON 报错、合并去重、旧备份格式兼容）、清空本地数据二次确认、结束示例预览/退出登录、车辆切换弹层、离线缓存入口、隐私模式下的原始 JSON 脱敏等：由 `test/ui/shell_test.dart`、`test/ui/energy_test.dart` 覆盖（26 passed）；本轮未在模拟器实拍这些弹层。
- 真实账号登录 UI 流程：未实机操作（无真实账号在手）；默认关闭、单次授权、失败清授权由 widget 测试与截图 02 佐证。

## 8. 验收对照（MG Go 1.0.1+2）

| 验收项 | 状态 | 证据 |
|---|---|---|
| 改名：显示名 MG Go、applicationId `com.mggo.assistant`、Dart 包 `mg_go`、版本 1.0.1+2 | ✅ | §1、§4 aapt2 / `dumpsys package` |
| 新图标：无 07、无官方 MG 商标、GO 能量字标 | ✅ | §2；SVG `grep 07`=0；抽屉实拍 |
| `flutter pub get` 重新解析 | ✅ | 本轮执行 `Got dependencies!` |
| `flutter analyze` 0 error / warning 0 | ✅ 0/0/20 info | §5.1 |
| `flutter test` 全绿 | ✅ 236 passed / 0 failed | §5.2 |
| debug / release APK 构建成功并复制到 `dist/` | ✅ | §4.1；`dist/` 仅两 APK |
| APK 校验：新包名、label MG Go、1.0.1 (2)、权限 | ✅ | §4.2 |
| 模拟器旧包卸载、新包 debug/release 安装运行 | ✅ | §7.1 |
| 17 张关键截图重抓 + 新品牌 + md5 唯一 | ✅ | §7.2；PASS |
| 隐私模式 / 浅色主题 / 月份切换 | ✅ | 截图 10、13–17；widget 测试 |
| 真实登录默认关闭、单次尝试、不保存密码 | ✅（实拍 + 测试） | 截图 02；`shell_test`；`docs/LOGIN_FIX.md` |
| 真实只读链路（协议级） | ✅ 用户本人账号经本机 web-verify 实测成功 | §6.1 |
| App 内真实账号 UI E2E | ⏳ 待真机复测 | §6.3 |
| 只读边界、无控车写接口、无逐次行程/GPS/账单占位 | ✅（对照协议测试与 UI/文档；build-qa 未逐行审计 `lib/`） | `docs/PROTOCOL.md`、`docs/VERIFICATION.md` §5；截图 07/09 聚合口径 |
| 旧备份兼容、旧包不互通 | ✅（旧备份兼容由测试/文档覆盖；旧包已卸载） | README「改名与包名」、`test/ui`；本机 `adb uninstall` |

## 9. 已知问题、限制与未验证项

1. **App 内真实账号 E2E 待复测**：用户本人账号已通过本机 `web-verify` 实测 loginV2 / 令牌交换 / Zone 车辆 / `queryMappingData` / 六个能耗接口全部 200（能耗 `code=200`），账号字段 `mobile` 已确认、字段映射已更新并新增 7 例回归；但 **App 界面内**用真实账号重新登录并走完 8 步同步尚未执行（需在真机/模拟器安装新 APK 后用受控账号复测一次；真实登录会挤掉手机端）。
2. **未在真机测试**：仅 Android 16（API 36）arm64 AOSP default 镜像、headless + `swiftshader_indirect` 软件渲染模拟器；未验证 Android 26–35、厂商 ROM、其它 ABI、真实 GPU、不同分辨率/字体缩放。
3. **release 签名**：使用 Android Debug 证书（v2），仅供本地侧载/验收；上架/分发前须替换自有 release keystore。
4. **示例车型仍为 MG07**（`MG07 620 长续航版` / `MG07 540 标准版`）：属允许保留的示例数据；App 品牌（欢迎/页脚/设置/关于/图标）已全部为 MG Go。旧标识 `MG07 助手` 不再出现在界面。
5. **截图 15/16/17 为 2026 年 11 月数据**：第 10 步切换「上一个月」后月份跨页保持（20 步隐私截图同样 11 月），属预期；12 月数据见 03–09。
6. **灰色三键导航栏与顶部状态栏**：Android 模拟器系统 UI（AOSP），不属 App 界面；系统 UI 语言本轮为中文。
7. **Flutter 3.50 弃用提示**：20 条 `deprecated_member_use` info；默认 `flutter analyze` 因 info 以 exit 1 结束，本报告用 `--no-fatal-infos` 验证 0 error / 0 warning；是否迁移 `material_ui` 由代码 owner 决定。
8. **`docs/WEB_VERIFY.md` §5 仍有旧表述（非 build-qa 作用域，已告知 lead）**：其中「本次没有做真实账号端到端」与 `docs/VERIFICATION.md` §3.1 的本轮实测记录不一致（以 VERIFICATION §3.1 与本报告 §6 为准）。`README.md` 已由 lead 更新为 1.0.1 (2)，并列出与本报告一致的新 APK 大小/SHA-256；`docs/VERIFICATION.md` §4 亦已同步新构建数字（2026-12-30 22:05 更新）。
9. **AVD 名 `mg07_api36`**：历史设备配置名称沿用（README 与脚本一致），仅为模拟器本机配置名；不影响 App 品牌、包名与产物。
10. **roundIcon**：`ic_launcher_round.*` 已生成但 Manifest 未设置 `android:roundIcon`（当前自适应图标在应用抽屉显示正常，不受影响）。
11. **未实拍项**：备份导出/导入、清空数据、退出登录、车辆切换等由 26 个 UI 单测覆盖，未纳入 17 张截图；旧备份 JSON 导入兼容由测试覆盖，未在真机用旧备份文件实测。
12. **其它**：未做真机性能/内存/功耗、弱网/断网 UI 走查、TalkBack 全量无障碍审计、逐行安全审计、抓包级「示例模式零网络请求」验证；release 为通用 APK（未拆 ABI / 未打 AAB）；uiautomator 快速连续 dump 偶发 helper 崩溃（本轮 capture/release logcat 未出现）；真实只读核对仅 1 辆 MG07，其它车型/混动字段待验证；web-verify 仅监听 127.0.0.1、会话仅在内存且重启已清空。
13. **旧版资料**：旧包 `com.mg07.assistant` 已卸载且与新版不互通；旧版 QA 日志/冒烟截图（含旧 07 图标）归档在 `design/qa_logs/legacy_mg07_1.0.0/`，仅供历史追溯；旧版 17 张截图已被新版覆盖；`design/icon/` 与 `assets/icon/` 已无任何 07 图标文件。

## 10. 交付物清单与改动声明

| 类别 | 路径 |
|---|---|
| APK | `dist/app-debug.apk`、`dist/app-release.apk`（仅这两个） |
| 截图 | `design/screenshots/01…17-*.png`（17 张，1080×2400，新品牌）、`design/screenshots/md5.txt` |
| 新图标 | `assets/icon/app_icon.png`、`assets/icon/app_icon_foreground.png`、`design/icon/*`、`android/app/src/main/res/mipmap-*/…`、`values/ic_launcher_background.xml` |
| QA 报告 | `docs/QA_REPORT.md`（本文件；附录 A 为旧版历史） |
| QA 证据（新版） | `design/qa_logs/`：`analyze.log`、`test.log`（236 passed）、`build_debug.log`、`build_release.log`、`capture_run.log`、`screenshots_manifest.txt`、`screenshots_verify.txt`、`capture_logcat.txt`、`release_smoke.txt`、`release_smoke_01_welcome.png`、`release_smoke_02_dashboard.png`、`release_smoke_logcat.txt`、`launcher_icon.png`、`release_install_info.txt`、`emulator.log`、`emulator_start.log`、`env_info.txt`、`last_ui_dump.xml` |
| QA 证据（旧版归档） | `design/qa_logs/legacy_mg07_1.0.0/`（18 个旧版文件，已废弃） |
| 脚本 | `tool/env.sh`、`run_emulator.sh`、`qa_pipeline.sh`、`capture_screens.sh/.py`、`ui_auto.py`、`verify_screenshots.py`、`generate_icon.py`、`install_android_sdk.sh`（已更新为 MG Go / `com.mggo.assistant` / `MG_GO_*` 变量） |
| 原始日志 | `tool/logs/`（gitignore；关键内容已归档到 `design/qa_logs/`） |

**本轮改动声明**：写入/覆盖 `tool/**`（脚本品牌与包名更新、图标生成器重写）、`assets/icon/**`、`design/icon/**`、`design/screenshots/**`、`design/qa_logs/**`、`dist/**`、`docs/QA_REPORT.md`、Android 图标资源（`res/mipmap-*/ic_launcher*`、`mipmap-anydpi-v26/*`、`values/ic_launcher_background.xml`）。**未改动** `lib/**`、`test/**`、`pubspec.yaml`、`analysis_options.yaml`、`README.md`、其他 `docs/*.md`、`android/app/build.gradle.kts`（上一轮已恢复的 `ndkVersion = flutter.ndkVersion` 保留）、`AndroidManifest.xml`、`web-verify/**`。

## 11. 复现命令速查

```bash
cd /Users/yanjunjie/codespace/awesome-project/mg_go
source tool/env.sh
adb -s emulator-5554 uninstall com.mg07.assistant   # 如仍装着旧包（一次性）
flutter pub get
flutter analyze --no-pub --no-fatal-infos            # 0 error / 0 warning / 20 info
flutter test --no-pub                               # 236 passed
tool/qa_pipeline.sh debug release                   # 构建 + 复制到 dist/（日志 tool/logs/）
python3 tool/generate_icon.py --android-res         # 重新生成 GO 图标与 Android 资源
tool/run_emulator.sh status                         # 模拟器状态（必要时 start）
tool/capture_screens.sh --apk dist/app-debug.apk    # 重抓 17 张截图
python3 tool/verify_screenshots.py                  # 尺寸/非空/MD5 唯一/关键页齐全
```

## 12. 附：新版关键日志摘录

- `design/qa_logs/test.log`：`+236: All tests passed!`
- `design/qa_logs/analyze.log`：`20 issues found.`（errors=0、warnings=0、infos=20，全部 `deprecated_member_use`）
- `design/qa_logs/build_debug.log`：`Running Gradle task 'assembleDebug'... 23.6s` → `✓ Built build/app/outputs/flutter-apk/app-debug.apk`
- `design/qa_logs/build_release.log`：`Running Gradle task 'assembleRelease'... 36.9s` → `✓ Built build/app/outputs/flutter-apk/app-release.apk (55.7MB)`
- `design/qa_logs/capture_run.log`：`done: 17 screenshots, 0 failures` / `exit=0`
- `design/qa_logs/screenshots_verify.txt`：`MD5 唯一性：17 张截图、17 个唯一 MD5，无重复 ✓` / `关键截图齐全（14/14）` / `RESULT: PASS`
- `design/qa_logs/release_smoke.txt`：`Status: ok`、`TotalTime: 406`、欢迎 → 示例总览成功；logcat 无 FATAL/Exception/RenderFlex/overflow
- `design/qa_logs/env_info.txt`：APK size/md5/sha256、aapt2 badging、设备信息

---

## 附录 A：旧版 MG07 助手（1.0.0+1）QA 历史归档（已废弃）

> **已废弃**：以下为改名前的「MG07 助手 1.0.0+1」（`com.mg07.assistant`、`mg07_assistant/`）QA 报告原文，仅作历史追溯，**不再对应当前交付物**。
> 路径对应关系：文中 `design/qa_logs/<file>` 现归档于 `design/qa_logs/legacy_mg07_1.0.0/<file>`；文中 17 张旧截图已被新版 MG Go 截图覆盖；旧包 `com.mg07.assistant` 已从模拟器卸载；旧版 APK 已被 `dist/` 中新版覆盖。旧版真实账号状态为「未复测」，该结论已被新版 §6（用户本人账号经本机 web-verify 实测成功）取代。

#### QA 报告 · MG Go（构建、测试、模拟器运行与截图）

> 角色：build-qa（构建与质量） · 日期：2026-12-30（CST） · 版本：1.0.0+1（versionCode 1）
> **2026-12-30 21:18 登录修复版说明**：真机/本地诊断发现 `loginV2` 账号字段应为 `mobile`（旧默认 `mobilePhone` 会得到 `14034 手机号为空`），已修复客户端并重建两个 APK：debug `187,233,760 bytes`（SHA-256 `065eeb6e…`、MD5 `e7006231…`，增量构建 8.4s）、release `55,626,922 bytes`（SHA-256 `2662de00…`、MD5 `fd1b8532…`，增量构建 23.1s）。`flutter test` 仍为 229 passed；`flutter analyze` 仍为 0 error / 0 warning / 20 info。下方 §1–§10 的大小、哈希、构建耗时和日志归档是 20:52 首次 QA 版（对应旧 APK，已不在 dist）；除登录账号字段外无其它变更，示例模式、截图与走查结论不变。最新哈希以本注与 `dist/` 实际文件为准。

> 范围：本机工具链、`flutter analyze` / `flutter test`、debug / release APK 构建与校验、Android 模拟器安装运行、17 张真实运行截图、应用图标与构建脚本。
> 约束：build-qa **未修改任何业务源码**（`lib/**`、`test/**`、`pubspec.yaml`、controller 等）；仅写入 `tool/**`、`assets/icon/**`、`design/**`、`docs/QA_REPORT.md`，并在 lead 授权下写入 Android 图标资源与 `android/app/build.gradle.kts` 中 `ndkVersion = flutter.ndkVersion` 一行（详见 §3.4、§8）。

##### 0. 结论摘要

| 验证项 | 结果 | 证据 |
|---|---|---|
| `flutter analyze` | **0 error / 0 warning / 20 info**（info 全部为 Flutter 3.50 `material.dart` 弃用提示） | `design/qa_logs/analyze.log` |
| `flutter test` | **229 passed / 0 failed**（exit 0，约 11s） | `design/qa_logs/test.log` |
| debug APK | **构建成功**；155.1 MiB（162,605,893 bytes）；耗时 323.3s（含首次自动补装 SDK 组件） | `dist/app-debug.apk`、`design/qa_logs/build_debug.log` |
| release APK | **构建成功**；53.05 MiB（55,626,922 bytes）；耗时 77.0s；v2 签名（Android Debug 证书） | `dist/app-release.apk`、`design/qa_logs/build_release.log` |
| APK 元数据 | 包名 `com.mggo.assistant`、标签 `MG Go`、minSdk 26 / targetSdk 36 / compileSdk 36；仅 `INTERNET` + 应用自用动态接收器权限 | `aapt2 dump badging`（§3.3） |
| 模拟器运行 | AVD `mg07_api36`（Android 16 / API 36，arm64，headless，HVF 加速）开机 28s；debug 与 release APK 均安装、冷启动、进入示例模式成功 | `design/qa_logs/emulator*.log`、`release_smoke*.{png,txt}` |
| 截图 | **17 张 1080×2400 PNG，17 个唯一 MD5，0 失败**；关键页 14/14 齐全，非空/非纯色校验通过 | `design/screenshots/`、`design/qa_logs/capture_run.log` |
| 应用图标 | 自研「能量环 0 + 暖橙闪电 7」；1024 主图 / 透明前景 / Android 各密度 legacy + adaptive icon；模拟器应用抽屉实拍确认渲染正常 | `assets/icon/`、`design/icon/icon_preview.png`、`design/qa_logs/launcher_icon.png` |
| 真实账号 E2E | **未执行**（本机无真实 MG Live 账号；避免挤掉手机端登录）；协议链路由 fake HTTP 单测覆盖，真车未复测 | `docs/PROTOCOL.md`、`docs/VERIFICATION.md` |
| 真机 | **未测试**（仅 Android 模拟器）；其他 Android 版本/厂商 ROM 未验证 | 见 §10 |

> 一句话：**应用可构建、可安装、可运行、可走查，自动化测试全绿；未验证项集中在真实账号链路与真机。**

##### 1. 环境与工具链

###### 1.1 主机与工具版本

| 项 | 值 |
|---|---|
| 主机 | Apple M2（arm64），8 核 / 16 GB，macOS 27.2.1（26B131） |
| Flutter | **3.50.4 stable**（framework `fd84ba6db8`，engine `6aa67838…` / `9cd60c2018`；flutter-io.cn 镜像，arm64） |
| Dart | 3.14.4（DevTools 2.61.0） |
| JDK | Temurin **17.0.21.1+2**，`JAVA_HOME=/Users/yanjunjie/.toolchains/jdk17/Contents/Home` |
| Android SDK | `ANDROID_HOME=/Users/yanjunjie/Library/Android/sdk` |
| Gradle / AGP / Kotlin | Gradle **9.5.0**（wrapper 缓存完整）/ AGP **9.3.1** / Kotlin **2.4.20** |
| 模拟器 | Android emulator **37.3.10.0**（build 16970787）；platform-tools **37.0.3**（adb 1.0.41） |
| AVD | `mg07_api36`：Pixel 6 轮廓，1080×2400 @420dpi，4096 MB RAM / 4 vCPU，Android 16（API 36），镜像 `system-images;android-36;default;arm64-v8a` |

###### 1.2 Android SDK 已安装组件

| 组件 | 版本 / 状态 | 说明 |
|---|---|---|
| `cmdline-tools` | sdkmanager 12.0 | lead 安装 |
| `platform-tools` | 37.0.3 | 正常 |
| `build-tools;36.0.0` | 36.0.0 | `aapt2`、`apksigner` 用于本报告校验 |
| `platforms;android-36` | rev 2 | 主 compileSdk |
| `platforms;android-34`、`platforms;android-35` | rev 3 / rev 2 | 首次构建时 AGP 因插件自动补装 |
| `emulator` | 37.3.10.0 | 可执行文件、HVF 加速正常 |
| `system-images;android-36;default;arm64-v8a` | rev 2，约 1.9 GB | 首次 google_apis 镜像下载损坏后改用 default 镜像成功 |
| `cmake;3.22.1` | 3.22.1 | 首次构建时 AGP 自动补装 |
| **NDK 28.2.13676358** | **手动安装**（官方 zip，sha1 校验通过） | 见 §1.4；Flutter 3.50 强制需要 NDK |

###### 1.3 模拟器配置与启动方式

- AVD 配置：`hw.cpu.arch=arm64`、`image.sysdir.1=system-images/android-36/default/arm64-v8a/`、`hw.ramSize=4096`、`hw.cpu.ncore=4`、`hw.lcd.width=1080`、`hw.lcd.height=2400`、`hw.lcd.density=420`。
- 启动命令（`tool/run_emulator.sh start` 封装）：

  ```bash
  emulator -avd mg07_api36 -port 5554 \
    -no-window -gpu swiftshader_indirect \
    -no-snapshot -no-audio -no-boot-anim -no-metrics \
    -camera-back none -camera-front none \
    -netdelay none -netspeed full -memory 4096 -cores 4
  ```

- 加速：`emulator -accel-check` → `accel: 0 / Hypervisor.Framework OS X Version 27.2`（HVF 可用）；headless 开机 **约 28 秒**（`design/qa_logs/emulator.log`：`Boot completed in 28120 ms`）。
- 运行时设置：屏幕常亮、关闭系统动画、解锁、`settings put system system_locales zh-CN`。`persist.sys.locale` 仍为空（系统界面英文），**App 通过 `MaterialApp(locale: zh_CN)` 强制中文**，截图中文渲染正常。
- 设备序列号：`emulator-5554`。

###### 1.4 工具链安装过程中的问题与处置（可复现记录）

1. **x64 Flutter 误装**：首次下载的 x64 包报 `Bad CPU type in executable`；lead 删除后改用 arm64 包（本报告所有结果均基于 arm64 Flutter）。
2. **JDK 路径**：Temurin 压缩包解压后 `java` 在 `~/.toolchains/jdk17/Contents/Home/bin/java`，而原脚本把 `JAVA_HOME` 指向 `jdk17` 根目录，导致 sdkmanager 报 `JAVA_HOME is set to an invalid directory`。已在 `tool/env.sh` 自动探测 `jdk17/Contents/Home`；lead 用正确 `JAVA_HOME` 重跑。
3. **Android 系统镜像两次下载损坏**：`system-images;android-36;google_apis;arm64-v8a`（1.87 GB）在 ~700 MB 中断，报 `Error on ZipFile unknown archive`；改用较小的 `default` 镜像（810 MB）后安装成功。
4. **NDK 强制下载与 sdkmanager 大包失败**：Flutter 3.50 的 `FlutterPluginUtils.forceNdkDownload()` 会强制项目具备 NDK（即使删除 `ndkVersion` 也会走 AGP 默认下载）；sdkmanager 下载 `ndk;28.2.13676358`（952 MB）在 852 MB 处报 `Failed to download package!`。**处置**：
   - 从腾讯镜像 `https://mirrors.cloud.tencent.com/AndroidSDK/android-ndk-r28c-darwin.zip` 用 `curl -L --retry 8 --retry-all-errors -C -` 下载（13.5 MB/s，约 1 分钟；dl.google.com 亦可达）；
   - 校验 `size=952,495,160`、`sha1=fc20a6bf15a30fb3428c9b60a7308793a362dc6d`（与 Google 仓库 `repository2-3.xml` 一致）；
   - 解压（去 `android-ndk-r28c/` 一层）到 `~/Library/Android/sdk/ndk/28.2.13676358`，确认 `source.properties`（`Pkg.Revision = 28.2.13676358`）与 clang 通用二进制（x86_64 + arm64）；
   - 按 lead 授权把 `ndkVersion = flutter.ndkVersion` 恢复到 `android/app/build.gradle.kts`。
   - Flutter 的 `_getInstalledNdkVersionsForGradle` 通过扫描 `$ANDROID_HOME/ndk/*/source.properties` 识别到该 NDK，构建时不再调用 sdkmanager。**注意**：手动安装的 NDK 不会出现在 `sdkmanager --list_installed` 中（无 package.xml），但构建正常。
5. **首次构建自动补装**：AGP 在首次成功构建时自动安装了 `platforms;android-34`、`platforms;android-35`、`cmake;3.22.1`（插件需要）；属于正常行为，仅首次构建耗时。
6. **构建脚本并发读**：我在后台 `qa_pipeline.sh release` 运行期间编辑该脚本，导致 bash 读到改写中的偏移、在结束时打印 `syntax error near unexpected token ';;'`；**产物无影响**（APK 已生成并复制到 dist）。当前 `bash -n tool/qa_pipeline.sh` 通过。

###### 1.5 环境变量与可复用脚本

- 环境探测：`source tool/env.sh`（自动定位 Flutter / JDK / Android SDK，导出 `ANDROID_HOME`、`JAVA_HOME`、`MG07_*` 变量并前置 PATH）。
- 模拟器管理：`tool/run_emulator.sh {start|stop|status|create|log|accel}`。
- 质量流水线：`tool/qa_pipeline.sh {pubget|analyze|test|debug|release|all}`（日志写入 `tool/logs/`、APK 复制到 `dist/`；`analyze` 使用 `--no-fatal-infos` 并单独统计 error/warning/info）。
- 截图：`tool/capture_screens.sh [--apk ...]`（→ `tool/capture_screens.py`），单步交互 `tool/ui_auto.py`。
- 截图校验：`tool/verify_screenshots.py`（尺寸/亮度/颜色数/MD5 唯一性/关键页齐全）。
- 图标生成：`tool/generate_icon.py [--android-res]`。
- 完整环境快照：`design/qa_logs/env_info.txt`。

##### 2. 构建

###### 2.1 命令与结果

```bash
source tool/env.sh
cd mg_go
flutter build apk --debug   --no-pub    # 成功；323.3s（首次含自动补装 SDK 组件）；日志 design/qa_logs/build_debug.log
flutter build apk --release --no-pub    # 成功；77.0s；日志 design/qa_logs/build_release.log
```

| 产物 | 路径 | 大小 | MD5 | 构建耗时（成功那次） |
|---|---|---|---|---|
| debug APK | `build/app/outputs/flutter-apk/app-debug.apk` → 副本 `dist/app-debug.apk` | 162,605,893 bytes（155.1 MiB / 162.6 MB） | `4fc9d4a899885ad25ce04c20f44f2fff` | 323.3s |
| release APK | `build/app/outputs/flutter-apk/app-release.apk` → 副本 `dist/app-release.apk` | 55,626,922 bytes（53.05 MiB / 55.63 MB） | `f586365551309a0be0050dc0b94ff25c` | 77.0s |

- `dist/` 仅包含上述两个 APK（已确认无其他文件）。
- SHA-256：debug `eaef5bdf2270d2e3bbf388eeeaa473f4ed5beb76a5625fbf1f2ef9b69a2c8c8f`；release `556b953c3bf89b2907760b61911c0ce582ccd938894645dc6c94ca8a4c9f577c`。
- 说明：323.3s 中包含了 AGP 自动补装 Android Platform 34/35 与 CMake 3.22.1 的下载/安装时间；第二次 release 构建 77s。更早两次 debug 尝试分别因 NDK 下载卡住（387s 被杀）与 NDK 下载失败（`sdkmanager` exit 1，Gradle `BUILD FAILED in 4m 57s`）而失败，根因与修复见 §1.4。
- release 构建启用 R8、资源收缩与图标 tree-shake（日志：`MaterialIcons-Regular.otf` 1,645,184 → 17,832 bytes，-98.9%）。

###### 2.2 签名与安装包内容

| 项 | 结果 |
|---|---|
| 签名方案 | APK Signature Scheme **v2: true**；v1: false；v3: false；v4: false；1 个签名者 |
| 证书 | `C=US, O=Android, CN=Android Debug`（模板默认使用 debug keystore） |
| 说明 | **release APK 使用 Android Debug 证书签名，仅适合本地侧载/验收**；正式分发前应换成自有 release keystore（修改 `android/app/build.gradle.kts` 的 signingConfig），不要上架/公开分发（与 README 的合规声明一致） |
| 包名 / 版本 | `com.mggo.assistant`，versionCode 1，versionName 1.0.0 |
| SDK | minSdk 26，targetSdk 36，compileSdk 36 |
| 应用标签 | `MG Go` |
| 启动 Activity | `com.mggo.assistant.MainActivity` |
| 权限（release） | `android.permission.INTERNET`、`com.mggo.assistant.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`（AndroidX 自用权限）；**无**存储/定位/相机/通讯录/后台服务等权限 |
| 原生 ABI | `arm64-v8a`、`armeabi-v7a`、`x86_64`（通用 APK，未按 ABI 拆分） |
| 图标 | `application-icon-480/640 = res/BW.xml`（自适应图标，资源名经 release 收缩混淆）；`aapt2 dump xmltree` 确认 `<adaptive-icon>` 含 background + foreground；`assets/flutter_assets/assets/icon/app_icon.png` 已打包 |
| debug 差异 | debug APK 含调试引擎与未收缩资源，体积 155 MiB；debug 冷启动约 1.8–2.4s，release 冷启动 447ms |

###### 2.3 直接复现

```bash
source tool/env.sh
cd mg_go
flutter pub get
flutter analyze --no-pub --no-fatal-infos
flutter test --no-pub
tool/qa_pipeline.sh debug release       # 或 flutter build apk --debug --no-pub / --release --no-pub
tool/run_emulator.sh start
tool/capture_screens.sh --apk dist/app-debug.apk
python3 tool/verify_screenshots.py
```

##### 3. 静态分析与自动化测试

###### 3.1 `flutter analyze`

- 命令：`flutter analyze --no-pub --no-fatal-infos`（保存于 `design/qa_logs/analyze.log`）
- 结果：**0 error / 0 warning / 20 info**，`rc=0`（`20 issues found`）。
- 20 条 info **全部**是 `deprecated_member_use`：Flutter 3.50 将 `package:flutter/material.dart`、`GlobalMaterialLocalizations`、`GlobalCupertinoLocalizations` 标记为 deprecated（建议改用 `material_ui` / `cupertino_ui`）；涉及 `lib/` 16 个文件 + `test/ui/{energy,shell}_test.dart`。
- 注意：**不带 `--no-fatal-infos` 时 `flutter analyze` 会因 info 返回 exit 1**（非 error）；验收口径「0 error」满足，warning 为 0。是否迁移到 `material_ui` 属于代码层决策（lead/各 owner），未在本次 QA 中改动。
- 期间已清零的历史问题：`test/normalize/_probe_test.dart`、`test/ui/_visual_probe_test.dart`、`test/ui/goldens/`、`test/ui/failures/` 等临时探针/产物已由对应 owner 在交付前删除（当前 `test/` 下无 `*_probe*`、无 goldens/failures 目录）；`test/mg/mg_client_login_test.dart` 的 3 个 unused_import warning 已修复。

###### 3.2 `flutter test`

- 命令：`flutter test --no-pub --reporter compact`（日志 `design/qa_logs/test.log`）
- 结果：**229 passed / 0 failed**（`00:11 +229: All tests passed!`，exit 0）。
- 分组（与 `docs/VERIFICATION.md` 一致）：

| 范围 | 通过数 | 覆盖要点 |
|---|---|---|
| `test/mg`（协议层） | 61 | 签名固定向量、登录/令牌交换、车辆/车况/六个能耗接口、401 刷新一次、错误映射；全部 fake HTTP，无真实网络 |
| `test/normalize`（归一化 + 示例数据） | 87 | 字符串数值、单位、乱序 `dayInfo`、空态、混动分支、车况多形态、示例数据自洽/确定性 |
| `test/storage`（存储层） | 55 | SQLite 内存/文件库、raw 幂等 UPSERT、快照往返、清空、设置往返、损坏自愈 |
| `test/ui`（UI） | 26 | Shell 11 + Energy/Records 15：五 Tab、欢迎/登录默认关闭、隐私脱敏、备份导入导出、清空数据二次确认、能耗五子页、记录/JSON 详情 |

- 过程中出现过的失败（均由 owner 修复，不残留）：早期 `energy_test`/`shell_test` 因 390dp 视口下 RecordsPage Row 溢出、StatusPage 高度约束、文案重复与脱敏格式不一致失败（build-qa 已把溢出位置 `records_page.dart:519`、`status_page.dart:236` 等反馈给 ui-energy/ui-shell/lead）；临时 golden 探针 3 个失败已随探针删除消失。最终树 229/229 全绿。

##### 4. 模拟器运行与走查

###### 4.1 安装与启动

| 场景 | 结果 |
|---|---|
| debug APK 安装（`adb install -r -t dist/app-debug.apk`） | Success；`am start -W` 冷启动 TotalTime 1754–2369 ms（首次 2369 ms） |
| release APK 安装（`adb install -r -t dist/app-release.apk`） | Success；冷启动 **447 ms**（AOT） |
| 示例模式 | 点击「用示例数据预览」后进入总览；无网络请求（示例数据全部来自 `DemoData`） |
| 走查路径（自动 + 人工核对截图） | 欢迎页 → 展开真实账号登录（默认关闭）→ 示例模式 → 总览 → 车况 → 能耗（总览/趋势/分布/驾驶行为/充电行为）→ 上一个月 → 记录 → 原始 JSON 详情 → 设置 → 浅色主题（设置/总览/能耗）→ 隐私模式开启（总览脱敏）→ 恢复深色 |
| release 冒烟 | 见 `design/qa_logs/release_smoke.txt`：release 版欢迎页 → 示例总览成功，UI 文案/示例徽标/指标齐全；`release_smoke_01_welcome.png`、`release_smoke_02_dashboard.png` |
| 图标 | 应用抽屉截图 `design/qa_logs/launcher_icon.png`：显示「07」字标 + 名称「MG Go」（启动器宽度截断为 `MG07 助…`，系统安装标签完整） |

###### 4.2 日志与稳定性

- **应用无崩溃、无 Flutter 异常、无 RenderFlex overflow**：
  - `design/qa_logs/release_smoke_logcat.txt`：仅 1 条 Impeller OpenGLES 初始化日志；`FATAL|Exception|RenderFlex|overflow` 命中 **0**。
  - 截图流程 logcat（`design/qa_logs/capture_logcat.txt`）：仅 `Using the Impeller rendering backend (OpenGLES)` 与调试版 `The Dart VM service is listening…`；无 Flutter error/overflow。
- 唯一的 `FATAL EXCEPTION` 来自 **uiautomator 辅助工具自身**（`UiAutomationService ... already registered!`，包进程为 uiautomator，不是 `com.mggo.assistant`），在快速连续 dump 时偶发；`tool/ui_auto.py` 带重试，不影响 App 与截图结果。
- 系统 locale：`persist.sys.locale` 为空、系统 UI 英文；App 内全部中文（`MaterialApp` 固定 `zh_CN`），字体由 Android 系统 Noto CJK 渲染正常。

###### 4.3 UI 自动化方式（可复现）

- 通过 `adb exec-out screencap -p` 截图；通过 `uiautomator dump` 读取语义树定位控件。
- 关键发现：**Flutter 在 Android 上把 Semantics label 暴露在 `content-desc`（`text` 为空）**，且部分控件带复合描述（如子页签 `趋势\n趋势`、底部导航 `车况\n第 2 个标签，共 5 个`、按钮 `真实账号登录\n默认关闭`）。`tool/ui_auto.py` 因此同时匹配 `text` 与 `content-desc`；`tool/capture_screens.py` 用「最靠下命中=底部导航 / 最靠上命中=能耗子页签」消歧，并在点击后等待目标页特征文案（如趋势→`每日能耗趋势`、分布→`分项能耗构成`、设置→`数据来源`、浅色→`外观` 分段控件）。
- 每个子页截图前后由 `design/qa_logs/capture_run.log` 记录实际点击坐标与命中数；最终一轮 17 张、0 failures、exit 0。
- 记录详情弹层关闭改用系统 Back 键并轮询确认「复制 JSON」消失，解决了此前「关闭」命中背景遮罩导致弹层不关闭、13–16 截图全被遮挡的问题。

##### 5. 截图清单（17 张，全部 1080×2400，MD5 唯一）

- 位置：`design/screenshots/`；完整 MD5 清单：`design/screenshots/md5.txt`；校验输出：`design/qa_logs/screenshots_verify.txt`。
- 校验结果：**PASS** —— 17 张 / 17 个唯一 MD5 / 关键页 14/14 齐全；每张均满足尺寸 1080×2400、文件大小 > 20 KB、亮度均值/标准差/颜色数非空非纯色。
- 采图环境：`emulator-5554`，安装 `dist/app-debug.apk`（debug，示例数据），`pm clear` 冷启动后按固定流程自动采集。截图中顶部状态栏与底部灰色的三键导航栏是 **Android 模拟器系统 UI**（AOSP 默认样式），不属于 App 界面。

| # | 文件 | 字节数 | MD5 前 12 位 | 内容核对（均已人工查看截图确认） |
|---|---|---|---|---|
| 1 | `01-welcome.png` | 394,559 | `27f0b2b4c1dd` | 欢迎页（深色）：品牌标识、三点特性、「用示例数据预览」主按钮、「真实账号登录」默认关闭 |
| 2 | `02-welcome-login.png` | 385,142 | `05f96256fb36` | 展开真实账号登录：风险提示、「本次允许真实登录」开关**关闭**、登录按钮禁用（「未开启…前，登录按钮不可用」） |
| 3 | `03-dashboard.png` | 324,886 | `b43c9df19de7` | 总览（示例数据）：示例徽标、车辆卡（电量 78% / 续航 486 km / 在线/已锁/未充电）、核心指标、底部五 Tab |
| 4 | `04-status.png` | 272,087 | `c97d1bfd50af` | 车况：四轮胎压车形图（2.4/2.5/2.4/2.4 bar）、座舱温度、门锁/车窗/后备箱/在线/充电/空调、数据来源 |
| 5 | `05-energy-overview.png` | 245,500 | `256178753b81` | 能耗 · 总览：月份选择器（2026 年 12 月）、本月概览 6 指标、累计数据 |
| 6 | `06-energy-trend.png` | 228,042 | `757a674812de` | 能耗 · 趋势：每日能耗折线图（能耗/电耗、折线/柱状切换）、最近 7 天明细 |
| 7 | `07-energy-distribution.png` | 247,063 | `87975b04c756` | 能耗 · 分布：分项能耗环形图（驱动 82% / 空调 12% / 其他 6%）、「按日汇总估算」口径说明 |
| 8 | `08-energy-driving.png` | 247,031 | `46fcc053b36d` | 能耗 · 驾驶行为：里程与车速、AI 辅助驾驶占比、驾驶事件（急加速/急减速等） |
| 9 | `09-energy-charging.png` | 252,609 | `1d9327287173` | 能耗 · 充电行为：充电概览（次数/电量/时长/快慢充等）、聚合口径说明（不含逐条账单） |
| 10 | `10-energy-prev-month.png` | 245,189 | `d91cd0fb0cec` | 能耗 · 上一个月：2026 年 11 月数据（1,126 km / 159.1 kWh / 6 次充电），证明月份切换生效 |
| 11 | `11-records.png` | 253,422 | `f4f811211d8c` | 记录：8 步同步进度全部完成（8/8）、原始记录列表（脱敏 VIN）、查看 JSON 入口 |
| 12 | `12-record-detail.png` | 251,607 | `464ffc1d6276` | 记录 · 原始 JSON 详情弹层：凭据字段始终隐藏提示、「复制 JSON」、关闭按钮 |
| 13 | `13-settings.png` | 325,355 | `e533c1e4fc86` | 设置（深色）：示例账号 138****0707、数据来源、外观分段（深色选中）、隐私入口 |
| 14 | `14-settings-light.png` | 327,633 | `483da6952400` | 设置（浅色）：浅色分段选中、说明「当前固定为浅色台账外观」、页面整体切换为浅色主题 |
| 15 | `15-dashboard-light.png` | 332,320 | `f03e53601e46` | 总览 · 浅色主题；**月份保持 2026 年 11 月**（因 10 步切换了月份，跨页保留，属预期） |
| 16 | `16-energy-light.png` | 254,786 | `faad09b2e3bc` | 能耗 · 总览 · 浅色主题（2026 年 11 月，浅色图表/卡片/底部导航） |
| 17 | `17-privacy-on-dashboard.png` | 331,163 | `12f049bcc4e2` | 总览 · 隐私模式开启：顶栏眼睛图标切换为关闭态，车牌 `沪A******`、VIN `LSJ******0001` 脱敏生效 |

> 说明：原 `17-energy-privacy-on.png`（仅体现能耗页隐私图标切换、页面数值不脱敏）已被替换为 `17-privacy-on-dashboard.png`（总览页真实可见 VIN/车牌脱敏），证据力更强；`14b-settings-light-top.png` 因与 `14-settings-light.png` 内容重复已从脚本与交付中移除。最终 **17 张**，无重复、无残留。

###### 5.1 非截图覆盖的功能（由 widget 测试覆盖，未逐一实拍）

- 备份导出 / 导入（含非法 JSON 报错、合并去重）、清空本地数据（二次确认）、结束示例预览/退出登录、车辆切换弹层、离线缓存入口、隐私模式下的原始 JSON 脱敏等：由 `test/ui/shell_test.dart`、`test/ui/energy_test.dart` 覆盖并通过（26 passed）。
- 真实账号登录流程：未在设备上实际操作（无账号）；默认关闭、单次授权、失败清授权由 widget 测试与截图 02 佐证。

##### 6. 应用图标与 Android 图标资源

- 设计：自研「能量环 0 + 暖橙闪电 7」字标——青绿渐变「0」环 + 暖橙渐变「7」+ 四芒星火花 + 能量基线；深夜石墨底（`#070D12` 系）+ 青绿/暖橙微光；不复制参考项目或官方 MG 素材。
- 交付文件：
  - `assets/icon/app_icon.png`（1024×1024 满幅方形，633,316 bytes）
  - `assets/icon/app_icon_foreground.png`（1024×1024 透明前景，图形位于中心 66% 安全区；195,371 bytes）
  - `design/icon/icon_preview.png`（1680×1180 预览：深/浅背景、48/72/96/144/192 多尺寸、圆形遮罩、透明前景）
  - `design/icon/icon_source.svg`、`icon_foreground_source.svg`、`app_icon_512.png`、`app_icon_1024.png`
- Android 资源（已告知 lead 后写入 `android/app/src/main/res/`；`AndroidManifest.xml` 仍使用 `@mipmap/ic_launcher`）：
  - 覆盖：`mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png`（48/72/96/144/192）
  - 新增：同目录 `ic_launcher_round.png`、`ic_launcher_foreground.png`（108/162/216/324/432）；`mipmap-anydpi-v26/ic_launcher.xml`、`ic_launcher_round.xml`；`values/ic_launcher_background.xml`（`#070D12`）
- 验证：release APK badging 显示 adaptive icon；`aapt2 dump xmltree` 确认 `adaptive-icon` 的 background/foreground；模拟器应用抽屉实拍 `design/qa_logs/launcher_icon.png` 显示正常。
- 备注：Manifest 未设置 `android:roundIcon`，故 `ic_launcher_round.*` 目前未被系统引用（不影响自适应图标与圆形遮罩）；如需圆形独立图标可在 Manifest 增加 `android:roundIcon="@mipmap/ic_launcher_round"`（lead 作用域，未改）。
- 与 App 内 `Mg07Mark` 的关系：App 内品牌标为青绿圆角方块 + 深色「07」+ 闪电徽章；启动器图标为同色系、同「07 + 闪电」母题的深底版本，二者共享青绿/暖橙与 07 识别元素。

##### 7. 交付物清单

| 类别 | 路径 |
|---|---|
| APK | `dist/app-debug.apk`、`dist/app-release.apk`（仅这两个文件） |
| 截图 | `design/screenshots/01…17-*.png`（17 张，1080×2400）、`design/screenshots/md5.txt` |
| 图标 | `assets/icon/app_icon.png`、`assets/icon/app_icon_foreground.png`、`design/icon/*`、`android/app/src/main/res/mipmap-*/…` |
| QA 报告 | `docs/QA_REPORT.md`（本文件） |
| QA 证据归档 | `design/qa_logs/`：`analyze.log`、`test.log`（最终 229 passed）、`build_debug.log`、`build_release.log`、`capture_run.log`、`screenshots_manifest.txt`、`screenshots_verify.txt`、`capture_logcat.txt`、`release_smoke_logcat.txt`、`release_smoke.txt`、`release_smoke_01_welcome.png`、`release_smoke_02_dashboard.png`、`launcher_icon.png`、`emulator.log`、`emulator_start.log`、`env_info.txt`、`release_install_info.txt`、`last_ui_dump.xml` |
| 自动化脚本 | `tool/env.sh`、`tool/run_emulator.sh`、`tool/qa_pipeline.sh`、`tool/capture_screens.sh`、`tool/capture_screens.py`、`tool/ui_auto.py`、`tool/verify_screenshots.py`、`tool/generate_icon.py`、`tool/install_android_sdk.sh`（辅助） |
| 原始日志 | `tool/logs/`（已被 `.gitignore` 忽略；关键内容已归档到 `design/qa_logs/`） |

##### 8. 对仓库的改动声明（build-qa 作用域）

- 新增/写入：`tool/**`、`assets/icon/**`、`design/**`（含 `design/screenshots/`、`design/icon/`、`design/qa_logs/`）、`docs/QA_REPORT.md`、`dist/**`（经 lead 同意）。
- Android 资源（经 lead 同意）：`android/app/src/main/res/mipmap-*/ic_launcher*.png`、`mipmap-anydpi-v26/ic_launcher*.xml`、`values/ic_launcher_background.xml`（见 §6）。
- `android/app/build.gradle.kts`：仅恢复 `ndkVersion = flutter.ndkVersion` 一行（lead 明确要求并授权；其余未动）。
- **未改动**：`lib/**`、`test/**`、`pubspec.yaml`、`analysis_options.yaml`、`README.md`、其他 `android/**` 文件、其他 `docs/*.md`。

##### 9. 验收对照（TEAM_SPEC §7）

| 验收项 | 状态 | 证据 / 说明 |
|---|---|---|
| `flutter analyze` 0 error，warning 尽量 0 | ✅ 0 error / 0 warning / 20 info | `design/qa_logs/analyze.log`；info 为 Flutter 3.50 `material.dart` 弃用提示（§3.1） |
| `flutter test` 全绿 | ✅ 229 passed / 0 failed | `design/qa_logs/test.log` |
| `flutter build apk --debug` 成功 | ✅ | `dist/app-debug.apk`；`build_debug.log` |
| `flutter build apk --release` 成功（未签名也可） | ✅（debug 证书 v2 签名） | `dist/app-release.apk`；`build_release.log`；§2.2 说明需换正式 keystore |
| 模拟器可运行：欢迎 → 示例预览 → 5 Tab | ✅ | 截图 01–17；`capture_run.log`；release 冒烟 |
| 月份切换 | ✅ | 截图 10（2026-11 数据）、15/16（保持 11 月） |
| 记录 / 设置 / 备份 | ✅（记录与设置实拍；备份导出/导入、清空由 widget 测试覆盖，未实拍） | 11、12、13、14；`test/ui/*` |
| 深色 / 浅色 | ✅ | 13 vs 14；03 vs 15；05 vs 16 |
| 隐私模式 | ✅ | 17（VIN/车牌脱敏）；12（凭据字段始终隐藏提示）；widget 测试 |
| 至少 1 张真实运行截图 | ✅ 17 张 | `design/screenshots/` |
| 真实登录默认关闭；勾选后才可请求；单次尝试 | ✅（实拍 + 测试；未真实登录） | 截图 02；`shell_test` 用例「真实登录默认关闭，显式授权后可提交，失败后需重新授权」 |
| 协议层不被演示路径调用；无真实凭据/真实 VIN 入库 | ✅（测试与代码走查；未做抓包级验证） | 示例 VIN 为 `LSJDEM07A0A000001/2`；`test/ui`、`test/mg`；示例模式逻辑在 `AppController`（lead/各 owner 实现） |
| 无控车/写接口；无逐次行程/GPS/账单占位 | ✅（对照协议测试与 UI 文案/截图） | `docs/PROTOCOL.md`、`docs/VERIFICATION.md`；截图 07/09 聚合口径说明；build-qa 未做逐行代码审计 |
| README 写清构建/运行/边界等 | lead 负责；QA 已核对截图数量差异 | 见 §10 第 12 条（README「16 张」vs 实际 17 张，已告知 lead） |

##### 10. 已知问题、限制与未验证项

1. **真实账号链路未做 E2E**：本机无真实 MG Live 账号，且真实登录会挤掉手机官方 App；登录/令牌交换/Zone 车况/六个能耗接口仅由固定向量与 fake HTTP 单测覆盖，**未经真实响应复测**。详见 `docs/PROTOCOL.md` §8 与 `docs/VERIFICATION.md` §3。真实使用前请按文档用受控账号单次验证。
2. **未在真机测试**：仅在 Android 16（API 36）AOSP default arm64 镜像、headless + `swiftshader_indirect` 软件渲染的模拟器上运行；未验证 Android 26–35、厂商 ROM、其他 ABI（APK 虽含 arm64-v8a / armeabi-v7a / x86_64）、真实 GPU（Impeller 已用 OpenGLES 后端初始化）与不同分辨率/字体缩放。
3. **release 签名**：使用 Android Debug 证书（v2），仅供本地侧载与验收；上架/分发前必须替换自有 release keystore。
4. **截图中的灰色三键导航栏**：AOSP 模拟器默认系统导航栏与状态栏（顶部时间/信号/电量），不是 App 绘制；App 内容为深/浅主题与青绿/暖橙配色。不同设备上系统栏样式会随系统主题变化。
5. **截图 15/16 显示 2026 年 11 月**：因为第 10 步点了「上一个月」且月份选择跨页保持；这是正确行为（20 步隐私截图 17 同样为 11 月），非数据错误；12 月数据见 03–09。若需 12 月浅色图，可在浅色流程前切回当前月。
6. **Flutter 3.50 弃用提示**：20 条 `deprecated_member_use` info（`material.dart`/本地化类）。默认 `flutter analyze` 会因 info 以 exit 1 结束；本报告用 `--no-fatal-infos` 验证 0 error/0 warning。是否迁移 `material_ui` 由代码 owner 决定。
7. **环境层面的 NDK / 网络问题**：Flutter 3.50 强制需要 NDK 28.2.13676358；本机 sdkmanager 对大包（google_apis 镜像 1.87 GB、NDK 952 MB）下载在 700–850 MB 处损坏/失败，NDK 改为镜像 curl 下载 + sha1 校验 + 手动解压（§1.4）。复现构建的机器若无 NDK，可让 Flutter 自动下载（网络需稳定）或按本报告手动安装；`ndkVersion = flutter.ndkVersion` 已恢复在 `android/app/build.gradle.kts`。首次构建还需联网让 AGP 拉取插件依赖与 Platform 34/35、CMake 3.22.1。
8. **当前机器状态**：模拟器 `emulator-5554` 仍在运行（headless），其上当前安装的是 **release APK**（最后一步冒烟）；如需重新采 debug 截图，`tool/capture_screens.sh --apk dist/app-debug.apk` 即可（会自动重装）。停止模拟器：`tool/run_emulator.sh stop`。
9. **uiautomator 辅助进程偶发崩溃**：快速连续 `uiautomator dump` 时 logcat 会出现 `UiAutomationService already registered!`（属于 uiautomator，不是 App）；脚本已带重试；App 自身无异常/无 RenderFlex overflow。
10. **未做项**：未做实机性能/内存/功耗测试（启动耗时仅冷启动一次参考值：debug 1.75–2.37s、release 447ms）；未做弱网/断网 UI 走查（离线缓存由单测覆盖）；未做 TalkBack 全量无障碍审计（但语义树可被 uiautomator 读取，文本均以 `content-desc` 暴露）；未做逐行安全审计/抓包验证「示例模式零网络请求」；未构建 split-per-ABI 或 App Bundle（release 为 55.6 MB 通用 APK）。
11. **部分页面未实拍**：备份导出/导入弹层、清空数据二次确认、车辆切换、结束示例预览等由 widget 测试覆盖，未纳入 17 张必需截图（任务要求的关键页面均已覆盖）。
12. **README 截图数量**：README 第 18 行写「完整 16 张见 design/screenshots/」，实际为 **17 张**（新增第 17 张隐私脱敏实证替换原 17 能耗页隐私图）；已告知 lead 更新 README（README 属 lead 作用域，build-qa 未改）。README 表格中展示的 14 张文件均存在且内容匹配。
13. **图标 roundIcon**：`ic_launcher_round.*` 已生成但 Manifest 未引用（`android:roundIcon` 未设置）；不影响当前自适应图标显示（应用抽屉实拍正常）。
14. **原始记录详情弹层中的示例 JSON**：隐私模式关闭时按原值显示示例 VIN/车牌（示例假数据，非真实车辆），凭据类字段始终隐藏；界面有明确「示例数据，非真实车辆」标注。

##### 11. 排障时间线（2026-12-30 CST）

| 时间 | 事件 |
|---|---|
| 19:58–20:06 | 图标设计与生成（SVG + Chrome headless + Pillow 预处理/预览）；`tool/generate_icon.py` 完成 |
| 20:03–20:16 | 工具链排障：发现 JDK 路径错误与 SDK 未安装；lead 改用 default 系统镜像；build-qa 编写环境/模拟器/自动化脚本并生成 Android 图标资源 |
| 20:14–20:18 | 首次 analyze（仅缺失 `status_parser.dart` 的 7 个 error）；修复后 0 error；首轮 test 104 pass / 15 fail（RecordsPage Row 溢出、StatusPage 高度约束、文案/脱敏口径）→ 反馈 owner |
| 20:18–20:33 | debug 构建两次因 Flutter 强制 NDK 下载卡住/失败；定位 `forceNdkDownload` 机制；20:33 用腾讯镜像下载 NDK 并 sha1 校验，手动安装；恢复 `ndkVersion` |
| 20:34–20:40 | `flutter build apk --debug --no-pub` 成功（323.3s；AGP 自动补装 Platform 34/35、CMake）；APK 复制到 `dist/` |
| 20:41–20:50 | 模拟器安装 debug APK；发现 Flutter 语义在 `content-desc`；修正子页签匹配、弹层关闭（Back 键）、总览等待条件；截图 01–17 全部正确 |
| 20:52 | `flutter build apk --release --no-pub` 成功（77s）；`aapt2`/`apksigner` 校验 |
| 20:52 | 最终 `flutter analyze --no-fatal-infos`（0/0/20）与 `flutter test`（229/229） |
| 20:53–20:59 | 最终干净截图 run（17 张、0 failures）；release APK 安装与冒烟（冷启动 447ms）；应用抽屉图标实拍；日志归档 `design/qa_logs/` |
| 21:00 | 本报告完成 |

##### 12. 附：关键日志摘录

- `design/qa_logs/test.log`（末行）：`00:11 +229: All tests passed!`
- `design/qa_logs/analyze.log`（末行）：`20 issues found. (ran in 1.7s)`；统计：errors=0、warnings=0、infos=20（全部 `deprecated_member_use`）
- `design/qa_logs/build_debug.log`：`Running Gradle task 'assembleDebug'... 323.3s` → `✓ Built build/app/outputs/flutter-apk/app-debug.apk`
- `design/qa_logs/build_release.log`：`Running Gradle task 'assembleRelease'... 77.0s` → `✓ Built build/app/outputs/flutter-apk/app-release.apk (55.6MB)`
- `design/qa_logs/capture_run.log`（末行）：`done: 17 screenshots, 0 failures` / `exit=0`
- `design/qa_logs/screenshots_verify.txt`：`MD5 唯一性：17 张截图、17 个唯一 MD5，无重复 ✓` / `关键截图齐全（14/14）` / `RESULT: PASS`
- `design/qa_logs/emulator.log`：`Boot completed in 28120 ms`
- `design/qa_logs/release_smoke.txt`：`Status: ok`、`TotalTime: 447`、欢迎页 → 示例总览成功；logcat 无 FATAL/Exception/RenderFlex/overflow

---

*报告生成：build-qa · 2026-12-30 21:00 CST。本报告所有结论均来自本机实际执行结果；未执行/未验证项已在 §10 明确标注。*
