# 高德足迹本机验证台（amap-verify）

> 仅监听 `127.0.0.1`，零 npm 依赖，Node 20+。  
> 目标：用**手机高德 APP 扫码**登录高德网页，本机验证登录态、网页历史与高德“行程报告”分享链接，为后续“足迹 → 导航类型 → 行程记录”确认接口与数据结构。

## 启动

```bash
cd mg_go
node amap-verify/server.mjs --port 8792
# 打开 http://127.0.0.1:8792
```

服务启动时会启动一个**无头 Chrome**（CDP 调试端口默认 `9333`，临时 profile 在 `/tmp/mggo-amap-chrome-<pid>`）打开 `https://www.amap.com/`，自动拉起高德官网登录弹窗，抓取其中的登录二维码并显示在本机页面。

1. 打开 <http://127.0.0.1:8792>，等待二维码出现；
2. 用**手机高德地图 APP** → 右上角「更多」→「扫一扫」，扫描页面上的二维码；
3. 在手机高德上确认登录；
4. 页面会自动变为「已登录高德」，并显示 Cookie **名称**（不显示值）与登录时间；
5. 登录后可使用：
   - **检查登录态**：用当前 Cookie 调用 `POST https://www.amap.com/service/checklogin?`；
   - **读取搜索历史**：`GET /service/getHistory?type=301`（网页版搜索历史）；
   - **读取路线历史**：`GET /service/getHistory?type=302,303,304`（网页版路线规划历史，**不等于**“足迹人生”的历史导航轨迹）；
   - **自定义 GET 探测**：只允许 `https://*.amap.com` / `https://*.gaode.com`，带当前登录 Cookie，响应会脱敏、截断展示。
6. **行程报告分享链接导入（不需要登录）**：  
   在高德 APP 足迹/导航记录里打开一条行程 → 分享 → 复制链接，粘贴到页面「行程报告分享链接导入」验证并还原。  
   服务端解析 `surl.amap.com` 短链 → `static3.amap.com/activity/2020NewDriveSafeV5/index.html?urlParameter=…`，再调用高德公开分享接口：
   - `POST https://m5.amap.com/ws/share/lbs/info`（表单 `param=<decode 后 urlParameter>&from=0`）→ 起终点/导航类型等；
   - `POST https://m5.amap.com/ws/share/lbs/route/restoration`（表单 `param=<decode 后 urlParameter>`）→ 路线还原数据（轨迹点等）。
   UI 会显示导航类型（`2=驾车`、`9=摩托车` 等）、起终点、里程/时长、轨迹点数量与首尾坐标，并展示脱敏后的原始摘要。
   注意：分享链接通常有有效期，过期会返回 `code=10001 / url expired`，请在高德 APP 里重新分享一条新行程。若粘贴的是“足迹分享图”二维码链接（`amapuri://footprint/locusDetail?navi_id=…`），页面会提示该链接只能在 APP 内打开、需改用「分享 → 复制链接/行程报告」。

## 安全与隐私

- 页面只监听 `127.0.0.1`；校验 Host、Origin、Content-Type 与 JSON 大小；
- 二维码来自本机无头 Chrome；**不保存账号密码**；无需在聊天/仓库提供密码、短信验证码或 Cookie；
- 高德 Cookie 只存在于本机 Chrome 临时 profile 与 Node 内存；**不返回给浏览器、不写日志、不写入仓库**；页面只显示 Cookie 名称与数量；
- 关闭服务（Ctrl+C / 终止后台任务）会关闭无头 Chrome 并删除临时 profile；
- 页面提供「清除会话」按钮：清除浏览器 Cookie 并重新生成二维码；
- 探测只允许 HTTPS 高德域名 GET；响应在服务端递归脱敏（token/cookie/手机号/昵称等）并限制长度；
- 分享链接只允许高德域名（手动跟随重定向，不自动跳外域）；路线点仅用于本机验证，不落盘；
- 仅用于用户本人账号与个人行程记录，不对外分发。

## 当前边界（重要）

- **高德没有公开“个人足迹/历史导航轨迹”接口，也没有 OAuth 足迹授权**；本工具先用「网页扫码登录 + 已知网页历史接口 + 分享行程还原」验证哪些数据可达。
- 高德网页版 `getHistory` 是**搜索/路线规划历史**，不是「我的 → 主页 → 足迹人生」的完整导航轨迹；要批量获取足迹，需继续确认高德 APP 使用的足迹接口（社区项目 Amap-Track 曾用 App 直连接口/API 提取，但仓库现已不可访问）。
- **2026-12-31 真实扫码验证**：登录成功（`checklogin status=1`，昵称脱敏），网页搜索历史 60 条、路线规划历史驾车/公交/步行各 20 条；候选足迹接口未在网页端暴露（`restapi.amap.com` 相关接口返回 `INVALID_USER_KEY`）。详见 `../docs/AMAP_FOOTPRINT_RESEARCH.md` §6.5。
- 目前**可立即验证的真实轨迹路径**是高德 APP 的「分享行程报告」链接（见上）；如果自动化足迹接口确认不可用，可由用户在高德 APP 分享行程 → 本工具还原 → MG Go 入库为行程（可筛选 `naviType=2` 驾车）。
- 地图显示仍需用户自行申请高德开放平台 **Web JS API Key**（只用于底图/路线渲染，不参与读取足迹）。

## 测试与自检

```bash
node --test amap-verify/test.mjs
# 9 tests: 链接解析/脱敏/分享接口还原/白名单/导航类型/Cookie 匹配
node --check amap-verify/server.mjs && node --check amap-verify/public/app.js
curl -s http://127.0.0.1:8792/api/state   # phase=waiting_scan，含二维码 data URL
```

验证台页面截图：`design/amap-verify-ui.png`。  
研究结论与来源见 [../docs/AMAP_FOOTPRINT_RESEARCH.md](../docs/AMAP_FOOTPRINT_RESEARCH.md)。
