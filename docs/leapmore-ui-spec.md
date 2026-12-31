# LeapMore UI 设计研究与 MG Go 参考复刻规格

> 文档性质：只读 UI 设计研究 + 实施规格，不改 MG Go 业务代码。
> 研究基线：**LeapMore 0.2.5 (Build 43)**，`/tmp/leapmore`（git `326d01e`，GPL-3.0-only，未修改）。
> 对照基线：**MG Go v1.0.1+2**（`mg_go/`，Flutter 3.50.x / Material 3 / 深色优先 / 5 Tab）。
> 证据标记：**〔源码〕** = 直接读自 `/tmp/leapmore/app/src`；**〔截图〕** = 读取 `docs/screenshots/*.png` 实看所得；**〔推断/建议〕** = 研究判断。
> 截图均为 Android 布局、演示账号，分辨率 1170×2532（约 390×844 pt @3x）；`overview.png` 是 5 张竖屏的拼图（车况 / 行程卡片 / 行程详情 / 充电 / 统计）。
> 文中 `/tmp/leapmore/...` 是参考项目只读路径；`lib/...` 相对 `mg_go/`。

---

## 0. 执行摘要（先看这 10 条）

| # | 结论 | 证据 |
|---|---|---|
| 1 | LeapMore 的“高级感”不是单个组件，而是 **浅色雾蓝渐变底 + 无描边白卡 + 极轻双层阴影/1px 内高光 + 黑色大数字 + 唯一蓝色强调 + 悬浮毛玻璃胶囊导航** 的组合。 | 〔源码〕`theme.css:7-44`、`surfaces.css:23-60`、`home.css:26-40`；〔截图〕`vehicle.png`、`statistics.png` |
| 2 | 它是 **浅色优先**（默认 `theme=system`，强调色默认蓝 `#286BB5`；深色是完整第二套，不是附属）。MG Go 目前默认深色，是第一大气质差异。 | 〔源码〕`features/context.tsx:164-165`、`theme.css:7-81`；〔源码〕`mg_go/lib/models/app_settings.dart:7` |
| 3 | 信息架构为 **4 Tab：车辆 / 记录 / 统计 / 我的**；记录内含 **行程｜充电**；一级页面共 5 个横滑位置（车辆→行程→充电→统计→我的）；二级页无底栏。 | 〔源码〕`ui/pageNavigation.tsx:5-8`、`App.tsx:332-377`、`README.md:64-66` |
| 4 | 核心页面可“一眼 LeapMore”：**统计 ≈ 90%**、**我的/设置 ≈ 95%**、**记录 ≈ 75%（视觉壳可 90%，内容语义不同）**、**车辆首页无车图 ≈ 60-70%，有一张自有 2D 车图后 85-90%**。 | 〔推断〕对照 `mg_go/design/screenshots/*` 与 LeapMore 截图 |
| 5 | **不能也不应 1:1 的部分**：远程控车/空调/充电/蓝牙钥匙/哨兵、行程轨迹/GPS、逐条充电/电费/电价、3D 车模/车衣、车辆位置地图、桌面小组件与快捷指令——MG Go 只读且 MG Live 只有月/日聚合数据。 | 〔源码〕`mg_go/README.md`「先看边界」；〔源码〕`App.tsx` 路由清单 |
| 6 | 最大的障碍不是 Flutter 能不能画，而是 **IA/数据能力错配 + 资产（车图/图标/品牌）+ GPL 与版权**。LeapMore 代码为 GPL-3.0-only，不能搬代码/CSS/SVG/图片；只能“读设计 → 用 Flutter 独立重写”。 | 〔源码〕`LICENSE`、`package.json`、`ui/Icon.tsx` |
| 7 | 关键交互在 Flutter 大多可等价：毛玻璃（`BackdropFilter` + `ClipRRect`）、胶囊滑动指示器、底部弹层、左滑操作、`PageView` 横滑、`Cupertino` 式转场、自绘图表都能做；**真正难/做不像的是**：iOS 原生 UIKit 玻璃 tab bar、SVG 位移折射“液态玻璃”、共享元素快照转场、3D、地图、原生小组件。 | 〔源码〕`SlidingSelector.tsx`、`WebGlassRefraction.tsx`、`useIosGlassNavigation.ts`、`useSwipeBack.ts`；〔推断〕Flutter 能力边界 |
| 8 | 建议走 **“LeapMore 视觉语言 + MG Go 只读内容”** 路线：4 Tab 信息架构重排（车辆=总览+车况；记录=同步/原始记录；统计=能耗五子页；我的=设置），不做无数据页面。 | 〔建议〕见 §4.4 / §5 |
| 9 | 粗略工作量（1 名 Flutter 工程师，不含车图/图标设计制作）：**24–34 人日（约 5–7 周）**；另有图标自制 2–4 人日、2D 车图 2–4 人日、浅色品牌标 0.5–1 人日（可并行）。最小“一眼 LeapMore”版本 ≈ **10–14 人日**。 | 〔建议〕见 §6 |
| 10 | 最大风险排序：**品牌/版权资产误用（GPL、L+、零跑车图）> 4→5 Tab 改造伤及现有测试与用户习惯 > 车图资产缺失导致首页不成立 > 毛玻璃在低端机性能 > 浅色对比度/深色回归**。 | 〔建议〕见 §7 |

**一句话结论**：可以“高度复刻 LeapMore 的视觉与交互语言”，但必须接受三件事——① 用 Flutter 从零重写、不复制代码和资产；② 4 Tab IA 与部分功能页按 MG Go 数据能力裁剪；③ 首页与车相关页面必须有自有的 MG 车型 2D 视觉资产，否则只能做到“形似 70%”。

---

## 1. 结论摘要：LeapMore 的设计密码与可量化 Tokens

### 1.1 核心气质（九条设计密码）

1. **自然光背景，而不是纯白**：全屏铺 `--tab-wash` —— 底色 `#f1f5fa → #f5f6f8 → #eff4f6` 的斜向渐变 + 三处 `radial-gradient` 冷雾蓝/青晕；底部落点 `--tab-floor #eff3f8`。〔源码〕`surfaces.css:23-34`；〔截图〕`vehicle.png` 上方天空、`statistics.png` 底色。
2. **白卡靠光影浮起，不靠边框**：卡片无 border；`--shadow-card: 0 1px 3px #253d5710, 0 7px 18px -3px #253d5726, inset 0 1px 0 #ffffffb3`（两层外阴影 + 1px 顶部内高光）。〔源码〕`theme.css:29-33`。
3. **玻璃是第二层材质**：首页方形瓦片、统计/记录卡片、地图上的信息面板使用半透明白渐变 + `backdrop-filter` + 1px 内描边；首页瓦片直接叠在天空+车图之上。〔源码〕`surfaces.css:44-60`。
4. **黑色大数字是主角**：所有关键读数用近黑 `#192632`、`font-variant-numeric: tabular-nums`，大字号 26–36px、字重 550–650、负字距；单位缩小变灰；彩色只用于少量语义（绿=充电/来源、橙=温度/提示、紫=充电站）。〔源码〕`home.css:77-109`、`stats.css:43-73`、`theme.css:775`；〔截图〕`vehicle.png` 的 `195 km`、`statistics.png` 的 `1,364.0 km`。
5. **单一蓝色主强调**：页面强调 `--accent #286bb5`；底部导航选中 `--nav-active #096bd7`；其余颜色只承担语义，不做装饰性多色。→ 视觉冷静、耐看、有“工具感”。〔源码〕`theme.css:16-28`、`surfaces.css:7`。
6. **首页是一张“天气海报”**：全幅天空渐变（`#d8e6f4 → #ccd8e8 → #e1e6ec → tab-floor`）+ 大车图 + 悬浮 58px 圆形操作 + 两张 23px 圆角方形毛玻璃瓦片 + 四个轻入口。车辆是唯一视觉主角。〔源码〕`home.css:26-40,178-210,276-297`；〔截图〕`vehicle.png`。
7. **底部导航是悬浮的**：左右 18px、底部 `max(16px, safe-area)`、最小高 64px、`999px` 胶囊、白玻璃模糊 + 选中镜片滑动；内容从它下面透出，而不是一条贴底实心横条。〔源码〕`app.css:63-65,115-139`、`surfaces.css:85-100`；〔截图〕所有主页面。
8. **克制而有手感的动效**：按压 `scale(.98)/opacity .74`、卡片刻意不用 ripple；弹层 300ms、页面 220–280ms、指示器 255–270ms；提供 `prefers-reduced-motion/transparency/contrast` 回退；没有花哨的装饰动画。〔源码〕`iosMotion.ts:5-25`、`surfaces.css:245-295`、`app.css:105-139`。
9. **列表页与卡片页有意分工**：“我的/设置”走 iOS Settings 风格——**无卡片**、分组小标题（13px 灰）+ 51px 行 + 从文字起始缩进的细分隔线；统计/记录/首页才用卡片。这种“留白 + 层级”是 LeapMore 不显得“卡片堆砌”的关键。〔源码〕`settings.css:1-30`、`theme.css:331-343`；〔截图〕`data-sources.png` 与 `statistics.png` 对比。

### 1.2 可量化 Tokens

#### A. 颜色 — 浅色（默认基准）

| Token | 值 | 用途 | 证据 |
|---|---|---|---|
| `--bg` / `--card` | `#ffffff` | 页面/卡片底 | `theme.css:8,10` |
| `--tab-floor` | `#eff3f8` | 底部雾蓝落点（导航渐变、底部遮罩） | `surfaces.css:29` |
| `--tab-wash` | 3×radial + `linear-gradient(155deg,#f1f5fa,#f5f6f8 46%,#eff4f6)` | 页面整体雾蓝底 | `surfaces.css:24-28` |
| `--bg-soft` / `--card-2` | `#edf2f6` / `#f3f6f9` | 输入底、胶囊底、弱卡片 | `theme.css:9,11` |
| `--text` | `#192632` | 主文字、大数字 | `theme.css:12` |
| `--text2` | `#5e6e7f`（统计页局部 `#526377`，记录页 `#495968`） | 次文字、单位、说明 | `theme.css:13`、`stats.css:11`、`surfaces.css:68` |
| `--line` / `--line-strong` | `#e8edf1` / `rgba(20,35,50,.14)` | 分割线/描边/开关轨 | `theme.css:14-15` |
| `--accent` | `#286bb5` | 主强调、链接、选中 | `theme.css:16-18` |
| `--nav-active` | `#096bd7` | 底栏选中（比 accent 更亮更蓝） | `surfaces.css:7` |
| `--icon-outline` | `#344353` | 线性图标默认色 | `app.css:6` |
| 成功 / 警告 / 错误 / 待定 | `#228360` / `#ffa600` / `#db4437` / `#d99117` | 语义状态 | `theme.css:19-22` |
| 成功/警告/危险 surface + ink | `#e2f5ec/#156447`、`#fff0d4/#7a4a05`、`#ffebe8/#ab3029` | 胶囊、提示条 | `theme.css:23-28` |
| 天空 Hero | `#d8e6f4 → #ccd8e8 38% → #e1e6ec 65% → tab-floor 85%` | 车辆页顶部 | `home.css:32` |
| 浅色天空备选 skys | `#c8d9e9 / #d8e4ee / #e8e6e7 / #eef0f2` | 原型/资源 | `theme.css:37-40` |
| 统计系列色 | 绿 `#257e6d`、蓝 `#3c6f9f`、橙 `#b95938`、紫 `#705ab3`；堆叠 `#c3b7dd/#dfd7f0/#efebf7` | 统计卡片、图表、图标底 | `stats.css:14-16` |
| 记录来源绿 | `#087456`（文字）/`#22aa821a`（底） | 手机/快充胶囊 | `records.css:159-165` |
| 删除红 / 导出灰 | `#d93635` / `#526575` | 左滑操作 | `records.css:120-124` |
| 导航玻璃（默认） | `linear-gradient(134deg,#ffffff7a,#ffffff52 75%,#ffffff61)`；rim `#ffffff80` | 底栏/卡片玻璃 | `surfaces.css:30-31` |
| 导航玻璃（完整版） | `linear-gradient(165deg,#ffffffad,#e5edf35e)` | `.nav-glass` | `app.css:117-121` |
| 首页圆按钮/瓦片 | 圆钮 `#fbfdffed`；瓦片玻璃 `#ffffff7a→#ffffff52`；浮钮 `#fffffff0` + rim `#ffffffeb` | 快捷操作/可点胶囊 | `home.css:4-9,180-184,246-247` |

#### B. 颜色 — 深色（第二套，完整对照）

| Token | 值 | 证据 |
|---|---|---|
| 夜底 `--night-floor` / `--bg` | `#13191f` | `theme.css:6,46` |
| `--bg-soft` / `--card` / `--card-2` | `#1a222b` / `#202831` / `#2c3743` | `theme.css:47-49` |
| `--text` / `--text2` | `#edf3f8` / `#aebdca` | `theme.css:50-51` |
| `--line` / `--line-strong` | `#35414d` / `rgba(255,255,255,.16)` | `theme.css:52-53` |
| `--accent` / `--nav-active` | `#8ac0fa` / `#8ac0fa` | `theme.css:54`、`surfaces.css:18` |
| `--icon-outline` | `#d4dfe9` | `app.css:8` |
| 深色 tab-wash | 两处 radial `#1d2937`、`#182a30` + `--night-floor` | `surfaces.css:35-37` |
| 深色玻璃 | `#2d3946d6 → #212b36bf → #27313ad6`，blur 20 | `surfaces.css:39-41` |
| 深色导航玻璃 | `#354653bf → #11192388` | `app.css:124-126` |
| 深色 Hero | `#0d1728 → #132238 46% → #0d1728/var(--night-floor) 66%` | `home.css:37-39` |
| 深色统计色 | 绿 `#78cdb8`、蓝 `#86b5df`、橙 `#ec9b7d`、紫 `#bdabf6` | `stats.css:17-18` |

