# MG 只读协议层说明（PROTOCOL；在 MG07 上完成真实账号核对）

> 面向其他开发者的总览、入参/响应示例与关键字段解读见 [DEVELOPER_GUIDE.md](DEVELOPER_GUIDE.md)；本文保留完整协议契约与边界。

> 状态（2026-12-30）：**协议层已实现，离线测试通过；用户本人授权账号经本机 `web-verify` 真实只读验证成功** —— `loginV2`（默认登录体 `mobile/password/...`）→ `getOutSideServiceToken` → 旧版车辆列表失败后回退 Zone `currentVehicle` → `queryMappingData` → 六个能耗接口全部 HTTP 200（能耗 `code=200`）。车况/能耗字段映射已按真实响应更新；**App 内真实账号 UI 端到端与其它 MG 车型仍待复测**。
> **车图资源接口（`fetchVehicleImageResource`，旧版 mp `getImgResourceByVinWithOstype`）已实现并通过离线 Mock 测试；2026-12-31 真实账号实测返回 HTTP 200 / `err_resp.code=14106`（无 `data.url`），同会话旧版 `findBoundVehicleList` 返回 `14102`**。疑为旧版 mp 接口需要 mp 网关登录 token（如短信登录）而非 `swapToken`，当前 App 未实现；因此官方车图未取得，首页使用原创车图（详见 §4.6 与 §8.2 第 13 条）。
> 真实登录必须由用户在设备上显式勾选风险确认后手动发起；本仓库不包含任何真实账号、真实 VIN、真实令牌或真实响应；验证会话只存在于 web-verify 的 Node 内存，已随进程重启清空。
>
> 真源与参考：
> - 桌面交接说明 `/Users/yanjunjie/Desktop/README.md`（2026-12-30 受控只读验证结论 + 交接契约）；
> - `.reference/MGLite/README.md`、`MGLite/Sources/{MGSign,ZGConfig,ZGService,MGClient,MGConfig,SelfTest}.swift`；
> - `.reference/morelive/docs/LIVE_API.md`、`.reference/morelive/docs/PENDING_APIS.md`；
> - 公开的 MGControl 项目 README（用于补齐 `MG_APP` 备选常量；其源码本机不可得，仅用于常量与命名参考）；
> - `docs/TEAM_SPEC.md` §3.2（团队内部接口契约）。
>
> 安全说明：**所有 appKey / appSecret / privateKey 只存在于 `lib/services/mg/zone_config.dart`**，本文、日志、测试期望与 README 示例都不展开具体值；固定签名向量只使用公开测试数据与演示数据。

---

> **2026-12-30 真实响应字段（用于归一化）**：`queryMappingData` 关键字段为 `bmsPackSOCDsp`、`vehElecRng`、`vehOdo`、`flTirePrs/frTirePrs/rlTirePrs/rrTirePrs`、`acAmbtTem/acInCarTem`、`flDoorOpenSts/...`、`flWndOpenSts/...`、`IsOnLine`、`bmsChrgSts`、`chrgngRmnngTime`、`UpdateTime`；能耗方面 summary 只有 `sumMileage/ecPer100kmAvg`，`sumElc`/`chargeMonth` 在 trend 中，分项为 `sumElcDriving` 与 `elcPark`，`driving` 的 `sharpTurnsCnt` 与 `dayInfo[].speedMax`，`charging` 的 `fastChargeCnt/slowChargeCnt` 与 `dayInfo[].chargeDuring`。未知语义字段（如 `vehLckSts` 状态码）保持 null，不猜。

## 1. 范围与只读边界

只实现**只读**接口：

| 能力 | 接口 |
|---|---|
| 手机号 + 密码登录 | `POST /app-mp/user/1.0/loginV2` |
| 令牌交换（swapToken / saicUserId / Zone 令牌） | `POST /app-mp/user/1.1/getOutSideServiceToken` |
| 旧版车辆列表（可能为空） | `POST /app-mp/user/2.0/findBoundVehicleList` |
| 官方车图资源包链接（只读，旧版 mp） | `GET /app-mp/vehicle/2.0/getImgResourceByVinWithOstype?data=...` |
| 新版 Zone 车辆列表 | `POST /car/api/app/currentVehicle` |
| 新版 Zone 车况 | `POST /biz/cvl/digitalMapping/queryMappingData` |
| 能耗配置 / 累计 / 月度总览 / 趋势 / 驾驶行为 / 充电行为 | `GET/POST /cid/*` 六个只读聚合接口 |

**不实现、不暴露任何写/控车接口**：门锁、空调、车窗、后备箱、寻车、座椅加热、数字钥匙、充电控制、预约充电、OTA、消息已读等均不在协议层中。也不实现逐次行程、GPS 轨迹、逐条充电账单/费用（未发现可用接口，界面不得虚构占位）。

实际代码中没有任何 `vp/`、`cvcc/`、`charge/1.0/chargeControl` 等写路径；新增接口前请先更新本文与安全评审。

---

## 2. 文件与公共 API

| 文件 | 内容 |
|---|---|
| `lib/services/mg/zone_config.dart` | 全部端点/路径常量、Banma 常量、`LegacyMpConfig`（车图接口旧版 mp 客户端常量）、Zone 预设（MG Live / MG_APP）、`--dart-define` 解析、`x-token` 拼接 |
| `lib/services/mg/mg_signer.dart` | `BanmaSigner`、`ZoneSigner`、纯 Dart HMAC-SHA256/SHA-256、UUID/nonce 生成 |
| `lib/services/mg/mg_session.dart` | `MgSession`（字段、`toJson/fromJson`、脱敏辅助） |
| `lib/services/mg/mg_exception.dart` | `MgErrorKind`、`MgApiException`（含 `toAppException()`） |
| `lib/services/mg/mg_client.dart` | `MgClient`：只读请求、令牌交换/刷新、车图资源链接读取（`fetchVehicleImageResource`）、错误映射、响应容错 |

`MgClient` 构造（可无参）：

```dart
MgClient({
  http.Client? httpClient,
  Duration timeout = const Duration(seconds: 20),
  String? deviceId,
  DateTime Function()? clock,
  // 以下为可选的测试/调优扩展（不影响 TEAM_SPEC 约定）
  ZoneConfig? zoneConfig,
  Random? random,
  void Function(String message)? logger,
  MgLoginPayloadBuilder? loginPayloadBuilder,
});
```

- 无参构造使用 `http.Client()`、20s 超时、`DateTime.now`、自动生成 32 位十六进制 `deviceId`、默认 Zone 配置（见 §3.3）。
- 注入 `clock` 后，所有 `timestamp`、JWT 过期解析回退与 `pt` 空值回退都使用该时钟；`pt` 使用时钟的本地时间字段（不做时区换算）。
- 可选 `logger` 只接收已 `redactForLog` 的元信息（方法/路径/状态），默认不输出任何日志；**任何情况下都不记录请求体、响应体、token、password、x-sign 或完整 VIN**。
- `close()` 关闭底层 `http.Client`。

为 `loginV2` 字段不确定性提供 `loginPayloadBuilder` 注入点：默认使用 `MgClient.defaultLoginPayload`，真机调整时无需改动协议层其他代码（见 §8.2）。

---

## 3. 签名

### 3.1 Banma（capi-pv 登录 / 旧版 mp 列表）

