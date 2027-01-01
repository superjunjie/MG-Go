# MG07 `queryMappingData` 车况字段字典与有效字段提取

> 面向开发者的整体接入指南（登录、令牌交换、请求/响应示例与能耗接口）见 [DEVELOPER_GUIDE.md](DEVELOPER_GUIDE.md)；本文是车况字段的完整字典。

> 适用车型：**MG07（国内版，纯电，斑马 / Z-One 车联网平台）**。
>
> 接口：`POST https://app-vc.z-onesoft.com/biz/cvl/digitalMapping/queryMappingData`
>
> 请求体：`{"vin":"<VIN>"}`，请求头另带 `vin: <VIN>` 及 Zone 签名头。只读接口，返回的是**平台最近一次缓存的车况快照**，不是每次请求都实时唤醒车辆采集。
>
> 样本来源：用户提供的真实响应（`code=200`，快照主更新时间为 `2026-12-30 23:03:17 ~ 23:03:25` 北京时间）。本地验证入口为 `http://127.0.0.1:8791/`（本仓库 `mg_go/web-verify` 只读验证台）；撰写本文时验证台处于未登录空闲状态，本文未重新登录、未调用任何上游接口、未做任何控车操作。
>
> 隐私说明：样本中的精确经纬度在本文中只保留到约 0.001° 并标注为约值；VIN、账号令牌等不在本文出现。

---

## 1. 研究依据与结论可信度

### 1.1 反编译来源

除对照本仓库 `mg_go/lib/services/normalize/status_parser.dart` 与协议文档外，本文静态反编译了应用宝当前分发的官方 **MG Live 2.3.1** Android 安装包（包名 `com.saicmotor.mg`，构建时间 2026-12-09，应用宝页面标注文件 MD5 `E96646A372DA1DC6F2D48FEA6F21CE8F`）：

1. APK 外层 `classes.dex` 是网易易盾 `libNetHTProtect.so` 加固壳，原始 20 个 DEX 依次拼接在偏移 `0xdd40` 之后；按各 DEX 头部 `file_size` 无损切出后用 jadx 1.5.7 反编译（纯离线静态分析，未安装运行该 APK）。
2. 接口返回的核心数据类确认为 `com.zone.tsp.atomic.model.vehicle.VehicleMappingDateBean`，该类共 **144 个字段**；网络响应经 `SingleController.formatVehicleStatusWrapper`（jadx 方法名为 `a`）逐字段拷贝为 `VehicleStatusWrapper`，再供原生首页、详情页、冰箱页和桌面小组件消费。
3. 业务含义与状态码交叉核对自以下官方类及资源表（`strings.xml`、drawable selector）：
   - `VehicleStatusWrapper`、`SingleController`、`VehicleStatusUtil`
   - `VehicleStatusConstants`、`VehicleStateValue`、`VehicleConstants`、`VehicleComponentType`
   - `VehicleInfoAC / Basic / Door / Fridge / HVBattery / HVCharge / Lock / Period / RVC / Seat / Window`（用于核对业务分组与模型中的 `*_updateTime` 字段）
   - `VehicleHomeFragment`、`VehicleHomeViewModel`、`VehicleDetailStateActivity`、`VehicleMiniFridgeActivity`、`VehicleElectricStateView`、`VehicleWisdomTemperatureViewModel`、`VehicleWisdomTemperatureFragment`、`vehicle/ui/control/a`、`vehicle/utils/o`、`CoordinateTransformUtil`
   - Flutter 充电/能量中心模块 `zone_power_center`、`saic_flutter_power_center` 的字符串与符号信息（用于确认预约时间窗、充电/放电提示等上下文）。

### 1.2 可信度标记

| 标记 | 含义 |
|---|---|
| **✅ 确认** | 官方代码分支、常量名、枚举文案或资源字符串直接确认 |
| **🔵 基本确认** | 官方数据类确认归属分组，缩写含义明确（如 `fl/fr/rl/rr`、`Lvl`、`Tem`、`Posn`），细节枚举未全部展开 |
| **🟡 推断** | 按命名和行业惯例推断，或仅由单一时间点样本交叉印证；不要当成完整协议常量表硬编码 |
| **⛔ 忽略/慎用** | MG07 无对应硬件、官方无效占位值，或只是原始有效位/内部诊断字段 |

### 1.3 字段规模统计

样本 `data` 共 **275 个键**：

- **149 个非 `_updateTime` 后缀字段**：
  - **141 个**与官方 `VehicleMappingDateBean` 精确同名（包括 `IsConnectedUpdateTime` 等）；
  - **8 个**不在该 Bean 中，由接口额外下发：`appVer`、`digitalVer`、`soaVer`、`bmsBattNoFuChargReq`、`ldspcOpenSts`、`frgtRmndrReq`、`wndOpenAppRmn`、`IsConnected`。其中 `ldspcOpenSts` 在官方 `VehicleStatusConstants` / 蓝牙心跳逻辑里有明确定义，属于**有效补充字段**；`IsConnected` 与 Bean 内的 `isConnected`（小写 i）存在大小写差异。
  - 官方 Bean 中另有 3 个字段在本次响应未出现：`IAMOnlineTime`、`IsIAMOnline`、`isConnected`（小写 i）。
- **126 个严格以 `_updateTime` 结尾的字段**：
  - 每个都对应一个业务字段的最后更新时间，**没有孤立的 `_updateTime` 键**（`IsConnectedUpdateTime` 不以 `_updateTime` 结尾，因此计入业务字段）；
  - 149 个业务字段中有 **23 个没有配套 `字段名_updateTime`**，完整精确名单见附录 A.2。

---

## 2. 外层响应与通用命名规则

### 2.1 外层 envelope

| 字段 | 样本值 | 含义 |
|---|---|---|
| `code` | `200` | 业务状态码。本接口 `200` 表示成功（与 HTTP 状态码区分判断）。 |
| `message` | `"成功"` | 业务提示文案。注意部分其他 Zone 接口用 `msg` 而非 `message`。 |
| `data` | 对象 | 车况扁平字典，本文核心内容。字段是“平台信号映射名”扁平铺开，不是 `VehicleStatus` 那种嵌套分组。 |
| `extraData` | `{}` | 扩展数据容器；本次为空对象，无业务信息。 |

### 2.2 命名缩写速查

| 缩写 | 含义 | 示例 |
|---|---|---|
| `Sts` | Status，状态（多为枚举整数） | `bmsChrgSts` 充电状态 |
| `Posn` / `Pos` | Position，位置/开度/挡位 | `flWinPosnSts` 车窗开度、`trShftLvrPos` 挡位 |
| `Lvl` | Level，档位/等级 | `flSeatHeatLvl` 主驾座椅加热档位 |
| `Tem` | Temperature，温度 | `acInCarTem` 车内温度 |
| `Prs` | Pressure，压力（胎压） | `flTirePrs` 左前胎压 |
| `Rmn` / `Rmnng` | Remain / Remaining，剩余 | `chrgngRmnngTime` 剩余充电时间 |
| `Rng` / `DrvngDist` | Range / Driving Distance，续航/里程 | `vehElecRng` 纯电续航 |
| `Chrg` / `DsChrg` | Charge / Discharge，充电 / 放电 | `bmsChrgSts`、`bmsDsChrgSpRsn` |
| `Crnt` / `Crn` / `Vol` | Current（电流）/ Current 缩写变体 / Voltage（电压） | `bmsPackCrnt`、`bmsPackVol` |
| `V`（末尾独立后缀） | Validity，信号有效位/质量位（非电压） | `bmsPackVolV` 电池包电压有效位 |
| `Abot` / `Sp` | Abort（中止原因）/ Stop（停止原因） | `rmtACAbotRsn`、`bmsChrgSpRsn` |
| `Rmt` | Remote，远程功能状态或远控回执 | `rmtACSts` |
| `App` | 与 App 远程控制/提示相关的状态或标志 | `flWndOpenAppRmn`、`rainClsWndAppMsg` |
| `HldFdgeAftLck` | Hold Fridge After Lock，**锁车后冰箱保持开启（离车冰箱恒温）** | `hldFdgeAftLckWorkSts` |
| `Fdge` / `Fridge` | Fridge，车载冰箱 | `rmtFdgeTripBookWorkingSts` 冰箱预约 |
| `Ofbd` / `Onbd` | Off-board（车外，即直流快充桩侧）/ On-board（车载充电机，交流慢充侧） | `bmsOfbdChrgrOtptVol` 快充输出电压 |
| `fl` / `fr` / `rl` / `rr` | 前左 / 前右 / 后左 / 后右（轮胎、车窗、车门） | `flTirePrs` 左前胎压 |
| `fl` / `fr` 座椅 vs `secRow` / `thrdRow` | 主驾 / 副驾（前排左右）/ 二排 / 三排 | `secRowLSeatVentLvl` 二排左通风 |

### 2.3 时间戳与“数据新旧”规则

1. 所有 `*_updateTime`、`UpdateTime`、`OnLineTime`、`OffLineTime` 都是 **Unix 毫秒时间戳**（数值型），时区显示按本地时间转换即可。
2. 业务字段的 `_updateTime` 表示**该信号上次被车端上报/平台刷新**的时间，不一定意味着值发生了变化。车端周期性整包上报时，一批字段的 `_updateTime` 会完全相同（本样本 95 个字段同为 `1798642997333`）。
3. 不要把 `UpdateTime`（平台快照/连接记录最新刷新时间）直接当成每个业务字段的新鲜度。**做展示或告警时必须检查对应业务字段自己的 `_updateTime`**：
   - `chrgngRmnngTime = 27` 的更新时间停在当天 `07:13:07`，而当前 `bmsChrgSts=0`（未充电）——这 27 分钟是早晨充电留下的旧缓存，**不能当成“还剩 27 分钟充满”展示**。
   - `rmtFindMyCarExecutionResp = 1` 的更新时间停在 `2026-12-12 13:40:00`——18 天前的寻车结果，**不代表现在正在闪灯鸣笛**。
   - `latitude1/longitude1` 等 6 个坐标值停在 `2026-12-30 14:38:34`，比主车况时间早约 8.4 小时。
