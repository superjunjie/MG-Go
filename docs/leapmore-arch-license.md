# LeapMore 架构、复刻与 GPL-3.0 许可研究

> 关联任务：`task-9`（MG Go 团队 · 架构/许可研究 owner：leap-arch）
> 研究日期：2026-12-30
> 研究对象：`MiRaToo/LeapMore` v0.2.5（Build 43），本地克隆 `/tmp/leapmore`，commit `326d01e`（`release: LeapMore 0.2.5 (Build 43)`，tag `v0.2.5`）
> 实验环境：macOS arm64；Node 26.15.1；pnpm 11.25.0（临时安装在 `/tmp/pnpm-tool`）；Temurin JDK 21.0.13.1（临时下载到 `/tmp/jdk21`）；Android SDK 36（本机已有）；**无 Xcode、无 DevEco Studio**
> 约束：不改 MG Go 业务代码；只读分析 LeapMore，实验仅在 `/tmp` 进行。
> **免责声明：本文第 4 节为工程视角的许可分析，不构成法律意见；涉及分发、上架、商业化的决定请让执业律师复核。**

---

## 0. 结论摘要（TL;DR）

| 问题 | 结论 | 依据（详见对应章节） |
|---|---|---|
| LeapMore 是什么 | React 18 + Vite 6 + TypeScript + Capacitor 8 的 Web 优先跨端 App（Android / iOS / 鸿蒙），**零跑汽车**专属：远程控车、蓝牙钥匙、行程/充电记录、3D 车模、小组件、快捷指令、自动签到、HA/魔搭/Docker 个人后端。 | 第 2 节；`app/package.json`、`src/`、`native/` |
| 规模多大 | 约 **43.1k 行 TS/TSX/CSS**（301 个源码文件）、约 **23k 行原生/平台代码**（Android Java + iOS Swift + 鸿蒙 ArkTS/C++）、**33.7k 行测试**；437 个单元测试；主 JS 1.28 MB（gzip 444 KB），Web 产物 7.2 MB。 | 第 2.2 节；本机实测 |
| 本机能不能跑 | **能**：`pnpm install` 29s，`pnpm test` 437/437 通过，`pnpm build` 12s，`pnpm dev` + 无头 Chrome 跑通整个浏览器演示流程（`errors: []`）；**Android debug APK 用 JDK 21 实际 `assembleDebug` 成功**（12 MB，2m40s），但**本机只有 JDK 17，必须另装 JDK 21**。iOS/鸿蒙本机无法构建（无 Xcode / DevEco）。 | 第 2.5 节；附录 A |
| 直接 fork 改 MG 数据可行吗 | 技术上可行，但**性价比差**：LeapMore 的核心卖点（控车、行程/充电明细、地图、3D 车模、蓝牙钥匙、小组件、后端）全部依赖 Leapmotor 私有接口与原生模块，MG Go 的只读数据源只在“车况 + 月/日聚合能耗”这一小部分对得上；其余界面只能删掉或空态，`不造假数据` 原则下无法保留。 | 第 3 节；第 3.1 映射表 |
| fork 要改多少 | 需重写：数据/协议层（~4.4k 行 TS + 状态 1.36k 行 context）、路由与 IA（48 条路由）、大部分功能 UI、原生壳（删/换 ~23k 行）、本地 DB、测试与 CI；预计 **4–6 人周出只读 MVP，6–10 人周打磨到接近当前 MG Go 完整度**（单人、Android 单端、不含重做 LeapMore 独占功能）。 | 第 3.2–3.4 节 |
| GPL-3.0 影响多大 | **只要复制/修改其代码并对外分发（APK/源码/网页 bundle 给他人），整个衍生作品必须以 GPL-3.0-only 开源并提供完整对应源码**；不能闭源分发、不能加“禁止商用/禁止修改”等限制；**不是 AGPL，纯服务端网络使用不触发网络 copyleft**；严格个人/单一法人内部自用且不对外分发时基本无开源义务。App Store 分发与 GPLv3 存在已知冲突；LeapMore 的图标、车图、截图、`marketSnapshot` 等素材不能想当然按 GPL 复用。 | 第 4 节 |
| 三条路线 | A 直接 fork（React/Capacitor）；B 保留 Flutter，clean-room 重做 LeapMore 风格 UI；C 只迁移主题/主壳/部分页面。 | 第 5 节 |
| **推荐** | **不推荐 A**。推荐 **C → B 分阶段**：保留 MG Go 的 Flutter + 已验证的 MG 协议 + SQLite + 测试，先落设计令牌、主壳与“车辆首页 + 能耗/统计”两页，再扩展成全量 LeapMore 设计语言；**全程不复制 LeapMore 的源码/CSS/图标/车图/截图**。许可风险低；C 约 **2–3.5 人周**，B 约 **4–7 人周**。 | 第 6 节 |
| 必须先验证什么 | ① 目标 IA（4 Tab 还是 5 Tab、记录页语义）；② MG 真实数据能支撑哪些 LeapMore 卡片（无逐次行程/GPS/逐条充电/费用/控车/车图）；③ Flutter 复刻玻璃、模糊、横滑、侧滑返回的性能与手感；④ 是否对外分发及许可证选择；⑤ clean-room 边界与商标/素材；⑥ 若坚持 A，将 MG 协议移植到 TS 的字段/签名对齐测试。 | 第 6.2 节 |

**一句话**：LeapMore 值得学的是它的**设计语言与交互骨架**（车辆 Hero、无边框卡片、玻璃底栏、四 Tab、统计大数字、手势与转场）；直接搬它的代码既不合 MG 的数据现实，也会把 MG Go 拖入 GPL-3.0 与零跑专属功能改写的双重成本。**以 Flutter 做“LeapMore 风格”的 clean-room 重写（C→B）是风险、成本、体验三者最优解。**

---

## 1. 研究方法与证据边界

| 项 | 做法 | 证据 |
|---|---|---|
| 源码/文档 | 只读阅读 `/tmp/leapmore` 的 `README.md`、`app/README.md`、`LICENSE`、`app/package.json`、`vite.config.ts`、`capacitor.config.ts`、`src/**`、`native/**`、`tests/**`、`.github/workflows/ci.yml`；按目录/后缀统计文件数与行数 | 本文数字均来自 `find`/`wc`/`grep`，未修改任何受版本控制的文件（`git status --porcelain` 为空） |
| Web 构建 | 在 `/tmp/leapmore/app` 执行 `pnpm install --frozen-lockfile`、`pnpm test`、`pnpm build` | 日志 `/tmp/leapmore-pnpm-install.log`、`/tmp/leapmore-test.log`、`/tmp/leapmore-build.log` |
| 演示界面 | `pnpm dev --port 5175`；无头 Chrome 159 通过 CDP 运行 `tests/browser-demo.mjs`；保存 320×700 截图 | `/tmp/leapmore-browser-demo.log`；`/tmp/leap-screenshots/leapmore-{home,energy,widget}-320.png` |
| Android 构建 | `pnpm native:android` 生成 `android/`；下载 JDK 21；`./gradlew :app:assembleDebug` | `/tmp/leapmore-native-android.log`、`/tmp/leapmore-gradle.log`（首次失败）、`/tmp/leapmore-gradle-retry.log`（成功）；APK `app/android/app/build/outputs/apk/debug/app-debug.apk` |
| 没有做 | 未修改/提交 LeapMore；未构建 iOS、鸿蒙、release APK；未安装 APK 到模拟器；未跑全量 42 个浏览器脚本（只跑了 `browser-demo.mjs`）；未 clone `ha-leapmotor-cn`（LeapToHA 后端）；未跑真实车辆/真实零跑账号；未做法律检索以外的正式法律意见 | 见第 7 节“未验证” |

**证据留存**：`/tmp/leapmore` 保留（其中 `app/node_modules`、`app/dist`、`app/android`、`app/public/assets` 是本次实验生成的未跟踪产物）；`/tmp/leapmore-evidence/` 另存日志与截图副本（若存在）。`/tmp` 可能被系统清理，关键结论已摘录进本文。

---

## 2. 技术栈与规模（事实）

### 2.1 仓库与发布

- 仓库：`https://github.com/MiRaToo/LeapMore.git`；本地 `/tmp/leapmore` 共 28 MB（`.git` 11 MB、`app/` 11 MB、`src/` 4.0 MB、`tests/` 2.2 MB、`native/` 1.6 MB、`public/` 2.7 MB）。
- 版本：`0.2.5`，`buildNumber: 43`；`package.json` 声明 `"license": "GPL-3.0-only"`、`"private": true`、`"engines": {"node": ">=22"}`。
- 本地 git 只有 **1 个提交**（`326d01e`）与 1 个 tag（`v0.2.5`），无法从历史评估贡献者演化；`app/README.md` 的 `build:identity` 要求“完整 Git 历史和标签 + Node 24”，本机快照不满足该条件（未跑）。
- 发布形态（README 宣称）：Android APK、鸿蒙 HAP、iOS IPA（含主应用 + 桌面小组件，面向 SideStore/LiveContainer 侧载），官网/ GitHub / GitCode / 夸克网盘分发；**不是应用商店上架**。
- 许可文件：根目录 `LICENSE` 为 GNU GPL v3 全文；无每文件版权头、无 NOTICE、无 CLA 记录；README 措辞是“**项目代码**按 GPL-3.0-only 发布”。

### 2.2 代码规模

| 范围 | 文件 | 行数/数量 | 备注 |
|---|---|---|---|
| `src/**` TS+TSX+CSS | 179 `.ts` + 98 `.tsx` + 24 `.css` = 301 | **43,131 行**（TS 19,422；TSX 18,148；CSS 5,561） | 另有 16 webp、7 json、1 svg、1 png 素材 |
| `src/data` | 108 个代码文件 | 12,948 行 | `cloud/` 34 文件 4,431 行；`backend/` 17 文件 2,018 行；`ha/` 20 文件 3,142 行 |
| `src/features` | 150 个代码文件 | 23,494 行 | `vehicle/` 57 文件 9,279 行；`records/` 44 文件 6,220 行；`appearance/` 24 文件 2,818 行；`account/` 13 文件 1,877 行；`settings/` 11 文件 1,940 行 |
| `src/platform` | 16 | 1,128 行 | 安全存储、设置/权限、小组件桥、蓝牙、录制、地图、局域网等桥接 |
| `src/ui` | 22 | 3,126 行 | 主题、通用组件、图标、手势、路由外壳 |
| 最大单文件 | — | `LiveClient.ts` 1,537；`features/context.tsx` 1,360；`records/pages.tsx` 1,121；`app.css` 1,077；`theme.css` 912；`commands.tsx` 699；`VehicleModel.tsx` 636；`settings/pages.tsx` 585；`AmapView.tsx` 583；`Widgets.tsx` 583 | 说明：状态与云端协议高度集中、耦合 |
| `native/**` | 176 个文件 | 代码约 22,969 行（Java 53 文件 10,525；Swift 31 文件 7,220；ArkTS 13 文件 2,831；TS 13 文件 2,217；C/C++ 176；另 62 个 XML 资源） | `native/android` 38 文件 8,092 行；`native/ios` 32 文件 7,231 行；`native/harmony` 21 文件 4,764 行；`native/android-test` 15 个 Java 仪表测试；`native/quick` 等 |
| `tests/**` | 171 文件（顶层 134） | 33,744 行 | 70 个 `*.test.ts`（437 个单测用例）；42 个 `browser-*.mjs`；12 个 Swift、4 个 Java、10 个 Python、15 个 `native/android-test` Java；12 个测试子目录（bluetooth/recorder/HA/parity 等夹具） |
| CSS 分文件 | 24 | 5,561 行 | 除 `theme.css`/`app.css` 外，`home.css` 489、`detail.css` 380、`surfaces.css` 323、`records.css` 300、`widgets.css` 277、`stats.css` 244、`settings.css` 234 |
| 路由 | — | `App.tsx` 中 48 个 `<Route>`；4 个一级 Tab（车辆 `/home`、记录 `/records`、统计 `/energy`、我的 `/mine`） | 另有 `/control`、`/climate`、`/charging`、`/location`、`/appearance`、`/trips/:id`、`/charges/:id`、`/widgets/*`、`/quick-controls`、`/backend`、`/ha`、`/mine/*` 等 |
| 图标 | `src/ui/Icon.tsx` 15.7 KB，约 128 个内联 SVG 图标 | — | 自绘线性图标（其中 `carFill`、`routeFill` 等为填充图标） |