**生产实现**（`BanmaSigner.sign`，对应桌面 README 的 `signAppRequest` 与 TEAM_SPEC §3.2）：

```text
path_rel = path 去掉 "/app-mp" 前缀与多余前导 "/"（如 user/1.0/loginV2）
msg      = sort([data, path_rel, timestamp, appType]).join("")
sign     = Base64URL_NoPad( HMAC-SHA256( key = BanmaConfig.privateKey, msg 的 UTF-8 字节 ) )
```

- `data` 是**实际发送的紧凑 JSON 字符串**（与表单 `data=` 中的完全一致），字段顺序即构造顺序；
- `timestamp` 为毫秒字符串；`appType = "mgapp"`；
- 排序按 UTF-16 码元（Dart `String.compareTo`，与 Java `String.compareTo` 一致；中文数据同样按 UTF-16 排序后整体以 UTF-8 参与 HMAC）；
- 输出 43 字符，不含 `+`、`/`、`=`；密钥只保存在 `zone_config.dart`，绝不进入日志或文档。

**请求格式**：

- URL：`<host>/app-mp/<path_rel>`；
- Body：`Content-Type: application/x-www-form-urlencoded; charset=UTF-8`，`data=<Uri.encodeQueryComponent(紧凑 JSON)>`；
- 公共头：`timestamp`、`app-type: mgapp`、`sign`、`brandCode: 2`、`appId: MG`；
- 登录额外头：`X-client-id: App`、`versionCode: 2.3.1`、`channelID: MG`、`os: Android`、`Accept-Language: zh-cn`、`Uuid: <deviceId>`（2026-12-30 真实账号用此默认头登录成功；其它版本/车型仍可能变化，见 §8.2）；
- 旧版列表额外头：`token: <swapToken>`、`userid: <saicUserId>`（README 明确 mp 域使用 `swapToken` / `saicUserId`）；
- 登录与令牌交换不带 `token` 头（登录令牌在交换请求体的 `token` 字段中）。

**与公开 MGLite 向量的差异（重要）**：

- MGLite 的 `SelfTest.swift` 6 组向量使用「含 `/app-mp` 的完整 path + **标准 Base64（含 `+` `/` `=`）**」；
- 桌面 README 的 `signAppRequest`（真实 2026-12-30 登录验证所用）与 TEAM_SPEC 约定「相对 path + **Base64URL 无填充**」；
- 本实现生产签名遵循后者；另提供 `BanmaSigner.standardBase64(path: 原样 path, ...)` 专门对照公开向量（测试 6/6 命中）。
- 公开资料里还出现过其它账号签名密钥/变体（如 MGControl 的账号签名），未采用；如真机登录被验签拒绝，请优先对照 POC 的 `mg-client.mjs` 核对 path/编码/密钥（见 §8.2）。

**固定向量**（由 Python 独立实现核对；完整 6 组公开向量见 `test/mg/mg_signer_test.dart`）：

| 调用 | 期望 |
|---|---|
| `sign(path: 'vp/1.1/requestLock', ts: '1700000000000', data: '{"nonce":"93721c4c-abc"}')` | `x31oo7GRibKen8cfsdAb91gwLXTk8n2y-c0Eaaj3O-c` |
| `standardBase64(path: '/app-mp/vp/1.1/requestLock', ts: '1700000000000', data: '{"nonce":"93721c4c-abc"}')` | `p52fuAjMzkrzPmJxFK4OY/KF3n7QaPPaWwk4Tf/oXrU=` |
| `sign(path: 'user/1.0/loginV2', ts: '1700000000000', data: <默认登录体>)` | `IFQZFRFRXWQjyqsjvqVGCh6gCLdecocxpK4BQBYh3MY` |
| `sign(path: 'user/2.0/findBoundVehicleList', ts: '1755000000000', data: '{"nonce":"demo-nonce"}')` | `xVEM6fTCWVDezD3RzKZ1p-EgzyHH-sFcFsslrAmjhhM` |

> 默认登录体固定向量：`{"mobile":"13800000707","password":"demo-pass","brandCode":"2","appType":"MG","deviceId":"0123456789abcdef0123456789abcdef","platformType":"android","appVersion":"2.3.1"}`（演示数据）。
>
> 2026-12-30 本机受控诊断（明显虚构手机号、非真实账号）：账号字段用 `mobilePhone` 时上游返回 `14034 手机号为空`；改用 `mobile` 后返回 `14030 该手机号未注册`，确认 **loginV2 的账号字段是 `mobile`**。

**Banma nonce**：`nonce = BanmaConfig.privateKey + UUID v4`，作为 JSON 字段追加在 `data` 末尾（MGLite `VehicleBasicDataManager.getRandomParam` 同形）。仅参与请求体与签名，不写日志。

### 3.2 Zone / 能耗（app-vc.z-onesoft.com）

与公开 H5 抓包、MGLite `SignUtil.getAuthorization` 一致：

```text
material = nonce + "\n" + timestamp + "\n" + METHOD + "\n" + path + "\n" + appKey
x-sign   = Base64( HMAC-SHA256( appSecret, material 的 UTF-8 字节 ) )   // 标准 Base64，44 字符
```

- `timestamp`：毫秒字符串；
- `nonce`：`timestamp + 16~20 位小写字母数字`（MG Live 抓包 20 位、总长 33；MG_APP 抓包 16 位、总长 29，由预设决定并夹在 16–20）；
- `METHOD` 大写；`path` 是实际请求路径（含 VIN/code 等路径参数、不含查询串）；
- 签名材料中的 `appKey` 与请求头 `x-appKey` 一致；`appSecret` 只用于 HMAC，绝不发送/记录；
- 固定向量（Python 独立核对）：
  - MG Live、`POST /car/api/app/currentVehicle`、`ts=1700000000000`、`nonce=1700000000000abcdefghij0123456789` → `SQWMvsxd7dIfcAkr2S0uQOvhin9HEHmiWg0VOCeapAk=`
  - 另见 `test/mg/mg_signer_test.dart` 中车况、六个能耗路径的固定向量。

**请求头**：

| 请求类型 | 头 |
|---|---|
| 能耗 `GET/POST /cid/*`（README 的 `buildEnergyHeaders` 最小集合） | `x-timestamp`、`x-nonce`、`x-appKey`、`x-sign`、`x-token`、`x-v: 4.0.0`、`t-devicetype: 2`、`t-devicename: 1`、`x-source: app`、`Content-Type: application/json; charset=UTF-8` |
| Zone 车辆 / 车况（额外带 MGLite 抓包中的客户端头，多带无害） | 上述全部（`x-appKey` 写法按 README）+ `t-brand: MG`、`t-tenantcode: R_Tenant`、`t-channel: APP`、`sdk-version-name: 1.0.0`、`sdk-version-code: 1382`、`t-usertype: 2`、`t-platform: Android`、`t-osversion: 1`、`t-deviceversion: 16`、`t-devicescreen: 1`、`t-deviceid: <deviceId>`、`path: <签名 path>`；车况另加 `vin: <vin>` |