4. 字符串型 `timestamp` / `timestamp1` 是定位信号自带的时间字段（样本为字符串 `"0"`，占位/无效），与平台毫秒时间戳不是同一概念。

---

## 3. 关键枚举速查表（官方代码核对）

### 3.1 车锁 `vehLckSts`（样本 `3`）

官方蓝牙心跳 `onHeartbeat` 把原始值映射到 `BluetoothVehicleState`（其中 `UNLOCKED=3`、`LOCKED=4`）：

| 原始值 | 官方逻辑归类 | 业务含义 |
|---|---|---|
| `0`、`1` | `carDoorLockedState = UNLOCKED`，首页车锁按钮 `CommandState.ON`（selector 的 `state_selected=true` 分支显示解锁图标 `icon_unlock_selected`） | **已解锁**。`VehicleStateValue` 与 `LockMode` 常量均命名 `0/1 = UNLOCKED`。 |
| `2`、`3`、`4` | `carDoorLockedState = LOCKED`，首页按钮 `CommandState.OFF`（`state_selected=false` 显示普通闭锁图标 `icon_lock_normal`） | **上锁/锁定组**。本样本 `vehLckSts=3` 对应实车已锁常态；`2/4` 的具体细分文案官方未写常量名，工程上可将 `0/1` 判为解锁、其余按已锁处理。 |

> 注意：官方小组件代码 `VehicleStatusUtil` 有一句 `isLock = [0,1].contains(vehLckSts)`，与上述首页按钮、selector 图标和蓝牙映射相反，属于官方小组件里的命名或逻辑瑕疵。第三方实现**不要照抄这句**，建议用“`vehLckSts in {0,1}` → 解锁”。

### 3.2 充电状态 `bmsChrgSts`（样本 `0`）——与本地 `mg_go` 现有代码有重要差异

以下来自官方 `VehicleElectricStateView.a(int)` 的 `switch` 分支与 `strings.xml` 实际文案，以及 `VehicleHomeFragment` 的组合判断：

| 值 | 官方首页显示文案 / 处理 | 备注 |
|---|---|---|
| `0` | 空字符串（不显示充电状态角标） | 未充电（本样本），`isCharging=false`。 |
| `1`、`10` | **“充电中”** | 首页明确用 `value == 1 \|\| value == 10` 判定正在充电。 |
| `2` | **“充电已完成”** | 充电完成态，不应算正在充电。 |
| `3` | **“涓流充电中”** | 另有一个特殊兜底：当 `bmsChrgSts` 为 `1/10`、`chrgngRmnngTime == 0` 且 `chrgngRmnngTimeV == 0` 时，官方首页临时用 `3` 走显示分支。 |
| `4`、`8` | **“充电中止”** | 故障/中止图标。 |
| `5`、`6` | 空字符串，且图标资源 ID 为 `0` | 官方默认分支未给文案，不要按充电中处理。 |
| `7` | **“已连接未充电”** | 插枪未充。 |
| `9` | **“充电已预约”** | 预约状态也会直接体现在 `bmsChrgSts=9`。 |
| `11` | **“放电枪已连接”** | 对外放电相关。 |
| `12`、`16` | 空字符串（`switch` 落到 `default` 返回 `""`）；`12` 在首页充电进度判断里也不属于充电态 | 不要当成普通充电中。 |
| `13`、`20` | **“放电中”** | 两者都显示 `status_discharging`（放电中），不是充电。 |
| `14` | **“放电中止”** | 故障/中止图标。 |
| `15` | **“放电结束”** | |
| `17` | **“电池预热中”** | 电池加热。 |
| `18` | **“电池校准中”** | |
| `19` | **“桩端供电中”** | |

> ⚠️ **对当前仓库 `mg_go` 的修正提示**：`lib/services/normalize/status_parser.dart:2242` 目前把 `{1, 3, 10, 12, 13}` 全当作 `isCharging = true`。按官方反编译结果，`13`（以及 `20`）是**放电中**，`12` 不是首页充电中状态，`3` 是涓流充电中，`2` 是已完成。更合理的纯电充电判定是 **`{1, 10}` 为常规充电中（展示层如需包含 `3` 涓流可另列状态）**，`7/9/2` 单独区分，`11/13/14/15/20` 归入放电域。另外 `reserChrgSts` 与 `bmsChrgSts=9` 是两套不同字段，不要混为一谈。

### 3.3 胎压与胎温

- 四个胎压字段：`flTirePrs`（左前）、`frTirePrs`（右前）、`rlTirePrs`（后左）、`rrTirePrs`（后右）。
- **单位与换算（✅ 官方代码确认）**：`VehicleDetailStateActivity.a(Long tirePressure)` 计算 `tirePressure / 100` 并格式化 `%.1f`，标签资源 `zone_vehicleui_state_text_pressure_unit` 值为 **`Bar`**。因此：
  - 原始值数值上等于 **kPa**（等价于 `0.01 bar`）；
  - `bar = raw / 100`，`kPa = raw`；
  - 官方页面只显示 1 位小数：样本 `flTirePrs=252` → `2.52 bar`（页面显示 `2.5 Bar`）；其余 `256` → `2.56 bar`（页面显示 `2.6 Bar`）。自家 UI 显示 2 位小数更精确。
- 四个胎压状态字段 `flTireSts` / `frTireSts` / `rlTireSts` / `rrTireSts`（✅ 确认）：

| 值 | 官方提示文案 |
|---|---|
| `0` | 正常（官方警告标志为 `tireSts > 1`，所以 `0` 和 `1` 都不亮警告色） |
| `1` | 未给出文字提示、不标红（可能为初始/未知态） |
| `2` | 胎压低 |
| `3` | 轮胎漏气 |
| `4` | 胎压高 |
| `5` | 胎温高 |
| `6` | 胎压不平衡 |
| `7` | 胎压传感器电量低 |

- 四个胎温字段 `*TireTem`：单位 **℃**。样本 `18 / 16 / 16 / 16` ℃。

### 3.4 车门、前备箱、后备箱、车窗

| 字段族 | 官方值与含义 |
|---|---|
| `flDoorOpenSts` / `frDoorOpenSts` / `rlDoorOpenSts` / `rrDoorOpenSts` | 官方 `VehicleStatusConstants`：`0` 关闭；`1` 无法检测门未关严状态（`CantDetectDoorAjarStatus`）；`2` 门未关严（`Ajar`）；`3` 车门打开（`Open`）。详情页代码对 `!= 0` 显示门开图标，但严格业务上建议 `0` 关闭、`2/3` 开启、`1` 未知/不可用。 |
| `bntOpenSts`（前机盖/前备箱，`bnt` = bonnet） | 官方常量 `BntOpenStsMode`：`0` 关闭（`BONNET_CLOSED`）、`1` 开启（`BONNET_OPEN`）、`2` 开关断开/信号断开（`BONNET_SWITCH_DISCONNECT`）。 |
| `ldspcOpenSts`（本响应额外下发字段） | 官方常量 `LdspcOpenStsMode`：`0` 关闭、`1` 开启；蓝牙心跳里被直接映射为 `trunkDoorState`（后备箱门状态），即 **Loadspace/行李舱盖开启状态**。`pwrLftgtSts` 更详细地描述电动尾门状态，两者可互相校验。 |
| `pwrLftgtSts`（电动尾门状态） | `0` 关闭；`1, 4, 5, 6` 官方枚举文案为已开启类状态；`2` 枚举文案为“后备箱-关闭执行中”；`3` 为“开启执行中”。官方首页/小组件把 `1~6` 全部视作非关闭（图标显示开启），只把 `0` 当全关。 |
| `pwrLftgtPosn` | 电动尾门开度位置（推断百分比，`0` 为关闭）。Bean 类型为 `Double`，官方 Java 页面未直接使用，单位按命名推断为 `%`。 |
| `rmtSlientUnlckSts` | 后备箱/车门“远程静默解锁”状态回执（Silent Unlock）：官方在后备箱按钮状态里用 `== 1` 表示静默解锁生效。 |
| `rmtPwrHoodSlientUnlckSts` | 前备箱（前机盖）静音解锁状态：`1` 表示前备箱解锁提示态（官方 `VehicleStateValue.HOOD_UNLOCKED = 1`）。 |
| `*WndOpenSts`（4 个车窗） | 官方常量：`0` 关闭（`close`）、`1` 未完全关闭（`notFullyclose`）、`2` 通风（`Aeration`）、`3` 未知（`Unknown`）。原生首页/详情页实际主要用 `*WinPosnSts` 数值判断。 |
| `*WinPosnSts`（4 个车窗开度） | 单位 `%`（官方 `Double`）。官方按钮/小组件阈值：四窗最大值 `<= 3` 视为全关；`> 3` 且 `<= 23` 视为微开/通风（`10072` 一键通风态）；`> 23` 视为车窗明显开启（`10070`）。工程上建议 **`<= 3` 视为关闭、`> 3` 视为未关严**。 |
| `*WndOpenAppRmn` 与 `wndOpenAppRmn` | 车窗远程操作相关的 App 提示/剩余标志（官方 `VehicleInfoWindow` 有前四个独立字段，原生首页 UI 未直接调用 getter）。🟡 具体 `0/1` 业务文案未确认，展示车窗开关状态优先用 `*WinPosnSts`。 |
| `rainClsWndAppMsg` | 雨天关窗 App 提示消息/标志（Rain Close Window App Message）。`0` 无提示；非零为雨天关窗提醒状态码（🟡 具体枚举未展开）。 |
| `srfSsdPosnSts` | 平台通用代码中的遮阳帘开度（Sunroof Sunshade Position Status），通用按钮逻辑为 `4~100` 开启、`0~3` 关闭、其余归关闭态。⛔ **MG07 没有遮阳帘配置**，本样本恒为 `255`（无效值），且它的 `_updateTime` 与一组冰箱旧数据完全相同（平台映射槽位残留），**MG07 应用中应直接忽略**。 |

### 3.5 空调、座椅与舒适功能