### 2.3 Web 技术栈（`app/package.json`）

- **框架**：React `^18.3.1`、React DOM `^18.3.1`、`react-router-dom ^6.30.0`（HashRouter；原生端用自定义 `createHashHistory` + `document.startViewTransition` 做页面转场）、`@tanstack/react-query ^5.90.0`（焦点/刷新管理，少量使用）、`@remix-run/router 1.23.4`。
- **构建**：Vite `^6.4.0`（实测 6.4.6）、`@vitejs/plugin-react ^4.7`、TypeScript `^5.9`（`strict`、`tsc --noEmit` 作为 build 前置）、`vite.config.ts` 里自定义 `leapmore-public-assets` 插件复制 `public/` 图片/查看器/品牌图并生成 `leapmore-build.json`。
- **运行时依赖**：`three 0.188.0`（3D 车模查看器）、`fflate ^0.8.2`（解 zip/gzip 的 3D 素材包）、`@noble/hashes 2.5.0`、`jsencrypt ^3.3.2`、`blueimp-md5 ^2.19.0`、`core-js ^3.51`、`dialog-polyfill 0.5.6`。
- **Capacitor**：`@capacitor/core` / `android` / `ios` 均为 `8.6.2`；官方插件 `@capacitor/app ^8.0.0`、`browser ^8.0.0`、`filesystem ^8.0.0`；鸿蒙用 `@capacitor-ohos/ohos 8.0.2`、`@capacitor-ohos/filesystem 8.0.2`、`hionic 2.1.16`（Apache-2.0）。
- **开发/测试依赖**：`fake-indexeddb 6.2.4`、`ws ^8.18`、`@types/node ^22`。
- **包管理**：pnpm（lockfileVersion 9.0；`pnpm-workspace.yaml` 指定 `allowBuilds: esbuild: true` 等；`package.json` 未写 `packageManager` 字段，README 要求 pnpm 11）。
- **浏览器端存储**：IndexedDB 数据库 `leapmore-records`，单 object store `datasets`（`src/data/localDatabase.ts`，`readDataset`/`saveDataset`/`saveDatasets`/`updateDataset`/`deleteDatasetsWithPrefix`），偏好存 `localStorage` 的 `leapmore.*` 键；原生端用 Capacitor Filesystem + `LeapVault` 安全存储。

### 2.4 原生壳与平台实现

| 平台 | 技术 | 构建要求（README/实测） | 原生模块/能力 |
|---|---|---|---|
| Android | Capacitor 8.6.2 + Java（AGP 8.13.0、Gradle 8.14.3、compileSdk/targetSdk 36、minSdk 24、Java 21） | **JDK 21**、Android SDK 36；`pnpm native:android` 后 `./gradlew :app:assembleDebug` | 9 个自注册 Capacitor 插件：`LeapVault`（安全存储/生物识别）、`LeapLan`（局域网后端发现/直连）、`LeapAuth`（HA OAuth 桥）、`LeapWidget`（5 种尺寸桌面小组件）、`LeapSettings`（定位/蓝牙/通知/后台/图标切换等设置与权限）、`VehicleBluetooth` 与 `DelegatedVehicleBluetooth`（BLE 蓝牙钥匙：申请/连接/认证/诊断）、`LeapCheckIn`（自动签到内置页）、`LeapRecorder`（后台行程采样前台服务）。另有 `LeapRecordingService`、`VehicleKeyService`、`VehicleKeyRestoreReceiver`、`LeapWidget` 5 个 receiver、`VehicleTile$*` 12 个快捷设置磁贴、`WidgetControlActivity`/`WidgetDirectReceiver`、`LauncherShortcutActivity`、`ApkDownload` 等。 |
| iOS | Capacitor 8.6.2 + Swift；Xcode 26+/iOS 26 SDK；Ruby `xcodeproj` gem；首次同步下载并校验固定版本 GmSSL（Apache-2.0） | **本机无 Xcode（只有 CLT），无法构建** | 31 个 Swift 文件 7,220 行：`VehicleBluetoothPlugin.swift`（79 KB，BLE 钥匙）、`LeapPlugins.swift`（38 KB）、`BackendTransport.swift`（35 KB，局域网/后端）、`LeapWidget.swift`（29 KB，WidgetKit 扩展 + App Group `group.com.leapmore.app`）、`LeapMapPlugin`、`LeapGlassNavigationPlugin`（iOS 原生标签栏/玻璃）、`LeapTripPlugin`/`TripRecorder`（后台位置采样）、`LeapCheckInPlugin`、App Intents/快捷指令/控制中心、`DirectQuickRuntime` 等。`VehicleSM` C 模块 + GmSSL 实现国密。 |
| 鸿蒙 | OpenHarmony Capacitor 适配（`hionic`）+ ArkTS + C++；API 26、DevEco Studio、OpenSSL 3.5.4（脚本构建）+ GmSSL | **本机无 DevEco/HarmonyOS SDK/OpenSSL 源码包，无法构建** | 13 个 `.ets`（2,831 行）+ `core/*.ts`（2,217 行）+ `VehicleCipher.cpp`：后台采样、蓝牙钥匙（国密）、自动签到、3 种尺寸桌面卡片（ArkTS 元服务/卡片 Ability）、Widget 数据桥等。 |
| 原生公共 | `native/quick` 共享 worker（`worker.ts`、`trip.ts`、`paired.ts`、`http.ts` 等）编译成 `dist/native/quick.js`（150 KB）供原生后台 WebView/worker 复用 | `scripts/quick-worker.mjs` | 蓝牙钥匙协议/记录采样核心在 TS 与原生之间共享 |

**Android 权限清单（实测生成后 Manifest）**：`INTERNET`、`USE_BIOMETRIC`、`USE_FINGERPRINT(maxSdk29)`、`BLUETOOTH/BLUETOOTH_ADMIN(maxSdk30)`、`ACCESS_FINE_LOCATION(maxSdk30)`、`BLUETOOTH_CONNECT`、`BLUETOOTH_SCAN(neverForLocation)`、`ACCESS_NETWORK_STATE`、`FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_CONNECTED_DEVICE`、`FOREGROUND_SERVICE_DATA_SYNC`、`FOREGROUND_SERVICE_SPECIAL_USE`、`POST_NOTIFICATIONS`、`WAKE_LOCK`、`RECEIVE_BOOT_COMPLETED`；`allowBackup=false`；`queries` 包含 `com.dahua.leapmotor`（零跑官方 App，用于一键跳转）。**与 MG Go 当前仅 `INTERNET` 的最小权限姿态差异巨大。**

### 2.5 本机实测结果

| 实验 | 命令 | 结果 |
|---|---|---|
| 依赖安装 | `pnpm install --frozen-lockfile`（pnpm 11.25.0 临时装于 `/tmp/pnpm-tool`） | 成功，29s，`node_modules` 约 244 MB；环境无预装 pnpm/corepack |
| 类型检查 + 单测 | `pnpm test`（= `node --experimental-strip-types --test tests/*.test.ts`） | **437 tests / 437 pass / 0 fail**，约 7.9s（Node 26.15.1） |
| Web 生产构建 | `pnpm build`（assets → `tsc --noEmit` → `vite build`） | **成功 12s**；532 modules；`dist/` 7.2 MB / 69 文件；主 JS `index-*.js` 1,284.94 kB（gzip 443.77 kB）；`ImportedModel-*.js` 717.90 kB（gzip 187.64 kB）；CSS 325,337 B（gzip 66,546 B）；JS+CSS gzip 合计约 893 KB；`viewer/` 2.4 MB、`cabin/` 612 KB |
| 本地预览 | `pnpm dev --port 5175` | 启动 72ms，HTTP 200；`http://127.0.0.1:5175/` |
| 浏览器演示流程 | Chrome 159 headless + CDP 9337；`node tests/browser-demo.mjs`（320×700 移动视口，演示账号） | **退出码 0，`errors: []`**；覆盖 100+ 路由状态：欢迎→演示→车辆首页→记录→统计→我的、控制/空调/充电/位置/外观、行程/充电详情、同步来源、小组件、快捷控制、编辑资料、电价、数据管理、模拟行驶等；保存 `leapmore-home-320.png`、`leapmore-energy-320.png`、`leapmore-widget-320.png` |
| 生成 Android 工程 | `pnpm native:android` | **成功**：`capacitor add/sync android`，找到 3 个官方插件；生成 `android/`（9.7 MB，含 `app/build.gradle`、`variables.gradle`、Manifest、原生 Java、res、`gradlew` 8.14.3）。日志中 Capacitor 的 gradle sync 因默认无 `JAVA_HOME` 警告跳过（不影响生成）。 |
| Android debug 构建 | 下载 Temurin JDK 21 → `JAVA_HOME=/tmp/jdk21/Contents/Home ./gradlew :app:assembleDebug` | **首次失败**：默认 `google()`/`mavenCentral()` 解析 AGP 8.13.0 依赖时对 `dl.google.com` 报 `Remote host terminated the handshake`（TLS/网络问题，非源码问题；同一 URL 用 `curl`/JDK HttpClient 可 200）。**改用阿里云 Maven 镜像 + `-Dhttps.protocols=TLSv1.2` 重试：`BUILD SUCCESSFUL in 2m 40s`，129 tasks 全执行**，产出 `app-debug.apk` 12 MB（debug 签名）。仅改了 `/tmp` 下生成的 `android/build.gradle` 仓库地址，未改 LeapMore 源文件。 |
| JDK 版本核对 | `@capacitor/android/capacitor/build.gradle` + 生成工程 | Capacitor 8.6.2 明确 `sourceCompatibility/targetCompatibility JavaVersion.VERSION_21`、compileSdk/targetSdk 36、minSdk 24；README 要求 JDK 21 + SDK 36；**本机原有 JDK 17（`~/.toolchains/jdk17`）不够用**，必须 JDK 21。 |
| iOS / 鸿蒙构建 | — | 未执行（无 Xcode 26/iOS 26 SDK/Ruby gem；无 DevEco/API 26/OpenSSL 3.5.4）。理论上按 `app/README.md` 准备工具链后可构建，但本机无法验证。 |
| 已装工具 | Node 26.15.1（`/opt/homebrew/bin/node`）、npm 11.21.3、Android SDK：platforms 34/35/36、build-tools 36.0.0、NDK 28.2.13676358、cmdline-tools、emulator、system-images；Chrome 159；无 pnpm/corepack/全局 Java（原 PATH 找不到 java） | — |

**注意**：`pnpm build` 的产物把 `icons/brand/leaplink-*.png`、`docs/wechat-reward.png`（复制为 `wechat-reward-qr.png`）等品牌/捐赠素材打进 `dist/`；源码仓库默认不含 3D 实车模型（README 明示“车模由已授权车况接口按需获取，源码仓库只提供查看器代码、通用图标和演示数据”；`LEAPMORE_LOCAL_3D_DEMO`/`LEAPMORE_LOCAL_CAR_ASSETS` 指向仓库外 `../prototype/`）。这意味着 fork 后不能想当然获得完整 3D 车模/车图。

### 2.6 设计语言观察（为路线 B/C 做输入）

> 以下基于 README、`docs/screenshots/*.png`、`src/theme.css`、`src/app.css` 及本机 320×700 实际截图；不是对源码的逐行复制规范。