- `x-token` 由 `ZoneConfig.authorizeToken()` 生成：默认跟随预设——**MG_APP 预设默认 `raw`**（与桌面 README 的 `x-token: zoneAccessToken` 一致）；切换到 MG Live 预设时默认 `bearer`（`zoneAccessToken` 已以 `Bearer ` 开头时原样，否则补前缀）。可用 `MG_ZONE_TOKEN_STYLE=raw|bearer` 显式覆盖。`zoneAccessToken` 为空时客户端抛 `auth`（可触发一次刷新）。
- 不关闭证书校验、仅允许 `https://`（代码内有 `_assertHttps` 守卫，非 HTTPS 直接 `protocol` 错误）。

### 3.3 Zone 常量与编译期覆盖

常量只在 `zone_config.dart` 的 `MgZonePresets`：

| 预设 | 来源 | nonce 后缀 | 本仓库状态 |
|---|---|---|---|
| `mgApp`（**默认**） | 公开 MGControl README 披露的 MG_APP 生产常量；桌面 README 的网页 POC 用它验证过 `currentVehicle`、`queryMappingData`、六个 `/cid/*` | 16 | 离线向量通过；未真车复测 |
| `mgLive`（可选） | MGLite 公开 README 的 MG Live 抓包常量；MGLite 用它对真实抓包 3/3 命中（车控、车况 `queryMappingData`、结果轮询） | 20 | 离线向量通过；未真车复测 |

- 默认采用 `mgApp`（raw token）：桌面 README 记录 2026-12-30 的真实 POC 验证（车辆/车况/六个能耗接口）用的是 MG_APP 常量；MGLite 记录车况接口用 MG Live 常量（bearer token）也命中过。两者都可能有效或按接口/版本不同，本机无法确认真实环境哪一个被接受，故保留零改代码切换。
- 覆盖方式（`--dart-define`，均为编译期常量）：
  - `MG_ZONE_PRESET=mg_app|mg_live`（默认 `mg_app`；切到 `mg_live`）
  - `MG_ZONE_APP_KEY` / `MG_ZONE_APP_SECRET`：分别覆盖 appKey / appSecret
  - `MG_ZONE_TOKEN_STYLE=raw|bearer`（默认跟随预设：MG_APP → raw，MG Live → bearer）
- 真机若默认 MG_APP 预设在车辆/车况/能耗上报验签失败，可试 `--dart-define=MG_ZONE_PRESET=mg_live`（或覆盖 appKey/appSecret/tokenStyle）。**未真车验证前不要同时开启多种重试/探测。**

---

## 4. 接口契约

所有 `MgClient` 的 `Map` 返回值都是**完整上游 envelope**（如 `{code, data, msg}` 或 `{resultCode, resultMsg, data}`），归一化由 `Normalize` 负责。`fetchVehicles` 例外，返回已解析的 `List<Vehicle>`。

### 4.1 登录：`loginV2`

```http
POST https://capi-pv.saicmotor.com/app-mp/user/1.0/loginV2
Content-Type: application/x-www-form-urlencoded; charset=UTF-8
timestamp: <ms>  app-type: mgapp  sign: <Banma>  brandCode: 2  appId: MG
X-client-id: App  versionCode: 2.3.1  channelID: MG  os: Android
Accept-Language: zh-cn  Uuid: <deviceId>

data=<URL 编码的紧凑 JSON>
```

默认 JSON 字段：

```json
{
  "mobile": "<手机号>",
  "password": "<密码原文>",
  "brandCode": "2",
  "appType": "MG",
  "deviceId": "<32 位十六进制>",
  "platformType": "android",
  "appVersion": "2.3.1",
  "nonce": "<privateKey + UUID v4>"
}
```

- **账号字段已由 2026-12-30 受控诊断确认**：`mobilePhone` → `14034 手机号为空`；`mobile` → `14030 该手机号未注册`（明显虚构手机号；未用真实账号）。
- `brandCode` 来自公开 MG 登录资料；`appType`/`deviceId`/`platformType`/`appVersion` 来自公开 MGControl 登录字段集合；`password` 为明文（桌面 README 只说「手机号、密码本身是对的」，未提及加密；POC 由 `login(phone,password)` 直接构造）。**密码字段名仍为保守假设 `password`，未在真实账号上验证过**；风控头同样未逐一确认。
- README 只明确：路径、表单 `data` 为 JSON、Banma 签名、以及「登录请求还带客户端风控标识头」。可用 `loginPayloadBuilder` 覆盖；如密码字段名不同，优先按错误提示（如「密码为空」）调整。
- 登录只尝试一次：网络/超时/业务/协议错误都只抛 `MgApiException`，不重试、不自动切换账号；`login()` 开始时会清空旧客户端会话缓存。
- **响应解析（宽容）**：
  - `loginToken`：`data.loginData.token`、`data.token`、`data.result.token`、`data.loginToken`、`tocToken` 等（递归 `data/result/loginData/...`，按候选键优先级）；
  - `userId`：`user_id`/`userId`/`userid`/`uid`；登录响应缺失时回退令牌交换响应的 `userId`；
  - `phone`：`mobile`/`mobilePhone`/`phone`…；缺省用输入手机号；统一经 `MgSession.maskPhone` 脱敏成 `138****0707`；
  - `nickname`：`nick_name`/`nickname`/`nickName`/`userName`…；不伪造默认昵称；
  - `expiresAt`：`expiry_time`/`expiryTime`/`expiresAt`…（毫秒或秒时间戳 / ISO 字符串）；缺失时尝试解析登录令牌 JWT 的 `exp`（不校验签名，仅用于时效提示）。
  - 必须得到 `loginToken`、`userId`、`zoneAccessToken`；缺失分别抛 `protocol`（`login_token_missing` / `user_id_missing` / `zone_token_missing`）。`swapToken`、`saicUserId`、`zoneUserId` 可为空但不阻断登录。

### 4.2 令牌交换：`getOutSideServiceToken`

```http
POST https://capi-pv.saicmotor.com/app-mp/user/1.1/getOutSideServiceToken
# 同 Banma 公共头（无登录风控头、无 token 头）

data=<URL 编码 JSON>:
{"types":[1,2],"deviceId":"<deviceId>","token":"<loginToken>","brandCode":"2","nonce":"<Banma nonce>"}
```

- 桌面 README 指定：`POST`、body `data` 含 `types:[1,2]`、`deviceId`、登录令牌、`brandCode:"2"`；本实现用 `token` 字段承载登录令牌（与公开 MGControl 的查询参数同名）。
- **偏差提示**：公开 MGControl-Public 对同一路径使用 `GET` + query（`deviceId`、`brandCode`、`types=[1,2]`、`token`）；本实现按桌面 README（2026-12-30 验证过的 POC）用 `POST` + 表单 `data`。若真机 POST 返回 4xx/业务错误，可在获得 POC `mg-client.mjs` 后调整；`refreshZoneToken` 复用同一请求。
- 响应解析候选：
  - `swapToken`：`swapToken`/`swap_token`/`swap`/`g25Token`；
  - `saicUserId`：`saicUserId`/`saic_user_id`…；完全缺失时回退同一响应里的 `userId`（旧版 `userid` 头兜底）；
  - `zoneAccessToken`：`zoneAccessToken`/`zone_access_token`/`zoneToken`…，或嵌套 `zone`/`zoneInfo`/`zoneAuth`/`zoneSession` 中的 `accessToken`/`token`；
  - `zoneUserId`：`zoneUserId`/`zone_user_id`…；
  - `expiresAt`：同登录候选，缺失时回退 Zone 令牌 JWT `exp`。