| 字段族 | 官方值与含义 |
|---|---|
| `rmtACSts` | `0` 空调关闭（`AC_OFF`）；`1`、`2` 空调开启的普通/运行态（智慧场景页 `1~5` 均判“已开启”，其中 `2` 允许调温，`0/1/3/4/5` 提示当前状态不支持调温）；`3` **极速降温**（`AC_ON_LOTS` / `AC_MAX_COOL`）；`4` **极速升温**（`AC_ON_HITS` / `AC_MAX_HEAT`）；`5` **除霜**（代码 `AC_DEFROST` 分支判断 `rmtACSts == 5`）。本样本 `0` = 关闭。 |
| `rmtACAbotRsn` | 远程空调中止原因（Remote AC Abort Reason）。`0` 正常/无中止原因；非零为具体中止原因码（🟡 具体码表未在原生层展开）。 |
| `acAPPDrvrTemDspCmd` | App 驾驶员侧空调设定温度显示命令值，单位 **℃**，步进通常 `0.5`（本样本 `21.5` ℃）。 |
| `acInCarTem` | 车内温度，单位 **℃**（样本 `16.5` ℃，与官方 App 截图“车内温度 16.5°C”一致）。 |
| `acAmbtTem` | 车外环境温度（Ambient Temperature），单位 **℃**（样本 `15` ℃）。 |
| `rmtHtdRrWndSt` | 远程后风挡加热/除雾开关状态（Rear Window Heating）：`0` 关、`1` 开（官方 `AC_DEFOG` 菜单判断 `== 1`）。 |
| `rmtHtdRrWndAbotRsn` | 远程后风挡加热中止原因：`0` 无异常/无中止原因，非零原因码未展开。 |
| 12 个座椅加热/通风 `*SeatHeatLvl` / `*SeatVentLvl` | 官方 `VehicleWisdomTemperatureViewModel.a(...)` + `CommandIntensityLevel`：`0` 关闭、`1` 低档位（`LOW`）、`2` 中档位（`MIDDLE`）、`3` 高档位（`HIGH`）。`fl` 主驾、`fr` 副驾、`secRowL/secRowR` 二排左右、`thrdRowL/thrdRowR` 三排左右。本样本全为 `0`。 |
| `swHtngReqDspCmd` | 方向盘加热请求/显示命令（Steering Wheel Heating Request Display Command）：`0` 关闭，`1/2/3` 开启（智慧场景判断非 0 即开；在强度枚举里 `1/2/3` 也对应低/中/高）。 |
| `rmtStrgWhlHeatCmpResp` | 远程方向盘加热响应/完成状态（官方模型有字段，原生 UI 未展开；样本 `null`）。🟡 |
| `rvsSts` / `rvsAbotRsn` | 远控子业务执行状态与中止原因码（`Abot` = Abort；样本分别为 `0` 和 `14`，其中 `rvsAbotRsn=14` 的更新时间是 `2026-12-29 20:44:21`，属于历史残留原因码）。官方 Java 页面仅透传，🟡 不建议据此做用户提示。 |

### 3.6 预约充电时间与冰箱枚举

1. **预约时间字段是“开始时间 + 结束时间”窗口，且原始小时按 UTC 下发（✅ 反编译确认）**：
   - Flutter 充电页字符串包含 `"开始时间"`、`"结束时间"`、`"开始时间与结束时间不能相同"`、`"开始时间与结束时间需大于5min"`，以及 `"预约时间开启后，在预约充电前提满足情况下，每天生效"`。
   - `SingleController.a(Long hour)`（内部日志名 `getDefaultZoneTime`）对 `reserStHour` 和 `reserSpHour` 都执行：**`本地小时 = (原始小时 + 设备时区偏移小时) mod 24`**。中国时区 `rawOffset = +8`。
   - 因此：
     - `reserStHour` / `reserStMinute` = 预约窗口**开始**小时/分钟（`St` = Start），原始为 UTC 小时；
     - `reserSpHour` / `reserSpMinute` = 预约窗口**结束/停止**小时/分钟（`Sp` = Stop/End，不是“出发时间”），原始为 UTC 小时；
     - 本样本原始 `15:00 ~ 23:00`，换算成北京时间是 **当天 23:00 ~ 次日 07:00**（跨午夜窗口）。直接拿 `15:00` 显示给中国用户会错 8 小时。
   - `reserChrgSts` = 预约充电状态码（样本 `3`），🟡 官方原生代码仅透传，未给出 `3` 的文案常量，建议只保留原值。
2. **车载冰箱枚举（✅ 来自 `VehicleMiniFridgeActivity`、`MiniFridgeMode`、`MiniFridgeState`）**：
   - `fridgePowerActrSts`：`0` 关闭，`1` 开启（`MiniFridgeState.STATE_ON = 1`）。
   - `fridgeModeActrSts`：`1` 制冷（调节范围 `-6 ~ 15℃`，默认 `0℃`），`2` 制热（调节范围 `35 ~ 50℃`，默认 `40℃`）。关闭或数据未下发时可返回 `null`（本样本即为 `null`）。官方枚举里 `MINI_FRIDGE_MODE_NONE` 的 `value` 也写成了 `1`，实际代码只按“是否等于 2”区分制热、否则制冷，因此第三方按 `1=制冷、2=制热` 处理即可。
   - `fridgeSetTempActrSts`：无分区（单温区）目标温度（℃）；关闭冰箱时返回历史/占位值（样本 `-10`），冰箱关闭时不应展示为当前制冷温度。
   - `fridgeActualTempActrSts`：冰箱当前实测温度（℃）；同样受开关状态影响，样本为 `-10`。
   - `fridgeTemRoomSts`：冰箱温区数量/分区配置状态，官方日志直接称为“冰箱温区数量 `fridgeTemRoomSts`”。代码判定**双温区显示**的条件是 `fridgeTemRoomSts == 2` 且 `fridgeTemLeftAreaSetSts != 127`。
   - `fridgeTemLeftAreaSetSts` / `fridgeTemRightAreaSetSts`：左区/右区目标温度设定状态；样本冰箱关闭为 `0`。**`127` 是特殊无效/不可用值**（官方代码显式检查 `== 127` 后禁用分区显示）。
   - `fridgeDoorOpenActrSts`：`0` 门关闭、`1` 门打开（🟡 命名直译，本样本 `0`）。注意它的 `_updateTime` 停在 12-24。
   - `fridgeFailureActrSts` / `fridgeAbnormalActrSts`：冰箱故障状态 / 冰箱异常状态，`0` 正常、非 `0` 异常/故障（🟡 具体非零码表未展开）。
   - `hldFdgeAftLck*`（离车冰箱恒温保持）：
     - `hldFdgeAftLckWorkSts`：离车冰箱保持功能工作状态（`0` 未工作）；
     - `hldFdgeAftLckSetInfo`：离车保持开启设置信息（开关/档位设定值）；
     - `hldFdgeAftLckRmnngTi`：离车保持剩余运行时间（命名 `Ti` = Time，🟡 单位官方代码未直接使用）；
     - `hldFdgeAftLckAutoOffRsn`：离车保持自动关闭原因（`0` 无）；
     - `hldFdgeAftLckTempSetInfo`（样本 `245`）与 `hldFdgeAftLckTiSetInfo`（样本 `127.5`）：官方 Java 层原样透传，未做比例尺或偏移量换算。`127.5 = 255 × 0.5` 是典型 CAN 信号 **SNA（无效值，Signal Not Available）** 编码特征，这两个字段值疑似底层原始编码/无效占位，**不要直接当成 245℃ 或 127.5 分钟显示**。
   - `rmtFdgeTripBookWorkingSts` / `rmtFdgeTripBookRmnngTime` / `rmtFdgeTripBookAutoOffRsn`：冰箱预约（定时开启）工作状态、剩余时间、自动关闭原因；样本均为 `null`（未启用/无进行中预约）。
   - `rmtFridgeItemRmndSts`：冰箱物品提醒状态（如忘取物品提醒），样本 `null`，官方未展开枚举。🟡
   - `rmtFridgeResp`：远程冰箱控制响应码，样本 `null`（当前无待确认指令回执）。

---

## 4. 本响应快照解读（2026-12-30 23:03 左右，MG07）

把确定的字段串起来，这份响应对应的车辆状态是：

- **停放且已上锁**：`vehLckSts=3`（已锁），`trShftLvrPos=1`（P 挡，官方判定文案“停泊中”），四个车门、前备箱、尾门、四车窗全部关闭，`sysPwrMd=0`（非行车电源状态）。
- **电量与续航**：电量 `90.7%`（`bmsPackSOCDsp`），当前展示续航 `467 km`（`vehElecRng`），总里程 `996 km`（`vehOdo`），动力电池总电压 `408.75 V`（`bmsPackVol`）。官方 12-31 00:31 的 App 首页截图同样显示 `467 KM`、车内温度 `16.5°C`。
- **充电与电池热管理**：当前**未充电**（`bmsChrgSts=0`），目标充电电量 `100%`（`chrgTrgtSOCVal`），交流充电电流设定/请求 `32 A`（`altngChrgCrntReq`），电池预热未开启（`rmtBattWarmSts=0`）。`chrgngRmnngTime=27` 是早晨 07:13 的旧缓存，忽略。预约充电参数对应北京时间 23:00~次日 07:00。
- **温度与空调**：车外 `15℃`、车内 `16.5℃`、空调设定 `21.5℃`，空调关闭（`rmtACSts=0`），后窗除雾关闭。所有座椅加热/通风与方向盘加热均关闭。
- **胎压正常**：四轮胎压 2.52~2.56 bar，胎温 16~18℃，四个 `*TireSts` 均为 `0`。
- **位置权限开放，但定位数据偏旧**：`privateSwSts=1` 且 `posAuthSts=2`，官方 `isShowVehicleLocation` 返回 `true`。当前 `drStatus=0`，官方会走 DR 经纬度（`latitude1/longitude1`，坐标系 `coOdntSysFmt1=1` 直接供高德使用）；另一组 GNSS 经纬度（`latitude/longitude`）的坐标系 `coOdntSysFmt=0` 是 WGS84（高德展示前需转 GCJ-02）。两组坐标点相距约 **557 米**，位置值本身的时间戳是 `2026-12-30 14:38:34`。
- **在线状态以 `IsOnLine` 为准**：`IsOnLine=0`，且 `OffLineTime = UpdateTime = 23:03:25.870`、`OnLineTime = 23:00:06.858`，说明 T-BOX 在 23:00 上线后约 3 分钟又离线了。官方 `VehicleHomeViewModel` 明确用 `isOnLine == 1` 判定在线并重置唤醒状态，所以 **`IsOnLine`：`1` 在线、`0` 离线**。`IsConnected` 更偏底层连接通道状态（本样本也是 `0`）。
- **部分远程回执是历史值**：寻车回执 `1` 停在 12-12，冰箱部分状态停在 12-24，个别中止原因停在 12-29。这是 `digitalMapping` 合并多来源信号快照的典型表现。

