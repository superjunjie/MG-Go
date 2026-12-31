# MG Go 本机网页验证台（web-verify）

> 用途：在**不启动 Android 构建**的情况下，逐步验证 MG Live 只读链路：**登录（loginV2）→ 令牌交换 → 车辆 → 车图资源 → 车况 → 六个能耗/驾驶/充电接口**，并定位类似「手机号为空 / 账号为空」的字段问题。
>
> Node.js 20+，**零 npm 依赖**（只用内置 `http` / `crypto` / `fetch` / `fs` / `path`）；只监听 `127.0.0.1`；只读；非官方工具。

---

## 1. 刚确认的关键事实（2026-12-30 delta 探测，默认已纳入实现）

以下结论来自 lead 侧的真实 delta 探测（不是本工具自行发起的真实登录；本工具的测试全部使用本地 mock）：

| 登录体账号字段 | 上游响应 | 结论 |
|---|---|---|
| `mobilePhone`（旧默认） | `{"err_resp":{"code":"14034","msg":"手机号为空"}}` | 账号字段未被识别 |
| `mobile`（新默认） | `{"err_resp":{"code":"14030","msg":"该手机号未注册"}}` | 字段被识别，进入账号校验 |
| 令牌交换使用 dummy token | `14101 账号已失效，请重新登录` | 交换请求结构与字段基本可用 |

因此：

- **loginV2 的账号字段必须是 `mobile`**（不是 `mobilePhone`）。
- 本工具默认登录体为：
  `{ mobile, password, brandCode:"2", appType:"MG", deviceId, platformType:"android", appVersion:"2.3.1", nonce }`（`nonce` 自动追加）。
- App 的 `lib/services/mg/mg_client.dart` `defaultLoginPayload` 已由 lead 同步为 `mobile`（本次只读确认，未改 `lib/`）。
- 令牌交换使用 `loginToken`（不是 dummy token）；若返回 `14101/14102`，说明 `loginToken` 未被接受/已失效或登录步骤并未真正成功。

### 1.1 车图资源接口（旧版 mp，只读；参考 morelive 实现）

| 项 | 内容 |
|---|---|
| 方法 / 路径 | `GET https://mp.ebanma.com/app-mp/vehicle/2.0/getImgResourceByVinWithOstype?data=<URL 编码 JSON>` |
| query `data` | `{vin, ostype:"IOS", appVersion:"2.0", appId:"MG", timestamp, token}`（`token` 即 `swapToken`；`timestamp` 为毫秒） |
| 请求头 | `token: <swapToken>`、`userid: <saicUserId>`、`brandCode/appId/app-type/versionCode/channelID/os/osVersion/Model/Accept-Language/timestamp/X-client-id/Uuid/User-Agent`（沿用参考实现 iOS 客户端取值；**不带 `sign`**，也不混入 Zone 头；`saicUserId` 为空时不发送空 `userid`） |
| 响应 | `data.url`：阿里云 OSS 上的 `carbody-img/<hash>.zip` 链接（含 `Expires`/`Signature` 等 OSS 签名参数）；只解析/展示链接，**不下载、不解压** |
| 真实账号验证 | **已实测，未成功**（2026-12-31）：HTTP 200 / `err_resp.code=14106 / msg=请求失败，请重试`，无 `data.url`；同会话旧版 `findBoundVehicleList` 返回 `14102`。疑为旧版 mp 接口需要 mp 网关登录 token（如短信登录）而非 `swapToken`；详见 `../docs/QA_REPORT.md` §6 |
| 安全 | 上游请求 URL 只在服务端构造；浏览器看到的请求摘要为 `?data=[已隐藏]`，`token`/`userid` 头显示 `[已隐藏]`；响应与状态不含 `swapToken`。解析出的 OSS 链接含 OSS 签名参数，只在本机页面展示/复制，不写日志、文档或诊断摘要 |

---

## 2. 启动

在 `mg_go/` 目录下：

```bash
node web-verify/server.mjs
# 打开 http://127.0.0.1:8791
```

要求 Node.js 20+（`node --version`）。零 npm 安装。

