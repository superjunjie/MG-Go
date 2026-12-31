# 登录「账号为空 / 手机号为空」定位与修复（2026-12-30）

> **最终结果**：用户本人授权账号随后在 `web-verify` 本机验证台中用默认登录体（`mobile` + `password` + 风控头）登录成功，并完成令牌交换、Zone 车辆、车况与六个能耗接口（全部 HTTP 200；能耗 `code=200`）；密码字段名与默认风控头也随之被证实可用。App 已按真实响应更新字段映射（详见 [VERIFICATION.md](VERIFICATION.md) §3、[PROTOCOL.md](PROTOCOL.md)）。
>
> **改名/包名**：项目现为 **MG Go**，包名 `com.mggo.assistant`（原 `com.mg07.assistant` 需卸载后重装；旧备份 JSON 仍可导入）。

## 现象

App 真实登录时，在登录阶段收到上游业务错误（用户描述为「账号为空」）。此前 `loginV2` 的默认请求体使用 `mobilePhone` 字段；该字段适用于发码接口，但**不是** `loginV2` 的账号字段。

## 本机受控诊断

使用**明显虚构、未注册的手机号**（`19900000000`，密码为一次性假字符串）直接探测官方 `loginV2`，不涉及任何真实账号；每次仅一次请求：

| 请求体账号字段 | 上游 HTTP | 上游 err_resp |
|---|---|---|
| `mobilePhone`（旧默认） | 200 | `code=14034`，`msg=手机号为空` |
| `mobilePhone + account + mobile + phone + userName + loginName + ...`（候选合并） | 200 | `code=14030`，`msg=该手机号未注册` |
| 仅 `account` | 200 | `code=14034`，`msg=手机号为空` |
| 仅 `phone` | 200 | `code=14034`，`msg=手机号为空` |
| 仅 `mobile` | 200 | `code=14030`，`msg=该手机号未注册` |

另外，用无意义 token 调用 `user/1.1/getOutSideServiceToken` 返回 `code=14101`「账号已失效，请重新登录」——这是交换接口对无效登录令牌的正常响应，说明交换 payload（`types/deviceId/token/brandCode`）没有「账号为空」问题。

**结论**：`loginV2` 的账号字段是 **`mobile`**；旧 payload 的 `mobilePhone` 导致服务端认为没有传账号。字段修正后请求通过账号字段校验，进入「账号是否注册 / 密码校验」阶段。

## 已做修改

- `lib/services/mg/mg_client.dart`：`MgClient.defaultLoginPayload` 的 `mobilePhone` 改为 `mobile`；`nonce` 仍由客户端追加。
- 测试更新：`test/mg/mg_client_login_test.dart` 断言 `mobile`；`test/mg/mg_signer_test.dart` 的默认登录体固定向量同步重算为 `IFQZFRFRXWQjyqsjvqVGCh6gCLdecocxpK4BQBYh3MY`（标准 Base64 对照 `...=`）。
- 文档同步：`docs/PROTOCOL.md`、`README.md`、`docs/VERIFICATION.md`；新增本文件与 `web-verify/` 网页验证台。
- 改名 MG Go / 新包名 `com.mggo.assistant` 后重建：`dist/app-debug.apk`（162,633,757 bytes，SHA-256 `6fbe0064e8553bc1fcfad661226ffb84b2b9cd512b0d0f551e8eee6fe84bad36`）与 `dist/app-release.apk`（55,739,174 bytes，SHA-256 `95b75d414cdec3b9041ca298af87ca200db8127a9f4a50df629f947c7ba136c7`）。版本 **1.0.1 (2)**；与旧 `com.mg07.assistant` 包不互通，需卸载旧版后安装。
- `flutter test` 236 passed；`flutter analyze` 0 error / 0 warning / 20 条弃用 info。

## 仍未验证 / 下一步

- **App 内真实账号 UI 端到端**：web-verify 已用真实账号验证全部只读接口；App 使用同一登录体与解析器，但改包名后仍需在真机/模拟器上安装新 APK 后重新登录复测一次。
- **其它 MG 车型/年款**：本次只在 1 辆 MG07 上核对真实响应；其它车型字段/接口可用性可能不同，缺失字段会安全降级为空态。
- 真实登录仍会挤掉手机 MG Live；先退出并关闭手机 App，失败后不要连续重试；网页验证台与 App 均限制单次登录尝试（网页验证台需重启 Node 进程才能再次登录）。
- 真实账号的响应中 `vehLckSts`（锁车状态）、后备箱状态等语义未确认，App 保持「接口未提供」而不猜测。