---

## 5. MG07 有效字段提取建议（按用途分级）

### 5.1 推荐直接采用的字段（核心车况 + 实车有效）

| 用途 | 字段 | 解析注意 |
|---|---|---|
| 电量/续航/里程 | `bmsPackSOCDsp`、`vehElecRng`、`vehOdo` | 已是百分比、km、km，无需乘除；`vehOdo` 为整数 km。 |
| 电量低提示 | `vehElecRngDspCmd`、`bmsPackSOCDsp` | 官方 `vehElecRngDspCmd` 为 `1/2/3` 时进度条走低电量样式；建议结合 SOC 阈值而非单看此码。 |
| 四轮胎压/状态/胎温 | `flTirePrs`、`frTirePrs`、`rlTirePrs`、`rrTirePrs` + 对应 `*TireSts`、`*TireTem` | 胎压 `/100` 转 bar；`tireSts > 1` 告警。 |
| 锁车状态 | `vehLckSts` | `0/1` = 解锁，其余（常见 `3`）= 已锁，不要照抄官方小组件的反向写法。 |
| 车门/尾门/前备箱 | `flDoorOpenSts`、`frDoorOpenSts`、`rlDoorOpenSts`、`rrDoorOpenSts`、`pwrLftgtSts`、`pwrLftgtPosn`、`bntOpenSts`、`ldspcOpenSts` | `pwrLftgtSts` 为电动尾门主状态；`ldspcOpenSts` 是官方常量定义里的行李舱盖开关补充字段；`bntOpenSts=2` 是开关信号断开。 |
| 车窗 | `flWinPosnSts`、`frWinPosnSts`、`rlWinPosnSts`、`rrWinPosnSts`（辅助 `*WndOpenSts`） | 优先用开度数值，`<=3` 视关闭、`>3` 视未关严。 |
| 温度/空调/除雾 | `acAmbtTem`、`acInCarTem`、`acAPPDrvrTemDspCmd`、`rmtACSts`、`rmtHtdRrWndSt` | 温度单位已是℃；`rmtACSts` 枚举见 §3.5。 |
| 挡位与电源 | `trShftLvrPos`、`sysPwrMd`（`usgMd` 仅留 raw） | 官方确认 `trShftLvrPos=1` P 挡停泊、`3` N 空挡；`sysPwrMd=2` 配合非 P 判行驶中。 |
| 充电/预约/电流电压 | `bmsChrgSts`、`chrgTrgtSOCVal`、`altngChrgCrntReq`、`bmsPackVol`、`bmsPackCrnt`、`chrgngRmnngTime`（仅充电时） | 充电状态按 §3.2 修正后的枚举解析；检查 `chrgngRmnngTime_updateTime`；预约小时需 UTC→本地换算。 |
| 电池加热 | `rmtBattWarmSts` | `0` 未开启；非零细分状态结合 `bmsChrgSts=17` 判断。 |
| 座椅与方向盘 | 12 个 `*SeatHeatLvl`、`*SeatVentLvl` + `swHtngReqDspCmd` | `0` 关、`1~3` 低/中/高（结合车辆功能权限过滤未配置座位/三排功能）。 |
| 车载冰箱（MG07 有该功能字段） | `fridgePowerActrSts`、`fridgeModeActrSts`、`fridgeSetTempActrSts`、`fridgeActualTempActrSts`、`fridgeDoorOpenActrSts`、`fridgeFailureActrSts`、`fridgeAbnormalActrSts`、`fridgeTemRoomSts`、`fridgeTemLeftAreaSetSts`、`fridgeTemRightAreaSetSts` | 冰箱关闭时不展示设定温度；`127` 是特殊无效值；`fridgeModeActrSts` 本接口无配套 `_updateTime`。 |
| 位置与隐私开关 | `privateSwSts`、`posAuthSts`、`drStatus`、`gnssSts`、`latitude`、`longitude`、`coOdntSysFmt`、`latitude1`、`longitude1`、`coOdntSysFmt1` | 先判 `privateSwSts != 0 && posAuthSts` 不为 `0/3`；再按 `drStatus` 选 DR 或 GNSS 坐标并处理坐标系；检查坐标 `_updateTime`。 |
| 在线与新鲜度 | `IsOnLine`、`UpdateTime`、`OnLineTime`、`OffLineTime` + 各字段自身 `_updateTime` | `IsOnLine==1` 判在线；用业务字段自身的 `_updateTime` 过滤过期缓存。 |

### 5.2 建议忽略、降级为诊断信息或仅作内部辅助的字段

| 分类 | 字段 | 原因 |
|---|---|---|
| MG07 无硬件配置 | `srfSsdPosnSts` | MG07 无遮阳帘；样本 `255` 无效值，来自平台通用映射槽位。 |
| 纯电不适用/替代口径字段本车未下发 | `fuelLvlPcnt`、`rmnDrvngDist`（燃油语境下）、`vehCltcElecRng`、`vehWltcElecRng`、`vehActuElecRng`、`cltcRmnDrvngDist`、`wltcRmnDrvngDist` | MG07 为纯电，燃油百分比无意义；主续航直接用 `vehElecRng` 即可，官方也只在特定 `mileageMode` 开关开启时才用这些分支字段覆盖 `vehElecRng`（见 `zxdSetVehRngAlg`）。 |
| 信号有效位 `*V` | `bmsPackVolV`、`bmsPackCrntV`、`bmsOfbdChrgrOtptVolV`、`bmsOfbdChrgrOtptCrnV`、`chrgngRmnngTimeV` | 它们是数据有效性标志，不是用户可读状态；且 `chrgngRmnngTimeV` 的官方特殊用法不能简单套“1 真 0 假”。 |
| 内部/诊断与版本元数据 | `netType`、`rsrp`、`appVer`、`digitalVer`、`soaVer`、`logOutReason`、`rvsSts`、`rvsAbotRsn`、`frgtRmndrReq` | 对车况主界面帮助小；版本号非手机 App 版本（样本 `appVer=2.0.3.0` 而官方手机 App 是 `2.3.1`，应是车端/T-BOX 侧软件版本）。 |
| 原始占位时间字符串 | `timestamp`、`timestamp1` | 本样本恒为字符串 `"0"`，无直接展示价值；看定位时间请用 `latitude_updateTime` / `latitude1_updateTime`。 |
| 历史命令回执 | `rmtFindMyCarExecutionResp`、`rmtFridgeResp`、`rmtStrgWhlHeatCmpResp` | 只在指令刚执行完（对照 `_updateTime` 在几十秒到几分钟内）有反馈意义，平时展示车辆静态状态应忽略。 |

---

## 6. 全部 149 个业务字段逐字段说明

说明：

- “Bean 类型”取自官方 `VehicleMappingDateBean` 私有字段声明；标 `Integer/Long` 的字段在 JSON 里通常是整数，标 `Double` 的是浮点（整数形式的 `Double` 在 JSON 里会显示成不带小数的整数）。少数声明为 `Long` 的字段接口实际发了字符串（如 `startTime`），客户端解析要兼容 String/Number。
- 标 **额外** 的 8 个字段不在该 Bean 中，但由接口直接下发。
- 样本经纬度仅保留到约 0.001°（约百米量级），精确原值不写入仓库文档。

### 6.1 在线、连接与车端版本元数据（12 个）

| 字段 | Bean 类型 | 样本值 | 含义与可信度 | 单位 / 取值说明与使用建议 |
|---|---|---|---|---|
| `IsOnLine` | `Integer` | `0` | T-BOX/车端在线标志（✅ 官方用 `==1` 判定在线并重置唤醒） | `1` 在线、`0` 离线；判断车况是否实时可连首选它。 |
| `IsConnected` | 额外 | `0` | 底层连接/通道连接状态（🔵） | `0` 未连接、`1` 连接（推断）。注意 Bean 里对应字段是小写 `isConnected`，原生反序列化存在大小写不一致风险。 |
| `IsConnectedUpdateTime` | `Long` | `1798643005870` | `IsConnected` 状态对应的更新时间（🔵，与 `UpdateTime` 同时刻） | Unix 毫秒。官方 `SingleController` 误把 `setConnectedUpdateTime` 的参数写成 `getTrShftLvrPos()`，第三方直接用原始 JSON 此字段即可。 |
| `OnLineTime` | `Long` | `1798642806858` | 最近一次上线时间（✅） | Unix 毫秒；样本为 `2026-12-30 23:00:06.858`（UTC+8）。 |
| `OffLineTime` | `Long` | `1798643005870` | 最近一次离线时间（✅） | Unix 毫秒；样本为 `2026-12-30 23:03:25.870`，与当前离线状态一致。 |
| `UpdateTime` | `Long` | `1798643005870` | 车况快照整体更新时间（✅） | Unix 毫秒；官方详情页“更新时间”显示的就是它。 |
| `logOutReason` | `Integer` | `0` | 离线/登出原因码（🔵 命名确认） | `0` 正常/无异常原因；非零码表未在原生代码展开。 |
| `netType` | `Long` | `null` | T-BOX 网络类型（如 4G/5G）（🟡 命名推断） | 平台网络诊断字段，样本 `null`，无需用于车况展示。 |
| `rsrp` | `Long` | `null` | 蜂窝网络信号参考信号接收功率 RSRP（🟡 行业缩写确认） | 单位通常 dBm（负值）；样本 `null`，车端离线或未上报网络质量。 |
| `appVer` | 额外 | `"2.0.3.0"` | 车端/T-BOX 应用组件软件版本（🟡） | **不是手机 MG Live App 版本**（手机 App 为 `2.3.1`）。纯诊断信息。 |
| `digitalVer` | 额外 | `"3.3.4"` | 数字系统/数字钥匙相关组件版本号（🟡） | 字符串版本号，纯诊断信息。 |
| `soaVer` | 额外 | `null` | SOA（面向服务架构）软件版本号（🟡） | 样本 `null`，纯诊断信息。 |