常用选项（CLI 优先于进程环境变量）：

```bash
node web-verify/server.mjs --port 8791
node web-verify/server.mjs --device-id 0123456789abcdef0123456789abcdef
node web-verify/server.mjs --env MG_ZONE_PRESET=mg_live --env MG_ZONE_TOKEN_STYLE=bearer
node web-verify/server.mjs --help
```

| 配置 | 默认 | 说明 |
|---|---|---|
| 绑定地址 | `127.0.0.1` | 固定，不支持对外暴露 |
| 端口 | `8791` | `--port` 或 `PORT`（默认 `--env PORT=...` 也可） |
| Zone 预设 | `mg_app`（`MG_APP`） | 与桌面 README 的 POC 验证一致；`MG_ZONE_PRESET=mg_live` 可切换 |
| `x-token` 样式 | `raw` | `MG_ZONE_TOKEN_STYLE=bearer` 可切换（已有 `Bearer ` 前缀不重复） |
| nonce 随机后缀 | 16 位（MG_APP）/ 20 位（MG Live） | 跟随预设；`timestamp + 后缀` |
| deviceId | 每次启动随机 32 位 hex | `--device-id` / `MG_DEVICE_ID` 可固定；首选项为 8–64 位字母/数字/下划线/连字符 |
| appKey / appSecret | 预设内置 | `MG_ZONE_APP_KEY` / `MG_ZONE_APP_SECRET` 可覆盖（仅服务端使用） |
| 上游超时 | 20s | 上游请求使用 `AbortSignal.timeout(20000)`；仅 HTTPS |
| 请求体上限 | 256KB | 超出返回 413 |

> 默认值为何是 MG_APP + raw：桌面 README 的 2026-12-30 网页 POC 用 MG_APP 常量验证过 `currentVehicle` / `queryMappingData` / 六个 `/cid/*`；MGLite 曾用 MG Live 常量命中车况。两者都可能有效，真实环境若默认失败，可用 `--env MG_ZONE_PRESET=mg_live` 对照（见 §8）。
>
> `--env` 也可通过进程环境变量提供（如 `MG_ZONE_PRESET=mg_live node web-verify/server.mjs`）；命令行 `--env` / `--port` / `--device-id` 优先。

退出：**Ctrl+C**。服务退出即清空内存会话与令牌；不写任何文件。

---

## 3. 安全边界与单次登录规则

- **真实登录默认关闭**：登录卡需要用户显式勾选「允许本次真实登录」；未勾选时点击不会发出上游请求，也不会消耗登录机会。
- **每次启动服务最多 1 次 `loginV2` 请求**（无论成败、无论 HTTP/网络错误）。用掉后：
  - 登录按钮禁用；再次请求 `/api/login` 返回 `409 LOGIN_ATTEMPTS_EXHAUSTED`；
  - 必须 **Ctrl+C 重启服务** 才能再试；`POST /api/reset` **不返还**登录次数。