- **信息架构**：4 个一级 Tab——车辆 / 记录（行程｜充电）/ 统计 / 我的；首页即车辆主页，二级页 48 条路由；一级页支持左右横滑切换，二级页支持侧滑返回（有快照预览），弹层可下滑关闭。
- **首页（Hero 式）**：顶部“我的 C10 / 续航 / 电量 / 驻车状态 / 更新时间”；中部大幅车图或 3D 模型（天空渐变背景）；四个圆形快捷按钮（解锁、后备箱、车窗、遮阳帘）；下方“车内空调”大卡（温度、预设、座椅）+ 地图小卡（位置、起终点、照片/寻车小按钮）；再下方“充电管理”“车辆控制”两块入口；底部胎压 chip；下拉刷新；`--sw: min(100vw, 460px)`，页面上限 460px 居中。
- **视觉令牌**：浅色 `--bg #fff`、`--bg-soft #edf2f6`、`--card #fff`、`--text #192632`、`--text2 #5e6e7f`、`--accent #286bb5`、`--success #228360`、`--warning #ffa600`、`--error #db4437`、圆角 `18px/14px/10px`；深色 `--bg #13191f`、`--card #202831`、`--card-2 #2c3743`、`--accent #8ac0fa`；系统字体栈（`-apple-system, "PingFang SC", "HarmonyOS Sans SC", "Microsoft YaHei", system-ui`），基础字号 13px；卡片以“零描边 + 双层柔和阴影 + 顶部内高光”（`--shadow-card`）为主，而非描边卡片；底部弹层 24px 顶部圆角；`color-scheme`/`prefers-reduced-motion` 均有处理。
- **质感与动效**：底栏玻璃（`backdrop-filter: blur(18px) saturate(165%)`，深浅色不同配方；原生 iOS 用 UIKit 原生标签栏；Android 默认轻量底栏，可选“液态玻璃”，另有 WebGL 折光 `WebGlassRefraction.tsx` 15 KB）；页面转场用 View Transitions API（Android/鸿蒙 WebView）与快照预览；图表有 `plot-reveal`、路线绘入动画；大量 160–280ms 缓动；iOS 有独立 motion 曲线；320px 小屏和横滑/底栏遮挡有专门适配。
- **内容节奏**：大数字指标（续航/电量/里程/统计值）+ 胶囊标签 + 分组卡片；统计页有“本月行驶 + 迷你柱状图”“周卡片”“能耗排名”“里程与能耗组合图”“累计数据”“构成堆叠条”；记录页有地图缩略图/轨迹、分段控件、左滑操作、导出 PNG 长图/CSV。
- **图标与素材**：`Icon.tsx` 128 个自绘 SVG；`icons/brand/leaplink-*` 品牌图标；大量 webp（`viewer/hd-*.webp` 6 场景、`cabin/*.webp` 车内 2D 图）；`c10-demo.png` 等车图；`public/checkin-page.js`。
- **不能/不宜照搬到 MG Go 的部分**：车图/3D 车模/车衣/官方车型市场（依赖零跑云端素材）、AMap/Apple 地图与轨迹、控车与空调/预约充电/预热/哨兵、蓝牙钥匙、后台采样、小组件/快捷指令/磁贴、HA/魔搭/Docker 后端、自动签到、更新下载与捐赠二维码、LeapMore 品牌与图标。MG Go 数据只有“车况只读 + 月/日聚合能耗”，因此首页 Hero 车图、记录页的行程/充电明细、地图/轨迹、费用/电价等都没有真数据支撑。

---

## 3. 路线 A：直接 fork LeapMore 并替换为 MG 数据源

### 3.1 数据能力映射：LeapMore 页面需要什么 vs MG Go 能提供什么

MG Go 的真实数据面（`docs/PROTOCOL.md`、`lib/models/*`、`docs/DATA_MODEL.md`）：

- 只读登录/会话：`loginV2` → `getOutSideServiceToken` → Zone 车辆列表/`currentVehicle` → `queryMappingData` 车况 → 六个聚合接口（`find-config`、`find-accumulate-data`、`comprehensive-data/query`、`find-energy-consumption`、`driving-behavior/find-performance`、`charging-behavior-analysis/query`）。
- 车况字段（可空）：电量、续航、累计里程、四轮胎压、车内外温度、门锁/车门/车窗/后备箱、在线、充电中、空调开关、剩余充电分钟、充电功率、状态原始码。
- 能耗字段：月度/累计里程、耗电、充电量、平均电耗、驾驶行为（急加速/减速/转弯/超速、均速/最高速、AI 辅助里程占比、驾驶时长）、充电行为（次数/充电量/时长/快慢充/充电天数）、按日 trend（日里程、日耗电、日充电、日均电耗、日均速、日充电时长、急加速/减速次数、AI 里程等）、能耗构成（可能为空/估算字段）。**没有逐次行程、GPS 轨迹、逐条充电会话、起止 SOC/电价/费用、位置、车图/3D 模型、远程控制、蓝牙钥匙、后台采样/小组件数据源。**

| LeapMore 界面/功能 | 依赖的数据或能力 | MG Go 现状 | fork 后处理 |
|---|---|---|---|
| 首页车况 Hero（续航、电量、锁车/插枪、更新时间） | 零跑车况 +（可选）车图 | **有**（车况只读，字段可空） | 可保留骨架，**车图/3D 改为 MG 自有插画或纯色 Hero** |
| 首页 4 个圆形快捷操作（解锁/后备箱/车窗/遮阳帘） | `appremotectl` 远程控制 | **无写接口** | **必须删除**；否则违反“只读” |
| 首页“车内空调”卡、预设/座椅/加热 | 空调/座椅远程控制 + 座舱图 | 无控车；仅有 `acOn` 状态与温度 | 删除控制交互；最多做只读状态小卡（且不仿造“目标温度”） |
| 首页地图/驻车照片/寻车 | 车辆位置、照片、寻车指令 | **无** | 删除 |
| 首页“充电管理”“车辆控制”入口 | 充电计划/预约/预热/控车 | 无 | 删除；可保留“充电状态”只读卡 |
| 首页胎压 | 胎压 + 胎压图 | **有**（四轮 bar，可空） | 可保留（重新绘制车形图） |
| 行程列表/行程详情/轨迹/CSV/PNG 长图 | 逐次行程、GPS 点、采样曲线 | **无**（只有按日聚合） | **必须删除**；不得用日聚合伪造行程/轨迹 |
| 充电记录/充电详情/费用/电价/电费编辑/电价时段 | 逐条充电会话 | **无**（只有月度充电行为与按日充电量） | 删除列表/详情/费用/电价；保留“月度充电行为”统计 |
| 统计：本月里程/环比/周报/能耗排名/能耗构成/成本 | 行程/充电/后端/手机采样多条来源合并 | **有月/日聚合一大部分**；无排名、无费用、构成可能为空 | 可做“月度总览/累计/趋势/驾驶行为/充电行为”；**费用、排名、逐次明细删除** |
| 记录来源/同步（手机/HA/后端）、数据管理、合并导出 | 手机采样、HA、魔搭/Docker、后端协议 | **无**（MG Go 是本地 SQLite + 原始 JSON + 8 步同步） | 替换为 MG Go 的同步进度 + 原始记录 + 备份导入导出 |
| 登录（验证码/子账号/车辆授权/切换后端/HA/魔搭） | 零跑账号、共享权限、后端配对 | **有但不同**：手机号+密码、默认关闭、单次尝试、无子账号/后端 | 整块重写为 MG Go 登录与风险确认；**不可沿用零跑登录思路** |
| 我的：账号、外观（主题/底栏/图标）、隐私、缓存、车辆管理、操作密码、车辆授权、状态/故障诊断、Amap Key、桌面卡片/快捷方式、实验功能、关于/更新/赞赏 | 混合 | 部分有对应（主题、隐私、备份、车辆管理、诊断/原始记录、关于） | 保留可对应的设置；删去 Leapmotor 专属项；外观/主题可作为设计参考 |
| 蓝牙钥匙/近车授权/蓝牙诊断 | 零跑 BLE 协议、国密、钥匙签发 | **无** | 全部删除（代码与原生模块） |
| 3D 车模/2D 车图/自定义车衣/车模市场/场景 | 零跑云端 3D 素材包、官方车型/颜色数据 | **无** | 全部删除；不以“占位车模”伪装 |
| 桌面小组件（小/中/大/宽）、快捷指令、控制中心、Android 磁贴/快捷方式 | 需车况快照 + 控车指令 + 原生扩展 | MG 无控车；车况快照可读但无推送/后台同步机制 | 小组件最多做“只读车况卡”，且要新建原生扩展；不建议 |
| 后台行程采样（前台服务/定位/后台任务） | 高频轮询零跑车况 + 定位权限 | MG Go **明确不做后台高频轮询**，且只读月度聚合 | 删除；不可引入后台记录 |
| 自动签到 | 零跑官方签到页/接口 | **无** | 删除 |
| 应用内更新/下载 APK、GitHub/GitCode/官网/夸克 | 自建发布清单 | 无 | 删除或仅保留“关于/版本” |
| 赞赏/微信二维码 | 项目运营 | 无 | 删除 |

**结论**：LeapMore 的“好看”很大程度来自车图/3D、地图轨迹、控车按钮、行程卡片、充电费用和小组件这些**MG Go 没有数据/能力支撑**的部分。真正可映射到 MG 数据的只有：车况字段、四轮胎压、月度/日度能耗趋势、驾驶行为、充电行为、累计统计、设置/主题/备份/诊断。若 fork 后坚持“不造假”，大量页面会变成空态或删除，只剩一个与 LeapMore 视觉相似度有限的“统计 + 车况”应用；若为了像 LeapMore 而保留演示/假数据，则直接与 MG Go 的“不造假数据”原则冲突。

### 3.2 需要改动的层（自上而下）