> 深色并非“把白色反过来”：车图有夜间滤镜、Hero 是深蓝夜空、玻璃是冷蓝灰、彩色系统一提亮；但实现成本可控（token 驱动）。

#### C. 字体与字号（全部系统字体，无内置字体文件）

- 字体栈：`-apple-system, BlinkMacSystemFont, "PingFang SC", "HarmonyOS Sans SC", "Microsoft YaHei", system-ui, sans-serif`；数字专用 `"Helvetica Neue", Arial, sans-serif` + `font-variant-numeric: tabular-nums`。〔源码〕`theme.css:85-93`、`surfaces.css:6`；未发现 `@font-face`/woff/ttf 资源。
- 根字号：app 屏幕 14px（原型阶段 13px），行高约 1.4。〔源码〕`surfaces.css:22-23`、`theme.css:90-91`。

| 层级 | 字号 / 行高 / 字重 / 字距 | 样本 | 证据 |
|---|---|---|---|
| 一级页大标题（我的/统计） | 31 / 44 / 650 / -1px | “统计”“我的” | `stats.css:4` |
| 登录页大标题 | clamp(26,7.4vw,32) / 1.3 / 640 / -0.6 | 登录文案 | `account.css:20` |
| 二级标题（设置页） | 18 / 1.3 / 650 | “记录与数据源” | `theme.css:179`、`account.css` |
| 首页车名 | 21 / 30 / 600 / -0.6 | “我的 C10” | `home.css:45` |
| 首页续航大数 | 32 / 38 / 560 / -0.9（单位 21/520） | `195 km` | `home.css:81-82` |
| 核心指标大数（统计） | clamp(25,8vw,32) / 1.1 / 550 / -0.05em | `1,364.0` | `stats.css:66-68` |
| 紧凑指标大数 | clamp(20,6.4vw,26) / 1.1 / 550 / -0.04em | `98.3` | `stats.css:43-46` |
| 首页温度大数 | 36 / 42 / 500 / -1.5（单位 18） | `24°C` | `home.css:203-204` |
| 费用/大金额 | 34 / 1.1 / 650 / -0.8 | `52.20 元` | `theme.css:775` |
| 记录/行程数字 | 17 / 1.2 / 650（详情 3×2 网格）；16 | 行程数据 | `theme.css:803-809` |
| 区块/卡片标题 | 15–16 / 1.25 / 650（列表区块 14 / 570） | “本月行驶”“行程数据” | `theme.css:332,545`、`stats.css:37-39` |
| 列表行标题 | 16 / 500（设置/我的）；13.5–14（卡片内） | “车辆管理” | `settings.css:16-18`、`theme.css:339` |
| 正文/说明 | 13–14；12–13 次要；10–11 tiny | 说明、单位、时间 | `theme.css:340,383` |
| 胶囊/标签 | 11–12 / 550–600 | “手机”“示例数据” | `theme.css:300-303`、`records.css:157-160` |
| 底部导航标签 | 11 / 14 / 500–600 | 车辆/记录/统计/我的 | `surfaces.css:210-213` |
| 按钮 | 15–16 / 600 | 主按钮 | `theme.css:357-360`、`surfaces.css:307-312` |

> 规律：**越重要的数字越黑、越大、越紧；标签是灰色小字；不用全大写、不用衬线、不用描边字。**

#### D. 圆角、间距、触控

| 项 | 值 | 证据 |
|---|---|---|
| 基础卡片圆角 `--r` | 18px（`--r-sm` 14、`--r-xs` 10） | `theme.css:34-36` |
| 首页方形瓦片 | **23px**（`--tile-radius`） | `home.css:195` |
| 统计指标卡 / 周期卡 | 16px | `stats.css:24` |
| 底部弹层 | 24–26px 顶部圆角（app 版 26） | `theme.css:428`、`surfaces.css:252` |
| 入口胶囊/小卡 | 12–16px | `theme.css:211-212,491`、`home.css:282` |
| 圆形按钮 | 50%（首页 58px、顶栏 40–44px、弹层 icon 44px） | `home.css:181`、`surfaces.css:241-243` |
| 页面左右留白 | `clamp(16px, 5.65vw, 22px)`；首页 18px；统计页 15px | `surfaces.css:5`、`home.css:3`、`stats.css:11` |
| 顶部起点 | `max(32px, safe-top+10px)`；Android `max(24px, safe-top+8px)` | `surfaces.css:4,15` |
| 内容间距 | 区块间 12px；首页双列 12px；统计网格 12×10px；记录卡片 11px | `app.css:52`、`stats.css:19`、`records.css:117` |
| 卡片内边距 | 14–16px（首页/统计）；列表页 0（靠行高） | `theme.css:202`、`stats.css:32`、`settings.css:3-10` |
| 最小触控 | iOS 44；Android 48（`--tap-size`） | `surfaces.css:8,13` |
| 底部导航参数 | 左右 18px、底部 16px / Android 12px+safe、高 64px、标签高 52px | `surfaces.css:85`、`app.css:63-64`、`surfaces.css:210` |

#### E. 阴影、毛玻璃、描边

| 名称 | 值 | 证据 |
|---|---|---|
| `--shadow-card` | `0 1px 3px #253d5710, 0 7px 18px -3px #253d5726, inset 0 1px 0 #ffffffb3` | `theme.css:30` |
| `--shadow-small` | `0 1px 3px #253d570d, 0 3px 10px -2px #253d571a` | `theme.css:31` |
| `--shadow-float` | `0 10px 28px rgba(25,45,65,.14)` | `theme.css:32` |
| `--shadow-dialog` | `0 16px 48px rgba(15,30,45,.22)` | `theme.css:33` |
| 玻璃卡 `--tab-glass` + `--tab-shadow` | 白渐变 + `inset 0 0 0 1px #ffffff80, inset 0 1px 0 #ffffff66, 0 2px 7px #273c5b0a`；`backdrop-filter: blur(16px) saturate(120%)` | `surfaces.css:30-32,57-60` |
| 导航玻璃 `.nav-glass` | `backdrop-filter: blur(18px) saturate(165%)`；阴影 `inset 0 1px 1px #fffe, inset 0 -1px 1px #61809a40, 0 6px 22px #152b4830` | `app.css:116-127` |
| 轻量底栏（非 Android / Android 轻量模式） | Android 轻量模式：`linear-gradient(155deg,#fff,#f6f9fc)` + `rgb(54 83 122 / 9%)` 镜片、无 blur、静态阴影；其它平台：`rgb(250 251 253 / 88%)` + 镜片 `rgb(46 62 83 / 8.5%)` + `blur(24px) saturate(180%)` | `surfaces.css:86-103` |
| 首页圆钮 | `0 1px 3px #1f374c12, 0 3px 10px #223a520f` | `home.css:8` |
| 弹层遮罩 | `rgba(10,20,28,.30)`（app dialog）/ `.42`（原型） | `app.css:143`、`theme.css:427` |
| 顶栏玻璃圆钮 | `rgba(255,255,255,.55)` + `blur(10px)` + `0 4px 14px rgba(30,50,70,.08)` | `theme.css:188` |
| 图标玻璃按钮（偏低） | `blur(4px)` | `theme.css:572` |

#### F. 图标与动效

- **图标风格**：24×24 viewBox、`fill:none`、`stroke:currentColor`、`strokeWidth=1.65`、round cap/join；共 **114** 个自绘 SVG 路径；底栏 4 个为实心图标（`carFill/routeFill/statsFill/userFill`）；列表图标 19–22px、底栏 23px、容器内 13–18px。〔源码〕`ui/Icon.tsx:146` 与文件图标表；〔截图〕`vehicle.png` / `statistics.png`。
- **动效 tokens**（iOS 特化值；非 iOS 用 `--ease-out cubic-bezier(.23,1,.32,1)`、`--ease-drawer cubic-bezier(.32,.72,0,1)`）〔源码〕`iosMotion.ts:6-25`、`app.css:4-5`：

| 场景 | 时长 / 曲线 |
|---|---|
| 页面 push/pop | 280ms / `cubic-bezier(.25,0,.45,1)`；Android 240/220ms 位移+淡入 |
| Tab 切换内容 | 210ms / `cubic-bezier(.25,0,.45,1)`（Android 170ms） |
| Sheet | 300ms / `cubic-bezier(.28,.68,.22,1)`；背景淡入 220ms |
| 按压反馈 | 150ms；`scale(.98)` + opacity `.74` |
| 弹层关闭/释放 | 210ms / `.22,.65,.32,1` |
| Popover | 220ms 弹性 `cubic-bezier(.34,1.25,.64,1)` |
| 开关/排序 | 280ms / 320ms 弹性 |
| 图表出现 | 360ms；读数滚动 380ms ease-in-out |
| 导航指示器 | 270ms（玻璃 255ms，`cubic-bezier(.22,.87,.25,1.045)`）；拖动时无过渡、镜片放大 1.1 |
| 按压 | 卡片/入口 `scale(.96)`、按钮 `.98`；不使用 Material ripple |

#### G. 截图观察补充（非源码值，帮助审美校准）

- 首页车图占屏宽约 80–85%，位于天空渐变中央偏下，底部与白底自然融合；四个快捷操作圆钮横跨全宽、等距；两张方形瓦片约 1:1，间隙 12；入口行只有图标 + 文字、无卡片底。〔截图〕`vehicle.png`。
- 底栏为**白玻璃浮岛**：左右留白约 18pt，底部约 16pt，四等分；选中项是浅灰蓝药丸底 + 蓝色图标/文字，无下划线；非选中是深灰图标 + 文字。〔截图〕`vehicle.png`、`statistics.png`。
- 统计页首屏信息密度高：宽卡（本月行驶 + 本月逐日柱）→ 3 小卡 → 大趋势卡 → 3 小卡 → 下一张卡露出顶部；卡片间 10–12pt。〔截图〕`statistics.png`。
- 记录页顶栏的“行程｜充电”是**纯文字 + 竖分隔线**，不是药丸 tab；右侧图标按钮无背景。〔截图〕`trips.png`、`charges.png`。
- 行程卡片是一半文字一半地图（卡片视图），地图占约 45% 宽；列表视图是左文右缩略图；列表可折叠成按天分组。〔截图〕`trip-cards.png`。
- 车辆控制页大量“白卡 + 浅灰圆角块”的嵌套：外层 18px 白卡，内层 3 个 `--card-2` 动作块；一键备车的预设条是浅蓝底 + 蓝色文字/图标。〔截图〕`controls.png`。
- 空调页是“全幅座舱插画 + 玻璃小卡 + 底部控制板”的三段式；目标温度滑杆为蓝→橙渐变轨道。〔截图〕`climate.png`。

### 1.3 命名澄清：hionic 不是“液态玻璃”

`app/package.json` 的 devDependency `hionic@2.1.16` 是 **HarmonyOS Capacitor 平台工程生成工具**（`scripts/native.mjs:201-207` 调用 `hionic/bin/hcap`），与视觉无关。LeapMore 的“液态玻璃”实际由三套自研实现组成：
1. **Android / Web**：CSS `backdrop-filter` + SVG `feDisplacementMap` 位移滤镜（`ui/WebGlassRefraction.tsx`、`ui/surfaces.css` 的 `data-edge-refraction` 样式）；
2. **iOS**：原生 `UITabBarController` 玻璃栏，由 Swift 插件 `LeapGlassNavigationPlugin.swift` 提供，Web 只传图标 mask 和选中态（`ui/useIosGlassNavigation.ts`）；
3. **降级**：`prefers-reduced-transparency/contrast` 时退化为纯白卡片 + 无 blur（`surfaces.css:74-80`）。

---

## 2. 信息架构与逐页布局拆解

### 2.1 导航模型

- 底部 4 Tab：**车辆 `/home` / 记录 `/records` / 统计 `/energy` / 我的 `/mine`**（`ui/pageNavigation.tsx:5-8`）。
- “记录”内含 **行程｜充电** 两个文字 Tab（`App.tsx:341-350`、`features/records/pages.tsx:341-350`）。
- 一级页面横滑顺序：**车辆 → 行程 → 充电 → 统计 → 我的**，到两端停止；记录入口在行程/充电之间共享；在统计页编辑卡片、地图/图表/滑块等手势区横滑被屏蔽（`README.md:64-65`、`useTabSwipe.ts:5-8`）。
- 一级页显示底栏，二级页隐藏底栏（`App.tsx:228,392-395`、`app.css:30-32`）；二级页返回后可恢复滚动位置/折叠状态/底栏显隐（`pageNavigation.tsx:35-52`）。
- iOS 使用系统原生 tab bar（`App.tsx:392-393`）；Android/Web 使用自绘胶囊底栏，Android 可在「我的→应用外观→底部导航」切“轻量/液态玻璃”（`features/settings/pages.tsx:99-102`、`App.tsx:195-198`）。