- **不自动重试、不自动切换字段**：一次点击只发出一次 loginV2；网络失败/业务失败都不会重试；「兼容候选字段」需要用户手动选择后（重启服务）再试。
- **字段校验失败不消耗机会**：未勾选允许（403）、手机号/密码为空（400）、自定义模板非法（400）、请求体超限（413）等本地错误不会发起 loginV2，也不会减少剩余次数。
- **密码只从浏览器提交到本机 127.0.0.1 服务**：只在内存中用于构造本次请求体；不写磁盘、不写日志；成功后浏览器密码框立即清空；`/api/state`、诊断摘要、结果区均不包含密码。
- **会话 / token 只在 Node 进程内存中**：不落盘、不写日志；浏览器只看到「是否存在 / 长度 / 前缀掩码（前 4 位 + …）」，任何接口都不返回完整 token。
- **完整 VIN 只保留在服务端内存**：页面与所有 API 响应只返回遮罩后的 `LSJ******0001` 之类；选择车辆使用服务端分配的 `v1`/`v2` 等 id。完整 VIN 仅用于构造后续只读请求。
- **车图资源 URL 在服务端生成、不暴露 token**：`swapToken` 只进入服务端 → 上游的车图 GET `data`/`token` 头；浏览器只看到 `?data=[已隐藏]`、`token`/`userid` 头为 `[已隐藏]` 的请求摘要，以及解析后的 OSS 链接（`step.url`）与 `host`；不会返回 `swapToken`。链接含 OSS 签名参数，**仅在本机页面展示/复制**，不进入日志、文档与诊断摘要（摘要只显示主机名）。
- **上游只允许 HTTPS**（测试 mock 除外，见 §9），20s 超时，不关闭/不绕过证书校验，不跟随重定向（3xx 视为协议错误）。
- **HTTP 防护**：仅绑定 `127.0.0.1`；校验 `Host` 为 `127.0.0.1`/`localhost`；POST 校验同源 `Origin`（存在时）与 `Content-Type: application/json`；body 上限 256KB；无 CORS 响应头；静态文件白名单（不暴露 `lib/`、`server.mjs` 等）；响应带 CSP / nosniff / DENY 等安全头；API 响应 `Cache-Control: no-store`。
- **日志**：只输出 `[web-verify] <METHOD> <path> -> <status>`（路径不含查询串/VIN/token）与启动/关闭提示；不记录请求体、响应体、请求头、上游错误详情。
- **只读**：本工具只包含上述只读接口；**不实现任何控车/写接口**（门锁、空调、车窗、寻车、数字钥匙、充电控制等）。
- **账号/账号安全**：真实登录可能挤掉同一账号的手机 MG Live；测试前请退出并关闭手机 App；仅使用本人账号；风险自担；不要公开部署或把本服务暴露到非本机网络。

---

## 4. 使用流程（阶段化）

页面结构：标题 + 安全提示 + 5 步状态条 → 登录卡 → 令牌交换卡 → 车辆卡 → 车况卡 → 能耗卡 → 底部诊断摘要（可复制）。

1. **STEP 01 登录**：填手机号/密码 → 选择字段变体 → 勾选允许 → 点击登录（1 次）。查看诊断（例如 14034 会提示字段应为 `mobile`；14030 会提示字段已被识别）+ 请求摘要 + 脱敏原始响应。
2. **STEP 02 令牌交换**：登录成功后单独点击；查看 `swapToken` / `saicUserId` / `zoneAccessToken` / `zoneUserId` 是否取得（只显示长度与前缀掩码）+ 诊断 + 脱敏响应。此步骤不消耗登录次数。
3. **STEP 03 车辆**：先请求旧版 `findBoundVehicleList`（空/失败自动回退），再请求 Zone `currentVehicle`；旧版/Zone 两次尝试分别展示请求摘要与脱敏响应；在车辆卡点击 radio 选择 VIN（内部用 `v1`/`v2` id，页面只显示遮罩 VIN）。
   - **读取车图资源**（车辆卡内，需先选车）：点击「读取车图资源」→ `POST /api/vehicle-image` → 服务端用当前会话的 `swapToken`/`saicUserId` 与选中车辆完整 VIN 调旧版 mp `getImgResourceByVinWithOstype`。成功时展示 OSS 链接（「打开链接」/「复制链接」）与资源主机，并提示下载 zip 后解压查看车图；服务端不下载、不解压。按钮仅在「已交换 + 已选车」时可用；未登录/未交换/未选车时接口直接返回 409（`LOGIN_REQUIRED` / `EXCHANGE_REQUIRED` / `VEHICLE_REQUIRED`），不会请求上游。