| 层 | LeapMore 现状 | 替换为 MG 数据源要做什么 | 粗估人日* |
|---|---|---|---|
| 工程/品牌/发布 | `leapmore` 名称、`com.leapmore.app`、LeapLink 品牌图、官网/更新清单、捐赠 QR、域名/包名 | 改 `appId`/`appName`/图标/HTML/manifest/标题/版本/更新脚本；移除赞赏、官网、GitCode、夸克、零跑相关链接；新应用图标（不能使用 LeapMore 品牌素材） | 1–2 |
| 路由与 IA | 48 条路由；4 Tab；首页重控车、记录=行程/充电、统计、我的 | 重新定 IA（4 或 5 Tab）；删除/重定向 ~25+ 路由（control/climate/charging/location/appearance/trips/charges/widgets/quick-controls/backend/ha/checkin 等）；重写 `App.tsx`/`pageNavigation`/`AppRouter` 中的页面映射 | 2–3 |
| UI 页面/设计系统 | 301 个源文件；设计系统 + 大量功能页；CSS 5,561 行；Icon 128 个；3D/地图/控车/记录/后端页面 | 保留可复用的**通用原语**（主题令牌、卡片、分段、弹层、选择器、下拉刷新、手势、转场、图表骨架）；删除/重写功能页（预计 UI 代码 70–80% 不用或大改）；图标、品牌素材、车图必须替换 | 8–12 |
| 状态层 | `features/context.tsx` 1,360 行，围绕 `LiveVehicleClient`、远程命令确认、后端/HA/录制/3D/设置等 | 以 MG Go `AppController` 的状态机为蓝本重写：初始化/欢迎/示例/实时/同步/缓存/备份/退出；保留 React Query 用法或简化；重做状态不变量（单次登录、默认关闭、隐私脱敏、示例不联网） | 4–6 |
| 数据/协议层 | `data/cloud` 4,431 行（`LiveClient` 1,537 行 + 远程/预热/车控/3D/市场/记录等）；`data/backend` 2,018；`data/ha` 3,142 | **全部删除**零跑/HA/后端协议；在 TS 重新实现 MG：`loginV2` → `getOutSideServiceToken` → Zone token 刷新 → 车辆列表/`currentVehicle` → `queryMappingData` → 六个聚合接口；Banma/Zone 签名头（x-timestamp/x-nonce/x-appKey/x-sign/x-token 等）；6 个归一化器 + 空态；把 Dart 测试向量迁移为 TS 单测；安全存储/会话；示例数据生成器 | 5–8（含测试） |
| 本地 DB/备份 | IndexedDB `leapmore-records` datasets + Capacitor Filesystem；旧数据迁移逻辑 | 改为 MG Go 的本地模型（车辆/车况/能耗快照/原始响应/同步记录/备份 JSON 导入兼容）；或保留 IndexedDB 重写 schema；备份导出/导入需与 MG Go 兼容格式；数据库含 VIN/原始响应的脱敏与“凭据永不落盘” | 2–3 |
| 原生壳 | Android 8.1k 行 + iOS 7.2k 行 + 鸿蒙 4.8k 行；9 个 Capacitor 插件；蓝牙/录音/小组件/签到/后端/更新/生物识别；15 个 Android 仪表测试；Manifest 16 项权限 | **可保留的极少**：`LeapVault`（安全存储/生物识别，名称需改）、系统栏/键盘/文件保存/分享/更新下载中少量通用部分；**必须删除**蓝牙钥匙、VehicleKey、LeapRecording/TripRecorder、Widget/Quick/Tile、CheckIn、BackendTransport/LAN/Auth、H5 后端、ApkDownload 等；Manifest 仅保留 INTERNET（+必要时生物识别）；移除 4 个权限组/服务/接收器/磁贴/小组件；重生成 Android 工程、改包名、图标；iOS/鸿蒙端除非确实要发布，否则直接不启用；安全存储可换用社区 MIT 插件或保留并改包名 | 3–5 |
| 后端 | 仓库外 `ha-leapmotor-cn`（LeapToHA / 魔搭 / Docker）配套协议；`tests/backend-*`、`tests/mock-ha.mjs` 等 | MG Go 无后端；删除全部后端/HA/局域网配对代码与文档；若未来需要“手机采样/服务端记录”，要另立项目（超出 MG Go 只读聚合范围，且 MG 无逐次行程数据可采） | 1–2（删除与回归） |
| 测试/CI | 437 单测 + 42 browser mjs + 12 Swift/4 Java/10 Python 原生测试；CI（Node 24/pnpm 11，test + browser:ci + build:identity + 配对后端） | 保留通用部分（主题/图表/存储/导出/手势等）；**新增 MG 协议与归一化 TS 测试**（以 Dart 版 437 个中的协议/归一化用例为参照）；重写 CI（去掉 iOS/鸿蒙/配对后端任务）；更新 `build-identity`/更新清单脚本（或删） | 2–4 |
| 文档/发布 | README/backend 文档/发布说明/截图 | 重写 README、隐私声明、构建说明、许可证与来源声明；截图用 MG 示例数据重新拍摄（不得用 LeapMore 截图） | 1–2 |
| **合计** | — | **只读 MVP（Android 单端、4–5 个主页面、不重做 LeapMore 独占功能）** | **约 20–30 人日 ≈ 4–6 人周** |
| **合计（打磨）** | — | 含设计打磨、真机 QA、CI/发布、文档、回归 | **约 30–50 人日 ≈ 6–10 人周** |

\* 假设：1 名熟悉 React/TS + Capacitor 的工程师；已具备 MG 协议文档与 Dart 实现可参照；不含从零逆向 MG 协议、不含发布上架/合规流程、不含重做 LeapMore 的控车/蓝牙/3D/小组件等无数据功能；误差约 ±40%。**没有计入**“让 MG 协议与 Dart 版长期双实现同步”的维护成本。

### 3.3 与 MG Go 只读原则、“不造假数据”的冲突

1. **只读 vs 控车 UI**：LeapMore 首页/控制/空调/充电/位置等是产品核心，按钮直接对应零跑写接口。MG Go 协议层不含任何控车/写接口；fork 后若不整块删除，只留“灰按钮”或模拟反馈，都会给用户错误预期。**必须删除或改成只读状态展示**。
2. **月/日聚合 vs 行程/充电明细**：MG 只提供月/日聚合（`EnergySummary`/`EnergyDay`/`DrivingBehavior`/`ChargingBehavior`）；LeapMore 的行程列表、轨迹、充电详情、费用、电价、SOC 曲线、采样点都需要逐次数据。MG Go 已明确“不提供逐次行程、GPS 轨迹、逐条充电账单或电费估算”。若为像 LeapMore 而把日聚合“画成”行程/轨迹，或保留演示数据混入实时模式，就是造假。
3. **空字段语义**：MG 的字段大量可空；LeapMore 的很多卡片默认有值（例如车图、位置、行程、充电费用、目标温度）。LeapMore 自己的“演示账号”与截图里的“模拟数据，非官方客户端”思路是 DEMO，而不是 MG Go 的“真实模式缺字段显示 接口未提供 / —”。fork 后必须全量改造空态/降级显示，UI 成本被低估。
4. **登录与风险控制**：MG Go 真实登录默认关闭、每次启动显式勾选、只尝试一次（避免挤掉官方 App）、不自动重试、凭据不落盘、日志脱敏；LeapMore 是短信验证码 + 子账号 + 后端配对 + 操作密码 + 生物识别的一整套零跑账号模型。直接复用其表单/状态机会把 MG Go 的安全不变量冲掉。
5. **隐私/最小权限**：MG Go 当前仅 `INTERNET`；LeapMore 要蓝牙、定位、通知、前台服务、开机广播、生物识别等。只做只读 MG 却保留这些权限/原生代码，会带来隐私质疑与商店/合规风险。**不能只注释插件注册而保留 Manifest 权限/服务**。
6. **示例模式不联网**：MG Go 示例模式不创建网络客户端且全局标注“示例数据”；fork 后要确保演示路径不会触发零跑/后端/更新检查（LeapMore 有更新检查、官网清单、GitHub/GitCode 拉取）。
7. **协议/合规风险叠加**：MG Go README 已写明 MG Live 为非公开协议、第三方接入受官方《用户协议》限制、**不要公开分发 APK/IPA、不要上架应用商店**；分叉 GPL 项目后一旦公开分发，既触发 GPL 源码义务，也把 MG 协议实现/签名常量公开，与 MG 自身的 ToS 风险叠加。两条风险方向相反（GPL 要求公开源码，MG ToS/安全要求谨慎分发），商业上很难自洽。

### 3.4 Android 可构建性结论（本机已验证到什么程度）

- **已验证**：Web 构建、Capacitor 同步/生成 Android 工程、完整原生 Java 代码编译、**debug APK 真正 `assembleDebug` 成功**。`app-debug.apk` 12 MB，位于 `/tmp/leapmore/app/android/app/build/outputs/apk/debug/`。129 个 Gradle task 执行完成（2m 40s）。
- **前置条件**（本机已核对）：JDK **21**（不是项目常见的 JDK 17；Capacitor 8 的 `@capacitor/android` 使用 Java 21，README 也要求 JDK 21）、Android SDK Platform 36 + Build-Tools 36.0.0、Gradle 8.14.3（wrapper 自动下载）、AGP 8.13.0、能访问 Google Maven/Maven Central 或可用镜像。本机初始无 `JAVA_HOME`、无 pnpm，已临时安装；本机 JDK 17 不含 Java 21 工具链，**用 JDK 17 会失败**。
- **本机遇到的唯一阻塞**：第一次构建在解析 AGP 依赖时对 `dl.google.com` 的 TLS 握手被重置；换阿里云 Maven 镜像 + `-Dhttps.protocols=TLSv1.2` 后成功。这属于网络/代理环境问题，**换一台网络正常的机器通常无需镜像**。在生成工程中改仓库地址，未改 LeapMore 源文件。
- **未验证**：release 构建（需自有 keystore/签名；README 说 `assembleRelease` 后自行对齐签名）；APK 安装到模拟器/真机运行；WebView 中 3D/地图/定位/蓝牙/小组件/后台录制在真机上的功能；iOS（需要 Xcode 26+ / iOS 26 SDK / Ruby xcodeproj / GmSSL，本机无 Xcode）；鸿蒙（需要 DevEco、API 26 SDK、OpenSSL 3.5.4 源码包；本机无）。**本机无 Xcode，Capacitor iOS/鸿蒙不可验证；Android 理论可构建已从“理论”升级为“实测 debug 成功”**。
- **对路线 A 的含义**：构建链不是障碍；真正的成本在“删功能 + 重写数据/状态/UI + GPL 义务”。若选择 A 且只面向 Android，可复用 Capacitor 8/Android 工程经验；但须改包名 `com.mggo.assistant`、签名、权限和图标。

---

## 4. GPL-3.0 许可分析（非法律意见）

> 事实前提：根目录 `LICENSE` 为 GPL v3 全文；`app/package.json` 为 `"license": "GPL-3.0-only"`；README 写明“项目代码按 GPL-3.0-only 发布”。源码中未发现逐文件版权声明、NOTICE 或 CLA；npm 依赖均为 MIT / Apache-2.0（`hionic` Apache-2.0、`three` MIT、React MIT、Capacitor MIT、`@noble/hashes` MIT、`fflate` MIT、`jsencrypt` MIT、`blueimp-md5` MIT 等）；iOS 使用 GmSSL（Apache-2.0），Android 使用 OkHttp（Apache-2.0）与 BouncyCastle（MIT）；**未发现与 GPL-3.0 不兼容的依赖**（但第三方依赖的版权声明/许可证原文在分发时仍应保留）。

### 4.1 GPL-3.0 是什么、不是什么

- **强 copyleft 许可证**：允许使用、研究、修改、再分发，但再分发衍生作品时须按 GPL 同样条款开放。
- **“GPL-3.0-only”**：只接受第 3 版，不含“或任何更新版本”（`or-later`）。衍生作品不能改许可为 GPLv4，也不能换成 MIT/Apache/闭源。
- **不是 AGPL**：GPLv3 自身**没有网络 copyleft**（AGPL 才有第 13 条网络条款）。若把 GPL 代码只用来运行服务端、不向用户分发程序副本，GPL 不要求公开服务端源码；但**若把 Web 前端（JS/CSS/HTML bundle）发给浏览器用户，这属于向用户分发程序副本**，触发源码义务。移动 App 分发 APK/IPA/HAP 同样触发。
- **GPL 不是“不能商用”**：可以收费、可以商业使用、可以卖服务；但必须保留用户获得/修改/再分发源码的自由，不能加“禁止商用/禁止修改/禁止逆向/仅限个人使用”等附加限制（§7、§10）。开源项目自身的“免费下载”宣传不改变 GPL 下的商业权利。
- **不授予商标权/素材权**：GPL 只覆盖“程序”及其衍生作品；LeapMore 名称/`L+` 图标/`leaplink` 品牌、零跑车图（`c10-demo.png`）、零跑官方车型/颜色数据（`marketSnapshot.json` 来源为零跑 CDN/接口）、`docs/screenshots` 截图等，可能是第三方的商标/著作权/数据库内容，**不因 GPL 而可自由复制**。README 说的是“项目代码”按 GPL 发布，文档/图片/品牌素材的许可本身存在模糊性；保守做法是全部不要复制。

### 4.2 什么行为触发 GPL 义务

GPLv3 用 **“convey”（传递）** 而非“使用”作为触发点（§0 定义：使他人能够制作或接收副本的传播）。对 MG Go 场景：

