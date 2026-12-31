# 高德足迹 / 行程轨迹接入研究（2026-12-31）

> 问题：MG Go 要读取车机高德的行程轨迹，登录高德需要提供账号，还是 API Key / token，还是 OAuth 授权？
> 结论基于公开资料与高德隐私政策，未做真实账号登录或接口探测；标注“待验证”的部分需要拿到用户本人授权后才能确认。

## 1. 结论（先看）

1. **高德开放平台 API Key 不能读取个人足迹**。Web 服务 Key 只提供地理编码、路径规划、POI、天气等公开能力；猎鹰 SDK/API 是让开发者自己上报设备轨迹，不是读取高德地图 App 的个人足迹。
2. **高德没有面向第三方的“个人足迹 OAuth 授权”**。开放平台的“支付宝授权登录”是开发者平台登录/认证，不是用户数据授权；不存在“授权 MG Go 读取我的历史足迹”的开放 scope。
3. **要拿到个人足迹，本质上需要高德账号的登录态（Cookie / token）**，或者走官方个人数据副本。车机高德与手机高德登录**同一个账号**并开启“手车互联”后，车机导航/足迹会同步到该账号下（高德官方说明）。
4. **推荐顺序**：
   - **A. 官方个人数据副本（最稳、合规）**：高德 App「我的 → 设置 → 关于高德地图」下载个人基本资料；或按高德隐私政策联系客服申请“行程信息副本 / 导航记录及历史轨迹副本”（承诺 15 日内回复）。用户拿到 ZIP/JSON/CSV/KML/GPX 后，MG Go 本地解析、筛选导航类型生成行程。
   - **B. 本机高德登录连接器（自动化、非官方）**：做一个仅本机运行的登录页/浏览器会话（优先扫码或短信登录，不收集密码），会话 Cookie/token 只放内存/临时配置，由连接器调用高德足迹相关私有接口，拉取列表与轨迹点，筛选导航类型后入库。**没有官方接口文档，存在风控、验证码、改版失效风险**；需真实账号小批量验证。
   - **C. 不推荐**：向聊天/仓库提供账号密码或长期 Cookie；使用来路不明的抓取脚本；破解车机/高德 App（root/Frida，复杂且违背 ToS）。
5. **地图渲染另需 API Key**：若要在地图上画轨迹，需用户在高德开放平台申请一个 Web JS API Key（或 Android SDK Key）；它只用于底图/路径规划，**不参与**读取个人足迹。没有 Key 时只能展示抽象折线或后续再补。

## 2. 车机高德数据从哪里来

- 高德隐私政策：用户可以在高德 App「我的 → 主页 → 足迹人生」查看导航记录及历史轨迹；**车机版登录用户按同样路径在手机版高德 App 查看**；个人基本资料可在「我的 → 设置 → 关于高德地图」自行下载，行程信息副本可联系客服获取（15 日内回复）。
- 高德官方“手车互联”说明：手机与车机登录**同一个高德账号**后，收藏、导航、搜索、**足迹**、车辆信息在双端同步展示；可通过“发送车机”把路线发到车机。
- 因此前提是：**车机高德已登录与手机高德相同的账号，并开启手车互联**。否则车机上的导航历史不会出现在手机账号的足迹里，任何云端抓取也拿不到。
- 车机本地文件（高德车机版数据库/导航日志）不在 MG Live 接口内，普通用户无法通过官方渠道导出；不建议拆车机/ADB 破解。

## 3. 三种“授权/凭据”方式对照

| 方式 | 能拿到个人足迹？ | 需要用户提供什么 | 风险 / 限制 |
|---|---|---|---|
| 高德开放平台 API Key（Web 服务/JS/Android） | ❌ 不能（只有地图/路径规划/地理编码等） | 免费申请 Key | 仅用于地图渲染/重建路线；不能读个人数据 |
| 高德 OAuth 授权 | ❌ 没有该开放能力 | — | 开放平台“支付宝授权登录”是开发者登录，不是数据授权 |
| 高德账号登录态（Cookie/token） | ⚠️ 可能（非官方接口，待验证） | 用户在本机扫码/短信登录，或提供会话（不建议发聊天） | 风控/验证码/改版；会话敏感，必须仅本机、不落库 |
| 官方个人资料 / 客服行程副本 | ✅ 官方渠道，字段以实际导出为准 | 用户自行下载或向客服申请，把 ZIP/JSON 给 MG Go | 可能只含基础资料、不含逐点轨迹；客服需等待；字段不固定 |
| 高德分享图 / 截图 | ⚠️ 仅有起终点/时间/里程 | 用户分享图 | 需 OCR + 按当前路网重建路线，历史路线不保证一致 |
| 手机端高德 App 本地数据库 | ⚠️ 理论可行（需 root/模拟器） | 设备调试权限 | 复杂、非官方、不可作为普通用户方案 |