4. **STEP 04 车况**：对选中车辆请求 `POST /biz/cvl/digitalMapping/queryMappingData`（body `{"vin":"..."}`）；展示轻量提取的电量/续航/里程/四轮胎压/温度/门锁/门窗/后备箱/在线/充电/空调等与脱敏原始响应。
5. **STEP 05 能耗**：选择月份（默认当前月；`YYYY-MM`）；六个接口可逐项点击，或「全部依次执行」（顺序：config → accumulate → summary → trend → driving → charging；不自动重试）。每项显示状态、主要数值、`mm/pt` 与可展开的脱敏请求/响应。
   - `config` / `accumulate`：GET。
   - `summary` / `trend` / `driving` / `charging`：POST；`{vin, code:"NHSJ", mm:"YYYYMM", pt:"YYYY-MM-DDTHH:mm:ss"}`。
   - `pt` 输入框未提供（页面只填月份）：当前月取服务端本地当前时间；历史月取该月最后一天 23:59:59（与 App controller 的 `pt` 规则一致）。API 可直接传 `pt` 覆盖。
   - `charging` **永不传 `isAiSmartDriving`**（即使 API 调用方传入也会被忽略）；`driving` 可通过 API 传 `updateTime` / `isAiSmartDriving`（页面默认不传）。
   - 各接口 `data` 为空 / `isHasData=0` 显示为「正常空态」，不当作 0。
6. **诊断摘要**：底部会自动生成脱敏摘要（配置、阶段、登录次数、token 存在与长度、各步 HTTP/code/message/诊断、车辆遮罩列表、车况/能耗提取值）；点「复制诊断摘要」复制。可用「清空会话与车辆」重置（不返还登录次数）。

每一步的 `请求摘要` / `脱敏原始响应` 可折叠；刷新页面后，之前步骤的状态/诊断会从 `/api/state` 恢复（原始响应详情只保留在当次动作的结果中，历史详情可重新执行获得；登录步骤受 1 次限制，不能重新执行）。

---

## 5. 字段变体与自定义模板

### 5.1 登录变体（`variant`）

| id | 名称 | 内容 |
|---|---|---|
| `default`（默认） | 默认（App 对齐：mobile） | `{mobile, password, brandCode:"2", appType:"MG", deviceId, platformType:"android", appVersion:"2.3.1", nonce}`；`nonce` 自动追加 |
| `compat` | 兼容候选字段 | `account/mobilePhone/mobile/phone/userName/loginName` 全部填手机号；`password/passwd/pwd` 全部填密码；再加 `brandCode/appType/deviceId/platformType/appVersion/nonce`。**仅用于排查**，可能触发风控；正常不要优先使用 |
| `custom` | 自定义 JSON 模板 | 占位符：`{{phone}}` `{{password}}` `{{deviceId}}` `{{nonce}}`（必须放在 JSON 字符串引号内，如 `"mobile":"{{phone}}"`）；模板为 JSON 对象；若模板不含 `nonce` 键会自动追加；不支持的占位符/非法 JSON 返回 400 且**不消耗登录机会** |

> 自定义模板的占位符值会按 JSON 字符串规则转义（引号、反斜杠、换行等）；请勿在模板里写真实手机号/密码，页面默认已填好安全模板。

### 5.2 令牌交换变体

| id | 内容 |
|---|---|
| `default`（默认） | `{types:[1,2], deviceId, token:<loginToken>, brandCode:"2", nonce}`（`nonce` 自动追加） |
| `custom` | 占位符：`{{loginToken}}` `{{deviceId}}` `{{nonce}}`；若模板不含 `nonce` 自动追加；`{{phone}}`/`{{password}}` 在交换阶段**不可用**（服务端不保存密码），会报 400 |

---

## 6. 如何判断错误阶段

先看**诊断摘要**和每步的 `HTTP 状态`、`业务码 code`、`err_resp/msg`，再展开脱敏原始响应。常见分流：