### 2.2 路由 / 页面树（源码事实，`App.tsx:332-377`）

| 分组 | 路由 | 页面/组件 | 说明 |
|---|---|---|---|
| 认证 | `/welcome` `/login` `/login/code` `/subaccount` `/backend` `/ha` | `Login` `Subaccount` `BackendConnect` `HAConnect` | 手机号 + 短信码；个人后端（HA/Docker/魔搭）配对；演示/离线缓存入口 |
| 选车 | `/vehicles` `/vehicle-access` `/states` `/states/identity` | `VehicleList` `VehicleAccess` `States` `StateIdentitySettings` | 选车/车辆授权/诊断 |
| 主 Tab | `/home` `/records` `/trips/:id` `/charges/:id` `/energy` `/mine` | `VehicleSurfaces`(home) `RecordsPage` `TripDetail` `ChargeDetail` `EnergyPage` `Mine` | 4 Tab + 记录详情 |
| 车辆 | `/control` `/control/remote` `/climate` `/charging` `/location` `/appearance` `/driving-lock` | `VehicleControl` `CabinRemotePage` `ClimatePage` `ChargingPage` `Location` `VehicleSurfaces`(appearance) `DrivingLock` | 控车/座舱遥控/空调/充电/位置/外观/行驶限制 |
| 记录/数据 | `/records-source` `/data-management` `/energy?section=cost` | `RecordsSource` `DataManagement` `ExpenseCard` | 数据源/同步范围/电价/费用 |
| 我的 | `/mine/appearance` `/mine/experiments` `/mine/profile` `/mine/privacy` `/mine/cache` `/mine/about` `/mine/reward` `/amap` | `AppAppearance` `Experiments` `AccountProfile` `PrivacyPage` `CachePage` `AboutPage` `RewardPage` `AmapSettings` | 外观/实验/资料/隐私/缓存/关于/赞赏/高德 Key |
| 车辆管理 | `/vehicle-manage` `/vehicle-manage/energy` `/vehicle-manage/nickname` `/operation-pin` `/background-guide` | `VehicleList(manage)` `VehicleEnergy` `VehicleName` `OperationPin` `BackgroundGuide` | 昵称/电池容量/操作密码/后台保活 |
| 小组件/快捷方式 | `/widgets/*` `/quick-controls` `/quick-action` `/widget-action` | `WidgetPreview` `QuickControlSettings` `QuickAction` `WidgetAction` | 桌面卡片、控制中心、磁贴、快捷指令 |

### 2.3 一级页面逐页拆解

#### 2.3.1 车辆（`/home`）— “天气海报 + 玻璃瓦片”

**结构（自上而下）**：
1. **全幅 Hero**（`features/vehicle/Home.tsx`、`home.css:26-190`）：
   - 天空渐变铺到状态栏下（`home.css:32`）；夜间/换场景时切换深色天空；
   - 顶行：`我的 C10 ⌄`（21/600，点开选车 sheet）+ 右侧刷新圆钮；副行：绿点 `已驻车 · 20:35 更新`（12/500，绿 `#086844`）；
   - 大读数 `195 km`（32/38，560）+ 下方 `电池 42% ｜ 未插枪`（12px，电池图标自绘）+ 右侧 `车门已锁`（带锁图标，未锁变红）；
   - 中部车型舞台：2D 车图或 3D 车模（可旋转/缩放，双击复位；2D 缩放 70–120%）；
   - 底部悬浮 4 个快捷操作：**解锁 / 后备箱 / 车窗 / 遮阳帘**（58px 白圆钮 + 13px 标签；开启态蓝底白图标）。
2. **两张方形瓦片**（`home.css:190-267`）：`grid2`，1:1，23px 圆角，玻璃渐变 + 模糊：
   - 左：**车内空调**（`24°C` 36/500、`车内空调 ›` 16/600、`目标 18°C` 13 灰、右上角风扇圆钮、底部两枚浮钮 `预设 / 座椅`、背景有淡蓝风纹）；
   - 右：**位置卡**（`世纪公园 ›` 15/600、`2 分钟前`、地图插画/真实底图 + 蓝底白车定位 pin 54px、底部浮钮 `照片 / 寻车`）。
3. **入口行**（`home.css:276-303`）：`充电 / 胎压 / 控制 / 外观` 四个图标+文字入口（`home-entries`，高 54–66px，16px 圆角玻璃条，无图标底），是进入二级页的快捷入口。
4. **说明**：`模拟数据 · 非官方客户端` 10–11px 居中灰字（`home.css:222,303`）。
5. **底部浮动胶囊导航**（18px 边距）。
6. **隐藏/长尾**：车型切换 sheet、胎压弹层、`车辆位置` 详情、`应用外观`、`车辆控制`、`空调`、`充电`、`行驶中的控车限制` 等二级页。

**视觉关键**：Hero 必须“满幅、有天空、有大车”，否则首页失去 60% 的识别度；两张瓦片必须是**半透明玻璃叠在车图/天空延续上**，不能换成普通白卡。〔推断/截图〕`vehicle.png`。

#### 2.3.2 记录（`/records`）— 行程 / 充电

**顶栏**（`records.css:34-59`、`pages.tsx:341-350`）：
- 左：`行程 ｜ 充电` 文字 Tab（选中黑、未选灰、竖线分隔）+ 记录类型 `SlidingSelector`；未授权里程时只显示“记录”；
- 右：时间范围按钮（`最近一次 / 本周 / 本月 / 全部`，`data/recordPeriod.ts`）+ 显示方式按钮（`列表 / 缩略图 / 卡片`，`RecordRow.tsx:15`）+ 设置齿轮（去 `/records-source`）；下拉菜单为 16px 圆角弹层。

**主体**（`pages.tsx:361-415`）：
1. **摘要区**（`RecordSummary.tsx`）：4 个核心读数横排（如 `本月行驶 71.0 km / 行程次数 4 段 / 累计用时 159 分钟 / 行程耗电 10.1 kWh`，首项 31px/550 大数字）；点按展开更多（平均单段/平均用时/百公里能耗）。
2. **区块头**：`行程记录`（15/650）+ 右侧视图切换图标；时间范围非“最近一次”时展示按天分组：`今天 12月14日 · 2 段 ⌄`（折叠行 44px 高，`record-fold-toggle`），全部范围再按月份分组。
3. **记录卡片**：
   - `cards`：左文右图（地图缩略图/充电缩略图），`--r 18`、浅阴影、>白色底；文字结构：时间 → 大里程 `12.6 km`（22–24/600）→ 起终点两行 → `34 分钟 · 1.8 kWh` 灰字；
   - `simple`：单行列表（时间、里程、地点、耗时/电量、右箭头），行间内缩分割线；
   - `thumbnail`：68px 地图缩略图 + 文字。
4. **左滑**（`records.css:100-160`）：`导出`（灰 `#526575`）+ `删除`（红 `#d93635`）两块从右侧滑出；仅点击行/操作生效；滑开状态单手关闭。
5. **最近一次**：`最近一次` 直接展示当前/最新一条的**地图 + 行程详情**（不是列表）。
6. **运行中/手动记录卡**：`ManualTripCard`/`RecordingCharge` 顶部插入；下拉刷新、空态、无权限/无数据提示（`MileageNotice`、`EmptyRecords`）。
7. **详情页 `/trips/:id`、`/charges/:id`**（`detail.css`、`pages.tsx:617-893`）：
   - 顶部玻璃胶囊返回栏（标题 + 时间/里程 + 导出图标）；地图 ≈ 视口 44%，路线按速度渐变着色 + 起终点 + 速度图例；底部上滑面板（玻璃）覆盖在地图上：起终点行 + `行程数据` 卡（3×2 网格：里程/耗时/耗电/百公里电耗/均速/轨迹点）+ 来源胶囊；
   - 采样曲线卡（车速/充电功率/电量/电池最低温，可拖动 scrub、长按十字线）；
   - 充电详情含 `充电数据与费用` 卡（可改电费/电价、恢复估算）、`采样曲线`；导出 CSV/长图海报；删除确认 Sheet。

> MG Go 映射：**没有逐次行程、GPS、逐条充电、电价/电费**，只能保留“记录”的视觉壳与结构语言，改承载“同步步骤 + 原始记录 + 数据管理”；不得造出行程卡/地图轨迹。

#### 2.3.3 统计（`/energy`）— 可编辑卡片网格

**顶栏**（`Energy.tsx:433-437`、`stats.css:1-8`）：无返回；左 `统计` 31/650，右编辑图标（进入编辑态后变“完成”）。

**主体**（`stats.css:12-120`、`Energy.tsx:438-468`）：
- 3 列网格（`grid-template-columns: repeat(3,1fr); gap: 12px 10px`）；卡片分三种尺寸：
  - **大卡**（跨 3 列）：`本月行驶 1,364.0 km`（左）+ `本月逐日` 12 根迷你柱（右，右端最后一天深色）+ 日均/日期范围；`里程与能耗`（左上标题 + 周日历 `上周/上月` 分段 + 折/柱切换按钮 + 大读数 + 三指标 chip `里程/耗电/百公里能耗` + 柱状/折线图 + 周日期范围 + 选中日读数）；`上周能耗构成`（堆叠条 + 图例/读数）；`近三月行驶图`（日历热力）；`充电费用估算`；
  - **小卡**（1 列）：左上 icon 底 + 标签（12px）、大数字（20–26/550）、单位、底部说明或迷你图/进度条。实例：本周行驶 `98.3 km`（迷你柱）、平均能耗 `15.1 kWh/100km`、能耗排名 `1%`（进度条 + 近 6 周）、累计天数 `436 天`、累计里程 `12,345 km`、累计能耗 `1,741.6 kWh`；
  - 卡片左上图标是 22px 圆角方块（`color-mix` 12% 色调底 + 同色图标，绿/蓝/橙/紫四色系）。
- **卡片内容**（`energyCards.ts`）：今日/本周/本月 里程与能耗、续航达成率、本周电耗、上次充电后里程/能耗/耗电、累计里程/能耗/天数、近 6 周排名、趋势、能耗构成、上周构成、上周占比、近三月行驶图、充电费用估算；**可增删排序**：编辑态长按拖动（`useCardReorder.ts`）、卡片右上删除钮；`添加卡片` 打开 86% 高弹层，按 `小号 1×1 / 横向 1×3 / 图表与明细` 分段选择。
- **交互**：下拉刷新；卡片入场逐张 stagger；趋势图 scrub 显示十字线/读数；无数据以 `—` 或占位说明代替；底部固定说明“数据为月/日聚合…”。（`Energy.tsx:457-468`、`stats.css`）

**视觉关键**：这是 LeapMore 最有代表性的“数据看板”页：大卡跨列 + 小卡三列 + 纯白卡 + 彩色小图标 + 黑数字 + 灰单位；柱图是圆角柱（顶 6px，底 3px）且非选中日灰/浅，选中日深。

#### 2.3.4 我的（`/mine`）— iOS Settings 风列表

**结构**（`features/settings/pages.tsx:172-228`、`settings.css:1-30`、〔截图〕`data-sources.png`/`widgets.png` 顶部）：
1. 顶栏：`我的`（`root-heading` 31px）+ 右侧无/刷新由页面自身决定；
2. **个人资料块**：60px 圆头像（`--card-2` 底 + 线性人像）+ 20px 昵称 + 小字账号状态（`演示模式` 等），下留 34px；
3. **4 个分组**（分组标题 13px 灰、550、无背景；每行 51px 高，图标 21px 灰蓝、标题 16/500、右侧值 13px 灰 + chevron；行分隔线从文字左缘 34px 开始，不是卡片）：
   - `账号与数据`：账号与连接（sub=连接摘要）/ 记录同步（right=来源状态）/ 数据管理；
   - `车辆`：车辆管理（right=数量）/ 车辆外观（right=车漆名/跟随车辆）；
   - `应用设置`：应用外观（right=主题名）/ 实验功能 / 桌面小组件或卡片与快捷方式 / 快捷方式 / 地图服务（right=已配置/未配置）/ 缓存管理；
   - `帮助与支持`：故障诊断 / 隐私与免责声明 / 关于 LeapMore / 赞赏作者 /（演示模式）演示情景；
4. 退出登录：整行浅灰底按钮（50px 高、15px 圆角、危险色文字）；
5. 页脚：`LeapMore 是免费提供的非官方项目` 12px 灰。

**设置子页**（`SettingsPage.tsx` + `settings.css:40-140`）：
- 统一 `AppBar`：返回 44px + 标题 18/650（可带副标题）+ 可选动作；内容 `page.settings-detail`（左右 `--page-side`），正文 13px 灰；
- 常见布局：`Section title="..."`（13px 灰小标题）+ 白卡（`sec`：18px 圆角 + 阴影 + 16px 内距）或透明列表；`Row list` 行；`Hint` 提示条；`Seg` 分段；`Switch`（46×27，开=accent）；`field` 输入（高 54、14 圆角、内描边）；`btn`（52 高、14 圆角；主=accent 或墨黑；次=card-2；ghost=描边；danger）。
- **应用外观**（`pages.tsx:77-113`）：界面模式 3 张预览小卡（浅/深/跟随系统，选中 accent 描边）；主题色 6 个圆形色板（蓝/青绿/紫/暖橙/玫红/石墨灰，带名称）；Android 底部导航分段；首页悬浮按钮（仅图标/图标+文字）；驻车照片开关；应用图标 2 选 1。
- **记录与数据源**（〔截图〕`data-sources.png`、`pages.tsx:894-1046`）：单选卡片组（手机记录 / HA 同步 / 手机+HA / 关闭记录；选中项淡蓝底 + 蓝色实心 radio + 推荐/默认胶囊）+ 提示条 + 充电费用（电价设置行）+ 数据管理（同步范围、清除记录）。
- **桌面卡片与快捷方式**（〔截图〕`widgets.png`）：大预览卡 + 小/中/大尺寸分段 + 桌面宽度 + 免密码控车开关 + 快捷方式开关 + 配置入口。