## 4. 建议的落地流程

1. **先在手机高德确认**：「我的 → 主页 → 足迹人生」里能否看到车机导航记录（若没有，先在车机高德登录同一账号并开启手车互联）。
2. **优先尝试官方导出**：
   - 「我的 → 设置 → 关于高德地图」→ 下载个人资料，检查包内是否含 `trip/track/导航/轨迹` 等文件；
   - 若只有基本资料，联系高德客服申请“行程信息副本 / 导航记录及历史轨迹副本”。
3. 把导出包（或脱敏样例）交给 MG Go：解析时间、起终点、里程、时长、导航类型、轨迹点；筛选“导航”类型，去重（日期+时间+起终点/里程）后写入本地行程库，在「记录」页新增“行程”子页，后续可补地图展示。
4. 若官方导出不含轨迹点，再走 **B 本机登录连接器**：我会做与 MG web-verify 类似的本机页面/自动化浏览器，由用户本人扫码或短信登录；先只拉 1–2 页足迹验证字段，再批量拉取，会话只留内存、不写日志/仓库。
5. **需要用户另行提供的**：高德 Web JS API Key（仅地图显示/路线重建；免费申请，填本机设置即可）。**不需要**向聊天提供账号密码、短信验证码或长期 Cookie。

## 5. 参考来源

- 高德隐私权政策（个人资料下载 / 行程信息副本 / 足迹人生 / 车机版路径）：<https://cache.amap.com/h5/h5/publish/238/index.html?app_id=1&platform=android&v=8.52.0>
- 高德隐私权政策（旧版，含“行程信息的副本、15 日内回复”）：<https://cache.amap.com/h5/h5/publish/659/index.html>
- 高德官方“手车互联”说明（双端记录同步、足迹同步、同一账号）：<http://mp.weixin.qq.com/s?__biz=MzA4NTQ4NzM1NQ==&mid=2651748848&idx=2&sn=4e957fc327591606c46dddc9af32ef4a>
- 高德开放平台隐私权政策（SDK/开放平台能力范围）：<https://lbs.amap.com/pages/privacy/4>
- 高德猎鹰 SDK/API（自建轨迹管理，不是个人足迹）：<https://lbs.amap.com/api/ios-track/summary>
- 高德轨迹转 GPX 工具（说明官方导出/客服副本优先，不建议提供账号密码或来路不明脚本）：<https://github.com/l723347801/Footprint>
- Amap-Track（社区项目，足迹轨迹提取；仓库当前返回 404，仅作存在性与方法参考）：<https://github.com/Michael-Hu1990/Amap-Track>
- Adapter: Travel & LBS（社区方案对比：高德 cookie+手机号、App 本地 SQLite 等）：<https://design.chainlesschain.com/Adapter_Travel_LBS.html>
- 高德地图 JS API Key 申请：<https://lbs.amap.com/>

> 说明：以上为公开资料研究，不构成法律意见；高德个人数据仅应由用户本人在授权范围内用于个人行程记录，不对外分发或用于商业用途。真实可用的字段、登录方式（扫码/短信/第三方）与接口稳定性需在用户本人登录后验证。


---

## 6. 2026-12-31 实测补充（本机验证台已落地）