| 现象 | 判断 | 下一步 |
|---|---|---|
| 本地 400/403/409 且上游无请求 | 本地校验/前置条件未满足：`CONFIRM_REQUIRED`（未勾选允许）、`PHONE_PASSWORD_REQUIRED`、`INVALID_LOGIN_TEMPLATE`、`INVALID_EXCHANGE_TEMPLATE`、`LOGIN_REQUIRED`、`EXCHANGE_REQUIRED`、`VEHICLE_REQUIRED`、`VEHICLE_ID_REQUIRED`、`LOGIN_ATTEMPTS_EXHAUSTED` 等 | 按提示修正。这些**不消耗**登录机会（除 `LOGIN_ATTEMPTS_EXHAUSTED` 表示已用完） |
| 登录返回 `14034` / 消息含「手机号为空」「账号为空」 | **账号字段未被识别**（旧默认 `mobilePhone` 的典型错误） | 使用默认变体（`mobile`）或检查自定义模板的字段名；修复后需**重启服务**才能再登录（本次机会已消耗） |
| 登录返回 `14030` /「该手机号未注册」 | **字段已被识别**：手机号被服务端解析到了，只是账号不存在/手机号不对 | 检查手机号是否为本人已注册 MG Live 的账号；不要在字段上继续折腾。重启服务后可重试 |
| 登录返回密码/账号错误、验证码、风控等其它业务码 | 字段名 OK；问题在账号/密码/风控 | 查看脱敏原始响应里的 `msg`/`code`；不要连续重试；重启服务后再试 |
| 登录返回 `14101/14102`、HTTP 401 | 登录态/令牌错误（可能账号互踢或风控） | 确认手机端已下线/关闭；重启服务后重新登录 |
| 登录成功，但交换返回 `14101` /「账号已失效，请重新登录」 | `loginToken` 未被服务端接受/已失效，或登录态被挤下线（lead 用 dummy token 探测时也会得到该码） | 先确认登录步骤确实成功且 `loginToken` 有值；不要手动重放 dummy token。可再次点击交换（不消耗登录次数）或重启服务重新登录；本工具**不会自动刷新/自动重登** |
| 交换 HTTP 200 但没有 `zoneAccessToken` | 响应字段形态与预期不同（或只有 swapToken） | 展开脱敏响应查看实际字段名；在 `lib/parse.mjs` 的 `parseExchangeFields` 补候选键；后续车辆/能耗暂不可用 |
| 车辆：旧版失败/返回 0，Zone 也失败或为空 | 旧版对授权账号可能本就没有车辆；Zone 才是主路径。若两者都失败：账号未授权、Zone 预设/签名/令牌问题或字段形态变化 | 看两段请求的 HTTP/code/msg；若 401/14101 先查令牌；若 Zone 验签失败可试 `--env MG_ZONE_PRESET=mg_live`；若成功但无车辆，查看脱敏响应是否为 `data:[]`/`null`/未知包装 |
| 车辆：旧版成功返回非空 | 旧版路径可用；不会调用 Zone | 直接选择车辆；后续请求仍走 Zone 令牌 |
| 车况/能耗：HTTP 200、`code==200`，但 `data` 为 `null` 或 `isHasData==0` | 正常空态（车辆未上报/当月无数据），不是请求失败 | 不要当作 0；切换月份/检查账号权限；查看原始响应 |
| 车况/能耗：业务失败（`code` 非 200、`err_resp`） | 上游业务失败 | 看诊断与脱敏响应中的 `code/msg`；注意能耗成功码是 `code==200`（不是旧版 `resultCode`）；401/14101 按登录失效处理 |
| 能耗：成功但提取值为空 | 提取层只覆盖常见字段名 | 展开脱敏原始响应核对实际字段名；App 侧归一化在 `lib/services/normalize/`，本工具不替代它 |
| 网络错误/超时 | 上游不可达、代理、DNS 或 20s 超时 | 登录/交换/车辆/车况/能耗步骤都不会自动重试；检查网络/代理后手动重试（登录需重启服务） |

补充：本验证台**不像 App 那样在 401 时自动刷新 Zone 令牌并重试**——它会把 401/失效业务码原样暴露在对应步骤，便于定位。App 的自动刷新逻辑在 `lib/services/mg/mg_client.dart`。

---

## 7. 如何把正确的载荷同步回 App

本工具**不改 `lib/`**；找到正确载荷/配置后，由 App owner 按以下位置同步：