#### 2.3.5 车辆控制（`/control`，〔截图〕`controls.png`）

- 顶栏：返回 + `车辆控制` 18/650 + 右侧文字 `演示模式`；
- 内容为一列 18px 白卡，卡间距 12：
  1. `蓝牙钥匙` 标题 + 右侧开关（开=蓝）；下属两行（图标 + 标题 + 副文 + chevron）：`解闭锁方式 / 自动解锁和闭锁`、`感应区设置 / 默认`；
  2. `哨兵模式`：浅灰方块图标 + 标题 + ⓘ + 说明 + 右侧 3 档滑块（灰/蓝/橙）；
  3. 三宫格内嵌浅灰动作块（中控手机遥控器 / 直进直出 / 泊车辅助；不可用置灰）；
  4. `一键备车` + 右侧蓝色文字 `管理预设` + 三枚浅蓝预设 chip（日常通勤/夏日出行/冬日温暖）；
  5. `预约备车` 行。
- 所有新页面（不实现）：仅作为卡片/开关/分段/预设 chip 的样式参考。

#### 2.3.6 空调（`/climate`，〔截图〕`climate.png`）

- 顶栏：返回 + 居中 `24°C 车内温度`（大数字 + 小标签）+ 右侧 `预约备车` 文本按钮；天气接入时并列车内/车外温度；
- 主舞台：全幅座舱俯视图（`public/cabin/two-row-light.webp` 等打包图），座位/方向盘/后视镜上叠半透明小卡片（座椅加热、通风、方向盘加热、后视镜、冰箱等），点按切档、长按直选；
- 底部控制板：`目标温度 18°C` + 蓝橙渐变滑杆 + 5 个大号圆形快捷按钮（空调/极速降温/极速升温/快速除味/风挡除霜）〔截图〕；
- 长按图标弹预设/座椅面板（底部 Sheet）。
- 不实现：MG Go 无控车；但“图标圆钮 + 底部渐变滑杆”的样式可迁移到筛选/图表控件。

#### 2.3.7 外观（`/appearance`）

- 全屏 3D/2D 舞台（`stage3d`）：顶部左右玻璃圆按钮（返回、设置）；车图/3D 车模居中；底部提示文案（拖动旋转/双指缩放/双击复位）；
- 底部上滑面板 `appearance-controls`（26px 顶部圆角、白色、可滚动）：
  - 收起态：车型名 + 来源/状态胶囊 + 快捷 chip（车漆、背景、车衣）；
  - 展开态 `车辆外观`：显示模式 `3D 车模/2D 车图`；缩放 70–120% 滑杆 + 百分比复位；`车漆` 手风琴（原厂色块 6 列 + 自定义「+」）；2D 图片来源（自动/商城/本机图片）；背景 9 选（跟随主题/日间/夜间/影棚/极光/花海/沙滩/稻田/雪地）；渲染（高清/省电）；车衣入口；高级设置（本机图片、导入 GLB 车模、清理缓存）；底部墨黑主按钮 `完成`；
  - 自定义车漆：HSV 拾色面板 + 色相/饱和度/明度滑杆 + 色值 chip；
  - 自定义车衣（`WrapEditor.tsx`）：车头/车尾/左右侧/车顶 5 面 × 4 槽位，可叠图片/内置图案、渐变两端、缩放/偏移，按车保存预设。
- 数据与资产依赖：零跑 3D 车模/官方车图/背景图/车漆色板；MG Go 不可复用，且无对应数据。

### 2.4 弹层 / 选择器 / 反馈体系

| 类型 | 规格 | 证据 |
|---|---|---|
| 底部弹层 Sheet | 顶角 24–26；白底；grabber 36×4 圆角灰；标题 21/650（可带 13px 副文/关闭×）；`padding:10px 20px 26px`；按钮 52 高/16 圆角/16px；取消=浅灰底，主操作=accent 或墨黑，危险=红；支持点遮罩关闭 + 下拉关闭（把手与内容顶部均可拖，`useSheetSwipe.ts`）；打开弹层时 Tab 横滑/返回手势被屏蔽 | `theme.css:426-431`、`surfaces.css:250-262`、`components.tsx:143-190`、`useSheetSwipe.ts` |
| 锚定弹层（菜单/Popover） | 相对触发点定位、半径 23、padding 7、每项 68px 宽 × 65px 高、图标+文字竖排、选中淡蓝底；`scale(.95)→1` 170ms 弹性 | `home.css:321-330`、`Surfaces` |
| 选择器 Picker | `choice-trigger` 浅灰底 46px 高；`choice-list` 浅灰容器 18px 圆角，选中行白底小阴影；`time-wheel` 滚动吸附带上下渐隐；月份/日期弹层；色板选色 | `picker.css:1-140`、`Picker.tsx` |
| Toast | 深色半透明 `rgba(27,32,38,.92)` 白字、12px 圆角、底部 92px（有导航时在导航上方），可带“撤销”按钮；`app-toast` 跟随主题色反色 | `theme.css:423-424`、`surfaces.css:266-278` |
| 确认/操作授权 | 底部弹层 + 圆形图标（46–48，accent 10% 底）+ 说明 15px + 密码/生物识别；发送指令时 76px 环形进度/成功/失败状态 | `theme.css:497-530,828-842` |
| 卡片编辑 | 统计页“编辑”态：卡片可长按拖拽排序、删除角标、添加卡片库；记录页左滑露出操作 | `useCardReorder.ts`、`records.css:100-160` |

---

## 3. 关键组件与交互：机制与 Flutter 等价实现

| # | 组件/交互 | LeapMore 实现（源码事实） | Flutter 等价方案 | 难度 | 备注 |
|---|---|---|---|---|---|
| 1 | **毛玻璃底部胶囊导航** | `SlidingSelector.tsx`：绝对定位 `left/right 18px`、`min-height 64`、`border-radius 999`；玻璃渐变 + `backdrop-filter: blur(18px) saturate(165%)`；4 个 `.tab`（图标 23 + 标签 11）；`.tab-indicator` 绝对定位，宽 = 容器/4，`translate: var(--nav-offset)` 连续跟手；拖动栏可换 Tab；Android 另有“轻量/液态玻璃”两套 | `Scaffold(extendBody: true)` + `Stack`：内容铺满 → 底部 `Positioned` 毛玻璃条；`BackdropFilter(filter: ImageFilter.compose(...))` + `ClipRRect(999)` + 渐变/白描边/阴影；`AnimationController` + `AnimatedBuilder` 驱动指示器 `Transform.translate`；`GestureDetector` 横向拖动计算 index 与连续位置；选中态 `AnimatedScale`。保持滚动区底部 padding = 导航高 + 安全区 | **中** | Flutter 的 `BackdropFilter` 只模糊其**背后已绘制**的层，必须让列表内容滚动到导航下方（`extendBody` 或 Stack）；`saturate` 可用 `ImageFilter.compose` 或叠加 `ColorFiltered`；低端机 blur 有成本→限制层数、`RepaintBoundary`、可退化为纯白+阴影（与 LeapMore 的 reduced-transparency 一致）；**真正的“边缘折射/液态玻璃”Flutter/Impeller 无现成等价，只能模糊+高光渐变近似** |
| 2 | **顶部大标题 + 右侧图标** | `AppBar`（`components.tsx:54`）：返回 44px 圆形、标题 18/650、副文 11–13 灰、右侧 40–44px 图标按钮；一级页 `.root-heading` 31/650；图标色 `--icon-outline` | 自建 `AppBar` Widget（不直接用 Material AppBar，避免默认样式）；`SafeArea` + `Padding`；`IconButton` 44/48 命中区；右侧按钮用 `Icon` + 无 ripple 按压缩放 | **低** | MG Go 现有 `PageHeader` 可以改造复用 |
| 3 | **卡片体系** | 普通卡（无 border + `--shadow-card`）；玻璃卡（渐变 + 内描边 + blur）；列表卡（`list-card` 圆角+行分隔）；入口/预设 chip；`card-2` 浅灰块 | `Container/DecoratedBox` + `BoxDecoration(boxShadow, gradient, border)` + `ClipRRect`；玻璃卡用 `BackdropFilter`；统一封装 `AppCard` / `GlassCard` / `ListCard` / `EntryTile` | **低-中** | 无 border 是关键；阴影必须极轻（0.07–0.15 透明度） |
| 4 | **分段控制（Seg）** | `.seg`：`card-2` 底、4px 内距、14 圆角；选中项白色凸起 + 小阴影；用于时间范围、视图、设置项；统计页另用带白底内嵌的“文字 chip”变体 | `SegmentedButton` 定制或自建 `Row` + `AnimatedContainer`；选中态白色 + 阴影，底色 `card-2` | **低** | MG Go 现有 `SegmentedPills` 是胶囊实心选中，需改为 LeapMore 的“浅灰轨 + 白片” |
| 5 | **记录类型文字 Tab** | `.record-tabs`：无底、细竖线分隔、选中黑 500/未选灰；高 40–44；结合 `SlidingSelector` 的键盘/拖动能力 | 自建 `Row` 文本按钮 + 布局约束 | **低** | 与底栏的胶囊形态区分 |
| 6 | **首页 Hero 天空 + 车图** | `home.css:26-190`：多层渐变天空、车图/3D iframe、遮罩渐隐、圆钮 58px、`drop-shadow`；2D/3D 切换、拖动旋转、双指缩放 | `Stack` + `DecoratedBox` 渐变；车图 `Image.asset`（透明 PNG/WebP）+ `ShaderMask`/渐变遮罩；圆钮 `GestureDetector`+`AnimatedScale`；缩放用 `InteractiveViewer` 或自管 `Matrix4`；3D 见下 | **中**（2D）/ **高**（3D） | 需自有 MG 车图资产；无车图可做“无车版”但识别度明显下降 |
| 7 | **首页毛玻璃瓦片（空调/地图）+ 浮钮** | 方形 1:1、23 圆角、`--tab-glass` + blur(16)+内描边；内容绝对定位；可点区用绝对铺满链接；底部 38px 浮钮（白 94% 底） | `AspectRatio(1)` + `GlassCard`；`Positioned` 内容与按钮；`InkWell` 或 `GestureDetector`；地图若用自绘插画可 `CustomPainter` | **中** | 地图若真实底图→SDK/WebView；MG Go 无位置数据，建议改为“车况摘要/胎压”或静态插画且不造假 |
| 8 | **自绘图表** | 趋势柱/折线（SVG，30–349 坐标，支持 scrub、同一图表切换指标与折/柱）、迷你柱、环形/堆叠条、排名进度、日历热图、折线 scrub 十字线、入场动画 | 复用 MG Go 现有 `CustomPainter`（`charts.dart` 已支持折线/柱/环形）；补齐：圆角柱顶 6px、非选中灰/选中深、清空态、拖动 scrub、`Tween` 入场、语义标签；`CustomPaint` + `GestureDetector`（`onPanUpdate` 转 index） | **中** | 现有 1237 行 charts.dart 可保留数据逻辑，重写样式与配色；无需引入图表库 |
| 9 | **地图与轨迹** | 高德瓦片/Apple MapKit 原生插件/自绘 DemoRoads；轨迹按速度分色；地图控件（定位/图层/缩放）；`AmapView.tsx` + `LeapMapPlugin.swift` | `flutter_map`/高德 SDK/WebView 三种路线；轨迹用 `Polyline` 分段着色；**MG Go 当前无 GPS/位置字段 → 不建议做** | **高** | 需地图 Key、合规、费用；且无数据；即使未来接入也是新功能非 UI 复刻 |
| 10 | **3D 车模 / 车衣** | `three@0.188` WebGL（`ImportedModel.tsx`、`viewer/`、GLTF 导入、环境贴图、镜头/缩放/背景/旋转）；原生 3D 车模从云端下载缓存；自定义车衣 5 面×4 槽 | 选项 A：2D 预渲染（多角度图片序列/切换，**推荐**）；B：WebView 嵌 three.js（重、需资产、离线缓存复杂）；C：Flutter GL 插件（维护/兼容风险高） | **高** | 无模型、无品牌授权；建议 MG Go 不做 3D |
| 11 | **底部弹层 + 下拉关闭** | `<dialog showModal>` + `.sheet` 300ms 上滑；`useSheetSwipe`：把手与内容顶部可下拉、滚动/输入不抢手势；返回键/遮罩关闭；嵌套组成的确认/授权/编辑弹层 | `showModalBottomSheet(isScrollControlled:true, backgroundColor: Colors.transparent, barrierColor: ...)`；`DraggableScrollableSheet` 或自建 `GestureDetector` + `AnimatedSlide`；`PopScope` 处理返回；键盘 `viewInsets` 避让 | **中** | Flutter 自带拖拽只跟 sheet 头部；内容顶部下拉关闭需自定义（与 `ScrollController` 联动）；注意 `isDismissible` 与危险操作防误触 |
| 12 | **左滑操作** | 指针跟踪，行 `translate` 跟手；右侧两个 64–84px 操作（导出灰/删除红）；松手吸附/回弹；拖拽中禁过渡；带阈值与单开 | 自建 `SwipeActionCell`（`GestureDetector` 水平拖动 + `AnimationController` + `ClipRect`），或用 `Dismissible`（只能整行滑出，不如 LeapMore 的双按钮）；`flutter_slidable` 需联网拉包 | **中** | 注意与列表纵向滚动冲突（`onHorizontalDrag` vs `ScrollView`） |
| 13 | **Tab 横滑 & 页面转场** | `useTabSwipe`：内容区横向拖动跟手，邻页预览/缓存、松手按速度切换或回弹；`useSwipeBack`：二级页右滑返回，有快照时露出返回页预览，Android 视差 0.09/iOS 0.30；iOS 边缘返回原生；Android View Transitions；一级页禁用返回手势 | Tab：`PageView`（4 页）+ `AutomaticKeepAliveClientMixin` + 自定义 physics/页面切换，或 `IndexedStack`+`SlideTransition`+自定义手势；二级页：`CupertinoPageRoute` 或自定义 `PageRouteBuilder`（slide + 旧页视差）；iOS 边缘返回接近原生；Android predictive back 需 Android 14+ 与 Flutter 支持；快照预览需自建 `RepaintBoundary.toImage`（复杂） | **中-高** | `PageView` 与地图/图表/滑块手势冲突要在子页用 `NeverScrollableScrollPhysics` 或拦截；滚动位置保留；一级页不响应返回；转场要尊重 `disableAnimations` |
| 14 | **iOS 液态玻璃 / 原生 tab bar** | `useIosGlassNavigation` + `LeapGlassNavigationPlugin.swift`：UIKit 自绘 tab bar、图标由 SVG 转 mask 传入、选中态由 Web 驱动；快照用于转场 | Flutter 做不到“系统原生 UITabBarController 液态玻璃”；可用 `UiKitView` 嵌原生 tab bar（复杂、交互同步难）或纯 Flutter 模糊近似；MG Go 目前仅 Android，**不建议** | **高/不做** | 纯视觉近似（白玻璃+高光边+模糊）在 Android/桌面都成立 |
| 15 | **图表/地图/车模内的手势保护** | 全局横滑/返回手势排除 `input, dialog, .amap-view, .energy-plot, .model-orbit, [data-no-tab-swipe]` 等 | 在 `PageView` 外层监听并判断手势来源，或在这些区域包 `AbsorbPointer`/自管 `RawGestureDetector`；使用 `NotificationListener<ScrollNotification>` 区分 | **中** | UI 复刻易被忽略的细节 |
| 16 | **桌面小组件 / 快捷指令 / 磁贴 / 控制中心** | Android `LeapWidget.java`+RemoteViews、iOS `LeapWidgetExtension.swift` WidgetKit、Harmony `WidgetAbility.ets`；App 内预览页复用同一套设计 token | Android：Glance/RemoteViews + Kotlin + 配置 Activity；iOS：WidgetKit + Swift；需平台工程（MG Go 当前仅 Android 工程）；Flutter 侧只做预览与配置 | **高** | 原生工作量 ≥ 8–12 人日；与本次 UI 改造解耦，不列入首期 |
| 17 | **选择器/滚轮/日历/色板** | `Picker.tsx` + `picker.css`：选项列表、2/3 列网格、时间滚轮、日历、颜色面板 | `ListWheelScrollView`/`CupertinoPicker`；`showDatePicker`/自建月历；`showModalBottomSheet` + Grid | **低-中** | MG Go 的月份选择、主题色板可复用 |
| 18 | **表单/按钮/开关/滑块** | `.field` 54px、14 圆角、内描边聚焦 accent；`.btn` 52px、14 圆角；`.switch` 46×27；`.slide` 6px 轨道、22px 白圈 accent 描边 | `ThemeData` 的 `inputDecorationTheme`/`filledButtonTheme`/`switchTheme`/`sliderTheme` 全面改写；或自建组件 | **低** | MG Go 现有 Material 3 圆角 16/18 + teal，需整体替换 |
| 19 | **Toast / SnackBar / 下拉刷新 / 空态** | 自绘 `app-toast`、`PullToRefresh`、`EmptyRecords`/空态卡、骨架/加载行；无内容时给明确说明或空态卡 | 复用 MG Go 现有 SnackBar（改色/位置）、`RefreshIndicator`（改色/玻璃感）；统一 `EmptyState` 组件 | **低** | 注意导航上方 76px + safe 的偏移 |
| 20 | **减少动效/透明/对比度无障碍** | 全站 `prefers-reduced-motion/transparency/contrast` 回退；tap 44/48；aria/键盘焦点 | `MediaQuery.disableAnimations`/`accessibleNavigation`、`MediaQuery.highContrast`；自建 `MotionScope` 读取系统设置；Semantics | **低-中** | 验收项 |