### 6.1 高德网页扫码登录
- 实测 `https://www.amap.com/` 打开后会自动弹出登录框：左侧为 **扫码登录**（“打开高德APP 扫码登录 / 点击右上角「更多」进行「扫一扫」”），右侧为手机号/验证码登录。
- 高德登录 SDK 的请求经过 `https://www.amap.com/ws/offplatform/pp/qrcode/get|scan|login`、`account/check-login` 等（参数 `in`/`xck` 加密，由登录 SDK + baxia 风控生成）；直接逆向该加密不现实。
- **可行做法（已实现）**：本机启动无头 Chrome 打开高德官网，从 DOM 取出登录二维码（`img.amap-qrcode-login-qrcode-img` 的 data URL）显示在本机页面；用户用高德 APP 扫码并在手机确认；同一 Chrome 登录态（Cookie）保留在临时 profile/Node 内存。登录成功后 `window.amap.userinfo` 为真、`POST /service/checklogin?` 返回非“暂无登录”，`/service/getHistory` 等接口可用。
- 因此用户只需**扫码**，无需提供账号密码、短信验证码或 Cookie 给聊天/仓库。

### 6.2 已知可达的网页接口
- `POST /service/checklogin?`：登录态检查（未登录返回 `data:"暂无登录"`）。
- `GET /service/getHistory?type=301`：网页搜索历史。
- `GET /service/getHistory?type=302,303,304`：网页路线规划历史（**不是**“足迹人生”的历史导航记录）。
- 收藏等接口：`/service/fav/*`（未验证）。
- 高德网页版没有“足迹人生”入口；个人历史导航轨迹的数据接口尚未找到公开文档，需用登录态进一步探测或走分享链接方案。

### 6.3 行程报告分享链接（已实测可达，无需登录）
高德 APP 行程/足迹中的“分享行程”短链（如 `https://surl.amap.com/...`）会 302 到：
`https://static3.amap.com/activity/2020NewDriveSafeV5/index.html?...&urlParameter=<加密参数>`
该活动页（Vue SPA）的公开 JS 显示它调用：
- `POST https://m5.amap.com/ws/share/lbs/info`，表单 `param=<decodeURIComponent(urlParameter)>&from=0`：返回分享成员、`driveInfo`、`locInfo`、`navigationInfo`、`naviType` 等；
- `POST https://m5.amap.com/ws/share/lbs/route/restoration`，表单 `param=<decodeURIComponent(urlParameter)>`：返回 `restorationInfo`（JSON 字符串，含路线 `paths/polyline` 等）与 `naviType`；
- 行前路线分享还可能是 `GET /ws/user/route/share/info` / `route/share/restoration`（未验证）。
- 实测旧样例 `https://surl.amap.com/2OANTKQ61ncrE`：`info` 返回 `code=10001 url expired`；`route/restoration` 仍返回 `naviType=9` 与 `restorationInfo`（空路线结果）。说明接口可达，但**链接有时效**，需在高德 APP 重新分享。
- `naviType`：`2=驾车`、`9=摩托车`（MotoNav PR 与分享页逻辑）；`1/4=骑行/步行`、`3=公交`。
- 结论：**分享行程链接是当前最稳的“真实轨迹”获取方式**；自动化批量获取“足迹人生”列表仍需继续确认私有接口。

### 6.4 已落地工具
`amap-verify/`（端口 8792）：无头 Chrome 扫码登录 + 登录态检查 + 网页搜索/路线历史 + 自定义高德 GET 探测 + 行程报告分享链接验证/还原；详见 `amap-verify/README.md`。测试：`node --test amap-verify/test.mjs`（9 passed）。


### 6.5 真实扫码登录验证结果（2026-12-31 08:13，用户本人扫码）
- 用户在高德验证台（`http://127.0.0.1:8792`）用高德 APP 扫码并确认；服务端在无头 Chrome 登录后检测到 `window.amap.userinfo`，状态变为 `logged_in`；账号昵称脱敏为 `账***`；高德相关 Cookie 13 个（名称含 `passport_login`、`sgcookie`、`x-csrf-token`、`tfstk` 等，值不落盘、不返回浏览器）。
- `POST /api/amap/checklogin` → `{"status":1,"info":{"uid":…,"nickname":"账***","username":"a***","email":"…"}}`；证明扫码登录会话有效。
- `GET /service/getHistory?type=301` → **60 条搜索历史**（POI 名称、地址、坐标、时间）。
- `GET /service/getHistory?type=302,303,304` → **驾车 20 条 / 公交 20 条 / 步行 20 条**路线规划历史，每条含 `ts`、`routeName`、`from_poi_json`、`to_poi_json`（mX/mY 坐标）等；这是路线规划历史，**不是**“足迹人生”的历史导航记录。
- 对候选个人足迹接口（`restapi.amap.com/ws/mapapi/navi/queryNaviHistory`、`/favorite/queryFavorite`、`/searchhistory/searchHistory/list`、`/v3/user/track`）实测均返回 `INVALID_USER_KEY`（这些更像开放平台 Key 接口，不是网页 Cookie 接口）；`m5.amap.com/ws/mapapi/navi/queryNaviHistory` 返回 404。**未找到公开的“足迹人生/历史导航轨迹”接口**。
- 结论：高德网页扫码登录可验证、可读网页历史；但批量“足迹人生”在网页端未暴露；真实导航轨迹目前可靠来源仍是高德 APP 的 **“分享行程/行程报告”**。请用户提供一条新分享链接以验证 `share` 全链路（旧样例已过期）。
- 脱敏截图：`design/amap-verify-logged-in.png`。