1. **登录字段**：`lib/services/mg/mg_client.dart` 的 `MgClient.defaultLoginPayload`。
   - 当前已使用 `{ mobile, password, brandCode:"2", appType:"MG", deviceId, platformType:"android", appVersion:"2.3.1" }`（`nonce` 自动追加）。
   - 若本工具通过 `compat` 或 `custom` 发现还需要额外字段（例如 `uuid`/`deviceName` 或字段改名），把最终验证通过的字段集合写回 `defaultLoginPayload`，并更新 `docs/PROTOCOL.md` 的「未验证」清单与 `test/mg/mg_client_login_test.dart` 的期望。
   - 若需要按请求注入特殊构造，可用 `MgClient(loginPayloadBuilder: ...)`，不必改客户端其它逻辑。
2. **登录请求头/风控头**：`lib/services/mg/zone_config.dart` 的 `BanmaConfig.loginRiskHeaders`。本工具内置的登录附加头为 `X-client-id: App`、`versionCode: 2.3.1`、`channelID: MG`、`os: Android`、`Accept-Language: zh-cn`、`Uuid: deviceId`；若发现额外/不同要求，同步修改常量并更新 `docs/PROTOCOL.md`。
3. **令牌交换字段/响应键**：
   - 请求体构造在 `MgClient._requestOutsideServiceToken`；当前为 `{types:[1,2], deviceId, token: loginToken, brandCode:"2", nonce}`。若需调整，同步 App 与该测试。
   - 响应解析在 `lib/services/mg/mg_client.dart`（`_parseExchangeEnvelope` 等）与本工具 `lib/parse.mjs` 的 `parseExchangeFields`；新增响应字段候选键时两边一起改。
4. **Zone 预设 / x-token 样式**：
   - App 默认按 TEAM_SPEC 使用 MG Live + bearer；本验证台默认 MG_APP + raw（与桌面 POC 验证一致）。
   - 若真实环境只有其中一种组合可用，可通过 App 的编译期 `--dart-define=MG_ZONE_PRESET=mg_app|mg_live`、`MG_ZONE_APP_KEY`、`MG_ZONE_APP_SECRET`、`MG_ZONE_TOKEN_STYLE=raw|bearer` 临时切换；是否改默认值由 lead 结合验证证据决定，并同步 `docs/PROTOCOL.md` 与 README。
5. **回归**：修改 App 后运行 `flutter test test/mg`、`flutter analyze lib/services/mg test/mg`；本工具运行 `node --test web-verify/test.mjs` 确认载荷/签名契约未漂移。

> 再次强调：`mobile` 已是双方默认；若本工具探测到可用变体，先确认它不是风控偶然/账号偶发，再用本人账号与 App 真机复核。

---

## 8. 本机 API（供脚本/curl 使用）

所有 API 只在本机 `127.0.0.1` 可用；响应 `Cache-Control: no-store`；**不返回完整 token / 密码 / 完整 VIN / 完整手机号**。

| 方法与路径 | 说明 |
|---|---|
| `GET /api/state` | 当前阶段、剩余登录次数、步骤摘要、会话 token 信息（仅存在/长度/前缀掩码）、遮罩车辆列表、选中车辆、配置摘要、脱敏诊断摘要 |
| `POST /api/login` | body：`{phone, password, variant?: "default"|"compat"|"custom", customJson?, allowLiveLogin: true}`；**每次启动最多成功发出 1 次 loginV2** |
| `POST /api/exchange` | body：`{variant?: "default"|"custom", customJson?}`；需先登录成功；不消耗登录次数 |
| `POST /api/vehicles` | 需先交换成功；旧版为空/失败自动回退 Zone |
| `POST /api/select-vehicle` | body：`{vehicleId}`（如 `v1`）；切换后车况/能耗摘要重置 |
| `POST /api/vehicle-image` | 需已登录、已交换（有 `swapToken`）并已选车；body：`{}`；服务端调旧版 mp `getImgResourceByVinWithOstype`，返回 `{ok, step:{url, host, ...}, state}`；`step.errorKind` 可为 `auth`/`business`/`protocol`（`data.url` 缺失或非 http/https → `protocol`）；不返回、不记录 `swapToken` |
| `POST /api/status` | 需已选车 + 有效 Zone 令牌 |
| `POST /api/energy/{kind}` | `kind ∈ config|accumulate|summary|trend|driving|charging`；body：`{month:"YYYY-MM", pt?, code?, updateTime?, isAiSmartDriving?}`。`config/accumulate` 忽略 month；`charging` 忽略 `isAiSmartDriving` |
| `POST /api/reset` | 仅清会话/车辆/步骤结果与诊断；**不返还登录次数** |