### 3.1 Flutter 实现要点（工程备忘）

1. **毛玻璃**：`ClipRRect(borderRadius: BorderRadius.circular(999), child: BackdropFilter(filter: ImageFilter.compose(outer: ColorFilter.matrix(saturationMatrix), inner: ImageFilter.blur(sigmaX: 18, sigmaY: 18)), child: DecoratedBox(gradient + border + shadow)))`。注意：`BackdropFilter` 的父级需有 `RepaintBoundary` 隔离范围，避免整页重绘；`Scaffold.extendBody = true` 或 `Stack` 让内容穿过底栏；内容底部加 `MediaQuery.padding.bottom + 76` 的留白；列表页底部可叠一条 `LinearGradient` 从透明到 `tab-floor` 的遮罩。
2. **滑动指示器**：底栏 `LayoutBuilder` 取宽 / 4 → 每段宽；`AnimationController` 使用 `Curves.easeOutCubic` 或自定义 `Cubic(0.22, 0.87, 0.25, 1.045)`；跟手时直接根据 `localPosition.dx` 算位置；选中图标 `AnimatedScale(1.1)`；同时可叠加“镜片高光渐变 + 内描边”。Android 轻量模式：无 blur，静态白渐变 + 阴影；与 LeapMore 的降级策略一致。
3. **Hero/转场**：MG Go 目前是 Material 3 默认 `FadeForwards`。改 LeapMore 风格建议：自定义 `PageTransitionsTheme`（Android 用 slide+fade 240ms；iOS 用 `CupertinoPageTransitionsBuilder`），二级页 `CupertinoPageRoute`；`Hero` 仅用于车图/统计卡等少量元素，避免和快照预览方案混用；不要依赖 Hero 做“返回页缩略预览”（Flutter 无内置 API，需自管快照，成本高、收益低，可先不做）。
4. **图表**：MG Go 现有 `charts.dart` 可保留 `CustomPainter` 框架，替换视觉；新增 `EnergyBarChart`（圆角顶柱 + 选中深色 + 周标签 + 值标签）、`MiniBars`、`StackedBar`、`RankBar`；用 `Semantics(label: ...)` 给读屏摘要；长按/拖动 scrub 用 `GestureDetector.onPanDown/Update` + `TextPainter` 画十字线。
5. **地图/3D**：当前 **不做**。若未来做：地图优先 WebView 高德 JS（无需原生 SDK 签名，但性能/离线弱）或 `flutter_map` + 自备瓦片（合规风险）；3D 优先 2D 预渲染多角度图，其次 WebView + three.js（包体 +20–30MB、资产另计）。
6. **原生小组件**：与 Flutter UI 并行但独立，Android 需 Kotlin/Glance + `appwidget-provider` XML + 共享数据（`shared_preferences`/文件/ContentProvider）与配置页；不建议在首期 UI 改造里混做。
7. **图标策略**：若要求 1:1 线性风格，需自有 24 网格 1.65 stroke 图标集（约 55–65 个：导航 4、车辆/车况 12、统计/图表 14、设置/通用 20、记录/同步 8）。实现方式：生成 TTF 图标字体（`IconData`）或 `flutter_svg`（当前 pub 缓存无 `flutter_svg`，需联网）；Material Rounded 图标做降级可接受但线条语言不一致（filled vs line，2.0 vs 1.65）。

---

## 4. 与 MG Go 现状的差距

### 4.1 MG Go 现状快照（源码 + 现有截图）

| 维度 | MG Go 现状 | 证据 |
|---|---|---|
| 主题取向 | **深色优先**：`AppSettings.theme` 默认 `dark`；浅色为可选项 | `lib/models/app_settings.dart:7`、`design/screenshots/03-dashboard.png`、`15-dashboard-light.png` |
| 色板 | 深色：底 `#070D12`、面板 `#0E171F`、卡 `#111C25`、卡高光 `#16242E`、描边 `#1E2E3A`、青绿 `#3FE0B5`、暖橙 `#FF9455`、正文 `#F2F7F9`、次文 `#8FA3B0`；浅色：底 `#F3F7F5`、白卡、绿灰描边 `#DCE7E1`、青绿 `#0F9C82`、暖橙 `#D96B2B` | `lib/core/theme.dart:5-140,355-420` |
| 视觉语言 | 深色石墨 + 青绿能量 + 暖橙关键数字；“台账/仪表”感；卡片 24px 圆角 + 1px 描边 + 轻渐变；青绿竖条区块标题；Material 3 水波反馈 | `docs/DESIGN.md`、`lib/ui/widgets/common.dart:510-665` |
| 信息架构 | **5 Tab**：总览 / 车况 / 能耗（5 子页）/ 记录（同步+原始 JSON）/ 设置；`IndexedStack` 保留状态 | `lib/ui/pages/shell_page.dart:88-180`、`energy_page.dart:27-38` |
| 顶栏 | 每页 `PageHeader`：标题 30 w800 + 副标题 + 示例胶囊 + 3 个 44px 圆角方形图标按钮（刷新/眼睛/设置）；无浮动玻璃 | `common.dart:426-508`、`03-dashboard.png` |
| 导航 | Material 3 `NavigationBar`（贴底实心 `#0B131A`/白底 + 顶部描边；高 66–68；选中青绿实心胶囊/文字加粗；4 状态图标 Material Icons） | `shell_page.dart:121-180`、`03-dashboard.png` |
| 首页 | 无天空 Hero、无车图；渐变青绿 Hero 卡（车型/车牌/VIN + 电量环 + 续航 + 状态 chip）；核心指标 2×3 网格；车辆信息卡；快捷入口；页脚声明 | `dashboard_page.dart:110-376,478-797`、`03-dashboard.png` |
| 图表 | 自绘 `CustomPainter`：折线/柱状/环形 + 迷你柱/进度条；青绿/暖橙/雾蓝等色；无图表库 | `lib/ui/widgets/charts.dart`、`05..09-energy-*.png` |
| 车况 | 电池环、四轮胎压自绘车形图、温度双卡、状态网格；无地图、无车图 | `status_page.dart`、`04-status.png` |
| 记录 | 8 步同步进度 + 原始响应列表 + 等宽 JSON 弹层；无行程/充电列表 | `records_page.dart`、`11-records.png`、`12-record-detail.png` |
| 设置 | 账号卡、外观（三选分段）、隐私开关、数据（备份/导入/清空）、关于 | `settings_page.dart`、`13-settings.png` |
| 动效 | Material 3 默认页面过渡（FadeForwards）、InkSparkle/水波、RefreshIndicator；无自定义转场/横滑/玻璃 | `docs/DESIGN.md:106-111` |
| 资产/依赖 | 仅 `assets/icon/app_icon.png`；无图片/SVG/字体资源；依赖仅 provider/http/sqflite/secure_storage/shared_preferences 等；**无 url_launcher / webview / flutter_svg / map**（pub 缓存里有 url_launcher 与 webview_flutter，但未引入） | `pubspec.yaml`、`.pub-cache` |
| 平台 | Android 优先（iOS 工程未建；只有 Android 工程与 MainActivity.kt） | `mg_go/` 目录、`README.md` |

### 4.2 差距矩阵