| 场景 | 是否触发 GPL 义务 | 说明 |
|---|---|---|
| 只在自己设备上研究/修改/运行, 不把代码或二进制给任何人 | 一般**不触发**对外开源义务 | GPL 允许为任何目的运行；私人修改无需公开（§2）。但若项目由公司/团队多人持有，是否“对内分发”需分析；跨法人/外包/外部测试者可能构成 convey。 |
| 把修改后的 APK 装到自己的多台设备、仅本人使用 | 一般不触发 | 同上。 |
| 把 APK 发给朋友、测试群、客户、应用商店用户 | **触发** | 须提供完整对应源码（含修改）、GPL 许可证、版权/修改声明；不能只给二进制。 |
| 把源码/修改版发到 GitHub/Gitee 或给同事继续开发 | **触发** | 源码分发同样受 GPL；须保留 LICENSE、版权声明、修改说明，衍生作品整体按 GPL-3.0-only。 |
| 把 Web 版部署到公网/公司内网供他人浏览器访问 | 很可能**触发**（前端 JS/CSS/HTML 被复制到用户设备） | 不是 AGPL 的“网络服务”条款，而是前端分发本身构成 convey。若能证明纯内部单一法人使用，风险较低；对外则应按分发处理。 |
| 把 GPL 后端代码部署为纯服务端 API（不向用户分发程序） | GPL 层面**不触发**网络 copyleft | 但 LeapMore 当前不是 AGPL；若未来要用 AGPL 代码则另论。LeapToHA（仓库外）的许可证本文未核实。 |
| 把 GPL 代码复制进 Flutter/其他项目，哪怕“只抄了几段” | **触发**（若被认定为衍生作品/包含受保护表达） | 代码、CSS、SVG 路径、注释、复制的大段结构都可构成受保护表达；一旦实质相似/复制，整个作品可能被要求按 GPL 发布。 |

### 4.3 分发时的具体义务（GPLv3 §4–§7、§10）

若以任何形式对外分发 LeapMore 及其衍生作品（包括 A 路线产出的 MG Go-for-MG）：

1. **附带许可证**：所有接收者都要收到 GPLv3 文本（可随源码/安装包提供链接+副本）；不得删除原有版权声明。
2. **标明修改**：修改版须显著标注“已修改”及修改日期/作者（§5a），保留原有版权声明与许可声明。
3. **整体以 GPL-3.0-only 授权**：修改后的整个作品（包括你新增的 MG 协议层、TS 数据层、UI 改写、脚本）须按 GPL-3.0-only 提供给接收者；不能把 MG 协议/签名常量/自研部分单独保留闭源，也不能对下游施加额外限制。
4. **提供完整对应源码（Corresponding Source）**：首选修改形式（TS/TSX/CSS/Java/Swift/ArkTS/C++ 源码、构建脚本、`package.json`/`pnpm-lock.yaml`、`vite.config.ts`、`capacitor.config.ts`、`scripts/`、原生工程生成脚本、测试等），而非仅压缩/混淆后的 JS。分发二进制（APK）时须以 GPL §6 方式提供源码（随附或书面承诺 + 可获取方式，通常用同一渠道提供源码包/仓库链接）。源码包必须对应**实际分发的二进制版本**。
5. **安装信息（§6，防“tivoization”）**：对“User Products”，若分发目标二进制并限制安装修改版（锁定引导、完整性校验、商店 DRM 等），须提供安装修改版所需的信息；Android 允许侧载通常可满足，但若接入应用商店 DRM、强制签名校验或“仅官方渠道安装”需评估。**Apple App Store 的分发条款与 GPLv3 存在广泛报告的冲突**（DRM/使用限制/安装限制）；LeapMore 采用 IPA 侧载而非 App Store，可能正与此有关；GPL-3.0 代码不要期待上架 App Store。
6. **不得附加限制**（§7/§10）：不得加“禁止商用”“禁止修改”“禁止再分发”“仅限个人/内部使用”等 EULA；不得用专利/技术措施限制用户行使 GPL 权利（§3 禁止以技术措施限制行使权利）；不得要求下游接受额外许可/保密条款。
7. **专利许可（§11）**：贡献者授予专利许可；不能以专利诉讼阻止他人行使 GPL 权利（除非对方先起诉）。
8. **无担保**（§15–17）；违反即终止授权（§8），首次违反有 30 天补正机会（须停止分发并按 §6 提供源码）。
9. **第三方组件**：React/Vite/Capacitor/three 等 MIT、hionic/GmSSL OkHttp 等 Apache-2.0 的版权与许可声明需保留（Apache-2.0 还要求 NOTICE 保留；本仓库未发现 NOTICE，需要自行补齐）；这些与 GPLv3 兼容，可与 GPL 代码一起分发，但不要把其原始版权声明删掉。

### 4.4 CSS / 图标 / 车图 / 截图是否受保护

| 对象 | 是否可能受版权/其他权利保护 | 复制风险与说明 |
|---|---|---|
| 源码（TS/TSX/Java/Swift/CSS） | 是（计算机程序、代码表达） | 复制/改写到 MG Go 会被认定为复制/衍生作品 → GPL 义务；即使“改写得不像”也可能构成实质性相似。CSS 也是代码，GPL 覆盖。 |
| CSS 设计令牌/布局思路（颜色、圆角、卡片+玻璃、四 Tab、大数字排版） | 通常**不单独受版权保护**（思想/功能/通用风格） | “借鉴风格”一般可以；但逐值照抄整套 CSS、复制类名/结构/阴影/滤镜组合，风险随相似度上升。 |
| `Icon.tsx` 128 个 SVG 路径、品牌图标 `leaplink-*` | 是（美术作品/图形作品、商标） | 复制 SVG 路径/PNG 高概率侵权；LeapMore 名称与图标不得用于 MG Go（商标/混淆/不实来源）。 |
| 车图（`c10-demo.png` 等）、3D 车模/场景 webp、`marketSnapshot.json` 官方车型/颜色数据 | 可能是零跑/第三方的著作权、商标、数据库权益 | GPL 不能覆盖第三方素材；**不要复制**；MG Go 也不要用零跑车型图片。 |
| `docs/screenshots/*.png`（含真实界面+车图） | 是（截图作为整体、所含车图/品牌） | 不要复制到 MG Go README/设计稿/宣传；截图只可作内部参考；公开引用需授权。 |
| `docs/wechat-reward.png`、README 文案、backend 文档 | 是 / 许可范围不明确（README 说“项目代码”GPL） | 不要复制文案/QR/文档；不要沿用“LeapMore”名称与来源暗示。 |
| 字体（系统字体栈） | 否（系统字体） | 用本机系统字体即可；不要打包未授权字体。 |

**视觉风格模仿的边界**：版权保护的是具体表达，而不是“深色玻璃卡片 + 大数字 + 四 Tab”这种通用风格/功能布局；因此“参考 LeapMore 设计”（学它的信息层级、卡片节奏、玻璃质感、动效）本身风险较低。但（a）**像素级复刻、逐屏照抄布局 + 素材**会显著提高“实质性相似”风险；（b）苹果/安卓图标、品牌名、标识会触发商标/仿冒/不正当竞争；（c）若产品名称、外观、图标、宣传造成来源混淆（中国《反不正当竞争法》第六条等），即使代码是原创也可能被追责；（d）LeapMore 虽是较知名开源项目，仍可能主张著作权/混淆。最稳妥：**学设计语言，不抄表达，做出有 MG 品牌辨识度的原创实现**。

### 4.5 内部使用 / 不公开分发：是否就没有义务

- **严格“自己用、不传给别人”**：GPLv3 主要约束“convey”，私人运行/修改不要求开源，风险最低。这与 MG Go README 的定位（“仅供车主本人只读研究与个人使用”“不要公开分发 APK/IPA”）在事实上吻合。
- **但“内部”边界要划清**：
  - 一个人/一台设备/一个法人内部少数人使用，通常仍可视为内部；但**“公司内部”若包含员工、外包、关联公司、客户、测试群**，则可能是向“其他方”分发，触发源码义务。
  - 把 Web 版放在公司内网供同事浏览器访问，前端文件已被复制到他人设备，应按分发谨慎处理。
  - 把源码/安装包放到公司 Git、共享盘给同事，亦同。
- **对 MG Go 的现实含义**：MG Go 本身面向“不公开分发”，所以若走 A 路线且只自用，GPL 的最坏后果暂时不会发生；但这只是把风险延后。一旦要分享 APK、发测试包、开源或上架，**整个应用（含 MG 协议/签名实现）必须按 GPL-3.0-only 公开**；对一个“非官方、只读、协议敏感”的 MG 工具，这通常不可接受。**若目标是“公开/商业/上架”，A 路线必须放弃，或取得 LeapMore 版权人的另行授权（当前仓库无 CLA/联系方式，实际不可行）**。
- **MG Go 当前没有 `LICENSE` 文件、git 无提交**：默认“保留所有权利”。若把 GPL 代码并入并分发，作者需先把 MG Go 部分也按 GPL-3.0-only 授权（因为它是同一衍生作品的一部分）；若想闭源，就不能复制任何 GPL 代码（包括 CSS/SVG）。此外，MG Go 若有其他贡献者，需要他们同意 GPL 授权。

### 4.6 商业 / 上架限制

- **收费/商业使用**：GPL 允许；但用户/购买者同时获得源码与再分发权，竞争对手可合法复用你的 MG 适配代码（须遵守 GPL）；不能以“SaaS/闭源”方式阻止。
- **Google Play / 国内安卓商店**：GPL 代码理论上可上架（须随附源码/开源、保留声明、不附加限制、满足商店政策与本地法规/软件著作权要求）；但需注意商店 DRM/签名/更新机制与 GPLv3 的兼容性、网络/隐私合规，以及 MG ToS 本身对第三方接入的限制（MG Go README 明确“不要上架应用商店”）。**国内商店要求软件著作权/ICP 等，与 GPL 的“必须允许再分发源码”并不矛盾，但需要把 GPL 合规纳入材料**。
- **Apple App Store**：GPLv3 与 App Store 条款普遍认为不兼容（DRM/使用限制/安装限制/反规避）；不建议把 GPL 代码放进 App Store 分发的 iOS 应用。若改走 GPL 例外/双许可或替换为 Google Play/侧载，需要单独法律评估。LeapMore 自己选择 IPA 侧载而非 App Store。
- **闭源商业产品**：如果 MG Go 未来要做闭源/商业/付费闭源，**A 路线完全不可用**；B/C 路线（clean-room、不复制 GPL 代码）才可行。MG Go 若要商业化，还需另行处理 MG 商标/数据/ToS 等问题（超出本文范围）。
- **“GPL 传染范围”**：与 GPL 代码在同一进程/同一 App 内组合的 MG 协议层、UI、原生胶水通常被视为同一衍生作品；只有独立进程/独立程序的“聚合”（aggregation）可能不被视为衍生，但不要用“后端独立进程”来规避——前端/数据层仍与 GPL 代码紧密结合。拿不准时假定整包 GPL。
- **实际合规成本**：源码发布流程（源码包/构建脚本/依赖声明/可复现构建）、LICENSE 与 NOTICE、修改说明、App 内“关于/许可证”页、第三方素材清理、CI 许可证扫描、制品与源码版本对应审计；这些都会增加每次发版的工作量。GPL 本身不禁止收费，但**真正麻烦的是源码公开与品牌/合规**。

### 4.7 建议：以 clean-room 规避，同时承认边界

**推荐做法（路线 B/C）**：

1. **零复制原则**：不复制任何 `.ts/.tsx/.css/.java/.swift/.ets/.mjs` 代码片段、CSS 规则/令牌组合、SVG 路径、图标/logo/车图/截图/文案/测试夹具/JSON 数据；MG Go 用 Flutter 重新实现视觉，从公开**截图、README、交互体验**抽象设计目标。
2. **Clean-room 流程**：
   - 由未阅读 LeapMore 源码的设计/实现者（或严格隔离的成员）编写**需求/设计规格**：页面清单、信息架构、视觉目标（可用自己的语言描述：“大圆角卡片、无描边、柔和阴影、玻璃底栏、大数字排版、横滑 Tab、侧滑返回”等），不包含任何源码/CSS/类名/路径数据。
   - 实现者只看设计规格 + MG Go 数据模型/Brand，不看 `/tmp/leapmore`；由代码审查/自动化扫描确保没有复制。
   - 因为**本文作者已阅读 LeapMore 源码**，建议实现阶段不要让同一成员同时承担“读源 + 写代码”；本研究文档只作为事实/风险参考，不作为实现蓝图拷贝。保留设计规格/评审记录以证明独立创作。
   - **重要**：clean-room 是降低“复制”证据的手段，不是绝对免责——如果成品的视觉表达与 LeapMore 高度相似，仍可能被主张实质性相似/不正当竞争；因此要**做出可辨识的原创差异**（自有品牌、图标、配色微调、排版/组件细节、插画/车形、文案、动效节奏），而不是像素级复刻。