### 6.2 电源、使用模式、挡位、总里程（4 个）

| 字段 | Bean 类型 | 样本值 | 含义与可信度 | 单位 / 取值说明与使用建议 |
|---|---|---|---|---|
| `sysPwrMd` | `Long` | `0` | 整车电源模式（System Power Mode）（✅ 部分分支确认） | 官方明确：`2` 且非 N/P 判为“行驶中”；`0` 为熄火/下电常态（样本）。`1` 常为 ACC/通电档（🟡 未在原生代码单独命名）。 |
| `usgMd` | `Long` | `0` | 车辆使用模式（Usage Mode，区分休眠/便利/行车等整车场景）（🟡） | 官方模型有字段但 UI 未展开枚举；样本 `0`。可保留在 raw，不建议自行解释枚举。 |
| `trShftLvrPos` | `Long` | `1` | 换挡杆/挡位位置（Transmission Shift Lever Position）（✅） | 官方确认：`1` = P 挡（显示“停泊中”），`3` = N 挡（显示“空挡中”）；`2`（R）、`4`（D）符合常规挡位编码但未经本包代码确认。 |
| `vehOdo` | `Long` | `996` | 车辆总里程 Odometer（✅） | 单位 **km**（官方直接整数显示）。 |

### 6.3 动力电池、电量与续航（16 个）

| 字段 | Bean 类型 | 样本值 | 含义与可信度 | 单位 / 取值说明与使用建议 |
|---|---|---|---|---|
| `bmsPackSOCDsp` | `Double` | `90.7` | 动力电池显示 SOC（BMS Pack State of Charge Display）（✅） | 单位 **%**，已经是百分比（不是千分比），官方直接取整或原值展示。 |
| `vehElecRng` | `Long` | `467` | 车辆当前显示纯电续航里程（✅） | 单位 **km**；本样本与官方首页 `467 KM` 完全一致。特定 `mileageMode` 下官方可能用下述分支字段覆盖它。 |
| `vehElecRngDspCmd` | `Long` | `0` | 纯电续航显示命令/低电量提示命令（✅ 官方低电量样式判断） | `0` 正常；`1/2/3` 会触发官方进度条低电量配色，小组件仅把 `3` 作为 `isLowBattery`。 |
| `zxdSetVehRngAlg` | `Long` | `0` | 续航显示算法选择码（用户设置的续航口径选择）（✅ 官方 `SingleController` 分支） | 在官方 `mileageMode` 开关为真时：`1` 采用 `vehActuElecRng`（实际/动态续航），`2` 采用 `vehWltcElecRng`（WLTC）及 `wltcRmnDrvngDist`，`3` 保持传入的旧 `vehElecRng`，其他（含 `0`/非1/2/3）走 `vehCltcElecRng`（CLTC）及 `cltcRmnDrvngDist` 分支（`null` 时条件也进入 CLTC 分支）。本车样本直接用 `vehElecRng` 即可。 |
| `vehCltcElecRng` | `Double` | `null` | CLTC 工况纯电续航里程（✅ 官方 CLTC 分支字段） | 单位 **km**；本样本未下发值。 |
| `cltcRmnDrvngDist` | `Double` | `0` | CLTC 工况剩余行驶距离（✅ 官方与 `vehCltcElecRng` 成对使用） | 单位 **km**；本样本 `0` 未用于主续航显示。 |
| `vehWltcElecRng` | `Double` | `null` | WLTC 工况纯电续航里程（✅ 官方 WLTC 分支字段） | 单位 **km**；本样本未下发值。 |
| `wltcRmnDrvngDist` | `Double` | `0` | WLTC 工况剩余行驶距离（✅ 官方与 `vehWltcElecRng` 成对使用） | 单位 **km**；本样本未采用。 |
| `vehActuElecRng` | `Double` | `null` | 实际/动态（Actual）纯电续航里程（✅ 官方 `zxdSetVehRngAlg==1` 分支） | 单位 **km**；本样本 `null`，不影响主续航 `vehElecRng`。 |
| `rmnDrvngDist` | `Long` | `null` | 剩余行驶里程（Remain Driving Distance，官方小组件作燃油/续航距离展示，并被 `zxdSetVehRngAlg` 分支复用）（✅ 代码确认） | 单位 km；本车纯电主续航看 `vehElecRng`，本样本为 `null`。 |
| `fuelLvlPcnt` | `Double` | `0` | 燃油液位百分比（Fuel Level Percent）（✅ 官方燃油续航卡片） | 官方小组件换算：值 `<=0` 返回 0；`0~1`（含 1）返回 1；`>1` 返回原数值整数（页面另在 `>=100` 截断 100）。MG07 纯电无油箱，直接忽略。 |
| `bmsPackVol` | `Double` | `408.75` | 动力电池包总电压（BMS Pack Voltage）（✅） | 单位 **V**；样本 `408.75 V` 是有效电压。 |
| `bmsPackCrnt` | `Double` | `0` | 动力电池包电流（BMS Pack Current）（✅ 模型确认） | 单位 **A**；正/负号惯例（充电正还是放电正）本包未确认，使用前先在充电/行车样本中实测符号。 |
| `bmsPackVolV` | `Long` | `0` | `bmsPackVol` 的信号有效位（Voltage Validity）（🔵 V 后缀惯例） | 有效位辅助字段，不要当电压展示。 |
| `bmsPackCrntV` | `Long` | `0` | `bmsPackCrnt` 的信号有效位（Current Validity）（🔵） | 有效位辅助字段，不要当电流展示。 |
| `bmsBattNoFuChargReq` | 额外 | `0` | BMS 电池禁止充电请求相关标志（`NoFuChargReq` 直译不完全明确）（🟡） | 不在官方 Bean 中，官方原生 App 未消费；样本 `0`，不建议第三方据此告警。 |

### 6.4 充放电、预约充电与电池加热（17 个）

| 字段 | Bean 类型 | 样本值 | 含义与可信度 | 单位 / 取值说明与使用建议 |
|---|---|---|---|---|
| `bmsChrgSts` | `Long` | `0` | BMS 充/放电综合状态（✅） | 完整 `0~20` 映射见 §3.2；`0` 未充电，`1/10` 充电中，`13/20` 放电中。 |
| `bmsChrgSpRsn` | `Long` | `0` | BMS 停止充电原因（BMS Charge Stop Reason，`Sp` = Stop）（🔵 命名与模型分组确认） | `0` 无停止原因；非零为 BMS 停充原因码（具体码表未在原生层展开）。 |
| `bmsDsChrgSpRsn` | `Long` | `0` | BMS 停止放电原因（Discharge Stop Reason，`Ds` = Discharge）（🔵） | `0` 无；非零为放电停止/故障原因码，具体码表未展开。 |
| `chrgngRmnngTime` | `Long` | `27` | 预计剩余充电时间（✅） | 单位 **分钟**。仅在充电状态下且其 `_updateTime` 较新时使用；样本为早晨旧缓存。 |
| `chrgngRmnngTimeV` | `Long` | `1` | 剩余充电时间有效位/状态标志（✅ 官方与 `chrgngRmnngTime` 组合判断） | 官方特殊分支在 `bmsChrgSts=1/10` 且剩余时间为 `0` 且本字段为 `0` 时改走状态 `3` 显示，因此不要简单当布尔值使用。 |
| `chrgTrgtSOCVal` | `Long` | `100` | 充电目标 SOC 值（Charge Target SOC Value）（✅） | 单位 **%**；当前设定充到 `100%`。 |
| `altngChrgCrntReq` | `Long` | `32` | 交流充电电流请求/设定值（Alternating Charge Current Request，`altng` = alternating AC）（✅） | 单位 **A**；用于交流慢充限流（如电网跳闸时调低电流）。 |
| `bmsOfbdChrgrOtptCrnt` | `Double` | `0` | 车外（直流快充）充电机输出电流（Off-board Charger Output Current）（🔵） | 单位 **A**；`Ofbd` 对应直流快充桩侧，交流慢充或未充电时通常为 `0`。 |
| `bmsOfbdChrgrOtptCrnV` | `Long` | `0` | 上述快充输出电流有效位（`CrnV` = Current Validity）（🔵） | 信号有效位，非电流值。 |
| `bmsOfbdChrgrOtptVol` | `Double` | `0` | 车外（直流快充）充电机输出电压（Off-board Charger Output Voltage）（🔵） | 单位 **V**；未快充时为 `0`。 |
| `bmsOfbdChrgrOtptVolV` | `Long` | `0` | 上述快充输出电压有效位（`VolV` = Voltage Validity）（🔵） | 信号有效位，非电压值。 |
| `reserChrgSts` | `Long` | `3` | 预约充电状态码（Reservation Charge Status）（🔵） | 状态码样本 `3`（具体枚举文案未在原生层展开）。 |
| `reserStHour` | `Long` | `15` | 预约充电开始小时（Reservation Start Hour）（✅ 代码确认 + UTC 换算） | **原始为 UTC 小时（0–23）**，官方加设备时区偏移后展示；样本 `15` 对应北京时间 `23`。 |
| `reserStMinute` | `Long` | `0` | 预约充电开始分钟（Reservation Start Minute）（✅） | 单位分钟（0–59），不做时区偏移；样本 `0` 分。 |
| `reserSpHour` | `Long` | `23` | 预约充电结束/停止小时（Reservation Stop/End Hour）（✅ 代码确认 + UTC 换算） | **原始为 UTC 小时**，需加时区偏移并 mod 24；样本 `23` 对应北京时间次日 `07`。 |
| `reserSpMinute` | `Long` | `0` | 预约充电结束分钟（Reservation Stop/End Minute）（✅） | 单位分钟（0–59）；样本 `0` 分。 |
| `rmtBattWarmSts` | `Long` | `0` | 远程电池包加热状态（Remote Battery Warm Status）（✅） | `0` 未开启/未加热；非零为加热相关状态（另可参考充电状态码 `17`“电池预热中”，本字段细分非零码未展开）。 |