| 维度 | LeapMore | MG Go 现状 | 改为 LeapMore 风格的动作 |
|---|---|---|---|
| 明暗 | 浅色优先（默认跟随系统） | **深色优先且默认深色** | 默认改 `system` 或 `light`；重写浅色为基准、深色为映射；保留用户已选项 |
| 底色 | 雾蓝径向+线性渐变 wash | 纯色 `#070D12` / `#F3F7F5` | 加入 `tab-wash`、`tab-floor`、底部渐隐；页面背景改为渐变容器 |
| 卡片 | 白/玻璃、无描边、轻双层阴影+内高光 | 深色卡+1px 描边+轻渐变 | 重写 `cardTheme`/`SectionCard`；去 border 改 shadow；新增玻璃卡 |
| 强调色 | 蓝 `#286BB5`；导航蓝 `#096BD7` | 青绿 `#3FE0B5`/`#0F9C82`；暖橙数字 | `AppColors.teal` 兼容映射到蓝；`orange` 映射到 `textPrimary`（黑数字）；保留语义色 |
| 顶栏 | 大标题 31/650 + 轻图标 | 标题 30/w800 + 3 个方形玻璃按钮 | 标题改 31/650/-1px；图标改线性、无底或玻璃圆；示例徽标改轻胶囊 |
| 底栏 | 4 Tab 悬浮毛玻璃胶囊 + 滑动指示器 | 5 Tab 贴底 NavigationBar + 青绿胶囊 | 重写 `_ShellNavBar`：4 Tab、`extendBody`、毛玻璃、指示器、横滑 |
| 首页 | 天空 Hero + 大车图 + 圆钮 + 玻璃瓦片 | 青绿渐变卡 + 2×3 指标 + 列表 | 重构为 Hero + 车图 + 4 入口/瓦片；把现有指标卡下沉或改为“核心数据”区 |
| 列表页 | 设置/我的为无卡列表；统计/记录为卡片 | 几乎全为卡片 | 重排“我的/设置”为列表；“统计”改 3 列卡片网格；记录改卡片壳 |
| 图标 | 114 个自绘线性图标（1.65 stroke） | Material Rounded 图标（填充/2px） | 引入自有线性图标集或降级用 Material Outlined/Rounded；统一线性语言 |
| 数字 | 黑色大数字 + 灰单位 + tabular | 暖橙大数字（部分）+ 白数字 | 改黑数字；保留橙色给语义（如温度/警示） |
| 动效 | 自管曲线/时长；按压缩放无 ripple；Tab 横滑/返回跟手 | Material 默认 | 统一 tokens；改按压缩放；加 Tab 横滑与转场；降级策略 |
| 导航语义 | 记录含行程/充电 | 记录含同步/原始记录 | 记录 Tab 保留，但顶部文字 Tab 改为“同步 ｜ 原始记录”或直接单页（见 §4.4） |
| 设置位置 | “我的”承载设置 | 独立“设置”Tab | 合并进“我的”；用分组列表容纳现有设置卡 |
| 平台能力 | iOS 原生玻璃 tab bar、小组件、3D、地图 | Android-only、无这些能力 | 首期不做；列为可选后续 |

### 4.3 若完全改成 LeapMore 风格：需替换/新增的文件清单

**主题与设计基础**
- `lib/core/theme.dart`：全面重写 `AppTheme.light/dark`、`AppColors`（建议新增语义字段：`accent/blue`、`accentStrong`、`textOnAccent`、`surfaceWash1..3`、`glassFill`、`glassRim`、`shadowCard` 等；为降低改动风险，可先用兼容字段名：`teal → #286BB5`、`orange → #192632`、`textMuted → #5E6E7F`、`cardBorder → transparent`，再逐页清理命名）。
- `lib/core/app_info.dart`：品牌副标题/免责声明文案若需微调（无需复制 LeapMore 文案）。
- `lib/app.dart`：`themeMode` 默认策略、`SystemUiOverlayStyle`、`PageTransitionsTheme`、`ThemeData` 组件主题（按钮/输入/开关/滑块/弹层/对话框/SnackBar/分段）。
- `lib/models/app_settings.dart`：默认主题（`dark → system/light`）与旧值迁移。
- `pubspec.yaml`：新增自有资产（图标字体/车图/品牌浅色标）；若采用 SVG 图标需加依赖（当前缓存无 `flutter_svg`，需联网评估）。

**通用组件（`lib/ui/widgets/`）**
- `common.dart`：`PageHeader`（30 w800 → 31/650）、`SectionHeader`（去青绿竖条，改 15/650 或分组 13 灰）、`SectionCard`（去 border 轻渐变 → 白卡+双阴影）、`MetricTile`（黑数字/灰单位/新圆角）、`StatusChip`/`DemoBadge`（轻胶囊）、`GlassIconButton`（改圆形/透明或浅玻璃）、`TopStatusIcons`（44px、线性图标、隐私/刷新保留）、`SegmentedPills`（改“浅灰轨+白片”）、`InfoRow`、`showAppSnackBar`/`showAppConfirmDialog`（改为底部弹层风格）、`MgGoMark`（保留品牌，新增浅色场景版本/改圆角 11–14 投影）。
- 新增：`surfaces.dart`（`WashBackground`、`GlassCard`、`AppCard`、`Pill`、`ListGroup`）、`glass_nav_bar.dart`、`swipe_action_cell.dart`、`sheet.dart`（底部弹层/下拉关闭/选择器）、`motion.dart`（曲线/时长/减弱动效）、`app_icons.dart`（若自建图标）。
- `status_widgets.dart`（电池环/胎压车图/状态卡配色与卡片外壳）；`energy_widgets.dart`（统计卡外壳、迷你图、排名条、趋势卡）；`charts.dart`（调色板、圆角柱、选中态、scrub、动画）。

**页面（`lib/ui/pages/`）**
- `shell_page.dart`：5 Tab → 4 Tab、IndexedStack/PageView、悬浮导航、背景 wash、底栏隐藏规则、返回逻辑（返回总览→返回车辆）。
- `dashboard_page.dart`：重写为“车辆”页（Hero + 车图/无车方案 + 快捷操作 + 双瓦片 + 入口 + 示例声明）；原核心指标迁移。
- `status_page.dart`：改为“车辆 → 车况详情”二级页（或首页内区块），卡片重绘；保留胎压/温度/状态网格内容；新增返回。
- `energy_page.dart`：改“统计”页：31px 标题 + 3 列卡片网格 + 趋势卡（可保留 5 子页为横向分段或改为卡片分区）；月份选择器改底部选择器；数据边界说明保留。
- `records_page.dart`：改“记录”页：顶栏 `同步 ｜ 原始记录`（文字 Tab）或单页；同步步骤卡、原始记录列表、JSON 弹层按 LeapMore 卡片/列表/弹层风格重绘；保留空态/重试。
- `settings_page.dart`：拆为“我的”主页（资料块 + 4 分组 + 退出）与子页（外观、隐私、数据、关于、诊断/备份弹层）；主题三选卡、主题色板、备份导入导出弹层按新视觉重写。
- `welcome_page.dart` / `login_page.dart`：浅色极简风（品牌标 + 大标题 + 白卡输入 + 墨黑主按钮 + 风险确认 + 示例入口）；保留“真实登录默认关闭”的强制流程。
- `vehicle_picker_page.dart`：车辆卡片列表（`vcard` 风格）+ 进入车辆。
- 可选新文件：`status_page` 若拆为独立路由需在 `shell_page` 增二级导航（`Navigator.push`）。

**测试与文档**
- `test/ui/shell_test.dart`（导航标签/数量/返回）、`test/ui/energy_test.dart`（文案/子页/卡片/记录）、以及 5 Tab 相关断言全部需要改（导航 4 Tab、我的合并设置、记录文案变化）。
- `docs/DESIGN.md` 全面重写（可引用本 spec 为设计基线）；`README.md` 截图与功能描述更新；`docs/TEAM_SPEC.md` 添加历史说明；`design/screenshots/*.png` 重新拍摄（17 张 + md5）；`QA_REPORT.md` 新增视觉验收记录。
- 若新增图标/车图/任何第三方素材：`docs/THIRD_PARTY_NOTICES.md`（新建或并入 README）+ 设计源文件归档到 `design/`。

### 4.4 4 Tab 重排映射（推荐方案 A）

| LeapMore Tab | 内容来源（MG Go） | 处理方式 |
|---|---|---|
| **车辆** | 总览 + 车况 | 首页 Hero 显示车型/示例徽标/电量/续航/状态；核心指标保留但以“玻璃瓦片/紧凑指标”呈现；车况完整面板改为二级页（或首页“查看车况”下的分区）；快捷入口改为有数据的入口：`车况`、`充电与能耗`、`记录`、`车辆信息`；无控车按钮 |
| **记录** | 记录（同步步骤 + 原始记录）+ 数据管理 | 顶栏文字 Tab 可映射为 `同步 ｜ 原始记录`；摘要区可用“最近同步时间/记录数/数据来源”等真实读数；列表为同步步骤与原始记录卡；左滑操作可映射为“复制/删除本地记录”（仅在现有能力内）；JSON 详情弹层保留；**不出现行程/充电/地图/电费** |
| **统计** | 能耗（总览/趋势/分布/驾驶行为/充电行为） | 3 列卡片网格承载现有全部指标；保留月份选择；5 个子页可改为横向分段或卡片分区；`排名/费用` 等无数据卡片不出现；保留“月/日聚合、不含逐次行程”的边界说明 |
| **我的** | 设置（账号/外观/隐私/数据/关于）+ 车辆管理 | 资料块 + 分组列表；保留隐私模式、示例声明、真实登录风险、备份/导入/清空、关于；无地图服务/小组件/赞赏等无对应功能入口（或标注暂不支持） |

> 备选方案 B：保留 5 Tab 只换皮。实现更省（不改路由/测试），但会失去 LeapMore 最核心的“4 Tab 悬浮胶囊 + 横滑顺序”辨识度，且 5 项在 390pt 宽度下拥挤（每项 78pt 可放下，但节奏与 LeapMore 不同）。**若“与 LeapMore 保持一致”是硬要求，选 A。**

---

## 5. 可行性分级

### 5.1 分级总览

| 等级 | 范围 | 说明 |
|---|---|---|
| **A. 可 1:1 视觉复刻**（Flutter 独立实现，高保真） | 设计 tokens/浅深双主题；白卡/玻璃卡/列表卡/胶囊/按钮/输入/开关/滑块；顶部栏与大标题；4 Tab 悬浮胶囊导航 + 指示器 + 滑动；底部弹层/菜单/选择器/Toast/下拉刷新；我的/设置全部子页；统计卡片网格与所有图表（柱/折/环形/堆叠/迷你/排名）；记录/同步步骤/原始记录与 JSON 弹层；欢迎/登录/选车；空/加载/错误态；Tab 横滑与常规页面转场；减弱动效/透明降级 | 约 85–95% 像素级；剩余差异来自字体渲染平台差异与自绘图标风格 |
| **B. 接近，但依赖自有资产 / SDK / 原生能力** | 首页天空 Hero + 车图（缺车图仅 60–70%）；2D 车图/车漆预览；3D 车模与车衣；车辆位置/行程地图；桌面卡片与快捷方式；iOS 原生玻璃 tab bar；Android 液态玻璃折射；带地图/图表的分享长图 | 需车图/图标/地图/原生开发；工作量与风险显著增加；MG Go 当前多数无数据，**不建议首期做** |
| **C. 不应做（数据不支持 / 越界 / 法务风险）** | 远程控车（解锁/后备箱/车窗/遮阳帘/寻车/空调/充电/预约充电/健康充电/预热/哨兵/蓝牙钥匙/一键备车/预约备车/直进直出/泊车辅助）；行程记录/GPS 轨迹/速度曲线/起点终点/路径回放；逐条充电账单/电费/电价/充电功率曲线；能耗排名；3D 车模/自定义车衣；车辆位置/驻车照片；桌面小组件/控制中心/磁贴/快捷指令；自动签到；HA/Docker/魔搭后端配对；复刻 LeapMore 源码或素材 | 违反 MG Go“只读、不造假、不虚构数据”的边界；或依赖 GPL/版权资产；或超出当前 Android-only 范围 |

### 5.2 页面级保真度预期

| 页面 | 现 MG Go 对应 | 目标保真度 | 关键依赖 / 备注 |
|---|---|---|---|
| 车辆首页 | 总览 | **85–90%**（有 2D 车图 + 天空 Hero）/ **60–70%**（无车图） | 车图资产、四个快捷操作必须换成 MG Go 有意义的入口（车况/能耗/记录/车辆信息） |
| 车况 | 车况 | **85–90%** | 卡片/胎压图/状态网格重绘；保留只读语义 |
| 统计 | 能耗 | **85–92%** | 图表样式、卡片网格；无数据的排名/费用卡不做 |
| 记录 | 记录 | **视觉壳 85%，内容 70–80%** | 同步步骤与原始记录需重新设计成 LeapMore 卡片语言；无行程/充电列表 |
| 我的 / 设置 | 设置 | **90–95%** | 纯 UI 重构；备份弹层、导入、清空等保留 |
| 欢迎 / 登录 / 选车 | 同 | **85–90%** | 文案/边界提示保持 MG Go 自身要求 |
| 车辆控制 / 空调 / 充电 / 外观 / 位置 | 无 | **0%（不做）** | 若未来开放控车/位置/3D，再按 B 级投入 |
| 记录详情（行程/充电） | 无 | **0%（不做）** | 无数据 |

### 5.3 “像 LeapMore”的六个必要条件（优先级最高）

按投入产出排序：① **浅色雾蓝 wash 底 + 白卡轻阴影 + 黑数字 + 蓝强调**（主题层，1–2 人日即可全局生效）；② **4 Tab 悬浮毛玻璃胶囊导航 + 选中蓝 + 滑动指示器**；③ **大标题 31/650 + 线性小图标 + 撤掉 Material 默认外观**；④ **统计卡片网格 + 圆角柱/折线**；⑤ **一张自有 MG 车型 2D 车图 + 天空 Hero**；⑥ **文字 Tab/分段/底部弹层/列表的细节统一**。做到 ①–④ 即“一眼 LeapMore”；⑤ 决定首页是否成立。

---

## 6. 建议实施方案（保持在 Flutter 内）与工作量

### 6.1 实施原则