3. **可借的“思想”**（相对安全）：四 Tab/车辆主页信息架构、Hero 车辆区 + 状态指标 + 大卡片、底部玻璃/胶囊 Tab、月/周统计的大数字与迷你图、分段切换、底部弹层、下拉刷新、横滑/侧滑返回、底部导航层级、空态/加载态设计方法。
4. **不要借的“表达”**：具体源码/CSS 值/类名/滤镜参数；`Icon.tsx` SVG 路径；`leaplink-*` 品牌与图标；车图/3D 模型/场景图/截图；`marketSnapshot.json` 及其零跑数据；README/文档文案；`wechat-reward`；测试代码；关闭页/关于页的贡献者名单/文案。
5. **许可与归属**：MG Go 自研代码可自行决定许可（当前无 LICENSE；若想开源可选 GPL-3.0/Apache-2.0/MIT 等，但与其他代码的兼容性需核对）；若**任何**受 GPL 保护的代码/素材进入仓库，就必须把整个分发产物按 GPL-3.0-only 合规，并发布完整对应源码。可在 CI 加“禁止 /tmp/leapmore 路径与特征字符串”扫描、LICENSE 清单检查、素材来源清单。
6. **商标/素材**：不使用 “LeapMore”“LeapLink”“L+” 等名称/标识；不使用零跑/名爵官方车图、logo、App 图标；用 MG Go 自己的 `MgGoMark`、青绿+暖橙品牌、原创车辆剪影/插画（现有 `design/icon/` 与 `lib/ui` 资产已自研）；README 只链接 LeapMore 公开仓库作“设计参考”，不放其截图。
7. **如确实要复用少量 GPL 代码**（不推荐）：先把 MG Go 按 GPL-3.0-only 整体授权、保留 LICENSE/版权/修改说明、提供完整源码下载、删除任何与 GPL 冲突的条款与 DRM/商店限制、清理第三方素材、由律师审阅；且**不要上 App Store**。这不是“合规捷径”，是换了一种产品形态。

---

## 5. 三条路线对比

> 工期均为**单人**、熟悉代码库、含自测的粗估（±40%）；不含法务/上架/应用商店流程、不含 MG 协议逆向、不含新后端。基准：MG Go 现 25.1k 行 Dart（UI 13.2k、services 8.3k、state 1.5k、models 1.2k）+ 15 个测试文件 8.4k 行，已有 17 张真机截图、Flutter 3.50.4；LeapMore 43.1k 行 TS/TSX/CSS + 23k 原生 + 33.7k 测试。

| 维度 | **A. 直接 fork LeapMore（React/Capacitor）改 MG 数据** | **B. 保留 MG Go Flutter，clean-room 重做 LeapMore 风格 UI** | **C. 只迁移部分界面/主题**（如主题令牌 + 主壳 + 车辆首页 + 统计页） |
|---|---|---|---|
| 内容 | 以 LeapMore 仓库为基线，删零跑功能，TS/React 重写 MG 协议/状态/存储，改 Android 等 | 保留 Flutter 全部数据/状态/DB/测试；按 LeapMore 设计语言重写 UI 层与主题；数据仍只读 | 在 B 基础上只做视觉令牌、主壳（底栏/转场/手势）、车辆首页、能耗/统计 1–2 页；其余页面先保留旧版或后续再改 |
| 优点 | ① 现成完整 UI/交互/动效/原生能力；② Web 预览、浏览器演示、Android debug 实测可构建；③ 若 MG 未来补齐行程/控车/地图/蓝牙，可直接复用其架构；④ 可参考/合并上游演进（需持续处理 GPL 与冲突） | ① 保留已验证的 MG 协议（loginV2/令牌/签名/6 接口）与真实核对结论，不重复逆向；② 保留 SQLite/备份/隐私/单次登录等安全不变量与测试；③ 单一 Flutter 栈，Android/iOS 可继续；④ 可逐页逼近 LeapMore 视觉，风险可控；⑤ 不触发 GPL；⑥ 工期最短、质量风险最低 | ① 最快看到“LeapMore 感”；② 改动面小、可回退；③ 不影响现有功能与测试；④ 可先验证 Flutter 能否做出玻璃/动效质感，再决定是否投入 B；⑤ 许可风险低 |
| 缺点 | ① **数据严重不匹配**：控车/行程/地图/3D/充电明细/费用/小组件/蓝牙全部要删，页面会“空壳化”，LeapMore 最好看的部分用不上；② 需重写 TS 协议层（4.4k 行云端 + 1.36k context 等）且与 Dart 版双维护；③ 需删 ~23k 原生代码与 16 项权限，保留少量安全存储也要改；④ 需替换所有品牌/图标/素材/测试/CI/发布；⑤ **GPL 高义务**（见 §4）；⑥ 工程体量大（43k+ 行）、耦合深（`LiveClient`、`context` 巨型文件），清理成本高；⑦ Flutter 现有代码与测试全部作废/重写；⑧ 用户已有的 MG 栈经验/验证资产浪费 | ① 无法 100% 复刻 Web/CSS 的质感与全部动效（玻璃模糊、WebGL 折光、View Transitions、原生 iOS 标签栏、AMap 滤镜等），需要 Flutter 手工近似；② 改动 UI 面大，需重做设计系统/组件/截图/真机回归；③ 没有车图/3D/地图/控车，LeapMore 的“车”视觉必须原创替代；④ 需要美术/设计投入（自有图标/插画）；⑤ Flutter 的玻璃/模糊在低端 Android 有性能风险；⑥ 若设计不当，容易变成“有形无神”的模仿 | ① 页面风格割裂（新旧并存），需设计过渡方案；② 最终要达到“完全参考”仍要走 B；③ 主壳/底栏改动可能影响现有 5 Tab 导航、测试与截图基线；④ 只做部分页时需要额外的导航/兼容层；⑤ 若选错 IA（4 vs 5 Tab），返工成本高 |
| 工期（粗估） | 只读 MVP 4–6 人周；打磨 6–10 人周；含重写 UI/状态/DB/协议/原生/测试/CI；若保留 LeapMore 原生功能但无数据→空壳，不划算 | **4–7 人周**（设计令牌/主题 3–5d；主壳/手势/转场 4–7d；组件 4–7d；5 个 Tab 全部页面 10–15d；真机/截图/回归 4–6d；可压缩到 3–5 人周若只求主要页面） | **2–3.5 人周**（令牌 2–3d；主壳/底栏/手势 3–5d；车辆首页 4–6d；能耗/统计 4–7d；截图/真机 2–3d）；后续按页扩展至 B |
| 许可风险 | **高**：衍生作品整体 GPL-3.0-only；对外分发须完整源码（含 MG 协议/签名实现）；App Store 不可行；素材/车图/图标不属可自由复用；与 MG ToS“不要公开分发”冲突；若闭源/商业则不可行 | **低**：不复制代码/CSS/图标/车图/截图/文案；只借鉴公开设计思想与视觉风格；自研实现；残余风险为“视觉过于近似/不正当竞争/商标”与个别元素误抄 → 通过原创差异+clean-room 记录+审查控制 | **低**：同 B；且改动面小，误抄概率更低；仍需避免复制 LeapMore 图标/车图/截图/品牌与 CSS |
| 维护成本 | **高**：React/Capacitor/native/TS 协议/CI/发布全重写；上游更新合并冲突；两套协议实现（Dart+TS）漂移；权限/安全/隐私持续审计；GPL 源码义务每次发版 | **中**：单一 Flutter 代码库，数据/协议/DB/测试原样保留；新增 UI/主题/组件长期维护；Flutter 渲染性能/组件一致性需持续打磨；无 GPL 负担 | **中低**：仅在现有 Flutter 上增改，数据层零改动；但需处理新旧 UI 并存与后续收口；可平滑转 B |
| 适用前提 | 若 MG 有与 LeapMore 等价的完整数据源（行程/控车/地图/蓝牙/后端），且团队接受 GPL 与 React/Capacitor 栈 | 认可“借鉴设计语言而非复制代码”；目标仍是 Flutter 单栈、只读、不公开分发/或愿意作为内部工具；愿意投入 UI 设计与 Flutter 适配 | 想快速看效果/低风险试水；先用首页+统计验证视觉方向，再决定是否全量 B |
| 对“完全参考 LeapMore”的满足度 | 视觉/交互最接近（因为直接复用），但受数据限制后真正能保留的页面少，实际“像”的程度有限；且要承担 GPL | 可做到“神似”（布局/节奏/玻璃/动效/大数字），非逐像素复刻；需要自制车形/插画与品牌；可覆盖 MG 数据能支撑的全部页面 | 在覆盖的页面里“神似”；其余页面维持 MG Go 现状，整体不完全统一 |

**补充判断**：

- **A 并非“省事”**：LeapMore 真正值钱的代码（BLE 钥匙、录制、控车、3D、后端、小组件、原生）恰恰是 MG 用不上、必须删的部分；而对 MG 有用的部分（只读聚合、诚实空态、单次登录、本地 SQLite、隐私）LeapMore 大多没有或要重写。等于**付费买了 80% 不需要的功能，还要自己重写 60% 的关键路径**。
- **B 的核心工作量在 UI/设计系统**，而不是协议；MG Go 已把最难的协议、签名、存储、隐私、真机截图与 QA 做完。B 的风险是“Flutter 能否做出 LeapMore 质感”，应先用 C 的 1–2 页原型验证再全量投入。
- **C 是 B 的第一步**，不是“凑合方案”；把 C 定义成“设计令牌 + 主壳 + 车辆首页 + 能耗/统计 + 动效”可以在 2–3 周内产出可对比截图，为 B 的设计/工期提供真实数据，且不需要触碰数据层。

---

## 6. 推荐与下一步验证清单

### 6.1 推荐（明确）

1. **不走 A（不 fork LeapMore 代码）**。理由：GPL 义务与 MG Go 的“不公开分发/非官方只读”定位冲突；LeapMore 的差异化能力在 MG 数据上无可映射；重写成本 4–10 人周且需要长期双栈/双协议维护；现有 MG Go 的协议、存储、测试与真机验证会全部作废。除非出现新前提（MG 开放行程/控车/地图等数据、团队决定全面转 React/Capacitor 并接受 GPL 开源），否则不启动 A。
2. **走 C → B：保留 Flutter，做“LeapMore 设计语言、MG 数据与品牌”的 clean-room 重写**。
   - **Phase 0（1–2 天）**：确定目标信息架构（建议 4 Tab「车辆 / 能耗 / 记录 / 我的」，或保留 5 Tab 并将「车况」并入车辆首页；由产品/设计 owner 拍板），输出“MG 数据可支撑的页面清单 + 禁做清单”。
   - **Phase 1（C，约 2–3.5 人周）**：设计令牌（颜色/圆角/阴影/字号/间距/玻璃配方）→ 主壳（底栏、横滑/侧滑返回、转场、下拉刷新、底部弹层）→ 车辆首页（Hero + 状态 + 胎压 + 只读卡）→ 能耗/统计（总览、趋势、分布、驾驶、充电）。**禁止使用 LeapMore 的 CSS/图标/车图/截图**；车形图、插画、图标、色彩体系用 MG Go 自研/原创。
   - **Phase 2（B，约 2–4 人周增量）**：统一其余页面（记录、设置、登录/欢迎、车辆管理、诊断/关于）到同一设计语言；补动效、可访问性、低端机性能、截图回归；清理旧 UI 与代码。
   - 每阶段产出对比截图（不是与 LeapMore 像素对齐，而是设计目标验收：卡片节奏、Hero、玻璃、手势、字体层级、深/浅色一致）。