### 6.5 车锁、车门、后备箱、车窗与遮阳帘平台字段（26 个）

| 字段 | Bean 类型 | 样本值 | 含义与可信度 | 单位 / 取值说明与使用建议 |
|---|---|---|---|---|
| `vehLckSts` | `Long` | `3` | 整车门锁状态（Vehicle Lock Status）（✅） | `0/1` 已解锁，其余（常见 `3`）已锁，详见 §3.1。 |
| `flDoorOpenSts` | `Long` | `0` | 左前（主驾）车门开启状态（✅） | `0` 关、`1` 无法检测是否关严、`2` 未关严、`3` 打开。 |
| `frDoorOpenSts` | `Long` | `0` | 右前（副驾）车门开启状态（✅） | 同上。 |
| `rlDoorOpenSts` | `Long` | `0` | 左后车门开启状态（✅） | 同上。 |
| `rrDoorOpenSts` | `Long` | `0` | 右后车门开启状态（✅） | 同上。 |
| `pwrLftgtSts` | `Long` | `0` | 电动尾门状态（Power Liftgate Status）（✅） | `0` 关闭；`1~6` 开启或执行中状态（详见 §3.4）。 |
| `pwrLftgtPosn` | `Double` | `0` | 电动尾门位置/开度（Power Liftgate Position）（🔵） | 单位推断 `%`，`0` 全关。 |
| `bntOpenSts` | `Long` | `0` | 前机盖/前备箱盖开启状态（Bonnet Open Status）（✅） | `0` 关、`1` 开、`2` 开关信号断开。 |
| `ldspcOpenSts` | 额外 | `0` | 行李舱/后备箱盖开关状态（Loadspace Open Status）（✅ 官方常量 + 蓝牙心跳映射） | `0` 关、`1` 开；与 `pwrLftgtSts` 可互相印证。 |
| `rmtSlientUnlckSts` | `Long` | `0` | 远程静默解锁状态（Silent Unlock，尾门解锁提示用）（✅ 官方按钮分支 `==1`） | `0` 非静默解锁态、`1` 静默解锁生效。 |
| `rmtPwrHoodSlientUnlckSts` | `Long` | `0` | 电动前备箱远程静音解锁状态（Power Hood Silent Unlock）（✅ 官方 `==1`） | `1` 前备箱已解锁提示态，`0` 否则。 |
| `flWndOpenSts` | `Long` | `0` | 左前车窗开启状态枚举（✅） | `0` 关、`1` 未全关、`2` 通风、`3` 未知。 |
| `flWinPosnSts` | `Double` | `0` | 左前车窗开度百分比（✅） | 单位 `%`；`<=3` 视全关，`3~23` 微开通风，`>23` 明显开启。 |
| `flWndOpenAppRmn` | `Long` | `0` | 左前车窗 App 远程开窗相关提示/剩余标志（🟡） | 原生首页不用它判开关，优先看 `flWinPosnSts`。 |
| `frWndOpenSts` | `Long` | `0` | 右前车窗开启状态枚举（✅） | 同 `flWndOpenSts`。 |
| `frWinPosnSts` | `Double` | `0` | 右前车窗开度百分比（✅） | 单位 `%`，阈值同上。 |
| `frWndOpenAppRmn` | `Long` | `0` | 右前车窗 App 远程开窗相关标志（🟡） | 同上。 |
| `rlWndOpenSts` | `Long` | `0` | 左后车窗开启状态枚举（✅） | 同 `flWndOpenSts`。 |
| `rlWinPosnSts` | `Double` | `0` | 左后车窗开度百分比（✅） | 单位 `%`，阈值同上。 |
| `rlWndOpenAppRmn` | `Long` | `0` | 左后车窗 App 远程开窗相关标志（🟡） | 同上。 |
| `rrWndOpenSts` | `Long` | `0` | 右后车窗开启状态枚举（✅） | 同 `flWndOpenSts`。 |
| `rrWinPosnSts` | `Double` | `0` | 右后车窗开度百分比（✅） | 单位 `%`，阈值同上。 |
| `rrWndOpenAppRmn` | `Long` | `0` | 右后车窗 App 远程开窗相关标志（🟡） | 同上。 |
| `wndOpenAppRmn` | 额外 | `0` | 全车车窗 App 级汇总提示/剩余标志（🟡 不在官方 Bean） | 平台额外下发汇总字段，不建议优先于四窗开度使用。 |
| `rainClsWndAppMsg` | `Long` | `0` | 雨天关窗 App 提示消息标志（Rain Close Window App Message）（🟡） | `0` 无提示；非零提示码未展开。 |
| `srfSsdPosnSts` | `Long` | `255` | 天窗遮阳帘开度状态（Sunroof Sunshade Position）（✅ 通用代码，⛔ MG07 不适用） | **MG07 没有遮阳帘**，本样本 `255` 为无效值；直接忽略。 |

### 6.6 空调、除雾、座椅、方向盘与远控回执（23 个）

| 字段 | Bean 类型 | 样本值 | 含义与可信度 | 单位 / 取值说明与使用建议 |
|---|---|---|---|---|
| `rmtACSts` | `Long` | `0` | 远程空调工作状态（Remote AC Status）（✅） | `0` 关、`1/2` 普通开启态、`3` 极速降温、`4` 极速升温、`5` 除霜。 |
| `rmtACAbotRsn` | `Long` | `0` | 远程空调中止原因（Remote AC Abort Reason）（🔵） | `0` 无中止；非零为原因码。 |
| `acAPPDrvrTemDspCmd` | `Double` | `21.5` | 空调驾驶员侧设定温度显示命令（AC APP Driver Temperature Display Command）（✅） | 单位 **℃**。 |
| `acInCarTem` | `Double` | `16.5` | 车内温度（AC In-Car Temperature）（✅） | 单位 **℃**。 |
| `acAmbtTem` | `Double` | `15` | 车外环境温度（AC Ambient Temperature）（✅） | 单位 **℃**。 |
| `rmtHtdRrWndSt` | `Long` | `0` | 远程后风挡加热/除雾状态（Remote Heated Rear Window Status）（✅） | `0` 关、`1` 开。 |
| `rmtHtdRrWndAbotRsn` | `Long` | `0` | 远程后风挡加热中止原因（✅ 模型命名） | `0` 无；非零原因码未展开。 |
| `flSeatHeatLvl` | `Long` | `0` | 主驾座椅加热档位（Front Left Seat Heat Level）（✅） | `0` 关、`1` 低、`2` 中、`3` 高。 |
| `flSeatVentLvl` | `Long` | `0` | 主驾座椅通风档位（Front Left Seat Vent Level）（✅） | `0` 关、`1` 低、`2` 中、`3` 高。 |
| `frSeatHeatLvl` | `Long` | `0` | 副驾座椅加热档位（Front Right Seat Heat Level）（✅） | `0~3`。 |
| `frSeatVentLvl` | `Long` | `0` | 副驾座椅通风档位（Front Right Seat Vent Level）（✅） | `0~3`。 |
| `secRowLSeatHeatLvl` | `Long` | `0` | 二排左侧座椅加热档位（✅） | `0~3`；具体座位配置以车辆功能权限为准。 |
| `secRowLSeatVentLvl` | `Long` | `0` | 二排左侧座椅通风档位（✅） | `0~3`。 |
| `secRowRSeatHeatLvl` | `Long` | `0` | 二排右侧座椅加热档位（✅） | `0~3`。 |
| `secRowRSeatVentLvl` | `Long` | `0` | 二排右侧座椅通风档位（✅） | `0~3`。 |
| `thrdRowLSeatHeatLvl` | `Long` | `0` | 三排左侧座椅加热档位（✅ 通用模型字段） | `0~3`；若本车配置无三排座椅加热，此值只是平台默认 0，展示前用功能码过滤。 |
| `thrdRowLSeatVentLvl` | `Long` | `0` | 三排左侧座椅通风档位（✅ 通用模型字段） | `0~3`，同上。 |
| `thrdRowRSeatHeatLvl` | `Long` | `0` | 三排右侧座椅加热档位（✅ 通用模型字段） | `0~3`，同上。 |
| `thrdRowRSeatVentLvl` | `Long` | `0` | 三排右侧座椅通风档位（✅ 通用模型字段） | `0~3`，同上。 |
| `swHtngReqDspCmd` | `Long` | `0` | 方向盘加热请求/显示命令（Steering Wheel Heating Request Display Command）（✅） | `0` 关，非 `0`（常见 `1/2/3`）开/档位。 |
| `rmtStrgWhlHeatCmpResp` | `Long` | `null` | 远程方向盘加热响应/完成状态（🟡） | 指令回执类字段，平时为 `null` 正常。 |
| `rvsSts` | `Long` | `0` | 远控子业务执行状态（Rvs Status，官方未展开具体业务名）（🟡） | 样本 `0`，不建议直接展示。 |
| `rvsAbotRsn` | `Long` | `14` | 上述远控业务的中止原因码（Abort Reason）（🔵 `Abot` 确认 / 🟡 业务归属） | 样本 `14` 的 `_updateTime` 是历史日期，属残留原因码，平时忽略。 |

### 6.7 车载冰箱（21 个）