1. **Clean-room 复刻**：只以本 spec 的 tokens/尺寸/交互描述为输入写 Dart，不复制 LeapMore 的 TSX/CSS/SVG/文案；不复用其截图/图片/标志。
2. **数据/逻辑不动**：只改 `lib/ui/**`、`lib/core/theme.dart`、`lib/app.dart`、`lib/models/app_settings.dart`、资产、测试与文档；`AppController`、服务层、协议层零改动。
3. **先主题后页面，先夹具后铺开**：先把 `AppColors`/`ThemeData`/通用组件/底栏做出来，在 2 个代表页（车辆 + 统计）校准，再批量迁移。
4. **风险开关**：毛玻璃可降级（低端机/减弱透明→实心白+阴影）；4 Tab 改造可先保留旧路由映射，避免一次性大爆炸。
5. **不引入重型依赖**：优先 `CustomPainter` + 现有 Flutter 能力；图标用自建字体或选择性引入；不引入图表库/3D/地图（首期）。

### 6.2 阶段拆分与工作量（1 名 Flutter 工程师）

> 估算单位：人日；S ≤ 1 天，M 2–3 天，L 4–6 天。**不含**车图/图标/品牌标等设计制作（另列平行资产）；含测试与视觉自检；假设工程师熟悉 Flutter 与现有 MG Go 代码。

| 阶段 | 内容 | 关键交付 | 估算（人日） |
|---|---|---|---|
| **P0 决策冻结** | 确认 4 Tab 方案；车图/图标/资产来源与授权；验收基线（截图/对比清单）；GPL 边界确认 | 决策记录 + 本 spec 冻结 | **S–M｜0.5–1** |
| **P1 设计底座** | 重写 tokens/`AppTheme`/`AppColors`；卡片/按钮/输入/开关/滑块/胶囊/弹层/选择器/Toast 基础组件；浅色优先 + 深色映射；图标集接入（先用自绘/Material 过渡） | 可复用设计系统 + 组件示例页（临时） | **L｜4–6**（tokens/主题 2–3 + 通用组件 1.5–2 + 图标接入 0.5–1） |
| **P2 壳与导航** | 4 Tab 落地（旧 5 页→4 页映射）；悬浮毛玻璃胶囊导航 + 指示器 + 拖动；`extendBody`/底部渐隐；Tab 横滑（`PageView`）；页面转场主题；隐藏底栏的二级页规则；返回键行为 | 新 Shell + 导航交互 + 路由映射 | **M–L｜3–4** |
| **P3 车辆 + 车况** | 天空 Hero（渐变、遮罩、标题/读数/刷新）；车图接入（透明 PNG/WebP；无图降级）；快捷操作/入口；双瓦片（真实数据：车况摘要/胎压/能耗，或玻璃入口卡）；车况二级页重绘；保留示例/隐私/只读声明 | 车辆首页 + 车况页 | **L｜4–6**（首页 3–4 + 车况 1–2） |
| **P4 统计** | 31px 标题；3 列卡片网格（宽卡/小卡/趋势卡）；图表重绘（圆角柱、折线、scatter/scrub 可选、迷你图、排名条不做）；月份选择器重做；5 子页改为横向分段或卡片分区；保留数据边界说明；可选编辑态（先不做） | 统计页 | **L｜4–6** |
| **P5 记录 + 我的** | 记录：顶栏文字 Tab（同步｜原始记录）、同步步骤卡、原始记录列表、JSON 弹层、左滑操作（复制/删除）；我的：资料块 + 分组列表 + 退出；应用外观（3 预览卡 + 色板 + 分段）；隐私/数据/关于/诊断子页；备份导入导出弹层 | 记录页、我的、设置子页 | **L｜4–6** |
| **P6 欢迎/登录/选车 + 收尾** | 欢迎/登录/风险确认/选车重绘；深色完整 parity；减弱动效/透明、对比度、44/48 触控、语义化；更新 `shell_test`/`energy_test`；重拍 17 张截图 + md5；`DESIGN.md`/`README` 更新 | 全量页面 + 测试通过 + 截图 | **M–L｜4–5** |
| **合计** | — | — | **≈ 24–34 人日（约 5–7 周）**；含约 15% 不确定性预留 |

**并行资产工作（非 Flutter，可外包/设计师）**：图标集自制 2–4 人日；MG 车型 2D 车图（3/4 前视、透明底、浅色棚拍风、1600×1000 以上、可选夜间版）2–4 人日；浅色品牌标/锁屏标 0.5–1 人日；合计约 5–9 人日。

**范围弹性**
- **最小“一眼 LeapMore”**（P0 + P1 基础 + P2 + P3 无车图 + P4 简化）≈ **10–14 人日**；适合先验证用户/团队观感。
- **完整首期**（上表）≈ **24–34 人日**。
- 若加入 B 级能力：2D 车图/3D（+10–25 人日，3D 可达 30+）、地图位置（+5–10 人日 + SDK/Key）、桌面小组件（+8–12 人日）、iOS 工程与原生玻璃 tab bar（+10–20 人日）——**不推荐纳入本次“UI 参考 LeapMore”范围**。

### 6.3 建议排期（串行，1 人）

```
Week 1      P0 决策 + P1 设计底座（主题/通用组件）+ 图标接入
Week 2      P1 收尾 + P2 Shell/导航/横滑/转场
Week 3      P3 车辆首页 + 车况（含车图接入）
Week 4      P4 统计（卡片网格 + 图表重绘）
Week 5      P5 记录 + 我的/设置
Week 6      P6 欢迎/登录/选车 + 深色 parity + 无障碍 + 测试/截图/文档
Week 7      缓冲：视觉走查修正、低端机毛玻璃性能、回归测试
```

**里程碑验收**：M1（Week 2）= 4 Tab 毛玻璃导航 + 主题在首页/统计可用；M2（Week 3）= 车辆首页可截图对标；M3（Week 4）= 统计对标；M4（Week 6）= 全部页面 + 测试 + 新截图；M5（Week 7）= 回归/打磨完成。

### 6.4 技术落地要点（建议给实现的 engineer）

- **兼容式迁移**：第一阶段保留 `AppColors` 的字段名但换值（`teal`→蓝、`orange`→黑、`cardBorder`→透明），这样 13k 行现有 UI 代码无需立即改完就能“变亮变蓝”；随后按页面重写组件并清理过时字段；避免一次性全局重命名造成 review 不可读。
- **主题只做浅色基准**：`ThemeData(brightness: light)` 从零定义组件主题；`dark()` 用同一结构 + 深色值；`AppColors.of(context)` 保持 API 不变（新字段可加 extension）。
- **背景**：在 `ShellPage` 外层或每页 `Scaffold` 里放 `WashBackground`（`DecoratedBox` + 多层 `RadialGradient`/`LinearGradient`，用 `Stack` + `Positioned.fill`）；二级页同样铺 wash，避免白底断裂；`Scaffold.backgroundColor = Colors.transparent`。
- **底栏**：`Scaffold(extendBody: true)` + `bottomNavigationBar` 之外更推荐 `Stack`（内容 `Positioned.fill`，底栏 `Positioned(left:18,right:18,bottom:safe+12)`）；这样 `BackdropFilter` 可以正确采样内容；`IndexedStack` 保留各页状态，Tab 横滑用 `PageView` 并和 `IndexedStack` 二选一（推荐 `PageView` + `AutomaticKeepAliveClientMixin`；非相邻页懒加载）。
- **车图**：`Image.asset('assets/car/mg07_front_light.webp')`，使用 `ShaderMask`/底部渐变将车图融入 wash；A/B 两套主题各一张或一张 + 夜间滤镜；统一从 `assets/car/` 读取，避免散落。
- **图表**：沿用现有数据模型与 `CustomPainter`；将 `AppTheme.teal/orange` 改由 `AppColors` 传入；新配色按 §1.2 统计色；`TextStyle` 统一 10–12px；柱宽 ≤ 19px、顶圆角 6、底 3。
- **测试**：先更新 `shell_test.dart`（4 Tab、无“车况/能耗/设置”独立 Tab、返回行为）、`energy_test.dart`（统计标题、卡片、图表文字、记录文案）；黄金截图测试可选（需字体固定，容易受平台差异影响，建议用真机/模拟器截图脚本代替，和现有 `design/screenshots` 流程一致）。

---

## 7. 资产风险与需自制资产清单

### 7.1 权利矩阵（先看清哪些绝不能碰）

| 资产 | 来源/位置 | 权利状态 | MG Go 能否直接用 | 替代方案 |
|---|---|---|---|---|
| LeapMore 源码（React/TSX/CSS/SVG/文案） | `/tmp/leapmore/app/src/**` | **GPL-3.0-only**（`LICENSE`、`package.json`） | **否**。复制进 MG Go 会构成衍生作品，需以 GPL-3.0 发布整个 MG Go 并提供源码，与项目现状冲突 | Clean-room：只按本 spec 的 tokens/布局/交互描述用 Dart 重写；不逐行翻译 CSS/TSX，不复制 SVG path、类名、文案 |
| L+ 标志 / LeapMore 名称 / 锁屏标 / 应用图标 | `icons/brand/leaplink-*.png`、`public/assets/leaplink-*.png` | 作者/商标类权利（不因 GPL 而可商用） | **否**（无论何种用途） | 使用 MG Go 现有自研 `MgGoMark`（`design/icon/`、`assets/icon/app_icon.png`），重绘浅色场景版本（圆角 11–14、轻投影、可加“MG Go”字标）；不使用“L+”或任何 LeapMore 字样/图形 |
| 零跑 C10 车图 / 3D 车模 / 车漆色板 / 渲染背景 / 演示图 | `features/appearance/c10-demo.png`、`paints/*.webp`、`public/viewer/*.webp`、车模云端资源 | 零跑汽车/项目资产（车图与 3D 模型很可能来自厂商或第三方，非 LeapMore 原创；项目未提供再许可） | **否** | ① 自行拍摄/渲染 MG 车型（需 MG/名爵授权，或按合规要求仅使用车主自有车辆照片并取得授权）；② 委托 3D/渲染原创；③ 无法取得授权时使用**中性抽象车形插画**并在页面标注“示意”，不得冒充真实车辆图；④ 联系 MG 官方获取媒体素材授权（留书面记录） |
| 座舱插画 | `public/cabin/two-row-*.webp`、`three-row-*.webp` | LeapMore 项目资产（GPL 代码库外的图片） | **否** | MG Go 无空调/座舱控制，**不需要**；若未来有座舱状态展示，自制 SVG/CustomPainter 或委托绘制 |
| 图标集（114 个 SVG path） | `app/src/ui/Icon.tsx` | GPL 代码；且逐 path 复制风险高 | **否** | 自制 24 网格线性图标（1.65 stroke，圆角端点）约 55–65 个；或采用 MIT/Apache 许可图标集（Lucide/Phosphor/Material Symbols）并保留 license 声明；建立 `docs/THIRD_PARTY_NOTICES.md` |
| 地图底图/轨迹 | 高德/Apple MapKit/`DemoRoads.tsx` | 地图服务商条款 + GPL | **否** | MG Go 无位置/轨迹数据，不做地图；如未来引入须申请高德 Key 并遵守其条款，`DemoRoads` 不可复用 |
| 主题色/统计色等数值 token | CSS/tokens | 数值型设计参数一般不受著作权保护（但整套 CSS 代码受 GPL 保护） | 可参考数值，**不复制代码** | 按本 spec 的取值在 Dart 常量中重写（独立表达） |
| 字体 | 系统字体 + Helvetica Neue/Arial | 系统字体；无内置字体文件 | 可沿用系统字体栈（不打包字体文件） | 不 bundle PingFang/Helvetica；`fontFamilyFallback` 用系统；数字 `Helvetica Neue`/`Arial` 在 Android 会回退，建议仅用 `FontFeature.tabularFigures()` |
| 截图 / 宣传图 | `docs/screenshots/*.png`、`overview.png`、`wechat-reward.png` | 项目/作者版权 | **否**（不得放入 MG Go 仓库/README/商店） | 改造完成后用 MG Go 自己的截图替换（`design/screenshots/`，更新 `md5.txt`）；LeapMore 截图仅作内部参考，不入库 |
| 文案（中文 UI 文案） | 各 TSX | GPL/作者版权 | 不整段照搬 | MG Go 保留既有术语（只读/示例数据/接口未提供/异常等），按自身语气重写；本 spec 中引用的短语仅用于分析 |
| 演示数据（C10、社区停车区、世纪公园等） | demo 数据/截图 | 项目数据 | **否** | 沿用 MG Go 自己的示例数据（MG07、VIN、沪A 等），不引入 LeapMore 的演示内容 |
| 第三方依赖 | React、Capacitor、TanStack、three、`hionic` 等 | 各自许可 | 不适用（Flutter 不引入） | 若新增 Flutter 包，记录版本/许可 |

### 7.2 必须自制/取得的资产清单（MG Go 交付前）