3. **许可与素材**：
   - 不复制任何 LeapMore 代码/`CSS`/SVG/图片/截图/文案；MG Go 仓库不引入 GPL 文件。保留本研究文档作为参考来源记录；实现阶段让未读源码的成员按设计规格编码（clean-room），并做一次“相似度/来源”审查。
   - 明确 MG Go 自己的许可证（当前无 LICENSE）；若未来公开，建议独立决策（例如自有代码选 GPL-3.0 或 MIT/Apache-2.0，取决于是否愿意被再分发）；**只要接触 GPL 代码就必须整包 GPL-3.0-only，不能混用闭源条款**。
   - 不使用 LeapMore 名称/Logo/车图/零跑商标；不使用零跑/名爵官方图片（MG Go 现有自研图标与车辆插画继续用）；如需“LeapMore 风格”，在 README 仅链接其公开仓库并注明“设计参考”。
   - 如要公开分发/上架：先解决 MG ToS/合规与软件著作权/隐私政策，再谈 GPL/开源；不要上 App Store（若含 GPL）或按 MG ToS 禁止分发的要求执行。
4. **如果最终仍想走 A**：先由决策者书面接受“整包 GPL-3.0-only + 公开源码 + 移除零跑功能 + 重写协议/UI/native”的后果，并做 Phase A0 的可行性验证（见 6.2 中 A 相关项），再决定是否投入；否则不要开启。

### 6.2 下一步验证清单（真实问题，先验再投入）

**产品/数据（决定“能参考多少”）**

- [ ] **IA 决策**：4 Tab（车辆/能耗/记录/我的）还是保留 MG Go 5 Tab？「记录」在 MG 语义下是“原始记录/同步”还是取消？「车况」是否并入车辆首页？由设计/产品 owner 输出逐页映射（LeapMore 页面 → MG 字段 → 可用/不可用/空态）。
- [ ] **逐字段核实 MG 数据能否支撑 LeapMore 卡片**：用真实 MG07 响应（已核对 2026-12-30）与示例数据逐项确认：胎压四轮/温度/门锁/车窗/后备箱/在线/充电/空调/剩余充电分钟/充电功率是否稳定；`EnergyDay` 是否有足够日粒度字段画趋势/驾驶/充电图；`EnergyBreakdown` 在真实模式是否可用（若为空须按 MG Go 现有空态）；确认“无逐次行程/GPS/逐条充电/费用/电价”是产品边界而非实现缺失。
- [ ] **跨车型验证**：MG Go 仅在 2026 款 MG07 纯电上完成真实只读核对；确认目标车型（MG 全系、混动 `dmh*`/`oil*`）字段差异与空态，再决定首页/统计卡片对全系是否成立。
- [ ] **是否仍坚持“只读”**：与用户/lead 确认不逆向 MG 控车/定位/行程写接口、不做后台高频轮询、不增加蓝牙/小组件/自动签到；若产品想要 LeapMore 的控车/行程，明确告知当前不可行，而不是用演示数据替代。
- [ ] **视觉验收口径**：把“完全参考 LeapMore”转成可验收项（Hero 布局、卡片阴影/无描边、玻璃底栏、四 Tab 节奏、大数字排版、横滑/侧滑、弹层、深浅色、动效时长），而不是“逐像素一致”；同时列出 MG Go 必须保留的诚实标注（示例数据、接口未提供、隐私脱敏、只读声明）。
- [ ] **品牌/素材**：确认 MG Go 图标/车形插画/配色是否沿用现有青绿+暖橙（有助于与 LeapMore 形成差异并降低相似风险）；确认不使用 LeapMore logo/截图/车图/字体；确认不使用零跑车图与车型数据。

**技术/构建（决定 C/B 能否落地）**

- [ ] **Flutter 基线**：用本机 Flutter 3.50.4 复跑 `flutter test` 与 `flutter build apk --debug`，记录基线耗时/体积；确认 Android SDK 36 / NDK 28.2.13676358 与当前环境可用（MG Go 已有 `dist/` APK，可作对照）。
- [ ] **Flutter 视觉能力原型**（C 阶段第一周）：在真实设备/模拟器上验证：① 背景模糊玻璃底栏/卡片（`BackdropFilter`/`ImageFiltered` 性能）；② 横向 Tab 跟手 + 回弹 + 页面快照；③ 侧滑返回；④ 底部弹层拖拽；⑤ 大数字排版/图表重绘；⑥ 深/浅色与 `prefers-reduced-motion` 等价实现；⑦ 低端 Android 帧率。**若玻璃性能不达标，调整配方（半透明渐变/噪声替代）**。
- [ ] **手势与可访问性回归**：现有 MG Go 的 5 Tab/IndexedStack/返回键行为若改为 4 Tab 横滑，需验证 Android 返回键、Tab 语义、TalkBack、字号放大、小屏 320dp、横屏/折叠屏（若有）。
- [ ] **截图/视觉回归**：建立 golden 或脚本截图（现有 `design/screenshots` 的 17 张为基线）；C/B 每阶段对比，确保示例数据、真实缓存、隐私模式、空态都覆盖。
- [ ] **目标端**：确认只做 Android 还是也要 iOS（Flutter 可编 iOS 但本机无 Xcode；当前 MG Go 仅 Android 交付）；不引入 LeapMore 的鸿蒙栈。
- [ ] **备份/数据兼容**：若改 IA/路由，确认 `mg07-assistant-backup` JSON 仍可导入，SQLite 数据与隐私模式不回归；不引入 LeapMore IndexedDB schema。

**如果仍评估 A（只做最小验证，不先投入）**

- [ ] 复现 Android 构建：在可访问 Google Maven 的网络上，用 **JDK 21 + 本机 Android SDK 36** 从干净 clone 跑通 `pnpm native:android` → `./gradlew :app:assembleDebug`（本机已验证通过，需在团队常用环境复现）；再验证 `assembleRelease` + 签名 + 安装到模拟器/真机；记录 APK 大小与启动/内存。
- [ ] 把 MG 协议层用 TS 重写的最小闭环：`loginV2` → `getOutSideServiceToken` → 车辆/车况 → 6 个聚合接口，使用 Dart 测试向量对齐签名与字段归一化；评估 3–5 天能否完成（本报告估算 5–8 天含测试）。
- [ ] 原生裁剪清单演练：从生成工程中删除 BLE/录制/小组件/签到/后端等插件与 Manifest 权限后，确认仍能 build、启动、示例模式不联网；检查 APK 体积/权限/隐私声明。
- [ ] 若仍打算对外分发：由律师确认 GPL-3.0 源码义务与 MG ToS/素材/商标；明确是否上架（Android/App Store）；测量“源码公开（含 MG 签名实现）”是否可接受；不能接受则终止 A。

**许可/合规**

- [ ] **法律意见**：就 GPL-3.0-only 义务、内部使用边界（员工/外包/关联公司/测试群）、Web 前端分发、App Store 兼容性、中国反不正当竞争/商标、MG ToS 与公开分发限制，咨询执业律师；本文只是工程判断。
- [ ] **MG Go 自身许可/权属**：确认 MG Go 代码的作者/贡献者与期望许可（当前无 LICENSE、git 无提交）；若未来开源/分发，先确定版权归属与许可证；若引入任何第三方素材/代码，做许可证与来源清单。
- [ ] **Clean-room 证据包**：设计规格、评审记录、实现者未读 LeapMore 源码的声明、无复制扫描（哈希/字符串/类名）、素材来源清单；避免把 LeapMore 的截图/代码贴进 MG Go 的仓库、设计稿、README、宣传或测试夹具。
- [ ] **商标检索**：`LeapMore`/`L+`/`LeapLink` 与零跑/名爵标识的使用边界；MG Go 名称/图标是否需检索（如需公开/商业化）。
- [ ] 若未来任何代码/素材来自 LeapMore：按 §4 执行（整包 GPL-3.0-only、LICENSE/版权/修改声明、完整对应源码、安装信息、无附加限制、第三方 NOTICE、App Store 避让），并重新评估产品是否仍符合 MG Go 定位。

---

## 7. 事实 / 推断 / 未验证

### 7.1 事实（本机或文件直接可证）

- 仓库地址/版本/许可：`MiRaToo/LeapMore`、v0.2.5 Build 43、commit `326d01e`、`GPL-3.0-only`、根 `LICENSE` 为 GPLv3 文本；本地 git 1 个提交、tag `v0.2.5`；无逐文件版权头/NOTICE/CLA 记录（`grep` 结果）。
- 代码规模与结构：`src` 301 个 TS/TSX/CSS，43,131 行；`native` 约 23k 行、176 文件；`tests` 171 文件/33,744 行；70 个 `.test.ts`、42 个 `browser-*.mjs`、12 Swift/4 Java/10 Python/15 Android 仪表测试；`App.tsx` 48 条 Route；4 个一级 Tab；依赖版本与 `engines`/`license`/`private` 字段（`package.json`）。
- 本机运行/构建：pnpm install 29s；`pnpm test` 437/437 pass；`pnpm build` 成功（dist 7.2 MB、69 文件；主 JS 1,284.94 kB gzip 443.77；CSS gzip 66,546 B）；dev server 5175 可用；`browser-demo.mjs` 退出 0、`errors: []`；`pnpm native:android` 生成 Android 工程；JDK 21 下 `assembleDebug` 成功（2m40s、APK 12 MB）；JDK 17 不满足 Capacitor 8（Java 21）要求；无 Xcode/DevEco。
- 本机初始无 pnpm/corepack、无全局 Java；已有 Android SDK 36/build-tools 36.0.0/NDK 28.2.13676358/emulator；Node 26.15.1。
- Android 生成工程配置：AGP 8.13.0、Gradle 8.14.3、compile/targetSdk 36、minSdk 24、appId `com.leapmore.app`、Manifest 权限/服务/接收器清单（见 §2.4）、3 个官方 Capacitor 插件 + 9 个自注册插件、5 种小组件、12 个 QS 磁贴。
- 平台能力存在性：`src/data/cloud`（4,431 行）、`data/backend`（2,018 行）、`data/ha`（3,142 行）、`native/android`（8,092 行，含 BLE/录屏/小组件/签到/后端/下载插件）、`native/ios`（7,231 行）、`native/harmony`（4,764 行）；`LiveClient` 请求 `carownerservice`、`appremotectl`、`carpicture/key`、`carpicture/3d/key`、`drivingrecord`、`charge/daily/detail/page` 等；`marketSnapshot.json` 来源含 `leapmotor.cn`/阿里云 OSS；README 宣称自建 HA/魔搭/Docker 后端、自动签到、3D 等。
- MG Go 现状：25.1k 行 Dart（40 文件）；15 个测试文件 8,433 行；协议仅只读 `loginV2`/`getOutSideServiceToken`/`queryMappingData`/六个 `/cid/*` 聚合接口；车况与能耗字段清单（§3.1）；无逐次行程/GPS/充电明细/控车/后台记录/3D/后端；真实账号 UI 端到端仍待用户复测；真实模型仅 MG07；README 明确“不要公开分发 APK/IPA、不要上架应用商店”；仓库无 LICENSE、`git log` 无提交。
- 依赖许可：React/Vite/three/Capacitor/@noble/hashes/fflate/jsencrypt/blueimp-md5 为 MIT；hionic 为 Apache-2.0；GmSSL Apache-2.0；OkHttp Apache-2.0；BouncyCastle MIT。
- 证据文件：`/tmp/leapmore-pnpm-install.log`、`/tmp/leapmore-test.log`、`/tmp/leapmore-build.log`、`/tmp/leapmore-browser-demo.log`、`/tmp/leapmore-native-android.log`、`/tmp/leapmore-gradle.log`、`/tmp/leapmore-gradle-retry.log`、`/tmp/leap-screenshots/`（实验结束前留存）。