- 失败分类：`err_resp` / 业务码非 0/200 / HTTP 401 → `auth`；其余见 §6。登录流程中此步失败不会建立会话。

### 4.3 车辆列表：`fetchVehicles`

1. 若会话有 `swapToken`，先请求旧版：

   ```http
   POST https://mp.ebanma.com/app-mp/user/2.0/findBoundVehicleList
   Headers: Banma 公共头 + token: <swapToken> + userid: <saicUserId>
   Body (form): data={"nonce":"<privateKey+UUID>"}
   ```

   - 旧版返回非空车辆 → **直接返回旧版车辆**（`Vehicle.fromLegacy`，`source: legacy`），不再请求 Zone。
   - 旧版返回空列表 → 回退 Zone。
   - 旧版业务失败（非 401）→ 记录脱敏日志并回退 Zone；旧版 HTTP/业务 401 → 刷新一次并重试旧版；重试仍失败或刷新失败 → 回退 Zone（是否成功由 Zone 决定）。
   - 无 `swapToken` → 跳过旧版，直接 Zone。
   - 旧版列表请求体只带 `nonce`：桌面 README 未给出旧版列表的 data 字段，MGLite 的通用旧版请求构造也只在 data 中追加 `nonce`，认证由 `token`/`userid` 头承担（见 §8.2）。
2. 回退 Zone：

   ```http
   POST https://app-vc.z-onesoft.com/car/api/app/currentVehicle
   Headers: Zone 车辆/车况富头（含 path，无 vin），无 body
   ```

   - 成功码 `code == 200`；解析 `data` 为列表/单对象/`data.result.list`/`data.list`/`result.list` 等多形态；
   - 用 `Vehicle.fromZone` 构造；过滤空 VIN、按 VIN 去重、保持返回顺序；**不把旧版与 Zone 结果混在一起**。
   - 注意：TEAM_SPEC §4 的「只保留 Zone 车辆」在本实现中理解为「回退后只用 Zone 结果、不混用」；若旧版非空则按任务要求返回旧版车辆（当前账号旧版实测为空，不影响真实路径）。

### 4.4 车况：`fetchVehicleStatus`

```http
POST https://app-vc.z-onesoft.com/biz/cvl/digitalMapping/queryMappingData
Headers: Zone 车辆/车况富头（含 path 与 vin: <vin>）
Body (JSON): {"vin":"<vin>"}
```

- 返回完整 envelope（如 `{code: "200", msg, data}`），不在这里做字段归一化；`VehicleStatus` 由 `Normalize.vehicleStatus` 生成。
- 成功判定见 §6；失败不返回半截数据。
- MG07 完整字段字典、官方反编译枚举与有效字段提取建议（含 `bmsChrgSts` 充电/放电码勘误）：见 [QUERY_MAPPING_DATA_FIELDS.md](QUERY_MAPPING_DATA_FIELDS.md)。

### 4.5 六个能耗 / 驾驶 / 充电接口

| 方法 | 路径（Host：`https://app-vc.z-onesoft.com`） | 请求体 |
|---|---|---|
| GET | `/cid/dict-mode-config/find-config-By-function-code-vin/{code}/{vin}` | 无（`code` 默认 `NHSJ`；空白 code 回退 `NHSJ`；路径段做 URL 编码且签名用同一 path） |
| GET | `/cid/comprehensive-data/find-accumulate-data/{vin}` | 无 |
| POST | `/cid/comprehensive-data/query`（summary） | `{vin, code:"NHSJ", mm, pt}` |
| POST | `/cid/comprehensive-data/find-energy-consumption`（trend） | `{vin, code:"NHSJ", mm, pt}` |
| POST | `/cid/driving-behavior/find-performance`（driving） | `{vin, code:"NHSJ", mm, pt}` + 可选 `updateTime`、`isAiSmartDriving`（仅在显式传入时写入） |
| POST | `/cid/charging-behavior-analysis/query`（charging） | `{vin, code:"NHSJ", mm, pt}` + 可选 `updateTime`；**永远不带 `isAiSmartDriving`** |

- 请求头：能耗最小头集合（见 §3.2），`Content-Type: application/json; charset=UTF-8`；所有请求带 `x-token`、`x-timestamp`、`x-nonce`、`x-appKey`、`x-sign`。
- `mm` / `pt`：
  - `month` 参数（app 层）统一传 `YYYY-MM`；实现也接受 `YYYYMM`（并宽容 `/`），请求体一律写 `mm: "YYYYMM"`；非法月份在发请求前抛 `protocol`（如 `月份参数格式应为 YYYY-MM`、`月份参数超出范围（01-12）`）。
  - `pt` 参数非空时**原样**写入；为空时使用注入时钟的**本地时间**格式化为 `YYYY-MM-DDTHH:mm:ss`（不强制时区、不转 UTC）。
  - 示例：`month: '2026-12', pt: '2026-12-30T17:50:00'` → `{"mm":"202612","pt":"2026-12-30T17:50:00"}`。
- `updateTime`：driving / charging 可选；空白字符串视为未传。
- `isAiSmartDriving`：仅 driving 支持；`true` 与 `false` 都会显式写入（区分未传与 false）；charging 的方法签名不接收该参数，body 构造也不会写入。
- `code`：config 可选；driving / charging 可选（默认 `NHSJ`）；summary / trend 固定 `NHSJ`。`code` 是功能码，**不是 token**。
- 六个方法都返回完整 envelope；`data` 可能为 `null` 或 `data.isHasData == 0`，由归一化层/UI 显示空态，不在协议层伪造。
- 不实现「选择最早月份」的 `find-bind-time` 接口（README 标注 POC 未包装；客户端月份筛选由 UI/归一化处理）。

### 4.6 车图资源：`fetchVehicleImageResource`

```dart
Future<String> fetchVehicleImageResource(MgSession session, String vin);
```

只读获取官方车图资源包链接（**不下载、不解压、不落盘**）。参考实现：公开 morelive 的 `LiveAPIClient.vehicleImageResource` / `send`（2026-12-25 抓包资料）；**真实账号调用返回 HTTP 200 / `14106`（未取得 URL）**，见 §8.2 第 13 条。

```http
GET https://mp.ebanma.com/app-mp/vehicle/2.0/getImgResourceByVinWithOstype?data=<URL 编码 JSON>
Content-Type: application/x-www-form-urlencoded
Accept: application/json
token: <swapToken>
userid: <saicUserId>          # saicUserId 非空时发送
brandCode: 2
appId: MG
app-type: mgapp
versionCode: 2.2.9
channelID: MG
os: iOS
osVersion: 18.0
Model: ehs
Accept-Language: zh-cn
timestamp: <ms>
X-client-id: App
Uuid: <deviceId>
User-Agent: MGProject_PD/2.2.9 (iPhone; iOS 18.0; Scale/3.00)
```

query `data` 为紧凑 JSON（`Uri.encodeComponent` 编码，`data=` 是唯一 query 参数）：

```json
{
  "vin": "<VIN>",
  "ostype": "IOS",
  "appVersion": "2.0",
  "appId": "MG",
  "timestamp": "<ms>",
  "token": "<swapToken>"
}
```