约定：

- 本地校验/前置条件失败：HTTP 4xx + `{ ok:false, error:{code,message}, state? }`，不请求上游。
- 上游请求已发出（无论成功/业务失败/网络失败/超时）：HTTP 200 + `{ ok: boolean, step:{...脱敏请求/响应/诊断...}, state }`。`step.status` 为 `ok` 或 `error`；`step.diagnosis` 给出可读判断。
- 所有 POST 需要 `Content-Type: application/json`；浏览器同源会自动带 `Origin`，本地脚本可不带；跨源 `Origin` 返回 403。
- 错误响应不包含 token/密码/VIN/手机号；`error.message` 已脱敏。

curl 示例（本机）：

```bash
curl -s http://127.0.0.1:8791/api/state

# 注意：下面会消耗唯一一次登录机会；不勾选 allowLiveLogin 不会发请求
curl -s -X POST http://127.0.0.1:8791/api/login \
  -H 'Content-Type: application/json' \
  -d '{"phone":"13800000000","password":"<本人密码>","variant":"default","allowLiveLogin":true}'

curl -s -X POST http://127.0.0.1:8791/api/exchange \
  -H 'Content-Type: application/json' -d '{}'

curl -s -X POST http://127.0.0.1:8791/api/reset \
  -H 'Content-Type: application/json' -d '{}'
```

> 不要把真实密码写进 shell 历史/脚本文件；建议通过页面操作，或在交互式终端里输入。

---

## 9. 测试与自检

```bash
cd mg_go
node --test web-verify/test.mjs      # 离线签名/载荷/本地 mock 端到端/HTTP 防护
node --check web-verify/server.mjs   # 语法检查
```

测试**全部使用本地 mock 上游**（`127.0.0.1` 随机端口）与纯函数断言，**不访问真实 MG 接口**，不发起真实 loginV2，不需要网络；测试结束后关闭 mock 与临时服务。

覆盖范围（29 个用例）：

- Banma 签名固定向量（含 `mobile` 默认登录体、令牌交换体、路径归一化、Base64URL 无填充、表单编码）；
- Zone 签名固定向量（MG_APP 默认 / MG Live / 各接口路径）、16/20 位 nonce、`x-token` raw/bearer；
- 默认登录体使用 `mobile` 且不含 `mobilePhone`；`compat` 字段；自定义模板占位符转义/自动 nonce/非法模板报错；
- 令牌交换默认/自定义模板；配置默认值、`--env`/env 覆盖、摘要不含密钥；
- 脱敏（token/密码/sign/cookie 隐藏、VIN/手机号/车牌/昵称遮罩、非 JSON 文本兜底、tokenInfo 仅长度/前缀）；
- 响应多形态解析（登录/交换/车辆）、JWT `exp`、envelope 成功判定、车况/能耗字段提取；
- 本地 mock 端到端：登录→交换→车辆（旧版空回退 Zone）→车况→六个能耗接口→重置；上游请求路径/方法/头/签名/body 断言；浏览器响应不含完整 token/密码/VIN/手机号；日志不含敏感值；
- 车图资源（旧版 mp 只读）：`buildVehicleImagePayload`/`parseVehicleImageUrl` 纯函数；上游 mock 断言 GET、路径、query `data`、`token`/`userid` 头、无 `sign`、`displayUrl` 与请求摘要不含 token；`/api/vehicle-image` 的 409 前置条件（未登录/未交换/未选车）、成功 url/host 与响应/状态不含 token/VIN、缺失/非法 `data.url` 的 protocol 错误、14101/HTTP 401 的 auth 分类且不自动刷新/重试、重置后步骤清空；
- 单次登录限制与失败诊断（14034→提示 `mobile`；14030→提示字段已被识别；各只请求一次、不重试；刷新/重置不返还次数）；
- 令牌交换 14101 诊断与手动重试；前置条件 409、非法月份/pt 400 不请求上游；
- HTTP 防护：Host/Origin/Content-Type/256KB 限制、静态白名单、安全头、`/api/state` 结构；
- 上游超时/网络错误映射（fake fetch，不真实网络）。