| # | 资产 | 规格/数量 | 用途 | 责任/工期（参考） | 验收 |
|---|---|---|---|---|---|
| 1 | **浅色品牌标/锁屏标** | 基于现有 MgGoMark：1024 图标 + 透明前景 + 浅色锁屏字标；圆角 11–14、轻投影；不出现“L+” | 启动/欢迎/页脚/图标 | 设计 0.5–1 人日；可复用现有 `tool/generate_icon.py` 扩展 | 与现有图标视觉一致；深/浅背景均可读；无 LeapMore 元素 |
| 2 | **MG 车型 2D 主车图** | 3/4 前视、透明底 WebP/PNG、≥1600×1000、浅色棚拍风；可选夜间版/深色版；配套小图（列表/选车） | 首页天空 Hero、选车卡、车况页 | 原创渲染/拍摄/委托：2–4 人日（含 3–5 轮修图）；**需先确认 MG 品牌/车型素材授权** | 透明边缘干净；与 wash 融合；在 390×844 与 360×800 下不裁切；标注“示意图”若为示意 |
| 3 | **自有线性图标集** | 约 55–65 个，24×24，1.65–1.8 stroke，圆头圆角；导航 4 个实心版；输出 TTF 图标字体（推荐）或 SVG | 全局图标 | 设计 2–4 人日 + 字体打包 0.5 人日 | 与 LeapMore 同风格但不逐 path 相同；建立名称映射表；许可自有 |
| 4 | 应用内插画/空态图（可选） | 空态、错误、欢迎页装饰 0–3 张；可用现有 CustomPainter 改造 | 空态/欢迎 | 0–2 人日 | 统一线性/淡彩风格，不复制 LeapMore |
| 5 | 浅色主题截图集 | 17 张（或按新 IA 重排）+ `md5.txt` | README / 交付证据 | 0.5–1 人日（脚本/手工） | 用 MG Go 示例数据、真机/模拟器拍摄；无 LeapMore 素材 |
| 6 | 图标/字体/第三方许可文件 | `docs/THIRD_PARTY_NOTICES.md` | 合规 | 0.5 人日 | 列出所用第三方图标/字体/包及许可 |
| 7 | （仅当后续做 3D）自有车模 | GLB，自研/委托，≤3MB，LOD2 | 外观页 3D | 10–20 人日 + 授权 | 仅在有明确授权与预算时启动；首期不做 |
| 8 | （仅当后续做地图）地图 Key 与合规 | 高德/其他 | 位置/轨迹 | 5–10 人日 + 账号/条款 | MG 当前无位置数据，**首期不做** |

### 7.3 合规与流程建议

1. **仓库卫生**：不把 `/tmp/leapmore` 的任何文件（源码、图片、截图、图标）复制进 `mg_go/`；文档中引用 LeapMore 仅限路径/事实描述。
2. **设计输入隔离**：以本 spec（tokens/尺寸/行为描述）作为实现输入；实现者不直接对照 LeapMore 源码逐行翻译；PR 审查关注“是否复制了 SVG path/CSS 片段/文案/资产”。
3. **声明措辞**：README/DESIGN 中写“视觉语言参考开源项目 LeapMore（GPL-3.0-only）的设计思路，界面、图标、车图与文案均独立实现，未复制其代码与素材”，并保留 MG Go 原有免责声明（非官方、只读、协议风险）。
4. **资产台账**：对车图、图标、字体、插画等建立来源/授权/制作人记录（`design/assets/` 或 `docs/ASSETS.md`），避免后续版权争议。
5. **GPL 触发红线**：若团队决定直接复用 LeapMore 任何代码（而非重写），则 MG Go 必须整体按 GPL-3.0 发布并提供对应源码——请 lead 明确否决或接受；本 spec 默认“不触发”。

---

## 8. 附录

### 8.1 证据索引（已阅读/查看）

- **文档**：`/tmp/leapmore/README.md`（功能/交互总述、4 Tab/横滑/侧滑返回/弹层下滑）、`/tmp/leapmore/app/README.md`（React/Vite/Capacitor/原生构建）。
- **截图（全部实际查看）**：`docs/screenshots/{vehicle,controls,climate,trips,trip-cards,charges,statistics,data-sources,widgets,overview}.png`；另对照 MG Go `design/screenshots/03-dashboard.png`、`15-dashboard-light.png`。
- **样式源码**：`theme.css`（912 行）、`app.css`（1077 行）、`ui/surfaces.css`（323 行）、`ui/iosMotion.css`、`ui/pageTransition.css`、`ui/picker.css`、`features/vehicle/home.css`（489 行）、`features/records/{records,stats,detail}.css`、`features/settings/settings.css`、`features/appearance/modelSettings.css`、`features/vehicle/widgets.css`、`features/account/account.css`。
- **组件/页面源码**：`App.tsx`（404 行）、`ui/{SlidingSelector,components,Icon,Picker,WebGlassRefraction,useIosGlassNavigation,useTabSwipe,useSwipeBack,useSheetSwipe,usePageScroll,pageNavigation}.tsx/ts`、`features/vehicle/{Home,VehicleControl,pages,Tires,HomeClimate,QuickControls}.tsx`、`features/records/{pages,Energy,RecordSummary,Trend,RecordRow,energyCards}.tsx/ts`、`features/settings/{pages,SettingsPage}.tsx`、`features/appearance/pages.tsx`、`features/account/pages.tsx`、`data/recordPeriod.ts`、`data/preferences.ts`、`features/context.tsx`。
- **构建/依赖**：`app/package.json`、`scripts/native.mjs`、`icons/`、`app/public/`、`native/{android,ios,harmony}` 文件清单。
- **MG Go**：`README.md`、`docs/DESIGN.md`、`docs/TEAM_SPEC.md`、`lib/core/theme.dart`、`lib/app.dart`、`lib/models/app_settings.dart`、`lib/ui/pages/{shell,dashboard,status,energy,records,settings,welcome,login,vehicle_picker}_page.dart`、`lib/ui/widgets/{common,status_widgets,energy_widgets,charts}.dart`、`test/ui/{shell,energy}_test.dart`、`pubspec.yaml`、`design/screenshots/`。

### 8.2 建议的 Flutter token 草案（与 MG Go 现有 `AppColors` 字段对齐，供 P1 直接使用）

> 仅为规格建议，不是最终代码；命名沿用 MG Go 现有字段以降低迁移成本；`textFaint` 为 LeapMore 未明确定义的衍生值，已按对比度估算，实现时用对比度工具复核。

| `AppColors` 字段 | 浅色（LeapMore 映射） | 深色（LeapMore 映射） | 说明 |
|---|---|---|---|
| `backgroundDeep` | `#EFF3F8`（+ shell 用 `tab-wash` 渐变） | `#13191F` | 页面底 |
| `panel` | `#FFFFFF` | `#202831` | 弹层/面板 |
| `card` | `#FFFFFF` | `#202831` | 卡片 |
| `cardHi` | `#F3F6F9` | `#2C3743` | 弱块/输入底 |
| `cardBorder` | `透明`（改用阴影） | `#35414D`（或透明） | 描边弱化 |
| `teal`（语义→accent） | `#286BB5` | `#8AC0FA` | 主强调/按钮/选中 |
| `orange`（语义→ink） | `#192632` | `#EDF3F8` | 关键数字改为墨黑；暖橙仅保留给 `warning` |
| `textPrimary` | `#192632` | `#EDF3F8` | 主文字 |
| `textMuted` | `#5E6E7F` | `#AEBDCA` | 次文字 |
| `textFaint` | `#7F8E9C`（衍生） | `#7E8E9D`（衍生） | 弱文字（需 ≥4.5:1） |
| `success` | `#228360` | `#76D3A7` | 成功/充电 |
| `warning` | `#B26A00`（原 `#ffa600` 在白底对比不足） | `#FFA600` | 警示（正文用更深的 ink） |
| `danger` | `#DB4437` | `#DB4437` | 错误/危险 |
| `grid` | `#E8EDF1` | `#35414D` | 图表网格/分割 |
| `navBackground` | 透明（用玻璃层） | 透明（用玻璃层） | 底栏由 `GlassNavBar` 自绘 |
| `chipBackground` | `#F3F6F9` | `#2C3743` | 胶囊/标签底 |
| 新增 `navActive` | `#096BD7` | `#8AC0FA` | 底栏选中 |
| 新增 `iconOutline` | `#344353` | `#D4DFE9` | 线性图标 |
| 新增 `navGlass` / `glassRim` | `#FFFFFF` 90–95% / 白 50% | `#1F252D` 95% / 白 18% | 底栏玻璃 |
| 新增 `shadowCard` | `0 1px 3px 12% #253D57, 0 7px 18px -3px 15% #253D57, inset 0 1px 0 70% #FFF` | 对应深色阴影 | 卡片阴影 |

> 说明：LeapMore 的 `--nav-glass` 在浅色实际为 `rgba(248,250,253,.95)`（`theme.css:244`），但 `.nav-glass` 玻璃版为 `#ffffffad` 渐变 + blur；Android 轻量版为 `#ffffff` 渐变。实现时以“模糊 16–18px + 白 85–95% 渐变 + 内高光 + 轻阴影”为准。

### 8.3 验收清单（建议并入 QA）

**视觉**
- [ ] 浅色为默认观感：页面底色是雾蓝 wash（非纯白），底部有 `tab-floor` 渐隐，无纯黑/纯白硬切。
- [ ] 白卡无描边；阴影轻且有两层 + 顶部内高光；卡片圆角按类型（18/23/16/26）而非一律 24。
- [ ] 关键数字为 `#192632` 墨黑、tabular、大字号；单位小且灰；强调色只用于蓝（主）+ 绿/橙/紫（语义）。
- [ ] 4 Tab 底栏为悬浮胶囊（左右 18、底 16+safe、高 64、999 圆角），选中蓝 `#096BD7`，选中镜片可随点击/拖动滑动；内容从底栏下透出。
- [ ] 顶栏标题 31/650/-1px；图标为线性（1.65 stroke 风格）；无 Material ripple 水波（改缩放/透明度）。
- [ ] 首页天空渐变 + 车图（或明示的降级方案）+ 4 圆钮 + 双瓦片 + 入口 + 说明；无车图时须有明确降级设计与验收同意。
- [ ] 统计为 3 列卡片网格（大/小/图表），圆角柱顶 6/底 3，未选灰/选中深；无数据卡不伪造。
- [ ] 记录/我的/设置为 LeapMore 列表与弹层风格；我的为无卡分组列表；JSON 弹层、备份弹层、导入弹层均重绘。
- [ ] 深色完整对照（非简单反色）：深蓝 Hero、深色玻璃、`#8AC0FA` 强调、`#13191F` 底。
- [ ] 未出现任何 LeapMore 的 L+ 标志、车图、图标、截图、文案、CSS/SVG 代码。

**交互/可用性**
- [ ] 底栏点击切换 + 横滑切换；滚动位置保留；二级页隐藏底栏并可返回；Android 系统返回键：非车辆 Tab → 车辆；二级页 → 上一级。
- [ ] 底部弹层支持：点遮罩关闭、下拉关闭、Android 返回关闭、键盘避让；危险操作不误触关闭。
- [ ] 左滑操作（若做）不与纵向滚动冲突；有“复制/删除本地记录”时二次确认。
- [ ] 44/48px 触控目标；对比度达 WCAG AA（正文 ≥4.5:1，大号 ≥3:1）；深浅色均检查。
- [ ] `disableAnimations`/减弱动效下无位移动画；减弱透明下无 blur，退化为实心白+阴影；低端机帧率抽检（首页滚动/底栏 blur）。
- [ ] 示例数据、隐私模式、只读声明、真实登录风险提示（默认关闭）全部保留且醒目。
- [ ] 空态/加载/错误/离线缓存/无权限（接口未提供）状态均有设计；不出现“假行程/假地图/假电费”。
- [ ] `flutter analyze` 0 error；`flutter test` 全绿；`shell_test`/`energy_test` 已按新 IA 更新；无 golden 之外的脆弱断言。
- [ ] README/`docs/DESIGN.md`/`design/screenshots` 更新；`THIRD_PARTY_NOTICES` 如涉及第三方素材已补齐。

### 8.4 待 lead / 产品确认的开放问题

1. **4 Tab 还是 5 Tab**？（推荐 4 Tab；若保留 5 Tab，导航/横滑/测试/截图策略需重定，且“与 LeapMore 一致”打折。）
2. **车图策略**：MG 车型 2D 素材能否获得授权/委托制作？若不能，是否接受“无车图 + 天空 Hero + 抽象车形插画”的降级首页？
3. **图标策略**：自建图标字体（2–4 人日 + 设计）还是先用 Material Rounded 过渡以换取更短周期？（自建才接近 1:1。）
4. **默认主题**：改为 `浅色` 还是 `跟随系统`？老用户的 `dark` 偏好是否保留（推荐保留，不改已有用户选择，只改新装默认）？
5. **“记录”页形态**：`同步 ｜ 原始记录` 文字 Tab，还是单页分区？原始 JSON 弹层是否保留等宽字体与复制功能（应保留）。
6. **统计子页**：保留 5 个能耗子页（以分段/横滑切换）还是按 LeapMore 合并成卡片网格 + 趋势卡？建议保留内容分区但视觉统一到卡片网格。
7. **范围**：首期是否只做 Android（当前工程现状）？是否明确把 3D/地图/小组件/iOS 列为“不做”？
8. **法务**：是否需要在 README 加入“视觉参考 LeapMore、代码与素材独立实现”的声明并留存资产授权记录？

---

*文档结束。文中所有 LeapMore 事实均来自 `/tmp/leapmore`（0.2.5 / Build 43）源码、README 与 `docs/screenshots` 实看；MG Go 事实来自 `mg_go/` 当前代码与 `design/screenshots`。工作量与优先级为研究建议，最终范围由 lead 决策。*