- 认证与旧版 mp 车辆列表一致：`token` 头 = `swapToken`、`userid` 头 = `saicUserId`；`data` 内也带 `token`。**不带 `sign` / `x-sign`**，也不混入任何 Zone 头；不依赖 `zoneAccessToken`（会话只需 `swapToken`；`saicUserId` 可缺省——缺省或空白时不发送 `userid` 头）。
- `timestamp` 与 `data.timestamp` 使用同一个注入时钟毫秒值；`vin` 两端空白被 trim 后只出现在 query `data` 中，不进入路径。
- 固定值来自 `LegacyMpConfig`（`zone_config.dart`）：`versionCode: 2.2.9` / `os: iOS` / `osVersion: 18.0` / `Model: ehs` / `User-Agent` / `ostype: IOS` / `appVersion: 2.0`；`Uuid` 使用 `MgClient.deviceId`（参考实现用随机 UUID v4，该差异未验证）。
- 请求方法为 GET，无 body；不自动重试、不自动刷新令牌。HTTP 401 或业务码 14101/14102 等登录失效 → `MgErrorKind.auth`（调用方需重新登录/刷新令牌后再试）；其余业务失败 → `business`（上游文案经脱敏）；非 2xx 映射同 §6。
- 响应：`data.url` 为阿里云 OSS 上的 `carbody-img/<hash>.zip` 链接（含 `Expires`/`Signature` 等签名参数）。仅解析 `data.url` 并**原样返回**（两端空白 trim）；缺失/空 → `protocol`（`code: image_url_missing`，`userMessage: 车图资源响应缺少 url（data.url）`）；非 `http`/`https` 绝对链接 → `protocol`（`code: image_url_invalid`）。
- 成功码宽容同 Banma / 旧版层（`resultCode/code ∈ {0,200}` 或缺失；`err_resp` 优先）。
- 安全：日志只记录 `GET <path> -> HTTP <status>`，不记录 query `data`、`swapToken`、`saicUserId`、VIN 或返回 URL；异常 `toString()`/`userMessage` 同样不包含这些值；不持久化 URL。
- **真实调用结果（2026-12-31）**：真实账号实测 HTTP 200 / `err_resp.code=14106 / msg=请求失败，请重试`，无 `data.url`；同会话旧版 `findBoundVehicleList` 返回 `14102`（Zone 正常）。据此本接口疑需 mp 网关登录（如短信登录）token，`loginV2 + getOutSideServiceToken` 的 `swapToken`/`saicUserId` 不被旧版 mp 接受。成功路径、字段形态与失败码仍属未验证假设；未能取得官方车图。

---

## 5. 会话模型（`MgSession`）

字段严格对齐 TEAM_SPEC §3.2：

```dart
class MgSession {
  final String loginToken, userId, phoneMasked;
  final String? swapToken, saicUserId, zoneAccessToken, zoneUserId, nickname;
  final DateTime? expiresAt;
  Map<String, dynamic> toJson();
  factory MgSession.fromJson(Map<String, dynamic> json);
}
```

- `toJson()` 输出全部字段（含真实令牌），**只可用于安全存储（Android Keystore / iOS Keychain 对应的 `flutter_secure_storage`）**，禁止用于日志、备份、导出或界面；`expiresAt` 以 UTC ISO8601 字符串保存。
- `fromJson()` 宽容：缺字段按空串/null；兼容 `login_token`/`user_id`/`zone_access_token` 等 snake_case；`phoneMasked` 已脱敏则原样保留，只有原始 `phone/mobile` 时才脱敏；`expiresAt` 支持 ISO 字符串、秒/毫秒时间戳。
- 脱敏辅助：
  - `MgSession.maskPhone('13800000707') == '138****0707'`；对短串/空串有安全兜底。
  - `toString()`、`toRedactedJson()`、`sessionRedactedJson()` 隐藏所有令牌、用户 ID、昵称，只保留 `phoneMasked` 与「是否已获取」状态，供日志/诊断。
- `hasLoginToken` / `hasZoneToken` / `hasLegacyToken` / `isExpiredAt(now)` 便于 controller 判断。
- 安全存储由 storage 层负责；**备份格式不含会话/令牌**（TEAM_SPEC §6）。协议层不落盘。

---

## 6. 成功码、错误分类与重试

### 6.1 成功判定（宽容）

| 层 | 判定 |
|---|---|
| Banma / 旧版（登录、令牌交换、旧版车辆列表） | `err_resp` 不存在或 `code ∈ {0,200}`；顶层 `code` / `resultCode` 若存在须为 `0` 或 `200`；`success/isSuccess == false` 或 `data.loginResult == false` 视为失败；字段缺失时按成功尝试解析（再由必需字段校验兜底） |
| Zone（车辆/车况） | `err_resp` 不存在或成功码；顶层 `code` 若存在须为 `200`；`code` 缺失/为空时回退 `resultCode ∈ {0,200}`；`success == false` 失败 |
| 能耗六接口 | 同 Zone，`code == 200` 为成功（**`code == 0` 视为业务失败**）；缺 `code` 时宽容（`resultCode ∈ {0,200}` 或无错误指示） |

- 数字/字符串成功码均接受（`200`、`'200'`、`200.0` 归一化）。
- 上述成功码规则基于桌面 README 与实车响应（`code=200`）；旧版 `resultCode` 为 0/200 的宽容来自 MGLite/公开资料。

### 6.2 `MgErrorKind`

| kind | 触发 | 典型 `userMessage` |
|---|---|---|
| `network` | `SocketException` / `HandshakeException` / `HttpException` / `http.ClientException` | `网络不可用，请检查连接后重试`、`网络请求失败，请检查连接后重试`、`安全连接失败，已停止请求` |
| `timeout` | 20s 超时、HTTP 408 | `请求超时，请检查网络后重试`、`请求超时（HTTP 408），请稍后重试` |
| `auth` | HTTP 401；业务码 `401/14101/14102/14103/14108`；上游文案命中登录失效关键词（如「登录已失效」「账号已失效」「请重新登录」「令牌为空」「token expired」「unauthorized」等）；刷新失败 | `登录已失效，请重新登录` |
| `business` | HTTP 400/403/409/422/429；`err_resp` 业务码非成功；`code/resultCode` 非成功；`success=false` | 上游脱敏文案（优先 `err_resp.msg`/`msg`/`resultMsg`/`message`），否则 `请求失败（业务码 X），请稍后重试` / `请求参数有误（HTTP 400），请检查输入后重试` 等 |
| `protocol` | 非 HTTPS（`insecure_transport`）、响应为空/非 JSON/非对象、HTTP 404/3xx/5xx、必需字段缺失（`login_token_missing`、`user_id_missing`、`zone_token_missing`、`image_url_missing`、`image_url_invalid`）、非法 month/VIN 等 | 如 `服务端响应格式异常（HTTP 200）`、`登录响应缺少令牌，请稍后重试或更新应用`、`月份参数格式应为 YYYY-MM`、`车图资源响应缺少 url（data.url）` |
| `unknown` | 未预期异常（不泄露原始内容） | `网络请求失败，请稍后重试` |

