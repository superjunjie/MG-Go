# 本机网页验证台（WEB_VERIFY）

> 配套目录：`web-verify/`（Node.js 20+、零 npm 依赖、仅监听 `127.0.0.1`、只读）。
> 完整用法、字段变体、错误阶段判断、同步回 App 的方法与安全说明见 [`web-verify/README.md`](../web-verify/README.md)。
> 本文只记录关键结论与验收状态。

## 1. 目的

在不需要 Android 构建/安装 APK 的情况下，用浏览器逐步验证 MG07 只读链路：

**登录（loginV2）→ 令牌交换（getOutSideServiceToken）→ 车辆（旧版/Zone）→ 车图资源（旧版 mp，可选）→ 车况（queryMappingData）→ 六个能耗/驾驶/充电接口**。

每一步可独立点击，展示脱敏后的请求摘要 + HTTP 状态 + 业务码/消息 + 原始响应；所有 token/密码/sign/cookie 隐藏，VIN/手机号部分遮罩；会话/token 只存于 Node 进程内存。**真实登录默认关闭；每次启动服务最多 1 次 loginV2 请求（无论成败），不自动重试、不自动切换字段。**车图资源在车辆卡内单独点击读取；解析出的 OSS 链接仅在本机页面展示/复制，不写日志、文档或诊断摘要。

## 2. 已纳入的关键事实（2026-12-30 delta 探测）

| 输入 | 上游响应 | 结论 |
|---|---|---|
| 账号字段 `mobilePhone`（旧默认） | `14034 手机号为空` | 字段未被识别 |
| 账号字段 `mobile`（新默认） | `14030 该手机号未注册` | 字段被识别，进入账号校验 |
| 令牌交换传 dummy token | `14101 账号已失效，请重新登录` | 交换 body 结构基本可用 |

- 默认登录体：`{ mobile, password, brandCode:"2", appType:"MG", deviceId, platformType:"android", appVersion:"2.3.1", nonce }`（`nonce` 自动追加）。
- 同时提供「兼容候选字段」变体（`account/mobilePhone/mobile/phone/userName/loginName` + `password/passwd/pwd`）与自定义 JSON 模板（占位符 `{{phone}} {{password}} {{deviceId}} {{nonce}}`）用于继续排查。
- App 的 `defaultLoginPayload` 已由 lead 同步为 `mobile`；本次只读确认，未修改 `lib/`。

### 2.1 车图资源接口（旧版 mp，只读；真实调用返回 14106）

| 项 | 内容 |
|---|---|
| 接口 | `GET https://mp.ebanma.com/app-mp/vehicle/2.0/getImgResourceByVinWithOstype?data=<URL 编码 JSON>` |
| query `data` | `{vin, ostype:"IOS", appVersion:"2.0", appId:"MG", timestamp, token}`（`token` = `swapToken`） |
| 请求头 | `token: <swapToken>`、`userid: <saicUserId>`（为空时不发）、`brandCode/appId/app-type/versionCode/channelID/os/osVersion/Model/Accept-Language/timestamp/X-client-id/Uuid/User-Agent`（参考实现 iOS 取值；**无 `sign`**、无 Zone 头） |
| 返回 | `data.url` 为阿里云 OSS 上的 `carbody-img/<hash>.zip` 链接（含 OSS 签名参数）；只展示链接，**不下载、不解压** |
| 页面入口 | 车辆卡内「读取车图资源」按钮（需已登录 + 已交换 + 已选车）→ `POST /api/vehicle-image` |
| 真实账号验证状态 | **已实测，未成功**：2026-12-31 在同一真实会话中调用，HTTP 200，上游 `err_resp.code=14106 / msg=请求失败，请重试`，无 `data.url`；同会话旧版 `findBoundVehicleList` 返回 `14102`。疑为旧版 mp 接口需要 mp 网关登录 token（非 `swapToken`）；详见 `docs/QA_REPORT.md` §6 |
| 安全 | 上游 URL 只由服务端构造；请求摘要显示 `?data=[已隐藏]`，`token`/`userid` 头为 `[已隐藏]`；响应与 `/api/state` 不含 `swapToken`；解析出的 OSS 链接仅在本机页面展示/复制，不进入日志与诊断摘要 |

## 3. 启动与自检