自检命令（启动后另开终端）：

```bash
curl -s http://127.0.0.1:8791/api/state | head -c 500
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8791/
```

**测试本身不对真实 MG 接口做任何探测**（全部本地 mock，包括车图资源）；真实账号 E2E 状态见 `../docs/WEB_VERIFY.md` §4：登录/交换/车辆/车况/六个能耗已由用户本人在本工具中验证通过，**车图资源真实账号调用返回 14106（未取得 URL）**，见 `../docs/QA_REPORT.md` §6。若后续需要真实冒烟，仅应使用本人账号并手动操作，且不要将真实令牌/链接/VIN 写入仓库或文档。

---

## 10. 约定与已知限制

- `loginV2` 字段中只有 `mobile` 经过真实 delta 探测确认；`password` 明文/加密、`appType` 取值、`platformType/appVersion`、登录风控头等属于当前默认/保守假设（与 App 契约一致）；若真实环境需要调整，优先改载荷/头并用本工具验证。
- 令牌交换按桌面 README 用 `POST` + 表单 `data`（`types/deviceId/token/brandCode/nonce`）；公开 MGControl 曾用 `GET` query；`loginToken` 有效性依赖登录步骤真实成功。
- 本工具不自动刷新 Zone 令牌（与 App 的 401 自动刷新策略不同），以便逐步定位；App 侧逻辑在 `lib/services/mg/mg_client.dart`。
- 车况/能耗「主要数值」提取只用于展示，不是完整归一化；字段缺失显示「未识别」，完整看脱敏原始响应；App 归一化在 `lib/services/normalize/`。
- 能耗 `trend` 只展示天数/首末日/合计；日明细见原始响应。
- 未实现任何写/控车接口；未实现逐次行程/GPS/账单/费用（上游未发现可用接口）。
- 页面无外部字体/脚本/图片/CDN；所有响应经脱敏；会话不落盘；不记录请求体/响应体。
- 车图资源：2026-12-31 真实账号调用返回 HTTP 200 / `14106`（无 `data.url`），同会话旧版 `findBoundVehicleList` 返回 `14102`；疑为旧版 mp 接口需要 mp 网关登录 token 而非 `swapToken`。接口按公开 morelive 的旧版 mp GET + `data` 实现（iOS 客户端头、无 `sign`、`Uuid` 用本服务 deviceId、`ostype=IOS`/`appVersion=2.0`），成功响应仍未验证。本工具只展示 OSS zip 链接，不下载/不解压/不缓存车图；链接含 OSS 签名参数，仅限本机查看，勿分享或提交到仓库。

---

## 11. 文件结构

```text
web-verify/
├── server.mjs                 # HTTP 服务、状态机、单次登录限制、API、静态白名单
├── lib/
│   ├── config.mjs             # 端点/预设常量、--env 解析、配置摘要
│   ├── protocol.mjs           # Banma/Zone 签名、nonce、登录/交换载荷、能耗 spec、车图载荷
│   ├── parse.mjs              # 登录/交换/车辆响应多形态解析、车图 data.url 解析
│   ├── extract.mjs            # 车况/能耗主要数值轻量提取（仅展示）
│   ├── redact.mjs             # 脱敏/遮罩/tokenInfo
│   └── upstream.mjs           # 上游只读客户端（fetch、超时、错误映射、车图 GET）
├── public/
│   ├── index.html             # 页面
│   ├── styles.css             # 深色台账风样式（无外部资源）
│   └── app.js                 # 前端交互（仅同源 API）
├── test.mjs                   # node:test 离线测试（本地 mock 上游）
└── README.md                  # 本文件
```

相关文档：`../../docs/WEB_VERIFY.md`（项目文档索引摘要）、`../docs/PROTOCOL.md`（App 协议层契约与未验证清单）、`../docs/TEAM_SPEC.md`。