- HTTP 状态映射：`400/403/409/422/429 → business`；`401 → auth`；`408 → timeout`；`404/3xx/5xx → protocol`；其余 4xx → `business`，其余 → `protocol`。
- `MgApiException` 字段：`kind, code, userMessage, httpStatus, cause`；`code` 优先取上游业务码（`err_resp.code`、`code`、`resultCode`），否则为 HTTP 状态码字符串；`httpStatus` 为实际 HTTP 状态码（业务失败时为 200）。
- 上游错误文案经 `_sanitizeMessage`：`redactForLog` 脱敏（手机号、VIN、token 形态）、去 HTML 标签、折叠空白、截断，再展示；**不会展示原始异常、请求头、请求体或 cause**。
- `MgApiException.toAppException()` 映射到 `AppException`（`AppErrorKind` 同名 1:1）；`canRetry` 对网络/超时/协议错误为 true，对 auth/business/unknown 为 false。
- 登录失败不重试；**本层没有自动重试/轮询**，只有 §6.3 的 401 刷新一次。

### 6.3 401 / 登录失效处理与 `refreshZoneToken`

- Zone / 能耗请求（`fetchVehicles` 的 Zone 回退、`fetchVehicleStatus`、六个能耗方法）收到 HTTP 401 或业务登录失效（`code=401`、`err_resp.code=14101/14102/...`、文案命中）时：
  1. 若会话有 `loginToken` 且本次操作尚未刷新过，调用一次 `getOutSideServiceToken`（与登录第二步相同）换取新令牌；
  2. 用新会话**重试原请求一次**；
  3. 刷新失败、或重试仍为登录失效 → 抛 `MgErrorKind.auth`；不无限重试。
- `fetchVehicles` 的旧版 + Zone 回退共享「一次刷新预算」；旧版已刷新过则 Zone 不再刷新。
- **车图资源接口不参与自动刷新**：`fetchVehicleImageResource` 收到 HTTP 401、业务码 14101 或登录失效文案时直接抛 `MgErrorKind.auth`，不自动刷新 `swapToken`/Zone 令牌、不重试；它也不读写 `currentSession` 缓存。调用方需重新登录/刷新后再试。
- 刷新成功后，新会话保存在 `MgClient.currentSession`；同一 `loginToken + userId` 的后续请求（即使调用方仍传旧的 `MgSession` 对象）会复用已刷新令牌，避免每次 401 都重复刷新。调用方如需持久化，请读取 `currentSession`。
- `refreshZoneToken(session)` 是公开的尽力实现：用 `session.loginToken` 重调交换接口，保留 `loginToken/userId/phoneMasked/nickname/expiresAt`，更新 `swapToken/saicUserId/zoneAccessToken/zoneUserId`（响应缺失的可选字段保留旧值）；不触发登录。上游业务/鉴权/协议失败统一抛 `auth`；网络/超时/未知异常保留原类型抛出。**自动 401 刷新路径会把任何刷新失败统一转为 `auth`。**
- 桌面 README 指出 POC 没有刷新 token 流程（收到 401/失效业务码清空会话并重新登录），且同一账号与手机 MG Live 同时在线会互踢；`refreshZoneToken` 是尽力而为，**不能保证服务端接受旧 `loginToken` 重新交换**（见 §8.2）。

---

## 7. 安全与隐私

- 仅 HTTPS：所有请求 URL 由 HTTPS 常量拼出，且 `_assertHttps` 拒绝非 `https` scheme；**不关闭、不绕过证书校验**，不引入信任任意证书的代码。
- 超时：默认 20s（可注入），覆盖连接+响应等待。
- 日志：默认无日志；注入 `logger` 时仅记录 `<METHOD> <path> -> HTTP <status>` / `-> timeout|network error|...`，统一经 `redactForLog`（VIN、手机号、Bearer token 等被掩码）；路径本身若含 VIN 也会被掩码。**不记录 password、loginToken、swapToken、zoneAccessToken、x-sign、请求体、响应体**。
- 车图资源：日志只输出 `GET /app-mp/vehicle/2.0/getImgResourceByVinWithOstype -> HTTP <status>`，**不记录 query `data`（内含 `swapToken`）、`userid`、VIN 与返回的 OSS URL**；`fetchVehicleImageResource` 返回的 URL 含 OSS 签名参数（`Expires`/`Signature`），只交由调用方展示/使用，不持久化、不写文档/日志/测试夹具。错误文案与 `MgApiException.toString()` 不含 URL、query 或 token。真实车图资源仅用于本人在本机查看；链接不要分享或提交到仓库。
- 异常：`MgApiException.toString()` 不包含 `cause`；`userMessage` 经脱敏；`MgSession.toString()` 不包含令牌；协议层无 `print`/`debugPrint`。
- 测试：所有 HTTP 测试均使用 `package:http/testing.dart` 的 `MockClient`；**不访问任何真实网络/真实账号**；测试数据全部为演示值（假 VIN `LSJDEM07A0A000001`/`...002`、假令牌、假手机号 `13800000707`）。固定签名向量使用公开 MGLite SelfTest 数据与演示数据。
- 凭据：`appKey/appSecret/privateKey` 仅内置于客户端常量（无法做到真正保密）；不公开分发 APK/IPA、不上架应用商店；真实登录默认关闭，每次启动由用户显式开启，且只尝试一次（由 controller/UI 保证）。
- 只读：协议层不包含任何控车/写接口；`vp/`、`cvcc/`、`charge/1.0/chargeControl` 等一律不实现。
- 合规：MG Live 及其接口为非公开协议；官方《用户协议》6.13(4) 限制未经授权的第三方工具接入。本 App 仅供车主本人只读研究与个人使用，风险自担。

---

## 8. 已验证 / 未验证（诚实边界）

### 8.1 已在本机离线验证

- **纯 Dart SHA-256/HMAC-SHA256** 与 Python `hmac/hashlib` 逐字节一致（`BanmaSigner`、`ZoneSigner`）；
- **Banma 公开 MGLite SelfTest 6/6 向量**通过 `BanmaSigner.standardBase64` 命中；生产 `sign` 与 Python 独立向量一致（含中文数据、排序、Base64URL 无填充、路径归一）；
- **Zone 固定向量**：`currentVehicle`（含 Lead 参考值 `SQWMvsxd...`）、`queryMappingData`、`config GET`、`accumulate GET`、`summary`、`trend`、`driving`、`charging` 与 Python 独立计算一致；
- **登录 + 令牌交换**（MockClient）：表单结构、Banma 签名、请求头、演示响应解析、多形态响应容错、JWT `exp`、缺令牌/缺 Zone 令牌协议错误、失败只请求一次不重试；
- **车辆**：旧版空 → Zone 回退、旧版非空不调 Zone、旧版业务失败回退、旧版 401 刷新重试、无 swapToken 跳过旧版、Zone 多形态解析与去重；
- **车况**：路径/方法/JSON 体/Zone 富头/签名/envelope 透传；业务失败；HTTP 401 刷新一次并重试、刷新后的会话复用、刷新失败/重试仍 401 → auth、业务码 401 处理；
- **六个能耗接口**：路径/方法/请求体/最小头/签名/envelope；`month=YYYY-MM → mm=YYYYMM`、`pt` 原样/空值回退；driving/charging 的 `updateTime`、`isAiSmartDriving` 差异（charging 永不传）；非法 month/空 VIN 本地拒绝；
- **车图资源（旧版 mp，MockClient）**：GET + 唯一 query `data`（`{vin, ostype:"IOS", appVersion:"2.0", appId:"MG", timestamp, token}`）、旧版 mp 客户端头、`token`=`swapToken`、`userid`=`saicUserId`（缺省/空白时不发送）、无 `sign`/Zone 头、`vin` trim 且不进入路径、`data.url` 原样返回；`resultCode=0`/`code=200`/缺 code 宽容；`data.url` 缺失 → `protocol(image_url_missing)`、非 `http/https` 或非绝对地址 → `protocol(image_url_invalid)`；业务失败保留脱敏文案；14101/HTTP 401 → `auth` 且不刷新/不重试；空 VIN/缺 `swapToken` 本地拒绝不发请求；日志与异常不泄露 token/VIN/URL；无需 `zoneAccessToken`；
- **错误映射**：网络、超时、HTTP 400/401/403/404/408/429/302/5xx、空/非 JSON/非对象、业务码（`err_resp`/`code`/`resultCode`）、`err_resp` 成功码、缺 code 宽容、`code=0` 能耗失败；
- **安全**：日志与错误文案脱敏、`x-token` raw/bearer/已有 Bearer 不重复、默认 MG_APP 与 MG Live 预设切换、HTTPS 常量；
- 测试命令：`flutter test test/mg`（**75 个用例**，含车图资源 14 个用例）；`flutter analyze lib/services/mg test/mg` 无问题。