```bash
cd mg_go
node web-verify/server.mjs            # http://127.0.0.1:8791
# 可选：--port 8791 / --device-id <id> / --env MG_ZONE_PRESET=mg_live / --env MG_ZONE_TOKEN_STYLE=bearer
node --test web-verify/test.mjs       # 离线测试（本地 mock 上游，不访问真实 MG 接口）
node --check web-verify/server.mjs    # 语法检查
```

- 默认 Zone 预设 **MG_APP**、`x-token` **raw**、nonce 后缀 16 位、上游超时 20s；`--env MG_ZONE_PRESET=mg_live` 可切 MG Live（nonce 20 位），`MG_ZONE_TOKEN_STYLE=bearer` 可切 Bearer。配置常量仅存在 `web-verify/lib/config.mjs`，不进页面/文档/日志。
- 页面：标题 + 安全提示 + 5 步状态条；登录、令牌交换、车辆（含「读取车图资源」按钮与结果区）、车况、六个能耗、底部可复制诊断摘要；深色台账风（石墨底/青绿+暖橙/卡片），无外部字体、CDN、图片。
- 退出 Ctrl+C 即清空内存会话；`POST /api/reset` 清会话与车辆但**不返还**登录次数；`GET /api/state` 返回阶段、剩余次数、步骤摘要、遮罩车辆、配置摘要与脱敏诊断（不含 secrets/tokens）。

## 4. 验收结果（协议实现方自测）

- `node --test web-verify/test.mjs` → **29 个测试全部通过**（本地 mock 上游；覆盖 Banma/Zone 固定签名向量、默认 `mobile` 载荷与变体、自定义模板、脱敏、解析、envelope 成功判定、单次登录限制、14034/14030/14101 诊断、完整端到端、车图资源全链路 mock、HTTP 防护）。
- 车图资源 mock 测试覆盖：`buildVehicleImagePayload` / `parseVehicleImageUrl`；上游 GET 路径、query `data`、旧版头、`token`/`userid`、无 `sign`、`displayUrl` 不含 token；`/api/vehicle-image` 未登录/未交换/未选车 409、成功 `url`/`host` 且响应与状态不含 token/VIN、`data.url` 缺失/非法 → `protocol`、14101/HTTP 401 → `auth` 且不自动刷新/重试、重置后步骤清空。
- `node --check web-verify/server.mjs` 通过；`--help` 可用。
- 启动后 `GET /api/state`、`GET /`、`/styles.css`、`/app.js` 自检通过；协议方自测阶段**未对真实 MG 接口发起请求**（全部本地 mock）。
- **2026-12-30 真实账号 E2E（用户本人在本工具中操作）**：`loginV2` HTTP 200 → `getOutSideServiceToken` HTTP 200（取得 swapToken/saicUserId/zoneAccessToken 等）→ 旧版车辆 14102 后回退 Zone `currentVehicle` 200（1 辆）→ `queryMappingData` 200/code=200 → config/accumulate/summary/trend/driving/charging 六个接口全部 200/code=200；默认 `mobile` 登录体、MG_APP + raw 预设、POST 表单令牌交换均被真实环境接受。验证会话仅存在于 Node 内存，已随服务重启清空，未落入仓库或文档。
- **车图资源真实账号 E2E：未验证 / 待用户重登网页验证台点击「读取车图资源」**。上一次真实会话已随服务重启清空；需用户本人重新走一遍「登录 → 令牌交换 → 车辆 → 选车 → 读取车图资源」（每次启动只有 1 次登录机会），确认是否返回 `data.url` 及真实失败码；验证后不要把完整 OSS 链接、token 或 VIN 写入文档。

## 5. 未验证与限制

- 真实账号 E2E 已通过（见 §4）；`loginV2` 默认字段/风控头、POST 表单令牌交换、MG_APP/raw 预设对该账号/版本有效。仍未验证：其它 MG 车型/年款、其它 App 版本或风控变化、`MG Live` 预设真实 E2E、401 自动刷新路径（本工具故意不刷新），以及 App 内真实账号 UI 端到端。
- **车图资源接口真实账号未验证**：旧版 mp `GET getImgResourceByVinWithOstype` + query `data` / `token`+`userid` 头 / 无 `sign`、iOS 客户端头、`Uuid` 用本服务 deviceId、`ostype=IOS`+`appVersion=2.0` 均来自公开 morelive 实现与抓包资料，未经真实账号确认；`data.url` 是否返回、字段形态、无资源/非车主车型的失败码、OSS 链接有效期均未知。待用户重登网页验证台点击「读取车图资源」。本工具不下载/不解压 zip；返回链接含 OSS 签名参数，仅本机展示，勿分享。
- 本验证台不会在 401 时自动刷新 Zone 令牌（与 App 的 401 刷新一次策略不同），以便暴露问题；App 刷新逻辑在 `lib/services/mg/mg_client.dart`。
- 车况/能耗「主要数值」是展示用轻量提取，不是完整归一化；字段缺失显示「未识别」，完整内容看脱敏原始响应。`trend` 只显示天数/首末日/合计。
- 不含任何写/控车、逐次行程、GPS 轨迹、逐条充电账单/费用功能。

