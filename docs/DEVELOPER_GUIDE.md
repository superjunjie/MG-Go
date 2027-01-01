# MG 行车助手开发指南（MG-Go / MG Live 只读协议实测版）

> 面向：准备基于本仓库继续开发「MG 行车助手」（MG-Go）的开发者。
> 覆盖：密码登录、令牌交换、Banma / Zone 两套签名、车辆列表、车况、六个能耗接口、车图接口、响应参数解释、错误与重试、实测边界、高德足迹研究结论。
> 最后更新：2026-12-31（Asia/Shanghai）；对应仓库版本 **MG-Go 1.3.0+5**。
>
> 真源文档：[PROTOCOL.md](PROTOCOL.md)（协议契约）、[QUERY_MAPPING_DATA_FIELDS.md](QUERY_MAPPING_DATA_FIELDS.md)（149 个车况字段字典）、[VERIFICATION.md](VERIFICATION.md)（真实验证）、[DATA_MODEL.md](DATA_MODEL.md)（归一化）。本文是面向开发者的总览与速查；字段语义有冲突时，以上述专项文档和真实字段字典为准。
>
> **重要声明**：这是**非官方、只读、个人自用**的研究与实现，与上汽集团 / 名爵 / 斑马 / 零束 / 高德均无关联或背书。MG Live 及其接口是非公开协议，官方用户协议可能限制第三方客户端接入；请只在**本人有权限的账号与车辆**上验证，自行评估账号、风控与合规风险。**不要公开分发 APK / 签名常量，不要公开本仓库，不要把真实凭据、VIN、令牌、坐标、原始响应提交到任何仓库、Issue、日志或聊天。** 本文中的令牌、VIN、手机号、坐标与链接均为占位符或虚构值；车况/能耗示例数值仅用于说明字段含义。

---

## 目录