### 7.2 推断（有依据但非直接实测）

- **工期估算**（A 4–6/6–10 人周；B 4–7 人周；C 2–3.5 人周）基于代码体量、耦合度与功能删改范围，未做团队速率实测，误差约 ±40%；设计/评审/法务/上架时间不计。
- **A 路线会“空壳化”**：由能力映射表推断，真正可保留的 LeapMore 页面主要是车况 + 月度聚合统计；行程/地图/控车/3D/小组件/蓝牙/后端必须删除。若产品愿意只看这几页，A 的视觉完整性仍不如直接 B（因为车图/3D 是 LeapMore 首页主体）。
- **GPL 到期/传染范围**：按 GPLv3 通常解释（整包衍生作品 GPL、非 AGPL 无网络条款、App Store 不兼容、内部使用边界）推断；具体到“公司内部/外包/测试群”是否构成 convey、以及“clean-room 能否完全免责”需律师个案判断，本文不保证。
- **素材权利**：`docs/screenshots`、`c10-demo.png`、`marketSnapshot.json`、`leaplink-*` 推断为作者/零跑/第三方权利，不属于可自由复用的 GPL 代码；README 只写“项目代码按 GPL-3.0-only”，未逐一列明素材许可，保守按“不可复制”处理。
- **Flutter 可复刻程度**：Flutter 可用 `BackdropFilter`、`CustomPainter`、`AnimationController`、`PageRoute`/自定义手势实现大部分视觉与交互；但 CSS 的 `backdrop-filter`、View Transitions、WebGL 折光、原生 iOS UIKit 标签栏、iOS 系统级动效无法 1:1 复刻，推断“可神似、难像素级”，需 C 阶段原型验证性能与手感。
- **“参考设计”风险**：通用布局/风格思想一般不受版权保护，但像素级复刻、使用其图标/车图/截图/品牌会提升风险；clean-room 能降低但不能完全消除“视觉实质性相似/不正当竞争”主张；推断“原创差异 + 无素材复制 + 记录留痕”是相对稳妥方案。
- **MG 数据无逐次行程/控车**：依据 MG Go 现有协议文档/模型与 README，推断 MG Live 当前只读接口面有限；未穷举 MG 其他未公开接口，也不建议去逆向写接口。
- **Android 构建网络问题**：首次 TLS 握手失败与镜像后成功，推断为网络/代理环境对 `dl.google.com` 的干扰，非代码缺陷；未确认具体根因（可能是 TLS 指纹/HTTP2/代理策略），但“JDK 21 + SDK 36 + 可访问 Maven 仓库”应可构建。
- **“本机只有 JDK17”** 与任务书一致，但不够：任务提到 JDK17，实测 LeapMore 需要 JDK21；MG Go Flutter 侧仍用 JDK17（参见其 README）；如团队同时维护两者，需要并存 JDK17（MG Go/Flutter）与 JDK21（LeapMore/若做 A）或统一升级。

### 7.3 未验证 / 不确定

- **Android APK 未安装运行**：`app-debug.apk` 已构建但未装到模拟器/真机；未测试启动、3D/地图/蓝牙/小组件/签到/录制/后端/推送、WebView 兼容性、性能/内存/耗电、离线、权限弹窗、release 签名与混淆。`assembleDebug` 只证明编译/打包成功。
- **release 构建未验证**：`assembleRelease` 未执行；README 要求自行签名；`minifyEnabled false` 未改；未验证与 GPL 安装信息/商店要求。
- **iOS/鸿蒙未构建**：本机无 Xcode 26/iOS 26 SDK/Ruby xcodeproj/GmSSL 构建；无 DevEco/API 26/OpenSSL 3.5.4；README 的 iOS/鸿蒙能力（原生标签栏、WidgetKit、App Intents、HAP 卡片等）仅按源码/README 归纳，未运行验证。
- **只跑了 `browser-demo.mjs`**：其余 41 个 `browser-*.mjs`（后端/HA/蓝牙/小组件/升级/同步/多端等）未跑；`pnpm test:pair`/`python check_app_contract.py` 需外部 `ha-leapmotor-cn` 与 Python 依赖，未执行；437 单测已全跑。
- **未 clone/分析 `ha-leapmotor-cn`（LeapToHA/魔搭/Docker 后端）**：其代码规模、许可证、协议、部署工作量未核实；本文对后端的删除/替代估算仅基于 LeapMore 侧代码（`data/backend`、`data/ha`）与 README。
- **未与真实零跑账号/车辆联调**：登录、短信、遥控、BLE、车图/3D 云端素材、HA 配对、录制、签到等均未实测；对零跑接口稳定性、账号封控/风控后果未评估。MG 侧也仅有现有团队的真实只读核对结论，本文未复测。
- **未验证 MG 全部车型/年款**：MG 协议文档与真实核对仅 MG07 2026 纯电；其他车型字段/空态未知；会影响 B/C 的页面设计。
- **未评估营销/社区/合规生态**：LeapMore 的官网、魔搭部署、夸克网盘、GitCode 同步、iOS SideStore/LiveContainer、Apple 签名、国内开源合规等未验证；也未查 LeapMore 上游最新提交/issue/贡献者，仅基于本地 1 个提交快照。
- **法律结论未验证**：GPL 与 App Store 兼容性、内部使用界限、clean-room 免责、反不正当竞争/商标、MG/零跑用户协议对第三方工具的限制，均未取得律师意见；`LeapToHA` 等外部项目许可证未核实；`docs/`/品牌素材许可归属不明确。
- **Build 网络根因未确认**：首次 Gradle 对 Google Maven 的 TLS 握手失败原因未深挖；镜像改动的实际影响（是否原生 `google()` 在别的网络可用）未验证；未尝试默认仓库+TLS1.2（即不换镜像）是否可成功，因此不能把失败归因确定到“必须用镜像”。
- **`/tmp` 证据持久性**：实验产物在 `/tmp`，系统重启/清理后可能丢失；若需长期审计，请转存到 MG Go 仓库外或内部归档（本文已摘录关键数字；不要将 `/tmp/leapmore` 的源码/素材复制进 MG Go）。

---

## 附录 A：本机实验命令与结果（可复现）

```sh
# 环境
node -v                      # v26.15.1
npm -v                       # 11.21.3
# 本机无 pnpm/corepack/全局 java；临时安装 pnpm 11.25.0：
npm install --prefix /tmp/pnpm-tool pnpm@11.25.0 --no-audit --no-fund
export PATH=/tmp/pnpm-tool/node_modules/.bin:$PATH

cd /tmp/leapmore/app
pnpm install --frozen-lockfile      # 29s，node_modules ≈ 244 MB
pnpm test                           # 437 tests / 437 pass / 0 fail（约 7.9s）
pnpm build                          # 12s；dist 7.2 MB / 69 文件
pnpm dev --port 5175                # http://127.0.0.1:5175/
# 无头 Chrome 159 + CDP 9337：
node tests/browser-demo.mjs         # exit 0, errors: []；截图：/tmp/leap-screenshots/

pnpm native:android                 # 生成 /tmp/leapmore/app/android
# 下载 Temurin JDK 21 到 /tmp/jdk21（约 191 MB）；本机只有 ~/.toolchains/jdk17
export JAVA_HOME=/tmp/jdk21/Contents/Home
export ANDROID_HOME=$HOME/Library/Android/sdk ANDROID_SDK_ROOT=$HOME/Library/Android/sdk
cd /tmp/leapmore/app/android
./gradlew :app:assembleDebug        # 首次：TLS 握手失败（dl.google.com）
# 把生成的 build.gradle 的 google()/mavenCentral() 换成阿里云镜像 + TLS1.2 后：
./gradlew :app:assembleDebug -Dhttps.protocols=TLSv1.2
# → BUILD SUCCESSFUL in 2m 40s；app/build/outputs/apk/debug/app-debug.apk（12 MB）

# 只读核对（实验后）
git -C /tmp/leapmore status --porcelain    # 空：未修改受版本控制文件
```

**本机环境要点**：Android SDK `~/Library/Android/sdk`（platforms 34/35/36、build-tools 36.0.0、NDK 28.2.13676358、emulator、system-images、cmdline-tools latest）；JDK 17 位于 `~/.toolchains/jdk17/Contents/Home`；无 Xcode（`xcodebuild` 报只有 Command Line Tools）；无 DevEco Studio。

**生成/留存的证据**：

- `/tmp/leapmore/app/dist/`：Web 构建产物（7.2 MB）。
- `/tmp/leapmore/app/android/`：Capacitor 生成的 Android 工程（含 `gradlew` 下载的 Gradle 缓存路径、构建产物）。
- `/tmp/leap-screenshots/`：`leapmore-home-320.png`、`leapmore-energy-320.png`、`leapmore-widget-320.png`。
- 日志：`/tmp/leapmore-{pnpm-install,test,build,browser-demo,native-android,gradle,gradle-retry}.log`。
- 实验结束后已停止 5175 dev server 与 Chrome 9337（不保留常驻进程）；未触碰任何 8791 端口的 web-verify 进程。**（注：`/tmp/leapmore` 内 `app/node_modules`、`app/dist`、`app/android`、`app/public/assets` 为实验生成的未跟踪产物，源码未改。）**

## 附录 B：关键文件索引（只读研究用）

| 主题 | 文件 |
|---|---|
| 许可/说明 | `/tmp/leapmore/LICENSE`、`README.md`、`app/README.md`、`docs/backend-*.md`、`docs/HA-TRIP-RANGE.md` |
| 工程配置 | `app/package.json`、`app/vite.config.ts`、`app/capacitor.config.ts`、`app/pnpm-workspace.yaml`、`app/tsconfig.json`、`.github/workflows/ci.yml`、`app/scripts/native.mjs` |
| 入口/路由/状态 | `app/src/App.tsx`、`src/main.tsx`、`src/ui/AppRouter.tsx`、`src/ui/pageNavigation.tsx`、`src/features/context.tsx` |
| 数据/云端/后端/HA | `src/data/cloud/LiveClient.ts`、`remote.ts`、`cloud3d.ts`、`marketSnapshot.json`、`t03.ts`、`src/data/backend/*`、`src/data/ha/*`、`src/data/localDatabase.ts` |
| 设计系统 | `src/theme.css`、`src/app.css`、`src/ui/Icon.tsx`、`src/ui/surfaces.css`、`src/ui/useSwipeBack.ts`、`src/ui/useTabSwipe.ts`、`src/ui/useSheetSwipe.ts`、`src/ui/WebGlassRefraction.tsx` |
| 原生 | `native/android/MainActivity.java`、`LeapVaultPlugin.java`、`LeapWidget.java`、`LeapRecordingService.java`、`VehicleKeyConnection.java`、`scripts/native.mjs`；`native/ios/*`；`native/harmony/*` |
| 测试 | `app/tests/*.test.ts`、`browser-demo.mjs`、`browser-ci.mjs`、`tests/README` 类文档、`native/android-test/*` |
| 视觉参考（只作参考，勿复制） | `docs/screenshots/overview.png`、`vehicle.png`、`controls.png`、`climate.png`、`trip-cards.png`、`trips.png`、`charges.png`、`statistics.png`、`widgets.png`、`data-sources.png` |
| MG Go 对应 | `mg_go/README.md`、`docs/PROTOCOL.md`、`docs/DATA_MODEL.md`、`docs/ARCHITECTURE.md`、`docs/DESIGN.md`、`docs/VERIFICATION.md`、`lib/services/mg/*`、`lib/models/*`、`lib/ui/*`、`lib/state/app_controller.dart`、`design/screenshots/*` |

---

*本文所有“人日/人周”为工程估算，不是承诺；所有法律表述为工程视角的风险提示，不构成法律意见。*