## 6. 同步回 App 的入口

- 登录字段：`lib/services/mg/mg_client.dart` → `MgClient.defaultLoginPayload`（当前已为 `mobile`）。
- 登录请求头：`lib/services/mg/zone_config.dart` → `BanmaConfig.loginRiskHeaders`。
- 令牌交换请求/响应解析：`MgClient._requestOutsideServiceToken` / `_parseExchangeEnvelope`（对应本工具 `web-verify/lib/protocol.mjs` 与 `parse.mjs`）。
- Zone 预设/x-token：App `--dart-define=MG_ZONE_PRESET=...`、`MG_ZONE_APP_KEY/SECRET`、`MG_ZONE_TOKEN_STYLE=...`；本工具同名的 `--env` 开关。
- 车图资源：App `MgClient.fetchVehicleImageResource` / `LegacyMpConfig`（`lib/services/mg/mg_client.dart`、`zone_config.dart`）对应本工具 `web-verify/lib/protocol.mjs`（`buildVehicleImagePayload`）、`parse.mjs`（`parseVehicleImageUrl`）、`upstream.mjs`（`vehicleImage`）与 `POST /api/vehicle-image`；修改后两端都要跑 mock 测试。
- 修改后跑 `flutter test test/mg` 与 `node --test web-verify/test.mjs` 双向回归。

## 7. 车图资源验证步骤（待用户手动执行）

> 前置：本人账号、已安装的 MG Live 可暂时关闭（真实登录可能挤掉手机端）；本工具只监听 `127.0.0.1`。不要在录屏/公开场合展示链接。

1. 重启本机验证台（登录机会按进程重置）：`cd mg_go && node web-verify/server.mjs`，打开 `http://127.0.0.1:8791`。
2. **STEP 01 登录**：填本人手机号/密码 → 选择默认 `mobile` 变体 → 勾选「允许本次真实登录」→ 点击登录（最多 1 次）。确认 HTTP 200 且登录成功。
3. **STEP 02 令牌交换**：点击令牌交换，确认取得 `swapToken`、`saicUserId`、`zoneAccessToken`（页面只显示长度/前缀）。
4. **STEP 03 车辆**：点击查询车辆列表；在车辆卡 radio 中选择目标车辆（内部 id 如 `v1`，页面仅显示遮罩 VIN）。
5. **读取车图资源**：点击车辆卡内「读取车图资源」按钮（`POST /api/vehicle-image`）。预期：`step.status = ok`、`step.url` 为 `https://<OSS 主机>/.../carbody-img/<hash>.zip?...` 形态的 OSS 链接、`step.host` 显示资源主机、诊断提示“已读取官方车图资源链接”。可点「打开链接」在浏览器下载 zip，或「复制链接」；本工具不会自动下载/解压。
6. **异常判断**：
   - 409 `LOGIN_REQUIRED` / `EXCHANGE_REQUIRED` / `VEHICLE_REQUIRED`：按提示回到对应步骤（未选车请先在第 4 步选中）；
   - `errorKind = auth`（HTTP 401 或 14101/14102 等）：登录态失效，需要重启服务后重新登录并交换（本接口不自动刷新、不重试）；
   - `errorKind = business`：看脱敏响应中的业务码/文案（可能无权限/无资源）；
   - `errorKind = protocol` + 消息提示缺少 `data.url`：响应成功但未返回链接（可能该车型/账号暂无资源，或字段与参考实现不同），请展开脱敏响应记录字段形态，**不要记录完整链接/token/VIN**；
   - 请求失败/网络问题：仅重试一次手动点击，避免高频调用。
7. 验证完成后在 `docs/QA_REPORT.md` 或交付说明中只记录结论（成功/错误码/日期），**不要写入真实账号、密码、token、完整 VIN、完整 OSS 链接或真实响应原文**；`POST /api/reset` 或 Ctrl+C 清空会话。