1. [先看结论：系统边界与完整链路](#1-先看结论系统边界与完整链路)
2. [公共约定：Host、设备、签名与请求格式](#2-公共约定host设备签名与请求格式)
3. [步骤一：手机号 + 密码登录 `loginV2`](#3-步骤一手机号--密码登录-loginv2)
4. [步骤二：交换令牌 `getOutSideServiceToken`](#4-步骤二交换令牌-getoutsideservicetoken)
5. [步骤三：车辆列表（旧版 + Zone 回退）](#5-步骤三车辆列表旧版--zone-回退)
6. [步骤四：车况 `queryMappingData` 与响应参数详解](#6-步骤四车况-querymappingdata-与响应参数详解)
7. [步骤五：六个能耗 / 驾驶 / 充电接口](#7-步骤五六个能耗--驾驶--充电接口)
8. [步骤六（可选）：官方车图资源](#8-步骤六可选官方车图资源)
9. [错误码、成功判定、刷新与重试](#9-错误码成功判定刷新与重试)
10. [实测状态与未验证边界](#10-实测状态与未验证边界)
11. [高德行程 / 足迹研究结论](#11-高德行程--足迹研究结论)
12. [本仓库实现地图、测试与验证台](#12-本仓库实现地图测试与验证台)
13. [从零实现清单与常见坑](#13-从零实现清单与常见坑)
14. [更多接口线索与后续方向](#14-更多接口线索与后续方向)
15. [参考文档](#15-参考文档)

---

## 1. 先看结论：系统边界与完整链路

### 1.1 只读边界

当前已实现、且经真实账号验证的完整链路是：

```text
手机号+密码
   │  POST /app-mp/user/1.0/loginV2                  （Banma 签名）
   ▼
loginToken + userId
   │  POST /app-mp/user/1.1/getOutSideServiceToken   （Banma 签名）
   ▼
swapToken + saicUserId + zoneAccessToken + zoneUserId
   │
   ├─ 旧版车辆列表 POST /app-mp/user/2.0/findBoundVehicleList（Banma + token/userid）
   │        └─ 真实账号返回 14102（auth）→ 刷新重试一次 → 仍失败回退 Zone
   │
   ├─ Zone 车辆列表 POST /car/api/app/currentVehicle          （Zone 签名 + 富头）
   │        └─ 真实返回 1 辆 MG 07
   │
   ├─ 车况 POST /biz/cvl/digitalMapping/queryMappingData     （Zone 签名 + 富头 + vin）
   │        └─ 扁平 149 业务字段 + 126 个 *_updateTime
   │
   ├─ 六个能耗接口（/cid/*）                                  （Zone 签名 + 最小头）
   │        ├─ 配置 / 累计 / 月度总览 / 趋势 / 驾驶行为 / 充电行为
   │
   └─ （实验性、未成功）旧版 mp 车图资源 getImgResourceByVinWithOstype
```

**只做只读**：不实现门锁、空调、车窗、后备箱、寻车、座椅加热、数字钥匙、充电控制、预约充电、OTA、消息已读等写/控车接口，也不实现 `vp/`、`cvcc/`、`charge/1.0/chargeControl` 等写路径。截至 2026-12-31，**未发现可用的 MG Live 历史行程 / GPS 轨迹 / 逐条充电账单接口**；不要用假数据填充这些页面。

### 1.2 接口总表

| # | 能力 | Method | URL | 认证 / 签名 | 真实账号结果（2026-12-30/31） |
|---|---|---|---|---|---|
| 1 | 密码登录 | POST | `https://capi-pv.saicmotor.com/app-mp/user/1.0/loginV2` | Banma 签名 + 登录风控头 | HTTP 200，登录成功 |
| 2 | 令牌交换 | POST | `https://capi-pv.saicmotor.com/app-mp/user/1.1/getOutSideServiceToken` | Banma 签名 | HTTP 200，取得 `swapToken` / `saicUserId` / `zoneAccessToken` / `zoneUserId` 等 |
| 3 | 旧版车辆列表 | POST | `https://mp.ebanma.com/app-mp/user/2.0/findBoundVehicleList` | Banma 签名 + `token`/`userid` 头 | 返回 `14102 登录已失效` → 刷新重试一次 → 仍失败回退 Zone |
| 4 | Zone 车辆列表 | POST | `https://app-vc.z-onesoft.com/car/api/app/currentVehicle` | Zone 签名 + 富头，无 body | HTTP 200，1 辆 MG 07 |
| 5 | 车况 | POST | `https://app-vc.z-onesoft.com/biz/cvl/digitalMapping/queryMappingData` | Zone 签名 + 富头 + `vin` 头，JSON body | HTTP 200，`code=200` |
| 6 | 能耗配置 | GET | `https://app-vc.z-onesoft.com/cid/dict-mode-config/find-config-By-function-code-vin/{code}/{vin}` | Zone 签名 + 最小头 | HTTP 200，`code=200` |
| 7 | 历史累计 | GET | `https://app-vc.z-onesoft.com/cid/comprehensive-data/find-accumulate-data/{vin}` | Zone 签名 + 最小头 | HTTP 200，`code=200` |
| 8 | 月度总览 | POST | `https://app-vc.z-onesoft.com/cid/comprehensive-data/query` | Zone 签名 + 最小头，JSON body | HTTP 200，`code=200` |
| 9 | 能耗趋势 | POST | `https://app-vc.z-onesoft.com/cid/comprehensive-data/find-energy-consumption` | Zone 签名 + 最小头，JSON body | HTTP 200，`code=200` |
| 10 | 驾驶行为 | POST | `https://app-vc.z-onesoft.com/cid/driving-behavior/find-performance` | Zone 签名 + 最小头，JSON body | HTTP 200，`code=200` |
| 11 | 充电行为 | POST | `https://app-vc.z-onesoft.com/cid/charging-behavior-analysis/query` | Zone 签名 + 最小头，JSON body | HTTP 200，`code=200` |
| 12 | 车图资源（实验性） | GET | `https://mp.ebanma.com/app-mp/vehicle/2.0/getImgResourceByVinWithOstype?data=...` | 旧版 mp 头（`token`/`userid`，无 `sign`） | HTTP 200，但 `err_resp.code=14106`，未取得 URL |

社区公开资料里的 `vp/1.2/getVehicleStatus`、`findBoundVehicleInfo`、`getFuncByVin`、蓝牙钥匙、消息等**尚未接入**，见 §14。

### 1.3 会话模型

`MgSession` 保存：

| 字段 | 来源 | 用途 |
|---|---|---|
| `loginToken` | `loginV2` | 交换令牌、刷新 Zone 令牌 |
| `userId` | `loginV2`（可回退交换响应） | 账号标识 |
| `phoneMasked` | 输入手机号或响应手机号脱敏 | 展示，如 `138****0707` |
| `nickname` | 登录响应 | 展示，不伪造默认值 |
| `swapToken` | 令牌交换 | 旧版车辆列表 / 车图接口 |
| `saicUserId` | 令牌交换（缺失回退 `userId`） | 旧版 `userid` 头 |
| `zoneAccessToken` | 令牌交换 | Zone `x-token` |
| `zoneUserId` | 令牌交换 | 会话记录 |
| `expiresAt` | 响应过期时间 / JWT `exp` 回退 | 时效提示，不用于自动登出 |

- 密码只在登录请求体中使用，**不写入设置、数据库、备份、安全存储或日志**。
- `toJson()` 含真实令牌，只可写入平台安全存储（本仓库用 `flutter_secure_storage`）；`toString()` / `toRedactedJson()` / 日志里不得包含令牌、用户 ID、昵称。
- 本仓库的 `MgClient.login()` 会连续完成 **`loginV2` → `getOutSideServiceToken`**，两步都成功才建立会话；仅登录令牌或仅 Zone 令牌都不算完成登录。

---

## 2. 公共约定：Host、设备、签名与请求格式

### 2.1 基础参数

| 项 | 规则 |
|---|---|
| `timestamp` | 当前时间 Unix **毫秒**字符串 |
| `deviceId` | 客户端生成的 32 位十六进制字符串；同一会话保持一致 |
| Banma nonce | `业务私有密钥 + UUID v4`，追加在登录 / 旧版请求的 `data` JSON 末尾；**不写日志** |
| Zone nonce | `timestamp + 16~20 位小写字母数字`（MG_APP 16 位、MG Live 20 位） |
| `appType`（Banma） | `mgapp` |
| `brandCode` | `2` |
| `appId` | `MG` |
| 传输 | 只允许 HTTPS；不关闭证书校验；默认超时 20 秒 |

> 签名所需的 `privateKey`、`appKey`、`appSecret` 在生产 Dart 代码中只位于 `lib/services/mg/zone_config.dart` 的常量/预设；但本机验证台 `web-verify/lib/config.mjs`、内部测试向量（`test/mg/mg_signer_test.dart`）与内部规格 `docs/TEAM_SPEC.md` 也含有副本。以上均属敏感内部资料，**本文不复述具体常量值**，不得公开分发或写入日志/崩溃上报/外部测试夹具。其它开发者应通过合法方式取得，或直接复用本仓库实现。

### 2.2 Banma 签名（登录、令牌交换、旧版车辆列表）

生产实现（已随真实账号登录成功）：

```text
path_rel = 去掉 "/app-mp" 前缀和多余前导 "/" 的路径
           例：/app-mp/user/1.0/loginV2 → user/1.0/loginV2

msg = sort([data, path_rel, timestamp, appType]).join("")

sign = Base64URL_NoPad(
         HMAC-SHA256(key = privateKey, msg 的 UTF-8 字节)
       )    // 43 字符，不含 + / =
```

要点：

1. `data` 是**实际发送的紧凑 JSON 字符串**（字段顺序就是构造顺序），必须与表单里 `data=` 的内容一致。
2. `sort` 按 **UTF-16 码元**排序（Dart `String.compareTo` / Java `String.compareTo` 一致），把四个字符串直接拼接后再整体做 UTF-8 HMAC。
3. 请求体不是 JSON body，而是表单：

```http
Content-Type: application/x-www-form-urlencoded; charset=UTF-8

data=<URL 编码后的紧凑 JSON>
```

4. 公共头（所有 Banma 请求）：

```http
timestamp: <毫秒>
app-type: mgapp
sign: <Banma 签名>
brandCode: 2
appId: MG
```

5. 登录额外头（已实测可用）：

```http
X-client-id: App
versionCode: 2.3.1
channelID: MG
os: Android
Accept-Language: zh-cn
Uuid: <deviceId>
```

6. 令牌交换**不带**登录风控头和 `token` 头；登录令牌放在请求体 `token` 字段中。
7. 旧版车辆列表额外带 `token: <swapToken>`、`userid: <saicUserId>`。

**重要差异**：公开 MGLite `SelfTest` 向量用的是「完整 `/app-mp/...` path + 标准 Base64（含 `+ / =`）」，而本实现的生产路径是「相对 path + Base64URL 无填充」，且已通过真实 `loginV2`。两者不要混用；测试里专门保留了 `standardBase64` 仅用于核对公开向量。

### 2.3 Zone 签名（车辆、车况、六个能耗接口）

```text
material = nonce + "\n" + timestamp + "\n" + METHOD + "\n" + path + "\n" + appKey
x-sign   = Base64( HMAC-SHA256(appSecret, material 的 UTF-8 字节) )
           // 标准 Base64，44 字符
```

要点：

1. `METHOD` 大写；`path` 是**实际请求路径**，包含 VIN / code 等路径参数，**不含查询串**；签名路径必须与请求路径完全一致。
2. `appKey` 与请求头 `x-appKey` 一致；`appSecret` 只参与 HMAC，不发送、不记录。
3. `timestamp` 为毫秒字符串；`nonce` 以该毫秒时间戳开头，后接 16~20 位小写字母数字。
4. `x-token` 有两种风格：
   - **MG_APP 预设（默认）**：`raw`，直接放 `zoneAccessToken`；
   - **MG Live 预设**：`bearer`，若令牌没有 `Bearer ` 前缀则补上，已有则不重复。
   - 可用 `MG_ZONE_PRESET=mg_app|mg_live`、`MG_ZONE_TOKEN_STYLE=raw|bearer` 覆盖。2026-12-30 真实验证使用 **MG_APP + raw**，车辆、车况与六个能耗全部成功；MG Live 预设没有真实账号 E2E。

**能耗 / GET `/cid/*` 最小请求头：**

```http
x-timestamp: <毫秒>
x-nonce: <timestamp + 随机后缀>
x-appKey: <appKey>
x-sign: <Zone 签名>
x-token: <zoneAccessToken 或 Bearer zoneAccessToken>
x-v: 4.0.0
t-devicetype: 2
t-devicename: 1
x-source: app
Content-Type: application/json; charset=UTF-8
```

**Zone 车辆 / 车况富头：** 在最小头之外再带：

```http
t-brand: MG
t-tenantcode: R_Tenant
t-channel: APP
sdk-version-name: 1.0.0
sdk-version-code: 1382
t-usertype: 2
t-platform: Android
t-osversion: 1
t-deviceversion: 16
t-devicescreen: 1
t-deviceid: <deviceId>
path: <签名 path>
```

- `currentVehicle`：富头，**无 body**。
- `queryMappingData`：富头 + **`vin: <VIN>`**，JSON body `{"vin":"<VIN>"}`。
- 六个能耗接口：最小头即可，不带 `path` / `vin` 头；VIN 在路径或 JSON body 中。

### 2.4 统一 envelope 与成功判定

上游响应统一是 JSON envelope，常见形态：

```json
{ "code": 200, "message": "成功", "data": { }, "extraData": {} }
```

或旧版 / Banma 形态：

```json
{ "resultCode": 0, "resultMsg": "success", "data": { } }
```

或错误：

```json
{ "err_resp": { "code": "14102", "msg": "登录已失效" } }
```

成功判定（宽容）：

| 层 | 成功条件 |
|---|---|
| Banma / 旧版 | `err_resp` 不存在或 `code ∈ {0,200}`；顶层 `code`/`resultCode` 若存在须为 `0` 或 `200`；`success`/`isSuccess == false` 或 `data.loginResult == false` 视为失败；缺字段时先尝试解析，再由必需字段校验兜底 |
| Zone 车辆 / 车况 | `err_resp` 不存在或成功；顶层 `code` 若存在须为 `200`；`code` 缺省时回退 `resultCode ∈ {0,200}`；`success == false` 失败 |
| 六个能耗接口 | 同上；**`code == 200` 成功，`code == 0` 视为业务失败** |
| 数字形式 | `200`、`"200"`、`200.0` 均接受 |

- `err_resp` 优先级最高。
- 上游错误文案在展示前需脱敏（隐藏手机号、VIN、令牌、URL 查询串、HTML 标签）并截断；不要把上游原始响应体回显到 UI 或日志。
- 详细错误分类、刷新与重试见 §9。

---

## 3. 步骤一：手机号 + 密码登录 `loginV2`

### 3.1 请求

```http
POST https://capi-pv.saicmotor.com/app-mp/user/1.0/loginV2
Content-Type: application/x-www-form-urlencoded; charset=UTF-8
timestamp: <毫秒>
app-type: mgapp
sign: <Banma 签名>
brandCode: 2
appId: MG
X-client-id: App
versionCode: 2.3.1
channelID: MG
os: Android
Accept-Language: zh-cn
Uuid: <deviceId>

data=<URL 编码的紧凑 JSON>
```

`data` 的 JSON 字段：

| 字段 | 类型 | 示例 | 说明 |
|---|---|---|---|
| `mobile` | String | `13800000707` | **账号字段必须是 `mobile`**，不是 `mobilePhone` |
| `password` | String | `<密码原文>` | 当前 App 版本/账号下按明文提交；不要写入日志 |
| `brandCode` | String | `"2"` | 与公共头一致 |
| `appType` | String | `"MG"` | 注意与公共头 `app-type: mgapp` 的大小写/值不同 |
| `deviceId` | String | `0123456789abcdef0123456789abcdef` | 32 位十六进制 |
| `platformType` | String | `"android"` | 固定小写 |
| `appVersion` | String | `"2.3.1"` | 与 `versionCode` 头一致 |
| `nonce` | String | `<privateKey + UUID v4>` | 追加在 JSON 末尾，参与签名 |

> 2026-12-30 受控诊断（使用明显虚构、未注册手机号）：传 `mobilePhone` 得到 `14034 手机号为空`；传 `account`/`phone` 同样是 `14034`；传 `mobile` 得到 `14030 该手机号未注册`。这说明字段名必须为 `mobile`。`password` 与默认风控头随后在用户本人真实账号上登录成功，证明它们对该账号/版本有效；其它版本或车型仍应做好用抓包校准的准备。

### 3.2 响应解析

真实响应可能把字段包在 `data`、`data.loginData`、`data.result` 等容器里。实现采用**候选键 + 容器递归**的宽容解析：

| 目标 | 候选键 / 路径 |
|---|---|
| `loginToken` | `data.loginData.token`、`data.token`、`data.result.token`、`data.loginToken`、`tocToken` 等 |
| `userId` | `user_id` / `userId` / `userid` / `uid`；缺失时可回退到令牌交换响应的 `userId` |
| `phone` | `mobile` / `mobilePhone` / `phone` 等；缺失用输入手机号；统一脱敏 |
| `nickname` | `nick_name` / `nickname` / `nickName` / `userName` 等；缺失为 `null`，不伪造 |
| `expiresAt` | `expiry_time` / `expiryTime` / `expiresAt` 等（秒/毫秒时间戳或 ISO 字符串）；缺失时尝试解析登录令牌 JWT 的 `exp`（不校验签名） |

**成功响应示意**（合成示例，值均为占位；只展示解析器期望的字段位置，不代表真实抓包）：

```json
{
  "code": 200,
  "data": {
    "loginData": { "token": "<loginToken>" },
    "userId": "<userId>",
    "mobile": "138****0707",
    "nickname": "<nickname>",
    "expiry_time": 1798730000000
  }
}
```

登录成功必须得到 `loginToken` 与 `userId`；本仓库的 `login()` 随后调用令牌交换并取得 `zoneAccessToken`（见 §4）。缺少必需字段时抛 `protocol` 错误：`login_token_missing` / `user_id_missing` / `zone_token_missing`。

### 3.3 登录注意事项

- **只尝试一次**：网络、超时、业务、协议错误都直接失败，不重试、不自动切账号、不循环换密码。
- 真实登录可能把手机 MG Live 挤下线；验证前先退出手机端，失败后不要连续重试。
- 真实账号成功后，登录令牌与后续 Zone 令牌只在内存 / 安全存储中使用；验证台进程重启即清空。
- 不要把 `password`、`loginToken`、`x-sign`、完整手机号写入日志、埋点、崩溃报告或测试夹具。

---

## 4. 步骤二：交换令牌 `getOutSideServiceToken`

### 4.1 请求

```http
POST https://capi-pv.saicmotor.com/app-mp/user/1.1/getOutSideServiceToken
Content-Type: application/x-www-form-urlencoded; charset=UTF-8
timestamp: <毫秒>
app-type: mgapp
sign: <Banma 签名>
brandCode: 2
appId: MG

data=<URL 编码的紧凑 JSON>
```

`data` 字段：

| 字段 | 类型 | 示例 | 说明 |
|---|---|---|---|
| `types` | Array\<int\> | `[1, 2]` | 固定两类型 |
| `deviceId` | String | `<deviceId>` | 与登录一致 |
| `token` | String | `<loginToken>` | **登录令牌**（不是密码、不是 swapToken） |
| `brandCode` | String | `"2"` | 与公共头一致 |
| `nonce` | String | `<Banma nonce>` | 同 Banma 规则 |

> 实现偏差：公开 MGControl 对同路径使用 `GET` + query（`deviceId`、`brandCode`、`types=[1,2]`、`token`）；本实现按桌面 POC 与真实账号验证结果使用 `POST` + 表单 `data`。无需带登录风控头，也不带 Zone 头。

### 4.2 响应解析

| 目标 | 候选键 / 路径 | 说明 |
|---|---|---|
| `swapToken` | `swapToken` / `swap_token` / `swap` / `g25Token` | 旧版 mp 与车图接口使用 |
| `saicUserId` | `saicUserId` / `saic_user_id` / `saicUserid` 等 | 完全缺失时回退同响应 `userId` |
| `zoneAccessToken` | `zoneAccessToken` / `zone_access_token` / `zoneToken` / `zoneJwt`，或嵌套在 `zone` / `zoneInfo` / `zoneAuth` / `zoneSession` 中的 `accessToken` / `token` / `jwt` | Zone 请求的 `x-token` |
| `zoneUserId` | `zoneUserId` / `zone_user_id` 等 | 会话记录 |
| `expiresAt` | 同登录候选；缺失时回退 Zone 令牌 JWT `exp` | 时效提示 |

**成功响应示意**（合成示例）：

```json
{
  "code": 200,
  "data": {
    "swapToken": "<swapToken>",
    "saicUserId": "<saicUserId>",
    "zoneAccessToken": "<zoneAccessToken>",
    "zoneUserId": "<zoneUserId>",
    "userId": "<userId>",
    "expiresAt": "2027-01-01T00:00:00Z"
  }
}
```

- 交换接口用无效 token 会返回 `14101 账号已失效，请重新登录`，这是正常的鉴权失败；它验证了 payload 结构基本可用。
- 交换失败不建立会话；本仓库登录流程中该步失败同样不重试。
- 刷新令牌 `refreshZoneToken(session)` 复用**同一个交换请求**，只使用已有 `loginToken`，不重新登录；刷新成功后更新 `currentSession`（保留登录令牌等字段）。真实服务端是否接受旧 `loginToken` 重新交换**尚未真实验证**。
- 登录与交换完成后的会话字段见 §1.3。

---

## 5. 步骤三：车辆列表（旧版 + Zone 回退）

### 5.1 旧版 `findBoundVehicleList`

```http
POST https://mp.ebanma.com/app-mp/user/2.0/findBoundVehicleList
Content-Type: application/x-www-form-urlencoded; charset=UTF-8
timestamp: <毫秒>
app-type: mgapp
sign: <Banma 签名>
brandCode: 2
appId: MG
token: <swapToken>
userid: <saicUserId>

data={"nonce":"<Banma nonce>"}
```

- 请求体只带 `nonce`；认证由 `token` / `userid` 头承担。
- 2026-12-30 同一真实会话调用该接口返回 `err_resp.code=14102`（登录已失效），而 Zone 正常。因此旧版成功返回的字段形态**没有真实样本**；实现仍保留宽容解析，便于其它账号/版本或未来修复。
- 旧版成功且返回非空车辆时，直接使用旧版结果（`source: legacy`），不再请求 Zone；旧版为空或业务失败则回退 Zone。
- 旧版收到 HTTP 401 或业务登录失效（`auth`，含真实返回的 `14102`）时，若本次操作尚未刷新，会先刷新令牌并重试旧版一次；刷新失败或重试仍为 `auth` 则回退 Zone（最终是否成功取决于 Zone）。该刷新与后续 Zone 请求共享一次刷新预算。
- 无 `swapToken` 时跳过旧版，直接 Zone。

**已观察到的失败响应（示意）：**

```json
{
  "err_resp": { "code": "14102", "msg": "登录已失效" }
}
```

### 5.2 Zone `currentVehicle`

```http
POST https://app-vc.z-onesoft.com/car/api/app/currentVehicle
<Zone 车辆/车况富头，含 path，无 vin>

（无 body）
```

- 成功条件：`code == 200`。
- 真实结果：HTTP 200，返回 1 辆 MG 07（VIN、账号等只保留在内存，不写入仓库）。
- 解析器支持 `data` 为列表、单对象，或 `data.result.list` / `data.list` / `result.list` 等容器；过滤空 VIN、按 VIN 去重且保持顺序；**不把旧版和 Zone 的车辆混在一起**。

**响应示意**（合成示例，字段为解析候选，实际容器可能不同）：

```json
{
  "code": 200,
  "msg": "success",
  "data": [
    {
      "vin": "LSJDEM07A0A000001",
      "modelName": "MG 07",
      "seriesName": "MG 07",
      "plateNumber": "沪A·D0707",
      "relation": "1"
    }
  ]
}
```

| 字段 | 说明 | 解析候选 |
|---|---|---|
| `vin` | 车辆唯一标识，后续车况 / 能耗请求必传 | `vin` / `VIN` / `vinCode` |
| `modelName` | 车型名，如 `MG 07` | `modelName` / `model_name` / `vehicleModelName` / `vehicleModel` / `model` 等 |
| `seriesName` | 车系 | `seriesName` / `series_name` / `vehicleSeriesName` 等 |
| `plateNumber` | 车牌 | `plateNumber` / `plate_number` / `vehicleNo` / `licensePlate` 等 |
| `relation` | 车主/授权关系：`1` = 车主、`2` = 授权用户；其它值不猜测 | `relation` / `vehicleRelation` / `relationType` |
| `source` | 本仓库内部标记：`legacy` 或 `zone` | 不来自上游 |

- 示例 VIN `LSJDEM07A0A000001`、车牌 `沪A·D0707` 均为仓库既有合成值，不是任何真实车辆。
- 真实车辆列表只显示在本地；文档、日志、截图必须脱敏。

---

## 6. 步骤四：车况 `queryMappingData` 与响应参数详解

### 6.1 请求

```http
POST https://app-vc.z-onesoft.com/biz/cvl/digitalMapping/queryMappingData
Content-Type: application/json; charset=UTF-8
<Zone 富头>
path: /biz/cvl/digitalMapping/queryMappingData
vin: <VIN>

{"vin":"<VIN>"}
```

- Zone 签名 path 固定为 `/biz/cvl/digitalMapping/queryMappingData`，**不含 VIN**；VIN 同时出现在 `vin` 请求头和 JSON body，两处保持一致。
- 返回完整 envelope，不在协议层做字段归一化。
- 这是**只读快照**：返回平台最近一次缓存的车况，不代表每次请求都实时唤醒车辆采集；各业务字段有自己的 `_updateTime`。

### 6.2 Envelope 与响应规模

真实 MG07 样本（2026-12-30 23:03 左右）：

| 字段 | 样本值 | 含义 |
|---|---|---|
| `code` | `200` | 业务成功（与 HTTP 状态码分开判断） |
| `message` | `"成功"` | 业务提示；部分其它 Zone 接口用 `msg` 而非 `message` |
| `data` | 对象 | **扁平字典**，不是嵌套分组 |
| `extraData` | `{}` | 扩展容器；本样本为空 |

样本 `data` 共 **275 个键**：

- **149 个业务字段**（非 `*_updateTime` 后缀）；
- **126 个 `*_updateTime` 字段**，表示对应信号的更新时间；
- 其中 141 个与官方 MG Live 2.3.1 的 `VehicleMappingDateBean` 同名，另有 8 个接口额外字段（`appVer`、`digitalVer`、`soaVer`、`bmsBattNoFuChargReq`、`ldspcOpenSts`、`frgtRmndrReq`、`wndOpenAppRmn`、`IsConnected`）。
- **完整 149 字段逐项语义、官方枚举、样本值与 `_updateTime` 名单见 [QUERY_MAPPING_DATA_FIELDS.md](QUERY_MAPPING_DATA_FIELDS.md)**；本节解释总体结构、核心字段与最容易踩的枚举。

**响应示意**（字段名取自真实样本；坐标为通用示例坐标，不代表真实车辆位置；数值仅用于说明字段）：

```json
{
  "code": 200,
  "message": "成功",
  "data": {
    "IsOnLine": 0,
    "bmsPackSOCDsp": 90.7,
    "vehElecRng": 467,
    "vehOdo": 996,
    "flTirePrs": 252,
    "frTirePrs": 256,
    "rlTirePrs": 256,
    "rrTirePrs": 256,
    "acAmbtTem": 15,
    "acInCarTem": 16.5,
    "vehLckSts": 3,
    "flDoorOpenSts": 0,
    "pwrLftgtSts": 0,
    "ldspcOpenSts": 0,
    "flWinPosnSts": 0,
    "rmtACSts": 0,
    "acAPPDrvrTemDspCmd": 21.5,
    "bmsChrgSts": 0,
    "chrgTrgtSOCVal": 100,
    "altngChrgCrntReq": 32,
    "reserStHour": 15,
    "reserStMinute": 0,
    "reserSpHour": 23,
    "reserSpMinute": 0,
    "trShftLvrPos": 1,
    "sysPwrMd": 0,
    "privateSwSts": 1,
    "posAuthSts": 2,
    "drStatus": 0,
    "gnssSts": 0,
    "latitude1": 31.2304,
    "longitude1": 121.4737,
    "coOdntSysFmt1": 1,
    "UpdateTime": 1798643005870
  },
  "extraData": {}
}
```

> 注意：`UpdateTime` 是平台快照/连接记录的最新时间；**不要拿它代替每个业务字段的 `_updateTime`**。样本中 `chrgngRmnngTime=27` 是早晨充电留下的旧缓存，而当时 `bmsChrgSts=0`（未充电）；坐标值也比主快照旧约 8 小时。

### 6.3 字段命名速查

响应里大量使用缩写，`data` 是扁平字段：

| 缩写 | 含义 | 示例 |
|---|---|---|
| `Sts` | Status，状态枚举 | `bmsChrgSts` 充电状态 |
| `Posn` / `Pos` | Position，位置/开度/挡位 | `flWinPosnSts` 车窗开度、`trShftLvrPos` 挡位 |
| `Lvl` | Level，档位 | `flSeatHeatLvl` 主驾座椅加热档位 |
| `Tem` | Temperature，温度（℃） | `acInCarTem` 车内温度 |
| `Prs` | Pressure，压力（胎压原始值为 kPa） | `flTirePrs` 左前胎压 |
| `Rmn` / `Rmnng` | Remain / Remaining，剩余 | `chrgngRmnngTime` 剩余充电时间（分钟） |
| `Rng` | Range，续航（km） | `vehElecRng` |
| `Chrg` / `DsChrg` | Charge / Discharge，充电 / 放电 | `bmsChrgSts`、`bmsDsChrgSpRsn` |
| `Crnt` / `Vol` | Current（电流 A）/ Voltage（电压 V） | `bmsPackCrnt`、`bmsPackVol` |
| `V` 独立后缀 | Validity，信号有效位（不是电压） | `bmsPackVolV` |
| `Abot` / `Sp` | Abort（中止原因）/ Stop（停止原因） | `rmtACAbotRsn`、`bmsChrgSpRsn` |
| `Rmt` | Remote，远程功能状态或回执 | `rmtACSts` |
| `Ofbd` / `Onbd` | 车外（直流快充）/ 车载（交流慢充） | `bmsOfbdChrgrOtptVol` |
| `fl` / `fr` / `rl` / `rr` | 前左 / 前右 / 后左 / 后右 | 轮胎、车门、车窗 |
| `secRow` / `thrdRow` | 二排 / 三排 | 座椅加热/通风 |
| `Fdge` / `Fridge` | 车载冰箱 | `fridgePowerActrSts` |

### 6.4 149 个业务字段分组总览

| 分组 | 数量 | 代表字段 | 用途 |
|---|---:|---|---|
| 在线、连接与车端版本元数据 | 12 | `IsOnLine`、`OnLineTime`、`OffLineTime`、`UpdateTime`、`appVer`、`digitalVer` | 在线状态、诊断 |
| 电源、使用模式、挡位、总里程 | 4 | `sysPwrMd`、`usgMd`、`trShftLvrPos`、`vehOdo` | 驻车/行驶、总里程 |
| 动力电池、电量与续航 | 16 | `bmsPackSOCDsp`、`vehElecRng`、`bmsPackVol`、`bmsPackCrnt` | 电量、续航、电压/电流 |
| 充放电、预约充电与电池加热 | 17 | `bmsChrgSts`、`chrgTrgtSOCVal`、`altngChrgCrntReq`、`reserStHour`、`reserSpHour` | 充电状态、目标、预约窗口 |
| 车锁、车门、后备箱、车窗 | 26 | `vehLckSts`、`*DoorOpenSts`、`pwrLftgtSts`、`ldspcOpenSts`、`*WinPosnSts`、`bntOpenSts` | 车身状态 |
| 空调、除雾、座椅、方向盘与远控回执 | 23 | `rmtACSts`、`acAPPDrvrTemDspCmd`、`*SeatHeatLvl`、`swHtngReqDspCmd` | 座舱舒适状态 |
| 车载冰箱 | 21 | `fridgePowerActrSts`、`fridgeModeActrSts`、`fridgeSetTempActrSts` | 冰箱状态（MG07 字段存在） |
| 胎压、胎压状态与胎温 | 12 | `*TirePrs`、`*TireSts`、`*TireTem` | 四轮胎压/告警/温度 |
| 定位、坐标系、GNSS/DR 与隐私授权 | 16 | `latitude`、`longitude`、`latitude1`、`longitude1`、`drStatus`、`gnssSts`、`privateSwSts`、`posAuthSts` | 当前位置（非历史轨迹） |
| 寻车与其他补充字段 | 2 | `rmtFindMyCarExecutionResp` 等 | 历史回执/诊断 |

> 统计口径与完整名单（含 126 个 `*_updateTime`、23 个无配套更新时间字段）见字段字典 §1.3、§6、§7、附录 A。

### 6.5 核心字段与正确读法

#### 6.5.1 电量、续航、里程、胎压、温度

| 字段 | 单位 | 样本 | 读法 |
|---|---|---|---|
| `bmsPackSOCDsp` | % | 90.7 | 已是百分比，无需换算 |
| `vehElecRng` | km | 467 | 当前显示纯电续航 |
| `vehOdo` | km | 996 | 总里程 |
| `flTirePrs` / `frTirePrs` / `rlTirePrs` / `rrTirePrs` | kPa | 252 / 256 / 256 / 256 | **bar = 原始值 / 100**（2.52 / 2.56 bar）；官方页面显示 1 位小数（MG-Go 预览数据使用近似值 2.54/2.56/2.52/2.55，仅用于界面演示） |
| `*TireSts` | 枚举 | 0 | 0 正常；2 胎压低；3 漏气；4 胎压高；5 胎温高；6 不平衡；7 传感器电量低；`>1` 官方报警 |
| `*TireTem` | ℃ | 16~18 | 胎温 |
| `acAmbtTem` | ℃ | 15 | 车外环境温度 |
| `acInCarTem` | ℃ | 16.5 | 车内温度 |
| `acAPPDrvrTemDspCmd` | ℃ | 21.5 | App 侧空调设定温度显示值，常见步进 0.5 |
| `bmsPackVol` | V | 408.75 | 动力电池包总电压 |
| `bmsPackCrnt` | A | 0 | 正负号方向尚未在充/放电样本中确认，勿按符号下结论 |

#### 6.5.2 车锁 `vehLckSts`

| 原始值 | 含义 |
|---|---|
| `0`、`1` | **已解锁**（官方 `UNLOCKED`） |
| 其余（常见 `3`） | **已锁**（`2/3/4` 为锁定组；样本 `vehLckSts=3` = 已锁） |

⚠️ 官方小组件里有一句 `isLock = [0,1].contains(vehLckSts)`，与官方首页按钮、selector 图标、蓝牙映射相反，是官方小组件的命名/逻辑瑕疵。**不要照抄**；按 `0/1 → 已解锁，其余 → 已锁`。

#### 6.5.3 车门、车窗、后备箱与前备箱

| 字段 | 取值与建议 |
|---|---|
| `flDoorOpenSts` / `frDoorOpenSts` / `rlDoorOpenSts` / `rrDoorOpenSts` | `0` 关闭；`1` 无法检测是否关严；`2` 未关严；`3` 打开。展示「全部车门关闭」时只认 `0` |
| `*WndOpenSts` | `0` 关、`1` 未全关、`2` 通风、`3` 未知 |
| `*WinPosnSts` | 开度 %；官方阈值 **`<= 3` 视为关闭**，`>3` 视为未关严；建议以它为主、`*WndOpenSts` 为辅 |
| `pwrLftgtSts` | 电动尾门：`0` 关闭；`1/4/5/6` 已开启类；`2` 关闭执行中；`3` 开启执行中。官方把 `1~6` 都当非关闭 |
| `pwrLftgtPosn` | 尾门开度（推断为 %，0 关闭） |
| `ldspcOpenSts` | 行李舱盖开关状态：`0` 关、`1` 开；与 `pwrLftgtSts` 交叉校验 |
| `bntOpenSts` | 前机盖/前备箱：`0` 关、`1` 开、`2` 开关信号断开 |
| `srfSsdPosnSts` | ⛔ MG07 无遮阳帘，样本 `255` 为无效平台槽位，直接忽略 |

#### 6.5.4 空调、座椅、方向盘

- `rmtACSts`：`0` 关闭；`1`、`2` 普通开启；`3` 极速降温；`4` 极速升温；`5` 除霜。
- `acAPPDrvrTemDspCmd`：设定温度（℃），见上表。
- `rmtACAbotRsn`：`0` 无中止；非零为中止原因码（细分未展开，不建议直接展示）。
- `rmtHtdRrWndSt`：后风挡加热/除雾 `0` 关、`1` 开。
- 座椅 `*SeatHeatLvl` / `*SeatVentLvl`：`0` 关、`1` 低、`2` 中、`3` 高；`fl` 主驾、`fr` 副驾、`secRowL/R` 二排、`thrdRowL/R` 三排。
- `swHtngReqDspCmd`：方向盘加热 `0` 关，`1/2/3` 开（低/中/高）。
- 车载冰箱 21 个字段：`fridgePowerActrSts`（0/1）、`fridgeModeActrSts`（1 制冷 / 2 制热）、`fridgeTemRoomSts`（双温区需 `==2` 且左区 `!=127`）、`127` 为无效值；关闭时目标/实测温度可能是占位值（样本 `-10`），不要当成当前温度。全部细节见字段字典 §3.6、§6.7。

#### 6.5.5 充电状态 `bmsChrgSts`（重要，官方枚举已核对）

| 值 | 含义 | 是否算“充电中” |
|---|---|---|
| `0` | 未充电（无状态角标） | 否 |
| `1`、`10` | 充电中 | **是** |
| `2` | 充电已完成 | 否 |
| `3` | 涓流充电中 | 展示层可算充电中（MG-Go 算 true，单独标注为涓流更佳） |
| `4`、`8` | 充电中止 | 否（故障/中止） |
| `5`、`6` | 无文案/默认分支 | 否 |
| `7` | 已连接未充电（插枪未充） | 否 |
| `9` | 充电已预约 | 否（预约态） |
| `11` | 放电枪已连接 | 否（对外放电域） |
| `12`、`16` | 无充电状态文案 | 否 |
| `13`、`20` | 放电中 | 否（放电，不是充电） |
| `14` | 放电中止 | 否 |
| `15` | 放电结束 | 否 |
| `17` | 电池预热中 | 否 |
| `18` | 电池校准中 | 否 |
| `19` | 桩端供电中 | 否 |

- 旧版 MG-Go 曾把 `{1,3,10,12,13}` 都当充电中；已按官方 `VehicleElectricStateView` / `VehicleHomeFragment` 的枚举修正为：`1/3/10` 充电中，`12`、`13/20` 不再算充电。若你的实现要更严格地区分常规/涓流，可将 `3` 单列。
- 衍生字段：
  - `chrgTrgtSOCVal`：目标 SOC（%），样本 100；
  - `altngChrgCrntReq`：交流充电电流请求（A），样本 32；
  - `bmsPackVol` / `bmsPackCrnt`：电池包电压/电流；
  - `chrgngRmnngTime`：剩余充电时间（分钟），**只在充电中且对应 `_updateTime` 较新时使用**；样本 27 分钟是旧缓存，不能展示；
  - `chrgngRmnngTimeV`：剩余时间有效位，官方有特殊组合逻辑，不能简单当 bool；
  - `bmsChrgSpRsn` / `bmsDsChrgSpRsn`：停充/停放电原因（0 无，非零码表未展开）；
  - `rmtBattWarmSts`：远程电池预热状态（0 未开启）。
- 预约充电窗口（**UTC → 本地**）：
  - `reserStHour` / `reserStMinute`：开始时间，原始小时为 UTC；
  - `reserSpHour` / `reserSpMinute`：结束/停止时间（`Sp` = Stop，不是“出发”），原始小时为 UTC；
  - 本地小时 = `(原始小时 + 设备时区偏移小时) mod 24`，中国时区 +8。样本 `15:00 ~ 23:00` UTC → 北京 **23:00 ~ 次日 07:00**；直接显示 15:00 会错 8 小时。
  - `reserChrgSts`：预约充电状态码（样本 3），官方原生层仅透传，建议保留原值或只显示“已开启/原值”；它与 `bmsChrgSts=9` 不是同一字段。

#### 6.5.6 挡位、电源模式与在线状态

- `trShftLvrPos`：`1` = P 挡（停泊中），`3` = N 挡（空挡）；`2`（R）、`4`（D）符合常规编码但未在官方包代码中确认。
- `sysPwrMd`：`0` 下电常态；`1` 通常为 ACC/通电；`2` 且挡位非 P/N → 判为**行驶中**。样本 `sysPwrMd=0`、P 挡 → 驻车。
- `usgMd`：整车使用模式，官方 UI 未展开，仅留 raw。
- `IsOnLine`：**`1` 在线、`0` 离线**（官方首页明确用它判在线）。本样本 `IsOnLine=0`，同时 `OffLineTime = UpdateTime`、`OnLineTime` 为更早时间，即 T-BOX 曾上线后离线。`IsConnected` 偏底层连接通道，不要替代 `IsOnLine`。

#### 6.5.7 当前位置与隐私授权（不是历史轨迹）

选择规则（官方 `formatVehicleLatLng` + `CoordinateTransformUtil`）：

1. 先判断是否允许展示：**`privateSwSts != 0` 且 `posAuthSts` 不为 0 也不为 3**（常见允许值为 1 或 2）。否则不展示位置。
2. `drStatus == 0`：优先用 DR 坐标 `latitude1` / `longitude1`；坐标系取 `coOdntSysFmt1`（缺省按 1）。
3. 否则若 `drStatus == 1` 且 `gnssSts ∈ {3,4,5}`：用 GNSS 坐标 `latitude` / `longitude`；坐标系取 `coOdntSysFmt`（缺省按 0）。
4. 两者都不满足：不采用新坐标。
5. 坐标系：`coOdntSysFmt* == 0` 表示 **WGS84**，高德展示前需转 GCJ-02；非 0（常见 1）表示已是 GCJ-02，可直接使用。
6. 位置值有自己的 `_updateTime`（样本停在当天 14:38，比主快照旧约 8.4 小时）；展示时要标注位置更新时间。
7. 真实样本：`drStatus=0`，使用 `latitude1/longitude1`；样本中 DR 与 GNSS 两组坐标曾相差约 557 米，说明二者不可混用。本节示例坐标（31.2304, 121.4737）为通用虚构值，不代表真实车辆位置。仓库的 `Normalize` 已在 WGS84→GCJ-02 时做偏移。

**边界**：`queryMappingData` 只提供最近一次定位快照；**不提供历史轨迹**，也不能据此生成逐次行程。

#### 6.5.8 车辆档案 / 车漆 / 钥匙分享字段

用户补充过以下字段（MG-Go 已解析，接口下发时优先于本机档案；但 149 字段样本字典中未列出，来源可能是其它接口或车型版本，接入时先 `grep`/打印脱敏键名确认）：

| 字段 | 示例 | 说明 |
|---|---|---|
| `saleModelName` | `MG 07` | 销售车型名 |
| `paintColor` | `粉` | 车漆颜色名 |
| `paintColorCode` | `5KRW` | 颜色代码；MG 07 官方色还包括莫雷洛紫、诺丁灰、盐湖白、牛津蓝、加州蓝等 |
| `shareBluetooth` | `false` | 是否分享蓝牙钥匙 |
| `shareNfc` | `false` | 是否分享 NFC 钥匙 |

### 6.6 时间戳与数据新鲜度规则

1. 所有 `*_updateTime`、`UpdateTime`、`OnLineTime`、`OffLineTime` 都是 **Unix 毫秒时间戳**。
2. `*_updateTime` 表示该信号上次上报/刷新时间，不代表值刚刚变化；同一批整包上报的字段时间会完全相同（样本中 95 个字段同为 `1798642997333`）。
3. 平台快照可能混有多个时间批次：
   - 主车况批次 95 个字段；
   - 云端/续航/隐私/补充配置批次；
   - 坐标值批次（样本旧约 8.4 小时）；
   - GNSS/DR 状态批次；
   - 冰箱/旧槽位批次（样本停在 12-24）；
   - 个别历史回执/中止原因（样本停在 12-29 或更早）。
4. 展示前必须结合对应业务字段的 `_updateTime`：例如未充电时不展示旧的 `chrgngRmnngTime`；寻车回执 `rmtFindMyCarExecutionResp=1` 若停在 18 天前，不代表现在正在闪灯鸣笛；`rvsAbotRsn` 也可能只是历史残留。
5. 字符串型 `timestamp` / `timestamp1` 是定位信号自带时间，样本为 `"0"` 占位；不要与平台毫秒时间戳混用。

### 6.7 读取车况字段的推荐顺序

1. 解包 envelope → `data` 载荷；`data == null` 或 `isHasData == 0` → 空态。
2. 原始值保留在 `raw`；未知字段不丢弃，供调试。
3. 对每个业务字段解析时：候选键/容器容错 → 枚举校验 → 单位换算 → `null` 安全降级。
4. **不补 0、不猜测未知语义**：无法判断的状态码显示「接口未提供」或原值，不造布尔值。
5. 给每个展示值附上更新时间或“最近一次快照”提示，避免让用户误以为是实时数据。
6. 隐私模式下隐藏 VIN、车牌、手机号、坐标；原始 JSON 视图始终隐藏 token/password/sign/cookie 等敏感键。

---

## 7. 步骤五：六个能耗 / 驾驶 / 充电接口

### 7.1 公共请求格式

Host：`https://app-vc.z-onesoft.com`，最小 Zone 请求头，`Content-Type: application/json; charset=UTF-8`。

| 方法 | 路径 | 业务含义 | 请求 |
|---|---|---|---|
| GET | `/cid/dict-mode-config/find-config-By-function-code-vin/{code}/{vin}` | 能耗配置 | 无 body；`code` 默认 `NHSJ`，路径段 URL 编码，签名用同一 path |
| GET | `/cid/comprehensive-data/find-accumulate-data/{vin}` | 历史累计 | 无 body |
| POST | `/cid/comprehensive-data/query` | 月度总览 summary | JSON body |
| POST | `/cid/comprehensive-data/find-energy-consumption` | 月度趋势 trend | JSON body |
| POST | `/cid/driving-behavior/find-performance` | 驾驶行为 driving | JSON body + 可选字段 |
| POST | `/cid/charging-behavior-analysis/query` | 充电行为 charging | JSON body + 可选 `updateTime`，**永不传 `isAiSmartDriving`** |

**POST body 基础字段：**

| 字段 | 类型 | 示例 | 说明 |
|---|---|---|---|
| `vin` | String | `LSJDEM07A0A000001` | 必填 |
| `code` | String | `NHSJ` | 功能码，不是 token；summary / trend 固定 `NHSJ`，config / driving / charging 可覆盖或省略（默认 `NHSJ`） |
| `mm` | String | `202612` | 请求月份，`YYYYMM`；App 层传 `YYYY-MM`，非法月份在发请求前拒绝 |
| `pt` | String | `2026-12-30T17:50:00` | 非空原样传；空则用本地时钟格式化 `YYYY-MM-DDTHH:mm:ss`（不强制 UTC） |

**可选字段：**

| 字段 | 适用接口 | 说明 |
|---|---|---|
| `updateTime` | driving、charging | 空白字符串视为未传；真实账号未传时仍 200 |
| `isAiSmartDriving` | **仅 driving** | `true`/`false` 都会显式写入；不传则不发；charging 的方法签名与 body 永不写入它 |

**请求示例（summary/trend）：**

```json
{
  "vin": "LSJDEM07A0A000001",
  "code": "NHSJ",
  "mm": "202612",
  "pt": "2026-12-30T17:50:00"
}
```

**请求示例（driving，带可选字段）：**

```json
{
  "vin": "LSJDEM07A0A000001",
  "code": "NHSJ",
  "mm": "202612",
  "pt": "2026-12-30T17:50:00",
  "updateTime": "2026-12-30T17:00:00",
  "isAiSmartDriving": true
}
```

- 六个接口都返回完整 envelope；`data` 可能为 `null` 或 `data.isHasData == 0`，此时展示空态，不在协议层伪造数据。
- 成功码均为 `code == 200`；`code == 0` 视为失败。
- 不实现「选择最早月份」的 `find-bind-time` 接口；月份筛选由 UI/客户端处理。

### 7.2 响应总览与字段口径

> 重要：MG07 真实样本暴露的字段比通用候选键少。下表把**真实样本已确认的字段**与**应用层为兼容保留的别名/推导**区分开。接入新车型时，先打印脱敏后的键名与类型，再决定映射；不要假设所有别名都会出现。

| 接口 | 真实样本已确认的主要字段 | 说明 |
|---|---|---|
| config | `energyType`、`isAiSmartDriving`、`dataSource`、`isHasData` | `energyType="0"` → AP4EM 纯电；`dataSource=1`；`isAiSmartDriving` 控制是否展示 AI 驾驶相关指标 |
| accumulate | **仅 `updateTime`（毫秒）已确认**；累计里程、累计电耗、累计充电量、平均百公里电耗由候选别名容错解析 | 具体累计键名未逐一取得真实样本，见 §7.3.2；`sumMileage`/`sumElc`/`sumCharge`/`ecPer100kmAvg` 只是常见候选形态 |
| summary | **只有** `sumMileage`、`ecPer100kmAvg` | 真实样本未下发总耗电、充电量、驾驶/充电聚合；不要把它当完整总览 |
| trend | `sumElc`、`chargeMonth`、`sumElcDriving`、`elcPark`、`dayInfo[]` | 总耗电/充电量/分项都从这里补；`dayInfo` 常见逐日 `pt`、`ecPer100kmAvg`（以及跨接口/样本中的 `chargeDay`、`chargeDuring`、`speedMax`） |
| driving | `commSpeed`、`rapAccelsCnt`、`rapDecelsCnt`、`sharpTurnsCnt`、`dayInfo[].speedMax` | 最高车速需从 `dayInfo` 取最大值；真实样本未确认 `maxSpeed` 顶层字段 |
| charging | `fastChargeCnt`、`slowChargeCnt`、`dayInfo[].chargeDuring`（以及 `dayInfo[].chargeDay`、`chargeMonth`） | 充电次数可由快充+慢充推导；充电天数/时长可由 `dayInfo` 推导 |

**为什么总览字段分散？** 真实账号下 `summary` 只返回 `sumMileage` / `ecPer100kmAvg`，而 `sumElc`、`chargeMonth`、`sumElcDriving`、`elcPark` 出现在 `trend` 响应里。MG-Go 的做法是：
- 用 `summary` 取里程与平均电耗；
- 用 `trend` 响应计算月度总耗电、总充电量与行驶/驻车分项；
- 用 `driving` 取急加速/急减速/急转弯/平均速度，并从 `dayInfo[].speedMax` 推导最高车速；
- 用 `charging` 取快/慢充次数与 `dayInfo` 推导充电天数、总时长；
- 缺失字段保持 `null` / 空态；绝不按比例拆分总量来伪造分项（`summary` 没有显式分项时，界面明确显示无分项）。

### 7.3 各接口响应详解与示例

以下示例均为**合成示例**，字段名按真实 MG07 样本整理，数值为演示值；`code` 为 200。

#### 7.3.1 能耗配置 config

`GET /cid/dict-mode-config/find-config-By-function-code-vin/NHSJ/{vin}`

```json
{
  "code": 200,
  "data": {
    "energyType": "0",
    "isAiSmartDriving": true,
    "dataSource": 1,
    "isHasData": 1
  }
}
```

| 字段 | 含义 | 用法 |
|---|---|---|
| `energyType` | 能源类型；`"0"`（AP4EM）为纯电 | 仅确认 `"0"` 时显示“纯电”；未知值保留原值，不猜 |
| `isAiSmartDriving` | 是否开启 AI 智驾 | 控制是否展示 AI 里程/占比等 |
| `dataSource` | 数据来源 | 实测 `1`；仅作诊断/元数据 |
| `isHasData` | 是否有业务数据 | `0` 视作空态 |

- 纯电也能返回 `dmh*` / `oil*` 字段；**不能用这些字段判断动力类型**。`energyType="0"` 时强制忽略油量/混动字段。
- config 与其它五个接口相隔独立；App 一般进入统计页时并行拉取，或用缓存。

#### 7.3.2 历史累计 accumulate

`GET /cid/comprehensive-data/find-accumulate-data/{vin}`

```json
{
  "code": 200,
  "data": {
    "sumMileage": "12345.6",
    "sumElc": "1876.5",
    "sumCharge": "1620.0",
    "ecPer100kmAvg": "13.9",
    "updateTime": 1798642997333
  }
}
```

> 示例中的 `sumMileage` / `sumElc` / `sumCharge` / `ecPer100kmAvg` 是候选字段名形态，**不是已逐一确认的真实响应**；真实样本仅确认 `updateTime` 为毫秒。接入时请先打印脱敏后的实际键名，再补映射。

| 语义 | 常见字段名（实现按候选容错） | 单位 |
|---|---|---|
| 累计里程 | `totalDistanceKm` / `totalMileage` / `sumMileage` 等 | km |
| 累计电耗 | `totalEnergyKwh` / `totalElc` / `sumElc` 等 | kWh |
| 累计充电量 | `totalChargeKwh` / `sumCharge` 等 | kWh |
| 平均百公里电耗 | `ecPer100kmAvg` 等 | kWh/100km |
| 更新时间 | `updateTime` 等 | 毫秒时间戳 |

> 真实样本确认 `updateTime` 为毫秒；其余累计字段采用候选键宽容解析。若某字段缺失，保持 `null`，不要显示 0 或拿月值冒充累计值。

#### 7.3.3 月度总览 summary

`POST /cid/comprehensive-data/query`

```json
{
  "code": 200,
  "data": {
    "energyType": "0",
    "isHasData": 1,
    "sumMileage": "1388.0",
    "ecPer100kmAvg": "14.2"
  }
}
```

- **真实样本只确认 `sumMileage` 与 `ecPer100kmAvg`**；`energyType`、`isHasData` 属通用元数据。
- 如果实现方希望单个接口返回全部总览，需自行用 `trend` 响应补齐，不得假设 `summary` 一定有 `sumElc` / `chargeMonth` / `chargeCnt` / `commSpeed` / `maxSpeed` 等字段。
- 应用层模型可包含：里程、总电耗、充电量、平均电耗、平均/最高车速、急加速/减速/转弯次数、活跃天数、充电时长、充电次数、AI 里程、驾驶时长等；但**每个值都必须有字段来源或明确标注为推导值**。
- 单位处理：
  - 里程 km、电耗 kWh、百公里电耗 kWh/100km、速度 km/h、次数（非负整数）；
  - `chargeDuring` 按**小时**处理（真实样本已确认）；
  - 显式带 `*Minutes` / `*Seconds` / `*Hours` 的键按名称换算；`driveTime` 等模糊键按分钟处理，属于已知不确定点；
  - 功率按候选键名判断 kW/W（含 `kw` 为 kW，含 `watt`/`powerW`/以 `w` 结尾为 W 并 /1000，否则按数值 >500 视为 W）；合理范围 0..400 kW。

#### 7.3.4 能耗趋势 trend

`POST /cid/comprehensive-data/find-energy-consumption`

```json
{
  "code": 200,
  "data": {
    "energyType": "0",
    "isHasData": 1,
    "sumElc": "50.0",
    "sumElcDriving": "42.5",
    "elcPark": "7.5",
    "chargeMonth": "30.0",
    "dayInfo": [
      {
        "pt": "20261202",
        "ecPer100kmAvg": "14.2"
      },
      {
        "pt": "20261201",
        "ecPer100kmAvg": "13.8"
      }
    ]
  }
}
```

`data` 字段：

| 字段 | 含义 | 单位 / 备注 |
|---|---|---|
| `sumElc` | 当月总电耗 | kWh |
| `sumElcDriving` | 行驶电耗分项 | kWh；用于分项图“行驶” |
| `elcPark` | 驻车电耗分项 | kWh；用于分项图“驻车” |
| `chargeMonth` | 当月充电量 | kWh |
| `dayInfo` | 逐日数据数组 | **可能乱序**，必须按日期排序；同一天去重 |
| `dayInfo[].pt` | 日期，`YYYYMMDD` | 用于筛选请求月份内日期 |
| `dayInfo[].ecPer100kmAvg` | 当日平均百公里电耗 | kWh/100km |
| `dayInfo[].chargeDay` | 当日充电量 | kWh（在充电行为等其它接口/样本出现；trend 是否下发以实际响应为准，没有就不造） |
| `dayInfo[].chargeDuring` | 当日充电时长 | 小时（在充电行为等其它接口/样本出现，按字段解析） |
| `dayInfo[].speedMax` | 当日最高车速 | km/h（驾驶行为最高车速由此取 max；其它接口若下发也可解析） |

- **逐日电量不是必有的**：样本中 trend 的 `dayInfo` 只确认逐日电耗类字段；不要假设每天都有 `sumElc` 或 `chargeDay`。如果逐日某指标缺失，图表只画有数据的点或显示空态，不能补 0 伪装成真实值。
- 如果上游返回跨月 `dayInfo`，按请求月份窗口过滤（MG-Go 的 `energyTrend` 会过滤）；`pt` 是 `YYYYMMDD` 无时区问题。
- 分项只来自显式字段（`sumElcDriving` / `elcPark`）；若都缺失，界面应显示「接口未提供分项数据」，不按 `otherElc` 或总量拆分凑图。
- `sumElc`、`chargeMonth` 可由 `Normalize.energySummary` 从 trend envelope 中解析，供总览补齐；`sumElcDriving`、`elcPark` 由 `Normalize.energyBreakdown` 从 trend envelope 中解析为“行驶/驻车”分项。

#### 7.3.5 驾驶行为 driving

`POST /cid/driving-behavior/find-performance`

```json
{
  "code": 200,
  "data": {
    "isHasData": 1,
    "commSpeed": "4.9",
    "rapAccelsCnt": 2,
    "rapDecelsCnt": 1,
    "sharpTurnsCnt": 3,
    "dayInfo": [
      { "pt": "20261201", "speedMax": "88.8" },
      { "pt": "20261202", "speedMax": "101.2" }
    ]
  }
}
```

| 字段 | 含义 | 用法 |
|---|---|---|
| `commSpeed` | 平均/常用车速 | km/h；真实样本已确认 |
| `rapAccelsCnt` | 急加速次数 | 非负整数 |
| `rapDecelsCnt` | 急减速次数 | 非负整数 |
| `sharpTurnsCnt` | 急转弯次数 | 真实字段名；模型映射为 `rapidTurnCount` |
| `dayInfo[].speedMax` | 每日最高车速 | 取最大值作为当月最高车速；不假设顶层有 `maxSpeed` |
| `dayInfo[].pt` | 日期 | 用于按月过滤、展示趋势 |
| 其它候选 | `overspeedCnt`、`aiMileage`、`aiDrivingRatio`、`driveTime`/`driveDuring`、`sumMileage`、`sumElc` | 实现按别名宽容解析；未下发时保持 `null`，不要伪装 |
| 请求可选 | `updateTime`、`isAiSmartDriving` | 仅在显式传入时写入 body |

- 若 `aiDrivingRatio` 上游未给，但 `aiDrivingKm` 与 `distanceKm` 都有且 `distanceKm > 0`，可用比值推导；需在 UI 或文档中标注推导口径。
- 超速次数暂无真实字段确认；缺失则显示未提供。

#### 7.3.6 充电行为 charging

`POST /cid/charging-behavior-analysis/query`

```json
{
  "code": 200,
  "data": {
    "isHasData": 1,
    "chargeMonth": "30.0",
    "fastChargeCnt": 1,
    "slowChargeCnt": 2,
    "dayInfo": [
      { "pt": "20261201", "chargeDay": "10.0", "chargeDuring": "2.0" },
      { "pt": "20261205", "chargeDay": "20.0", "chargeDuring": "4.5" }
    ]
  }
}
```

| 字段 | 含义 | 用法 |
|---|---|---|
| `chargeMonth` | 当月充电量 | kWh |
| `fastChargeCnt` | 快充次数 | 非负整数 |
| `slowChargeCnt` | 慢充次数 | 非负整数 |
| `dayInfo[].chargeDay` | 当日充电量 | kWh |
| `dayInfo[].chargeDuring` | 当日充电时长 | 小时 |
| `dayInfo[].pt` | 日期 | `YYYYMMDD`；用于去重/按月过滤 |
| 可能存在的候选 | `chargeCnt`、`chargeDays`、`chargeDuring`、`avgChargePower`、`maxChargePower` 等 | 宽容解析；未下发保持 `null` |

- MG-Go 的 **充电次数 = `fastChargeCnt + slowChargeCnt`**（真实样本两者均有）；充电总时长 = `dayInfo[].chargeDuring` 之和；平均功率 = 充电量 / 时长（仅在两者都有时作为推导值，不能覆盖上游 `avgPowerKw`）。
- **注意 `chargeDays` 的现有实现**：当前 `Normalize.chargingBehavior` 在缺少 `chargeDays` 时，只统计 `dayInfo` 中“有可解析日期”的条数，**未按日期去重，也未按请求月份过滤**。自己实现时建议用 `Set` 去重并按 `month` 过滤；如需与 MG-Go 当前行为一致，则不要把它宣传为“去重天数”。
- `chargeDay` 是单日 kWh，不是充电天数；不要把它当月充电量或次数。
- **charging 永远不带 `isAiSmartDriving`**；不要因为 driving 支持就复用到充电接口。

### 7.4 空态、部分数据与容错

- `data == null`、`data.isHasData == 0`、`data` 为空对象或没有任何可解析业务字段 → 返回空态，不生成任何业务值；**`code != 200` 属于业务/鉴权失败，按 §9 抛出错误，不进入空态**。
- 上游字段可能是字符串数字（`"1388.0"`）、整数、`null`、缺键；归一化要宽容解析并做非负/范围校验，超范围则尝试下一个候选或丢弃。
- 只返回日期、没有任何指标的 `dayInfo` 条目丢弃；同一天多条时保留指标更完整的一条，完整度相同保留后出现者；输出按日期升序。
- `summary`/`trend`/`driving`/`charging` 的月份与日期：`month` 用于模型展示或日期窗口过滤；不要信任上游一定返回请求月份。
- 不生成未来月份数据；非法月份（格式、超出 01–12）在请求前拒绝。

---

## 8. 步骤六（可选）：官方车图资源

**状态：接口已实现并通过离线 Mock；真实账号调用未成功（2026-12-31）。首页使用原创/公开素材重着色车图，不依赖该接口。**

```http
GET https://mp.ebanma.com/app-mp/vehicle/2.0/getImgResourceByVinWithOstype?data=<URL 编码 JSON>
token: <swapToken>
userid: <saicUserId>          # saicUserId 非空时才发送
brandCode: 2
appId: MG
app-type: mgapp
versionCode: 2.2.9
channelID: MG
os: iOS
osVersion: 18.0
Model: ehs
Accept-Language: zh-cn
timestamp: <毫秒>
X-client-id: App
Uuid: <deviceId>
User-Agent: MGProject_PD/2.2.9 (iPhone; iOS 18.0; Scale/3.00)
Content-Type: application/x-www-form-urlencoded
Accept: application/json
```

`data` 是唯一 query 参数（紧凑 JSON、URL 编码）：

```json
{
  "vin": "<VIN>",
  "ostype": "IOS",
  "appVersion": "2.0",
  "appId": "MG",
  "timestamp": "<毫秒>",
  "token": "<swapToken>"
}
```

- 认证沿用旧版 mp：`token` 头 = `swapToken`，`userid` = `saicUserId`；`data` 内也带 `token`。**不带 `sign`/`x-sign`，不混入 Zone 头，不依赖 `zoneAccessToken`。**
- 只解析 `data.url`（阿里云 OSS `carbody-img/<hash>.zip`，含 `Expires`/`Signature` 签名参数），缺失或非 http/https 绝对链接报协议错误；不下载、不解压、不落盘、不记录 URL。
- 不自动刷新、不自动重试；401/14101 等直接报 auth。
- **真实结果**：HTTP 200，`err_resp.code=14106 / msg=请求失败，请重试`，无 `data.url`；同会话旧版车辆列表 14102、Zone 正常。推测旧版 mp 接口需要 mp 网关登录（如短信登录）token，而不是 `swapToken`；未验证。
- 车图资源包是官方车型素材，仅限本人在本机使用，不要二次分发或公开托管；OSS 链接不要贴到文档/Issue/聊天。

---

## 9. 错误码、成功判定、刷新与重试

### 9.1 已观察到的业务码

| 码 | 场景 | 上游文案 | 客户端处理 |
|---|---|---|---|
| `14034` | `loginV2` 未识别账号字段（如传了 `mobilePhone`） | `手机号为空` | 登录失败；检查字段名为 `mobile` |
| `14030` | `loginV2` 手机号未注册（用明显虚构号验证得到） | `该手机号未注册` | 登录失败；不重试、不自动注册 |
| `14101` | 交换接口使用无效/失效登录令牌；或通用登录失效 | `账号已失效，请重新登录` | 归类 `auth`；重新登录（登录流程本身不重试） |
| `14102` | 旧版车辆列表 token 不被接受 | `登录已失效` | 归类 `auth`；旧版列表先刷新重试一次，仍失败则回退 Zone |
| `14106` | 车图资源接口 | `请求失败，请重试` | 归类 `business`；当前不重试，未取得 URL |
| `0` | 能耗接口业务失败（注意不是成功） | — | 归类 `business`；不要当成功 |
| `401` | HTTP 或业务码登录失效 | — | 旧版 / Zone / 能耗最多刷新令牌一次并重试一次（旧版仍失败则回退 Zone） |

> 其它业务码可能随车型/版本出现；客户端应保留 `code` 与脱敏文案，不要硬编码只有上述几种。

### 9.2 错误分类

| kind | 触发 | 是否可自动重试 |
|---|---|---|
| `network` | Socket / TLS 握手 / HTTP 客户端异常 | 可按 UI 策略让用户重试；协议层不自动轮询 |
| `timeout` | 20s 超时或 HTTP 408 | 同上 |
| `auth` | HTTP 401；业务码 `401/14101/14102/14103/14108`；文案命中“登录已失效/账号已失效/请重新登录/令牌为空/token expired/unauthorized”等；刷新失败 | 仅 Zone/能耗的 401 刷新一次；其余需用户重新登录 |
| `business` | HTTP 400/403/409/422/429；`err_resp` 业务码非成功；`code/resultCode` 非成功；`success=false` | 不自动重试（可展示脱敏后的上游文案） |
| `protocol` | 非 HTTPS、响应空/非 JSON/非对象、HTTP 404/3xx/5xx、必需字段缺失、非法月份/VIN、车图 URL 异常 | 网络/协议错误可按 UI 策略重试；不无限重试 |
| `unknown` | 未预期异常 | 不自动重试，展示通用错误 |

HTTP 状态映射：`400/403/409/422/429 → business`；`401 → auth`；`408 → timeout`；`404/3xx/5xx → protocol`；其余 4xx → `business`，其余 → `protocol`。

### 9.3 401 刷新规则

1. 针对 **旧版车辆列表、Zone 车辆 / 车况、六个能耗接口**：收到 HTTP 401 或业务登录失效时，若会话有 `loginToken` 且本次操作尚未刷新，则调用一次 `getOutSideServiceToken`；用新会话重试原请求一次；仍失败则抛 `auth`（旧版列表仍失败则回退 Zone）。**不无限重试。**
2. `fetchVehicles` 的旧版 + Zone 回退共享一次刷新预算；旧版已刷新过，Zone 不再刷新。真实账号在旧版返回 14102 时会经历“刷新 → 重试旧版 → 回退 Zone”这条路径；旧版成功响应仍未取得样本。
3. **车图资源接口不参与自动刷新**：401 / 14101 直接 `auth`，不重试。
4. 登录本身只尝试一次；登录失败不刷新、不重试。
5. 刷新成功后新会话存入 `currentSession`；同一 `loginToken + userId` 的后续请求会复用，避免旧会话对象反复触发刷新。需要持久化时读取 `currentSession`。
6. 真实服务端可能对重复交换/并发请求有风控，甚至使旧令牌失效；客户端应保持单线程、按需刷新。**自动刷新路径尚未在真实账号上验证**（真实验证只覆盖了正常 200 链路）。

### 9.4 日志与脱敏

- 默认不输出日志；注入 logger 时仅记录 `METHOD path -> HTTP status`，路径中的 VIN 也会被掩码。
- **不记录**：`password`、`loginToken`、`swapToken`、`zoneAccessToken`、`x-sign`、请求体、响应体、`userid`、完整 VIN、手机号、车图 OSS URL。
- 异常 `toString()` 不含 cause；对用户的错误文案先去 HTML 标签、折叠空白、截断并脱敏。
- 真实账号响应、原始 JSON 只保存于本机；分享截图/日志前先过一遍隐私检查。

---

## 10. 实测状态与未验证边界

### 10.1 已验证

| 项目 | 结果 |
|---|---|
| `loginV2` | 2026-12-30，用户本人账号经本机验证台 HTTP 200 成功；默认登录体（`mobile` + `password` + 默认风控头）有效 |
| `getOutSideServiceToken` | HTTP 200；取得 `swapToken` / `saicUserId` / `zoneAccessToken` / `zoneUserId` 等 |
| 旧版车辆列表 | 返回 `14102`（auth）→ 刷新重试一次 → 回退 Zone |
| Zone `currentVehicle` | HTTP 200，1 辆 MG 07；默认 MG_APP + raw token 有效 |
| `queryMappingData` | HTTP 200，`code=200`；扁平 275 键样本；字段字典与真实响应核对完成 |
| 六个能耗接口 | 全部 HTTP 200，`code=200`；字段布局见 §7 |
| 协议 / 归一化 / UI / 存储测试 | `flutter test --no-pub` → **253 passed**（2026-12-31，v1.3.0+5） |
| 静态分析 | `flutter analyze --no-pub --no-fatal-infos` → 0 error / 0 warning / 20 info |
| 验证台测试 | `node --test web-verify/test.mjs` → 29 passed；`node --test amap-verify/test.mjs` → 11 passed |
| 构建 | release APK v1.3.0+5：57,724,735 bytes，SHA-256 `67291102f86631e721ae70ea1a00bffe014bbac2e81da9a68401e23831706824`；模拟器截图 18 张 |

### 10.2 未验证 / 不确定

- **App 内真实账号 UI 端到端**：web-verify 已证明协议链路；App 使用相同登录体与解析器，但尚未在 App 界面用真实账号完整重登走 8 步；华为 P60 / 真机也未验证。
- **其它 MG 车型/年款**：真实样本只有 1 辆 MG 07；其它车型字段、能量类型、可用接口可能不同；混动字段（`dmh*`/`oil*`）未实测。
- **MG Live 预设 + bearer**：离线向量通过，公开抓包命中过车况；未做真实账号 E2E；默认 MG_APP + raw 已验证。
- **401 自动刷新真实路径**：仅 Mock 测试；服务端是否接受旧 `loginToken` 重新交换未验证。
- **车图接口**：成功响应、`data.url` 形态、14106 的真实原因未确认；当前未取得官方车图。
- **旧版车辆列表成功响应**：未取得；请求体只带 nonce 与头认证未获成功样本。
- **driving/charging 可选字段**：`updateTime`、`isAiSmartDriving` 的取值语义未逐一验证；不传时六接口均 200。
- **累计接口字段名**：`updateTime` 已确认毫秒；具体累计字段以候选键解析，未逐一取得真实样本。
- **`expiresAt` 语义**：按公开资料处理，仅用于提示，不用于自动登出。
- **历史行程 / 逐点 GPS 轨迹 / 充电账单 / 费用**：未发现可用接口；高德方案见 §11。
- **iOS / 鸿蒙 / 桌面 / Web**：仅 Android 适配；其它平台未验证。
- **官方接口/风控/签名常量变化**：可能随时导致失效，需可快速校准的验证台与清晰错误提示。

---

## 11. 高德行程 / 足迹研究结论

> 详见 [AMAP_FOOTPRINT_RESEARCH.md](AMAP_FOOTPRINT_RESEARCH.md) 与 [amap-verify/README.md](../amap-verify/README.md)。

### 11.1 结论

- 高德开放平台 API Key **不能**读取个人足迹；只用于地图渲染、地理编码、路径规划等。
- 高德没有面向第三方的“个人足迹 OAuth 授权”；拿到个人足迹需要高德账号登录态或官方个人数据副本。
- MG Live 本身没有发现历史行程/轨迹接口；`queryMappingData` 只有当前定位快照。

### 11.2 已实测（2026-12-31，本机 `amap-verify`，端口 8792）

- 无头 Chrome 打开高德网页，用户扫码登录成功；`checklogin status=1`，昵称脱敏为 `账***`。
- 网页可读历史：
  - 搜索历史 60 条（`GET /service/getHistory?type=301`，POI 名称、地址、坐标、时间）；
  - 路线规划历史（`type=302,303,304`）：驾车 20 / 公交 20 / 步行 20，每条含 `ts`、`routeName`、`from_poi_json` / `to_poi_json`（`mX`/`mY` 坐标）等。
  - 这是**路线规划历史**，不是实际导航轨迹。
- 网页搜索历史/路线历史接口可达；候选个人足迹接口（`restapi.amap.com/ws/mapapi/navi/queryNaviHistory` 等）返回 `INVALID_USER_KEY`，`m5.amap.com` 猜测路径 404；**未找到公开的“足迹人生”历史导航轨迹接口**。
- 行程报告分享链接：短链 302 到 `static3.amap.com/activity/2020NewDriveSafeV5/...?...urlParameter=...`，页面可调用：
  - `POST https://m5.amap.com/ws/share/lbs/info`；
  - `POST https://m5.amap.com/ws/share/lbs/route/restoration`；
  - 可还原 `restorationInfo` 路线和 `naviType`（2=驾车、9=摩托车、1/4=骑行/步行、3=公交）；链接有时效。
- **用户提供的“足迹分享图”**：二维码解出短链 → `static8.autonavi.com/activity/2020CommonLanding/index.html?schema=amapuri://footprint/locusDetail?navi_id=...`，落地页只负责唤醒高德 APP 打开足迹详情，**不返回网页轨迹 JSON**；截图只能读时间、里程、时长、均速/最快、起终点文字等元数据，无法还原逐点轨迹。
- **用户确认其高德 APP 版本没有“复制链接/行程报告/分享链接”入口**，只能生成足迹分享图；因此“分享行程报告链接”路径对该用户不可用。

### 11.3 可行替代路线

1. **官方个人数据副本（最推荐、合规）**：高德 APP「我的 → 设置 → 关于高德地图」尝试下载个人资料；或联系客服申请“行程信息副本 / 导航记录及历史轨迹副本”（隐私政策承诺 15 日内回复）。拿到 ZIP/JSON/CSV/KML/GPX 后本地解析、筛选导航类型、去重后入库。
2. **路线规划历史（可立即做）**：使用已验证的网页扫码登录与 `getHistory?type=302,303,304` 数据，展示为“路线规划记录”，**明确标注不是实际导航足迹**；如要画路线，需用户申请免费高德 Web 服务 Key，用路径规划 API 重建（非当时真实轨迹）。
3. **截图 OCR**：只提取元数据，不能冒充逐点轨迹。
4. **App 私有足迹接口**：未找到；继续逆向需要 App 登录态/抓包，复杂且不稳定，暂不作为主路径。

> 高德接入原则：仅用户本人在本机授权使用；账号会话只放内存；不收集/不向聊天或仓库提供密码、验证码或长期 Cookie；轨迹与位置数据按敏感个人信息处理。

---

## 12. 本仓库实现地图、测试与验证台

### 12.1 目录与代码位置

| 位置 | 内容 |
|---|---|
| `lib/services/mg/zone_config.dart` | 全部 Host/路径/预设/签名常量、编译期覆盖、`x-token` 样式 |
| `lib/services/mg/mg_signer.dart` | `BanmaSigner`、`ZoneSigner`、纯 Dart SHA-256/HMAC-SHA256、UUID/nonce |
| `lib/services/mg/mg_session.dart` | `MgSession` 序列化、脱敏辅助 |
| `lib/services/mg/mg_client.dart` | 登录、交换、车辆、车况、六能耗、车图；401 刷新；错误映射 |
| `lib/services/mg/mg_exception.dart` | `MgErrorKind`、`MgApiException`、`toAppException()` |
| `lib/services/normalize/status_parser.dart` | 车况字段解析（真实字段、枚举、位置、隐私、WGS84→GCJ-02 等） |
| `lib/services/normalize/normalize.dart` | 能耗配置/累计/总览/趋势/分项/驾驶/充电解析 |
| `lib/models/vehicle_status.dart` | 车况模型（电量、门窗、锁、尾门、空调、充电配置、预约、挡位、位置、档案等） |
| `lib/models/energy_models.dart` | 能耗、趋势、分项、驾驶、充电模型 |
| `lib/state/app_controller.dart` | 初始化 → 登录/离线 → 同步 → 缓存/备份/退出 |
| `lib/services/storage/` | SQLite 缓存、安全会话、设置；备份不含会话 |
| `test/mg/` | Banma/Zone 签名向量、登录/交换、回退、六接口、401 刷新、错误映射、车图（全部 Mock HTTP） |
| `test/normalize/` | 真实字段映射、单位、乱序 dayInfo、空态、混动分支、WGS84→GCJ02 等 |
| `test/ui/`、`test/storage/` | 页面/隐私/缺失字段空态；SQLite/设置/会话 fake |
| `web-verify/` | 本机 MG 只读验证台（Node 20+，零 npm 依赖，仅监听 `127.0.0.1:8791`） |
| `amap-verify/` | 本机高德验证台（端口 8792，无头 Chrome 扫码 + 分享链接还原） |
| `design/screenshots/` | 18 张模拟器实拍 + `md5.txt` |
| `docs/` | 协议、字段字典、数据模型、验证记录、QA、设计等 |

### 12.2 运行与验证命令

```bash
# Flutter 测试（协议测试不访问真实网络，全部 Mock）
flutter test --no-pub
flutter test --no-pub test/mg
flutter analyze --no-pub --no-fatal-infos

# MG 本机验证台：Node 20+，零 npm 依赖，仅 127.0.0.1:8791
node web-verify/server.mjs
node --test web-verify/test.mjs

# 高德验证台：端口 8792（需本机 Chrome）
node amap-verify/server.mjs --port 8792
node --test amap-verify/test.mjs

# 构建（可选；不要把 APK/build 产物提交到仓库）
flutter build apk --release --no-pub
# Zone 预设覆盖示例（编译期常量）
flutter build apk --release --no-pub \
  --dart-define=MG_ZONE_PRESET=mg_app \
  --dart-define=MG_ZONE_TOKEN_STYLE=raw
```

- `web-verify` 默认只允许本机访问，真实登录入口重置为 1/1（重启 Node 即可重置）；会话只在内存，退出即清空。
- 真实登录前请手动确认风险；不要将验证台暴露到公网，不要把真实响应抄进文档。
- 详细说明：[WEB_VERIFY.md](WEB_VERIFY.md)、[web-verify/README.md](../web-verify/README.md)。
- 模拟器环境、构建问题与排查见 [VERIFICATION.md](VERIFICATION.md) 与 [QA_REPORT.md](QA_REPORT.md)。

---

## 13. 从零实现清单与常见坑

### 13.1 最小实现顺序

1. **生成设备标识**：32 位十六进制 `deviceId`，会话内保持不变。
2. **实现 Banma 签名**：相对 path、UTF-16 排序、正确 `data` 字符串、HMAC-SHA256、Base64URL 无填充。
3. **实现 Zone 签名**：`nonce\ntimestamp\nMETHOD\npath\nappKey`、HMAC、标准 Base64；准备 `x-token` 样式开关。
4. **`loginV2`**：表单 `data`；字段 `mobile` + `password` + `brandCode/appType/deviceId/platformType/appVersion/nonce`；带登录风控头；只试一次。
5. **`getOutSideServiceToken`**：表单 `data`；从响应取 `swapToken` / `saicUserId` / `zoneAccessToken` / `zoneUserId`；建立会话。
6. **车辆列表**：先旧版（可选），失败/为空回退 Zone `currentVehicle`；按 VIN 去重。
7. **车况**：Zone 富头 + `vin` 头 + JSON body；保存完整 envelope / `raw`；按字段字典解析；为空字段返回 `null`。
8. **六个能耗接口**：先 config/accumulate，再并/串行 summary/trend/driving/charging；合并字段口径；按月份和 `pt` 校验。
9. **错误层**：统一 envelope 解包、成功码、HTTP 映射、错误分类、脱敏。
10. **401 刷新**：最多一次，旧版/Zone 共享预算，车图不刷新。
11. **本地缓存**：缓存原始响应/归一化模型；会话只进安全存储；备份不含会话。
12. **界面空态 / 隐私**：缺失显示“接口未提供”，不补 0；位置、VIN、车牌、手机号默认脱敏；只读无控车按钮。

### 13.2 常见坑清单

| 现象 / 坑 | 正确做法 |
|---|---|
| 登录返回 `14034 手机号为空` | 账号字段用 `mobile`，不是 `mobilePhone`；检查 `data` 是否被错误嵌套 |
| Banma 验签失败 | 确认是相对 path（去掉 `/app-mp`）、Base64URL 无填充、`data` 是实际发送的紧凑 JSON、按 UTF-16 排序 |
| 把标准 Base64 与 Base64URL 混用 | 生产 Banma 用 Base64URL 无填充；Zone 用标准 Base64；测试里的公开 MGLite 向量是另一套变体 |
| `x-token` 401 | 默认 MG_APP 用 raw；MG Live 用 Bearer；已有 `Bearer ` 不要重复加 |
| 车况字段找不到 | 响应是扁平的 275 键，业务字段 149 个；按真实字段名与候选键解析，不要按嵌套结构找 |
| 锁状态判反 | `vehLckSts 0/1` = 解锁，其余（常见 3）= 已锁；别照抄官方小组件反向逻辑 |
| 充电中误判 | `1/10/3` 充电，`13/20` 放电，`12/16` 非充电，`2` 已完成，`7` 插枪未充 |
| 预约时间差 8 小时 | `reserStHour`/`reserSpHour` 是 UTC 小时，+8 并跨午夜模 24 |
| 胎压显示 252 bar | 原始值是 kPa，`/100` 才是 bar |
| 把旧充电剩余时间当当前值 | 检查 `chrgngRmnngTime` 的 `_updateTime`，仅充电中使用最新值 |
| 位置不显示或显示错 | 先判 `privateSwSts` 与 `posAuthSts`，再按 `drStatus` 选 DR/GNSS，WGS84 转 GCJ-02 |
| `IsOnLine` 与 `IsConnected` 混用 | 用 `IsOnLine` 判在线（1 在线 / 0 离线） |
| `summary` 当完整总览 | 真实 `summary` 只有 `sumMileage` / `ecPer100kmAvg`；总耗电、充电量、分项从 `trend` 补 |
| `chargeDay` 当月充电量 | 它是单日充电量；月充电量用 `chargeMonth` |
| 每日数据缺失时补 0 | 缺失就是缺失；图表可断点/空态，不能造 0 |
| `code=0` 当作成功 | 六个能耗接口 `code==200` 才成功，`0` 是失败 |
| charging 传了 `isAiSmartDriving` | 只有 driving 支持；charging 永不传 |
| 401 无限重试 | 每次操作最多刷新一次、重试一次；仍失败让用户重新登录 |
| 日志/文档泄露敏感信息 | 不记录令牌、密码、签名、VIN、手机号、响应体、OSS URL；示例用占位符 |
| 试图实现控车/轨迹 | 当前只读边界；不要接写接口，不要用假轨迹伪造历史行程 |

### 13.3 隐私与安全开发清单

- 真实登录默认关闭，需用户显式确认风险；每次启动或会话后重置授权；失败后要求重新授权。
- 密码只从输入框进内存请求体；不写设置/DB/日志/备份。
- 会话仅写入平台安全存储；日志/异常/导出全部脱敏。
- 仅 HTTPS；不绕过证书校验；仅申请 `INTERNET` 权限；`allowBackup=false`。
- 隐私模式隐藏 VIN、车牌、手机号、坐标；原始 JSON 视图始终隐藏敏感键。
- 备份不含会话与令牌；清除本地数据需二次确认并清理会话。
- 车型图片与公开素材只作本机个人使用，不要二次分发；项目保持私有。

---

## 14. 更多接口线索与后续方向

### 14.1 公开 morelive 研究中的未接入接口

以下来自公开 morelive 项目研究，**本仓库未接入、未用真实账号验证**：

- `vp/1.2/getVehicleStatus`：可能提供当前车锁/后备箱/空调/行驶状态/位置等快照；但它使用旧版 mp 网关登录 token（如短信登录），与当前 `swapToken` 不同；且仅可能是当前快照，不是历史轨迹。用户补充的字段字典已证明**锁、后备箱、空调、充电配置、预约、挡位、位置等都可以从 `queryMappingData` 取得**，因此 MG-Go 暂不需要接它。
- `findBoundVehicleInfo`、`getFuncByVin`、蓝牙钥匙、消息中心等：未接入；需先评估只读边界、账号与合规风险。
- **`vp/1.1` 等写/控车路径明确不实现。**

若未来要接这些接口：先更新 [PROTOCOL.md](PROTOCOL.md) 与安全评审，确保仍是只读；默认不进入正式版；用独立开关与本地验证台先做小规模验证。

### 14.2 旧版 mp / 短信登录

旧版车辆列表（`findBoundVehicleList`）与车图接口在本次 `loginV2 + getOutSideServiceToken` 会话中分别返回 14102 / 14106，而 Zone 正常。推测旧版 mp 网关需要 mp 登录（短信登录等）token；当前 App 未实现短信登录、微信登录或扫码登录。若要补齐官方车图或旧版接口，需要先合法取得 mp 登录态并验证，不应直接把 `swapToken` 当 mp token 重试。

### 14.3 行程 / 轨迹 / 充电账单

- MG Live 未发现历史行程、逐点 GPS、逐条充电账单/费用接口；`queryMappingData` 位置只是当前快照。
- 高德方案现状与替代路径见 §11；在用户的高德 APP 没有复制链接/行程报告入口的前提下，优先走**官方个人数据副本/客服申请**；路线规划历史只能标注为规划记录。
- 若未来拿到官方导出包，设计一个本地解析器：解析时间、起终点、里程、时长、导航类型、轨迹点 → 筛选“导航”类 → 按日期+时间+起终点/里程去重 → 写入本地行程库；地图底图/路线重建另需用户的高德 API Key。

### 14.4 多车型与版本兼容

- 目前真实样本只覆盖一辆 MG 07（国内版，MG Live 2.3.1 / Zone 平台）。
- 其它车型可能字段不齐、枚举不同、接口版本不同；解析器必须允许缺失、保留 raw、提供“接口未提供”空态。
- 建议每次遇到新车型先收集脱敏后的键名/类型清单，更新字段字典与回归测试；不要在没有样本时凭字段名猜枚举。
- Zone 验签失败时可尝试 `MG_ZONE_PRESET=mg_live` 或编译期覆盖 `MG_ZONE_APP_KEY` / `MG_ZONE_APP_SECRET` / `MG_ZONE_TOKEN_STYLE`；未验证前不要同时开启多种探测/重试。

---

## 15. 参考文档

| 文档 | 内容 | 何时读 |
|---|---|---|
| [QUERY_MAPPING_DATA_FIELDS.md](QUERY_MAPPING_DATA_FIELDS.md) | 149 个车况字段逐项说明、官方枚举、样本解读、126 个 `_updateTime` 名单、可信度标记 | 接车况字段 / 查枚举 / 看某字段含义 |
| [PROTOCOL.md](PROTOCOL.md) | 完整协议契约、签名、请求头、响应成功码、错误、刷新、测试与安全 | 改协议层 / 排查接口 |
| [DATA_MODEL.md](DATA_MODEL.md) | 归一化规则、能耗与车况模型映射、单位与空态、demo 差异 | 改归一化 / 单位有问题 |
| [VERIFICATION.md](VERIFICATION.md) | 真实验证记录、构建环境、未验证边界、安全检查 | 确认“验过什么、没验什么” |
| [QA_REPORT.md](QA_REPORT.md) | 各版本自动化、构建、截图、真实账号与车图结论 | 发版 / 看 QA 状态 |
| [WEB_VERIFY.md](WEB_VERIFY.md) / [web-verify/README.md](../web-verify/README.md) | 本机 MG 验证台与 API | 快速验证登录/刷新/字段 |
| [AMAP_FOOTPRINT_RESEARCH.md](AMAP_FOOTPRINT_RESEARCH.md) / [amap-verify/README.md](../amap-verify/README.md) | 高德足迹研究、扫码验证台、分享链接还原 | 做行程/足迹功能 |
| [ARCHITECTURE.md](ARCHITECTURE.md) | 应用架构、状态机、分层 | 接手 App 代码 |
| [STORAGE.md](STORAGE.md) | SQLite、安全存储、备份与清理 | 改缓存/存储 |
| [DESIGN.md](DESIGN.md) | UI 设计语言、页面、主题 | 改界面 |
| [README.md](../README.md) | 项目总览、截图、快速开始 | 第一次打开仓库 |
| [docs/README.md](README.md) | 文档索引 | 找文档 |

---

## 附录：一页式最小调用流程（伪代码）

```text
deviceId = randomHex(32)
banmaNonce = privateKey + uuidV4()

# 1. loginV2
loginData = compactJson({
  mobile, password, brandCode:"2", appType:"MG", deviceId,
  platformType:"android", appVersion:"2.3.1", nonce: banmaNonce
})
sign = base64UrlNoPad(hmacSha256(privateKey,
        sortUtf16([loginData, "user/1.0/loginV2", ts, "mgapp"]).join("")))
resp = postForm(hostBanma + "/app-mp/user/1.0/loginV2", loginData,
        commonBanmaHeaders(ts, sign) + loginRiskHeaders(deviceId))
loginToken, userId = parseLogin(resp)          # 失败：不重试

# 2. getOutSideServiceToken
exData = compactJson({types:[1,2], deviceId, token:loginToken,
                      brandCode:"2", nonce:newBanmaNonce()})
exSign = banmaSign("user/1.1/getOutSideServiceToken", exData, ts)
ex = postForm(hostBanma + "/app-mp/user/1.1/getOutSideServiceToken",
              exData, commonBanmaHeaders(ts, exSign))
session = {loginToken, userId, ...parseExchange(ex)}

# 3. currentVehicle
path = "/car/api/app/currentVehicle"
headers = zoneHeaders("POST", path, session.zoneAccessToken, deviceId,
                      rich: true)
vehicles = postJson(hostZone + path, null, headers).data

# 4. queryMappingData
path = "/biz/cvl/digitalMapping/queryMappingData"
headers = zoneHeaders("POST", path, session.zoneAccessToken, deviceId,
                      rich: true) + {vin: vehicles[0].vin}
status = postJson(hostZone + path, {vin: vehicles[0].vin}, headers)

# 5. 六个能耗接口
path = "/cid/comprehensive-data/query"
body = {vin, code:"NHSJ", mm:"202612", pt:""}   # 空串由客户端回退到本地 YYYY-MM-DDTHH:mm:ss
energySummary = postJson(hostZone + path, body,
                        zoneHeaders("POST", path, token, deviceId, rich:false))
# 其余接口同理；GET 接口把 path 参数编码进 path，签名用同一 path
```

> 完整实现、边界处理和测试以本仓库代码为准。遇到真实接口行为与本文不一致时，请先在 `web-verify` 中做最小化、单次、脱敏探测，再更新 [PROTOCOL.md](PROTOCOL.md) 与本文。