### 8.2 未验证 / 不确定项（真机前必须知道）

1. **已完成/仍待**：真实账号只读 E2E 已通过本机 web-verify 完成（登录 → 令牌交换 → Zone 车辆 → 车况 → 六个能耗接口全部成功，2026-12-30）；App 内真实账号 UI 端到端、其它 MG 车型和真实手机仍未验证；官方接口/签名/风控仍可能随版本变化，真实登录可能挤掉手机 MG Live。
2. **`loginV2` 请求字段与登录风控头**：2026-12-30 已用真实账号经 `web-verify` 登录成功（默认登录体 `mobile/password/brandCode/appType/deviceId/platformType/appVersion` + `X-client-id/versionCode/channelID/os/Accept-Language/Uuid` 风控头被接受），并成功换取 Zone 令牌；账号字段 `mobile` 与密码字段 `password` 对该账号/版本有效。其它 MG 车型/App 版本或风控升级仍可能要求不同字段/头/设备校验；如失败（400/风控/验签/密码为空），请对照抓包调整 `MgClient.defaultLoginPayload` / `loginPayloadBuilder` / `zone_config.dart`，可用 `web-verify/` 快速试字段变体。
3. **Banma 签名变体**：生产签名（相对 path + Base64URL 无填充 + `BanmaConfig.privateKey`）已随真实账号 loginV2 请求成功通过；旧版 `findBoundVehicleList` 使用 swapToken 时返回 14102（登录已失效），由 Zone 回退接手。公开 MGLite SelfTest 是「含 `/app-mp` path + 标准 Base64」；公开 MGControl 还使用另一账号签名密钥——这些不是本实现的生产路径。
4. **令牌交换的请求形式与字段**：本实现按桌面 README 用 `POST` + 表单 `data`（`types/deviceId/token/brandCode`）+ 与 loginV2 相同的 Banma 签名；真实账号已成功换取 swapToken/saicUserId/zoneAccessToken/zoneUserId，响应字段解析被验证可用。`refreshZoneToken` 依赖服务端接受旧 `loginToken` 重新交换，仍未真实验证。
5. **旧版 `findBoundVehicleList`**：真实账号调用返回 14102，自动回退 Zone 成功；请求体只带 `nonce`、认证放 `token`/`userid` 头的具体实现未获得成功样本（不影响 Zone 主路径）。
6. **Zone 默认预设**：默认 MG_APP + raw 已于 2026-12-30 用真实账号验证通过车辆/车况/六个能耗接口。若其它车型或后续版本验签失败，可切换 `MG_ZONE_PRESET=mg_live`（或覆盖 key/secret/tokenStyle）；MG Live 常量在 MG07 车况接口的公开抓包中命中过，未做真实账号 E2E。
7. **响应成功码/字段形态**：真实账号确认 loginV2/令牌交换成功、Zone 车辆 200、车况 `code=200`、六个能耗接口 `code=200`；解析规则按真实响应验证。其它车型可能返回 `data` 空 / `isHasData=0` 或其它成功码形态，仍需逐一验证；测试锁定当前规则。
8. **driving/charging 可选字段**：`updateTime`、`isAiSmartDriving` 的取值语义与是否必传未逐一验证；本实现默认不传（除 driving 显式传入时），charging 永不传 `isAiSmartDriving`。真实账号六个接口在不传这些可选字段的情况下均返回 200。
9. **`refreshZoneToken` 与自动刷新副作用**：真实服务端可能对重复交换/并发请求有风控或使旧令牌失效；本层只在 401 时刷新一次、单线程顺序调用，无轮询。刷新会更新 `swapToken`，可能影响其他端（如手机 App）——与账号互踢风险一致。
10. **`expiresAt` 语义**：登录响应的 `expiry_time` 与 JWT `exp` 的时区/单位（秒/毫秒）按公开资料处理（毫秒时间戳与秒级 JWT `exp`）；只用于提示，不用于自动登出。
11. **非 HTTPS/证书**：仅 HTTPS 守卫已实现；真实账号请求均经 HTTPS 成功（系统证书校验），未额外验证代理/抓包环境。
12. **`MG_ZONE_APP_KEY/SECRET` 覆盖**：通过 `--dart-define` 的编译期覆盖路径已实现但未在真机验证；`MG_ZONE_PRESET` 为额外开关，未列在 TEAM_SPEC 原始要求中。
13. **车图资源接口（`fetchVehicleImageResource` / 旧版 mp `getImgResourceByVinWithOstype`）**：**真实账号已实测但未成功**（2026-12-31）——HTTP 200，`err_resp.code=14106 / msg=请求失败，请重试`，无 `data.url`；同会话旧版 `findBoundVehicleList` 返回 `14102`（Zone 正常）。疑为旧版 mp 接口需要 mp 网关登录（如短信登录）token 而非 `swapToken`；当前 App 未实现该登录方式，**官方车图未能获取**，首页保留原创车图。以下为原未验证假设：未验证假设：旧版 mp GET + query `data` 与 `token`/`userid` 头、无 `sign` 被真实网关接受；iOS 客户端头（`versionCode 2.2.9`/`os iOS`/`osVersion 18.0`/`Model ehs`/`User-Agent`）与 `Uuid=deviceId`（参考实现为随机 UUID v4）可被接受；`ostype=IOS`/`appVersion=2.0` 对目标车型返回 `data.url`；真实响应必为 `data.url` 且为 OSS `carbody-img/*.zip`；非车主/无资源车型/资源未发布时的业务码与 HTTP 状态未知；返回的 OSS 链接有效期（`Expires`）与是否需要额外鉴权未知。本层不下载/不解压/不缓存 zip；仅返回链接。

---

## 9. 与桌面 README / 公开资料的偏差和取舍