| 字段 | Bean 类型 | 样本值 | 含义与可信度 | 单位 / 取值说明与使用建议 |
|---|---|---|---|---|
| `fridgePowerActrSts` | `Long` | `0` | 冰箱电源开关执行器状态（Fridge Power Actuator Status）（✅） | `0` 关、`1` 开（`MiniFridgeState.STATE_ON=1`）。注意其 `_updateTime` 停在 12-24。 |
| `fridgeDoorOpenActrSts` | `Long` | `0` | 冰箱门开启状态（🟡 命名明确） | `0` 关、`1` 开（推断）；同样停在 12-24。 |
| `fridgeModeActrSts` | `Long` | `null` | 冰箱工作模式（✅） | `1` 制冷、`2` 制热；关闭/未下发时为 `null`。本键无配套 `fridgeModeActrSts_updateTime`。 |
| `fridgeSetTempActrSts` | `Long` | `-10` | 单温区/无分区设定目标温度（✅） | 单位 **℃**；冰箱关闭时只是缓存值，不要当当前制冷目标展示。 |
| `fridgeActualTempActrSts` | `Long` | `-10` | 冰箱当前实测温度（✅ 官方字段名与模型） | 单位 **℃**；关闭状态下的数值参考意义有限。 |
| `fridgeFailureActrSts` | `Long` | `0` | 冰箱故障状态（✅ 模型命名） | `0` 正常，非 `0` 故障码（具体码表未展开）。 |
| `fridgeAbnormalActrSts` | `Long` | `0` | 冰箱异常状态（✅ 模型命名） | `0` 正常，非 `0` 异常状态。 |
| `fridgeTemRoomSts` | `Long` | `0` | 冰箱温区数量/分区状态（✅ 官方日志“冰箱温区数量”） | 官方双温区判断要求本字段 `==2` 且左区设定值 `!=127`；其余走单温区显示。 |
| `fridgeTemLeftAreaSetSts` | `Long` | `0` | 冰箱左区目标温度设定状态（✅） | 单位 **℃**；`127` 为特殊无效/不可用值。 |
| `fridgeTemRightAreaSetSts` | `Long` | `0` | 冰箱右区目标温度设定状态（✅） | 单位 **℃**。 |
| `hldFdgeAftLckWorkSts` | `Long` | `0` | 离车（锁车后）冰箱保持工作状态（Hold Fridge After Lock Work Status）（🔵） | `0` 未工作；非零为保持工作中状态码（官方无单独枚举类展开）。 |
| `hldFdgeAftLckSetInfo` | `Long` | `0` | 离车冰箱保持设置信息（Set Info）（🔵） | 设置项编码；样本 `0`（未开启/默认）。 |
| `hldFdgeAftLckTempSetInfo` | `Long` | `245` | 离车保持温度设定原始值（🟡 原始编码值） | 官方未做比例换算；样本 `245` 疑似编码/原始量，不要直接当 ℃ 显示。 |
| `hldFdgeAftLckTiSetInfo` | `Double` | `127.5` | 离车保持时长设定原始值（Ti = Time）（🟡 原始编码值） | `127.5` 极似 `255×0.5` 的 CAN SNA 无效码，**不要当分钟/小时直接展示**。 |
| `hldFdgeAftLckRmnngTi` | `Long` | `0` | 离车保持剩余时间（Remain Time）（🔵） | 官方未直接使用，单位（分钟或秒）未确认。 |
| `hldFdgeAftLckAutoOffRsn` | `Long` | `0` | 离车保持自动关闭原因（Auto Off Reason）（🔵） | `0` 无；非零原因码（具体码表未展开）。 |
| `rmtFridgeResp` | `Long` | `null` | 远程冰箱控制响应码（Remote Fridge Response）（🔵） | 远控指令回执，平时 `null` 正常。 |
| `rmtFdgeTripBookWorkingSts` | `Long` | `null` | 冰箱预约（行程定时开启）工作状态（Fridge Trip Booking Working Status）（🔵） | 样本 `null` 表示无进行中预约/未下发。 |
| `rmtFdgeTripBookRmnngTime` | `Long` | `null` | 冰箱预约剩余时间（Remain Time）（🔵） | 样本 `null`，单位官方未使用确认。 |
| `rmtFdgeTripBookAutoOffRsn` | `Long` | `null` | 冰箱预约自动关闭原因（🔵） | 样本 `null`，非零为原因码。 |
| `rmtFridgeItemRmndSts` | `Long` | `null` | 冰箱物品提醒状态（Item Remind Status）（🟡） | 样本 `null`，枚举未展开。 |

### 6.8 胎压、胎压状态与胎温（12 个）

| 字段 | Bean 类型 | 样本值 | 含义与可信度 | 单位 / 取值说明与使用建议 |
|---|---|---|---|---|
| `flTirePrs` | `Long` | `252` | 左前轮胎压（Front Left Tire Pressure）（✅） | 原始数值等于 kPa；`/100` 得 bar（样本 `2.52 bar`）。 |
| `frTirePrs` | `Long` | `256` | 右前轮胎压（Front Right Tire Pressure）（✅） | 同上（`2.56 bar`）。 |
| `rlTirePrs` | `Long` | `256` | 左后轮胎压（Rear Left Tire Pressure）（✅） | 同上（`2.56 bar`）。 |
| `rrTirePrs` | `Long` | `256` | 右后轮胎压（Rear Right Tire Pressure）（✅） | 同上（`2.56 bar`）。 |
| `flTireSts` | `Long` | `0` | 左前胎压状态码（✅） | 见 §3.3：`0` 正常，`2~7` 具体告警。 |
| `frTireSts` | `Long` | `0` | 右前胎压状态码（✅） | 同上。 |
| `rlTireSts` | `Long` | `0` | 左后胎压状态码（✅） | 同上。 |
| `rrTireSts` | `Long` | `0` | 右后胎压状态码（✅） | 同上。 |
| `flTireTem` | `Long` | `18` | 左前轮胎温度（✅ 模型确认） | 单位 **℃**。 |
| `frTireTem` | `Long` | `16` | 右前轮胎温度（✅） | 单位 **℃**。 |
| `rlTireTem` | `Long` | `16` | 左后轮胎温度（✅） | 单位 **℃**。 |
| `rrTireTem` | `Long` | `16` | 右后轮胎温度（✅） | 单位 **℃**。 |

### 6.9 定位、坐标系、GNSS/DR 状态与隐私位置授权（16 个）

官方选点规则（✅ 来自 `formatVehicleLatLng` 与 `CoordinateTransformUtil`）：

1. `drStatus == 0`：优先采用 DR 坐标 `latitude1` / `longitude1`，坐标系类型取 `coOdntSysFmt1`（缺省按 `1`）。
2. 否则若 `drStatus == 1` 且 `gnssSts` 属于 `{3, 4, 5}`：采用 GNSS 坐标 `latitude` / `longitude`，坐标系类型取 `coOdntSysFmt`（缺省按 `0`）。
3. 两者都不满足：官方认为 DR/GNSS 状态异常，不采用新坐标。
4. `coOdntSysFmt` 或 `coOdntSysFmt1` 的值 **`0` = GPS/WGS84 原始坐标**（高德展示前需转火星坐标）；**非 `0`（通常为 `1`）= 已是高德/GCJ-02 坐标，直接使用**。
5. 是否允许向用户展示位置：`privateSwSts != 0` 且 `posAuthSts` 不为 `0` 也不为 `3`（即常见为 `1` 或 `2`）时才显示。

| 字段 | Bean 类型 | 样本值 | 含义与可信度 | 单位 / 取值说明与使用建议 |
|---|---|---|---|---|
| `latitude` | `String`（官方 Bean 声明 String，JSON 实发浮点数） | `≈28.299`（脱敏约值） | GNSS 纬度（✅） | 度（`°`）；当 `coOdntSysFmt=0` 为 WGS84。 |
| `longitude` | `String`（JSON 实发浮点数） | `≈112.921`（脱敏约值） | GNSS 经度（✅） | 度（`°`）；解析时兼容数字或字符串。 |
| `heading` | `Double` | `88.3` | GNSS 航向角（Heading）（✅） | 单位 **度**，方位角惯例正北 0、正东 90；样本 `88.3` 接近正东。 |
| `gnssSts` | `Long` | `0` | GNSS 定位状态（GNSS Status）（✅ 有效码集合） | 官方只把 `3/4/5` 视为 GNSS 有效可用状态；样本 `0` 非有效定位态。 |
| `coOdntSysFmt` | `Long` | `0` | GNSS 坐标系格式（Coordinate System Format，官方 `CoOdnt` = Coordinate）（✅） | `0` = GPS/WGS84，需要转 GCJ-02；`1` = 直接可用坐标。 |
| `timestamp` | `String` | `"0"` | GNSS 定位时间字符串（✅ 模型类型） | 本样本 `"0"` 为无效/占位，定位新鲜度请看 `latitude_updateTime`。 |
| `latitude1` | `Double` | `≈28.295`（脱敏约值） | DR（航位推算）纬度 1（Dead Reckoning Latitude）（✅ 官方日志称 DR 经纬度） | 单位度；`drStatus=0` 时官方优先用它。 |
| `longitude1` | `Double` | `≈112.925`（脱敏约值） | DR 经度 1（✅） | 单位度。 |
| `heading1` | `Double` | `0` | DR 航向角 1（✅ 模型与定位分组） | 单位度；样本 `0`。 |
| `drStatus` | `Long` | `0` | DR（航位推算）状态（DR Status）（✅ 分支行为确认） | `0` 走 DR 坐标分支；`1` 走检查 GNSS 状态分支；`VehicleStatusConstants` 另有 `0/1/2/3` 常量但未写文字名。 |
| `timestamp1` | `String` | `"0"` | DR 定位时间字符串（✅ 模型类型） | 本样本 `"0"`，看 `latitude1_updateTime` 更可靠。 |
| `coOdntSysFmt1` | `Long` | `1` | DR 坐标系格式（✅） | `1`（非 0）官方直接原样作为地图坐标使用。 |
| `privateSwSts` | `Long` | `1` | 位置隐私开关状态（Privacy Switch Status）（✅） | `0` 时官方不显示车辆位置；`1` 允许（还需配合 `posAuthSts`）。 |
| `posAuthSts` | `Long` | `2` | 位置授权状态（Position Authorization Status）（✅ 分支确认） | `0` 或 `3` 官方判定不可显示位置；其余（本样本 `2`）在 `privateSwSts!=0` 时可显示。 |
| `startTime` | `Long`（JSON 实发字符串） | `"1795958171"` | 位置隐私授权起始时间（Start Time）（🔵） | **Unix 秒**（注意是秒不是毫秒，且是字符串）；样本对应 `2026-11-29 21:16:11`（UTC+8）。 |
| `spanTime` | `Long`（JSON 实发字符串） | `"31449600"` | 位置隐私授权持续时长（Span Time）（🔵） | **秒**；`31449600 / 86400 = 364` 天（服务端下发的有效期秒数，按原值使用即可）。 |