### 6.6 用户提供的“足迹分享图”验证（2026-12-31）
- 用户发来一张高德「账单遇到三峡大坝」足迹分享图（2020-12-19 16:11，17.4 km，00:33:29，平均 31 km/h、最快 69 km/h，起点 广东深圳市盐田区 S30 惠深沿海高速，终点 东部华侨城天麓，超速 1 次得 97 分，右下角“长按扫码，查看我的足迹”）。
- 用 macOS Vision 从截图中成功解码二维码：`https://surl.amap.com/…（已脱敏）`。
- 解析该短链：302 → `https://static8.autonavi.com/activity/2020CommonLanding/index.html?schema=amapuri%3A%2F%2Ffootprint%2FlocusDetail%3Fnavi_id%3D…%26travel_type%3D1%26customer_uid%3D…&gd_from=footprint`。
- 结论：这是 **“足迹分享图”二维码**，schema 为 `amapuri://footprint/locusDetail?navi_id=…`，落地页只负责唤醒高德 APP 打开足迹详情，**不在网页返回轨迹 JSON**；截图本身只能提供时间、里程、时长、均速/最快、起终点文字等元数据，无法得到逐点轨迹。
- 验证台已加入该类型识别：`detectShareKind` 返回 `footprint-image`，并提示改用高德 APP 的「分享 → 复制链接 / 行程报告」；行程报告（`urlParameter`）才是本工具可还原路线的链接类型。
- 下一步需用户在高德 APP 该行程页选择“复制链接/行程报告”而不是“保存图片/分享图”；若该版本只提供图片分享，则批量路径只能继续寻找 App 私有足迹接口或走截图 OCR + 路线重建（非精确）。


### 6.7 高德 APP 分享入口实测（用户反馈）
- 用户确认其高德 APP 版本在足迹详情页**没有**“复制链接 / 行程报告 / 分享链接”入口，只能生成“足迹分享图”（二维码为 `amapuri://footprint/locusDetail?navi_id=…` 深链）。因此“分享行程报告链接”路径对该用户不可用。
- 当前可选替代：
  1. **官方个人数据副本**：高德 APP「我的 → 设置 → 关于高德地图」下载个人资料；或联系高德客服申请“行程信息副本 / 导航记录及历史轨迹副本”（官方承诺 15 日内回复）。拿到 ZIP/JSON/CSV/KML/GPX 后本地解析、筛选导航类型。
  2. **网页路线规划历史**：扫码登录后可读 `getHistory?type=302,303,304`（样本：驾车 20 / 公交 20 / 步行 20，含 ts、routeName、from/to `mX/mY`）；这是规划历史而非真实导航轨迹，可用高德 Web 服务 API 重建路线（需用户申请免费 Web 服务 Key），但需明确标注“规划重建”。
  3. **截图 OCR**：可提取时间、里程、时长、均速/最快、起终点文字等元数据；无法还原逐点轨迹。
  4. 高德 App 私有“足迹人生”接口仍未找到（网页端无；候选 `restapi` 路径返回 INVALID_USER_KEY；`m5` 猜测路径 404）；继续逆向需要 App 登录态/抓包，复杂且不稳，暂不推荐作为主路径。
- 结论：在用户该版本高德 APP 上，获取**真实逐点轨迹**的合规可行路径目前是官方数据副本/客服导出；MG Go 的“行程记录”可先支持导入官方导出文件，或临时使用路线规划历史并清楚标注。