| 项 | 决策 | 原因 |
|---|---|---|
| 登录/旧版请求体 | 统一用表单 `data=<URL 编码 JSON>`（`Content-Type: application/x-www-form-urlencoded; charset=UTF-8`）；非 MGLite 的 JSON body `{"data":"..."}` | 桌面 README 明确「表单字段 `data` 为 JSON」「旧版请求采用表单 `data=<JSON>`」；POC 以此验证成功 |
| Banma path/编码 | 生产用相对 path + Base64URL；另留 `standardBase64` 对照 MGLite 向量 | TEAM_SPEC/桌面 README 为真源；MGLite 向量作为公开回归基线 |
| 登录字段 | 保守字段集合 + `loginPayloadBuilder` 注入点；`nonce` 自动追加 | 公开资料缺失，最小化猜测并保留快速修正能力 |
| 令牌交换 | `POST` + 表单 `data`，`token` 字段承载登录令牌；`refreshZoneToken` 复用它 | 按桌面 README；公开 MGControl 的 GET 形式记为备选 |
| 车辆来源 | 旧版非空 → 返回 legacy；旧版空/失败 → Zone；不混用 | 任务要求「先旧版，空则 Zone」；同时满足「回退后的车辆只保留 Zone」 |
| 旧版失败 | 非 401 失败静默回退 Zone；401 先刷新重试一次 | 旧版对授权账号实测为空/可能失败；Zone 是当前账号的可用数据源 |
| 车辆/车况头 | 在 README 基础上补充 MGLite 抓包中的 `t-brand/t-tenantcode/t-channel/sdk-version-*/t-usertype/t-platform/t-osversion/t-deviceversion/t-devicescreen/t-deviceid/path`（车况加 `vin`） | 公开抓包真实客户端如此发送；「多带无害」；仅能耗接口保持 README 最小集合 |
| 能耗成功码 | `code==200`；`code=0` 视为失败；缺 code 宽容 | README 明确「上游成功码是 code == 200，不是旧版 resultCode」 |
| 月份/时间参数 | `month` 接受 `YYYY-MM`（主）与 `YYYYMM`；`pt` 非空原样、空则时钟本地时间 | controller 统一传 `YYYY-MM`；TEAM_SPEC 原写 `YYYYMM`，两者兼容；避免时区歧义 |
| driving/charging 可选参数 | 在 TEAM_SPEC 方法签名上**增加可选** `updateTime`、`isAiSmartDriving`（仅 driving）、`code`；不改变必需参数 | README 明确这些可选字段；保持旧调用兼容 |
| 成功判定 | Zone `code==200`；Banma `code/resultCode ∈ {0,200}`；宽容缺 code / `err_resp` 成功码 / 数字字符串 | README 与实车验证的 `code=200` + 旧版 `resultCode` 兼容 |
| 401 自动刷新 | 每个操作最多刷新一次并重试一次；刷新后会话缓存到 `currentSession`；同账号后续请求复用 | 满足「401 时 refreshZoneToken 一次」并避免旧 session 反复触发刷新；controller 无需改签名 |
| 错误映射 | 400/403/429 → business；404/3xx/5xx → protocol；408 → timeout；401 → auth | 便于 UI 区分「输入/权限/频率」与「应用/服务异常」；与 `AppException` 对齐 |
| 纯 Dart HMAC | 自实现 SHA-256/HMAC-SHA256，不引入 `crypto` 依赖 | 项目 pubspec 仅含 `http` 等依赖；避免额外依赖与版本协调；已用 Python 与公开向量验证 |
| 额外构造参数 | `zoneConfig`、`random`、`logger`、`loginPayloadBuilder` | 便于离线测试、预设切换与字段不确定时的快速修复；无参构造保持兼容 |
| 额外 `MG_ZONE_PRESET` | 支持 `mg_live`/`mg_app` 切换 | 默认取桌面 POC 使用的 MG_APP；与 MG Live 原生抓包常量存在冲突，保留零改代码切换手段 |
| 旧版请求体 | 仅 `nonce`；`token/userid` 放请求头 | 桌面 README 未给字段；MGLite 通用旧版请求构造仅追加 nonce；README 明确 mp 域请求使用 swapToken/saicUserId |
| 车图资源 | 旧版 mp `GET ?data=`；`token`/`userid` 头 + `data.token`；不带 `sign`；不复用 Zone 签名/刷新；仅接受 `http/https` 绝对 URL 并原样返回 `data.url`；`saicUserId` 为空时不发 `userid` 头 | 对齐公开 morelive `LiveAPIClient.vehicleImageResource` / `send`（同时 `call` 自动补 `appId/timestamp/token`）；旧版 mp 的 sign 非强制；不自动刷新避免额外副作用；缺失/非法 URL 不返回半截结果 |

---

## 10. 测试

```bash
cd mg_go
flutter analyze lib/services/mg test/mg
flutter test test/mg
```

- 当前：**75 个用例全部通过**（`flutter test test/mg`），分析 0 issue；全部使用 `MockClient`，**不访问真实网络**。
- 测试文件：
  - `test/mg/mg_signer_test.dart`：Banma 6 组公开向量 + 生产向量、Zone 固定向量、nonce/UUID、ZoneConfig/预设/覆盖/token 样式；
  - `test/mg/mg_session_test.dart`：会话 JSON 往返、多形态容错、脱敏、过期判断、异常到 `AppException` 映射；
  - `test/mg/mg_client_login_test.dart`：登录/令牌交换完整请求断言、多形态响应、JWT exp、失败不重试、`refreshZoneToken`；
  - `test/mg/mg_client_data_test.dart`：车辆/车况/六个能耗接口、401 刷新一次与复用、字段差异、成功码/业务码、网络/超时/HTTP 状态/协议错误、日志与错误文案脱敏；
  - `test/mg/mg_client_vehicle_image_test.dart`：车图资源 GET/data query/旧版头/token+userid/无 sign、成功码宽容、URL 解析与非法 URL、缺失 `data.url`、业务失败与 14101/401、空 VIN/缺 swapToken、日志与异常脱敏、缺 `saicUserId` 不发 `userid` 头；
  - `test/mg/mg_test_support.dart`：测试常量、Mock 辅助与签名重算断言（非测试入口）。
- Python 独立核对脚本用于生成 Zone/Banma 固定向量（未入库）；公开 MGLite SelfTest 6 组向量直接来自 `.reference/MGLite/MGLite/Sources/SelfTest.swift`。
- 真机/真实账号验收需由用户在设备上显式开启「本次允许真实登录」后手工执行；测试不得使用真实账号或真实 VIN。

---

## 11. 合规与风险提示

- 本项目为非官方个人只读工具，与上汽集团 / 名爵 / 斑马 / 零束无关联或背书；MG Live 及其接口为非公开协议。
- 官方《用户协议》6.13(4) 限制未经授权的第三方工具接入及复制客户端与服务器交互数据；请仅使用本人有权限的账号与车辆，自行评估账号与合规风险。
- 真实登录可能使手机 MG Live 被挤下线；不要把真实凭据、真实 VIN、真实响应写入仓库、Issue、日志或测试夹具。
- 车图资源包（`carbody-img/*.zip`）为官方车型素材；仅限本人在本机查看，不要二次分发、公开托管或用于商业用途；OSS 链接含签名参数，不要粘贴到 Issue/文档/聊天记录。
- `appKey/appSecret` 内置于客户端无法真正保密；不要公开分发 APK/IPA 或上架应用商店。