### 6.10 寻车与其他补充字段（2 个）

| 字段 | Bean 类型 | 样本值 | 含义与可信度 | 单位 / 取值说明与使用建议 |
|---|---|---|---|---|
| `rmtFindMyCarExecutionResp` | `Long` | `1` | 远程寻车执行响应（Remote Find My Car Execution Response）（✅） | 官方常量：`0` 无（None）、`1` 完成成功（FinishedSuccess）、`2` 动作中止（ActionAborted）；首页按钮逻辑另把 `3` 当作寻车进行中（`VehicleStateValue.FIND_CAR_ING=3`）。必须结合 `_updateTime` 使用。 |
| `frgtRmndrReq` | 额外 | `0` | 遗忘提醒请求（Forget Reminder Request，`frgt` = forget）（🟡） | 不在官方 Bean，样本 `0`；具体提醒类型码表未确认，暂不建议使用。 |

---

## 7. `_updateTime` 字段说明与全部名单

所有 126 个严格以 `_updateTime` 结尾的字段语义统一：**去掉后缀后对应业务字段在平台的最后更新时间（Unix 毫秒）**，不是独立的传感器测量值。

本样本中这 126 个字段恰好只取以下 8 个时间值（按批次完整列出全部字段名）：

### 批次 1：2026-12-30 23:03:17.333 主车况批次（95 个，值均为 `1798642997333`）

`acAPPDrvrTemDspCmd_updateTime`、`acAmbtTem_updateTime`、`acInCarTem_updateTime`、`altngChrgCrntReq_updateTime`、`bmsChrgSpRsn_updateTime`、`bmsChrgSts_updateTime`、
`bmsDsChrgSpRsn_updateTime`、`bmsOfbdChrgrOtptCrnV_updateTime`、`bmsOfbdChrgrOtptCrnt_updateTime`、`bmsOfbdChrgrOtptVolV_updateTime`、`bmsOfbdChrgrOtptVol_updateTime`、`bmsPackCrntV_updateTime`、
`bmsPackCrnt_updateTime`、`bmsPackSOCDsp_updateTime`、`bmsPackVolV_updateTime`、`bmsPackVol_updateTime`、`bntOpenSts_updateTime`、`chrgTrgtSOCVal_updateTime`、
`chrgngRmnngTimeV_updateTime`、`flDoorOpenSts_updateTime`、`flSeatHeatLvl_updateTime`、`flSeatVentLvl_updateTime`、`flTirePrs_updateTime`、`flTireSts_updateTime`、
`flTireTem_updateTime`、`flWinPosnSts_updateTime`、`flWndOpenAppRmn_updateTime`、`flWndOpenSts_updateTime`、`frDoorOpenSts_updateTime`、`frSeatHeatLvl_updateTime`、
`frSeatVentLvl_updateTime`、`frTirePrs_updateTime`、`frTireSts_updateTime`、`frTireTem_updateTime`、`frWinPosnSts_updateTime`、`frWndOpenAppRmn_updateTime`、
`frWndOpenSts_updateTime`、`fridgeAbnormalActrSts_updateTime`、`fridgeActualTempActrSts_updateTime`、`fridgeFailureActrSts_updateTime`、`fridgeSetTempActrSts_updateTime`、`fridgeTemLeftAreaSetSts_updateTime`、
`fridgeTemRightAreaSetSts_updateTime`、`fridgeTemRoomSts_updateTime`、`fuelLvlPcnt_updateTime`、`hldFdgeAftLckAutoOffRsn_updateTime`、`hldFdgeAftLckRmnngTi_updateTime`、`hldFdgeAftLckSetInfo_updateTime`、
`hldFdgeAftLckWorkSts_updateTime`、`ldspcOpenSts_updateTime`、`pwrLftgtPosn_updateTime`、`rainClsWndAppMsg_updateTime`、`reserChrgSts_updateTime`、`reserSpHour_updateTime`、
`reserSpMinute_updateTime`、`reserStHour_updateTime`、`reserStMinute_updateTime`、`rlDoorOpenSts_updateTime`、`rlTirePrs_updateTime`、`rlTireSts_updateTime`、
`rlTireTem_updateTime`、`rlWinPosnSts_updateTime`、`rlWndOpenAppRmn_updateTime`、`rlWndOpenSts_updateTime`、`rmtACAbotRsn_updateTime`、`rmtACSts_updateTime`、
`rmtBattWarmSts_updateTime`、`rmtHtdRrWndAbotRsn_updateTime`、`rmtHtdRrWndSt_updateTime`、`rmtSlientUnlckSts_updateTime`、`rrDoorOpenSts_updateTime`、`rrTirePrs_updateTime`、
`rrTireSts_updateTime`、`rrTireTem_updateTime`、`rrWinPosnSts_updateTime`、`rrWndOpenAppRmn_updateTime`、`rrWndOpenSts_updateTime`、`rvsSts_updateTime`、
`secRowLSeatHeatLvl_updateTime`、`secRowLSeatVentLvl_updateTime`、`secRowRSeatHeatLvl_updateTime`、`secRowRSeatVentLvl_updateTime`、`swHtngReqDspCmd_updateTime`、`sysPwrMd_updateTime`、
`thrdRowLSeatHeatLvl_updateTime`、`thrdRowLSeatVentLvl_updateTime`、`thrdRowRSeatHeatLvl_updateTime`、`thrdRowRSeatVentLvl_updateTime`、`trShftLvrPos_updateTime`、`usgMd_updateTime`、
`vehElecRngDspCmd_updateTime`、`vehElecRng_updateTime`、`vehLckSts_updateTime`、`vehOdo_updateTime`、`wndOpenAppRmn_updateTime`。

### 批次 2：2026-12-30 23:03:22.868 云端/续航/隐私/补充配置批次（11 个，值均为 `1798643002868`）

`bmsBattNoFuChargReq_updateTime`、`cltcRmnDrvngDist_updateTime`、`frgtRmndrReq_updateTime`、`posAuthSts_updateTime`、`privateSwSts_updateTime`、`pwrLftgtSts_updateTime`、`rmtPwrHoodSlientUnlckSts_updateTime`、`spanTime_updateTime`、`startTime_updateTime`、`wltcRmnDrvngDist_updateTime`、`zxdSetVehRngAlg_updateTime`。

### 批次 3：2026-12-30 14:38:34.379 坐标值批次（6 个，值均为 `1798612714379`）

`heading_updateTime`、`heading1_updateTime`、`latitude_updateTime`、`latitude1_updateTime`、`longitude_updateTime`、`longitude1_updateTime`。

### 批次 4：2026-12-30 22:57:43.632 定位状态与格式批次（6 个，值均为 `1798642663632`）

`coOdntSysFmt_updateTime`、`coOdntSysFmt1_updateTime`、`drStatus_updateTime`、`gnssSts_updateTime`、`timestamp_updateTime`、`timestamp1_updateTime`。

### 批次 5：2026-12-24 19:56:40.891 旧快照/映射槽位批次（5 个，值均为 `1798113400891`）

`fridgeDoorOpenActrSts_updateTime`、`fridgePowerActrSts_updateTime`、`hldFdgeAftLckTempSetInfo_updateTime`、`hldFdgeAftLckTiSetInfo_updateTime`、`srfSsdPosnSts_updateTime`。

### 批次 6~8：独立历史时间（各 1 个）

| `_updateTime` 字段 | 值 | 北京时间（UTC+8） |
|---|---|---|
| `rvsAbotRsn_updateTime` | `1798548261492` | 2026-12-29 20:44:21.492 |
| `chrgngRmnngTime_updateTime` | `1798585987434` | 2026-12-30 07:13:07.434 |
| `rmtFindMyCarExecutionResp_updateTime` | `1797054000111` | 2026-12-12 13:40:00.111 |

---

## 附录 A：键集合与 Bean 差异核对

### A.1 官方 Bean 有、但本响应没有下发的字段（3 个）

| 字段 | Bean 类型 | 含义 |
|---|---|---|
| `IAMOnlineTime` | `Long` | IAM（身份与访问管理/车云账号在线域）在线时间，官方 `VehicleStatusWrapper` 对应小写驼峰 `iamOnlineTime`。 |
| `IsIAMOnline` | `Integer` | IAM 在线标志；与 T-BOX 网络在线标志 `IsOnLine` 不是同一个域，车况在线判断用 `IsOnLine`。 |
| `isConnected`（小写 `i`） | `Integer` | Bean 内的连接字段；本响应实际下发的是大写开头的 `IsConnected`。若用严格大小写的 JSON 反序列化映射到官方 Bean，会漏接这个键。 |

### A.2 没有配套 `_updateTime` 的 23 个业务字段（精确清单）

按原始响应机器提取、排序后的 **23 个精确键名**如下。它们大多是状态/时间元数据或本次值为 `null` 的可选业务字段；特别要注意 `fridgeModeActrSts` 本次为 `null` 且没有 `fridgeModeActrSts_updateTime`，而其余很多冰箱字段有对应时间戳。

`IsConnected`、`IsConnectedUpdateTime`、`IsOnLine`、`OffLineTime`、`OnLineTime`、`UpdateTime`、`appVer`、`digitalVer`、`fridgeModeActrSts`、`logOutReason`、`netType`、`rmnDrvngDist`、`rmtFdgeTripBookAutoOffRsn`、`rmtFdgeTripBookRmnngTime`、`rmtFdgeTripBookWorkingSts`、`rmtFridgeItemRmndSts`、`rmtFridgeResp`、`rmtStrgWhlHeatCmpResp`、`rsrp`、`soaVer`、`vehActuElecRng`、`vehCltcElecRng`、`vehWltcElecRng`。

> 说明：`fridgeModeActrSts` 本次为 `null` 且确实没有对应的 `_updateTime` 键；其他 `fridge*ActrSts` 大多有。写代码时不要假定“非 `null` 就必有 `_updateTime`”或反之，统一用 `map[key + '_updateTime']` 安全取值。
