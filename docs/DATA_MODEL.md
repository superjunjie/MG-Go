# 数据模型与归一化（DATA_MODEL）

> 作用域：data owner。实现文件：
> - `lib/services/normalize/normalize.dart`（`Normalize`：能耗 / 驾驶 / 充电 + 共享解析工具）
> - `lib/services/normalize/status_parser.dart`（`part of normalize.dart`：车况 `VehicleStatus`）
> - `lib/services/demo/demo_data.dart`（`DemoData`：示例车辆 / 车况 / 月度能耗包；由 lead 落盘维护）
> - `test/normalize/{normalize_energy_test,normalize_status_test,demo_data_test}.dart`
>
> 字段真源：桌面 README 的「能耗 / 驾驶 / 充电只读接口」「数据类型（实车验证）」与
> `docs/TEAM_SPEC.md` §0、§3.1、§3.3、§7。模型类型以 `lib/models/energy_models.dart`、
> `lib/models/vehicle_status.dart`、`lib/models/vehicle.dart` 为准，本层不修改模型。
>
> 真实账号的端到端验证不在本机完成；README 未给出的字段（尤其是 Zone
> `VehicleMappingDateBean` 与分项能耗字段）属于**宽容猜测**，见 §9。

## 1. 原则

1. **只读、不造数**：没有的字段就是 `null` / 空集合 / 空态；不补 `0`、不拿日值当月值、不按比例反推分项
   （唯一例外是模型明确允许的 `DrivingBehavior.aiDrivingRatio`：上游未给时可由 `aiDrivingKm / distanceKm` 推导）。
2. **字符串数值宽容解析**：真实接口的数值多为字符串（如 `"15.1"`、`"132.3"`），计数为整数；解析失败返回 `null`。
3. **raw 保留上游**：
   - 能源模型 `raw` = **解包后的 data 载荷**（`data.result` 存在时取内层 `result`）；
   - `EnergyDay.raw` = 该日 `dayInfo` 元素原始 Map；
   - `EnergyMonthBundle.rawResponses` = 六个完整上游 envelope（`config/accumulate/summary/trend/driving/charging`）；
   - `VehicleStatus.raw` = 解包后的车况 data 载荷。
   - 载荷中的未知字段原样保留；外层信封字段（`code/msg/resultCode/...`）不在模型 `raw` 内，由 `rawResponses`/原始记录承载。
4. **空数据语义**：`data == null`、`data` 为空对象、`data` / `result` 内 `isHasData == 0`（含 `"0"`、`false`）→ 空数据。
   - `energyConfig` / `energyAccumulate` / `vehicleStatus` 返回空对象（业务字段 null，`hasData:false`，尽量保留 `raw`）；
   - `energySummary` / `drivingBehavior` / `chargingBehavior` 返回 `null`；
   - `energyTrend` 返回空 `EnergyTrend`；`energyBreakdown` 返回 `hasData:false, segments:[]`。
5. **不校验业务成功码**：normalizer 只解码数据载荷；HTTP/业务错误由协议层 `MgClient` 抛出、控制器处理。`code`/`resultCode` 不参与字段解析。
6. **不做单位换算的字段**：里程/续航/车速按 **km、km/h** 原样读取；温度按 **°C** 读取（不识别 °F，不换算）；燃油按 **L** 读取。这些如需扩展应作为新的已知单位处理，不能静默猜测。

## 2. Envelope 解包（`_decodeEnvelope` / `_payloadMap` / `_rawDataOf`）

支持形态：

| 输入形态 | 结果 |
|---|---|
| `{code:200, data:{...}}` | 取 `data` 对象 |
| `{resultCode:'0', data:{result:{...}}}` | 取 `data.result` 内层对象（`result` 为 JSON 字符串时也会解码尝试） |
| `data` 为 JSON 字符串 | 先 `jsonDecode` 再按对象处理 |
| 直接传 data 载荷（无 `data` 键） | 若它不全是信封字段，则视为载荷（便于单测/复用） |
| 纯信封（如 `{code:200, msg:'success'}` / `{resultCode, resultMsg}`） | 视为无数据 |
| `data == null` / `data == {}` / `data` 非对象 | 空数据 |
| `data.isHasData == 0` / `"0"` / `false`（或 `result` 内同名字段） | 空数据（`VehicleStatus` 保留 raw 载荷） |
| `data: {result: []}` 且无其它字段 | 空数据 |

- `isHasData` 的“有数据”值：`1`、`true`、`"1"`、`"true"`、`"yes"` 等；未知取值按“有数据”宽容处理。
- 解包后 `isHasData` 字段仍保留在 `raw` 中。
- 能源载荷是**平面字段**：`_firstNumber` 等只读取直接键，**不会**递归进 `dayInfo` 等列表/子对象，避免把某一天的 `sumElc` 错当成月值（车况解析是例外，见 §6）。

## 3. 通用解析规则

### 3.1 数值（`_num`）

- 接受 `num`（拒绝 NaN/Infinity）与字符串。
- 字符串归一化：全角数字/字母/逗号/句点、全角减号、Unicode 负号 `−`、en-dash `–`、全角/不换行空格。
- 去掉所有空白后取第一个形如 `[+-]?(1,234.5|1234.5)` 的数字 token：
  - `" 1,458.6 km "` → `1458.6`；`"210.4kWh"` → `210.4`；`"78%"` → `78`；`"-3.5℃"` → `-3.5`；`"１，２３４．５ km"` → `1234.5`；
  - `"--"`、`"N/A"`、`"暂无"`、空串 → `null`。
- 逗号仅按千分位处理（`"1,23"` 会解析为 `1`）；不接受科学计数法；单位后缀不参与乘除。
- `_int`：解析为数值后 `round()`；负值/非法值在该字段被拒绝（计数字段要求非负）。
- 各字段按语义做范围校验（负值拒绝、合理上限），超范围时**继续尝试下一个候选键**，全部失败才为 `null`。

### 3.2 日期时间（`_dateTime`，能耗与车况共用）

| 输入 | 处理 |
|---|---|
| `DateTime` | 原样 |
| 无时区 `YYYY-MM-DD HH:mm[:ss[.fff]]`、`YYYY/MM/DD HH:mm[:ss]` | 按本地时间构造 |
| 带时区 ISO 8601（`Z`、`+08:00`） | `DateTime.tryParse`（保留偏移语义） |
| `YYYYMMDD`（8 位） | 本地日期 00:00 |
| `YYYYMMDDHHmm`（12 位）/ `YYYYMMDDHHmmss`（14 位） | 本地时间 |
| 10 位数字 / 字符串 | 秒时间戳 → 本地 `DateTime` |
| 13 位数字 / 字符串 | 毫秒时间戳 → 本地 `DateTime` |
| 其它 | `null` |

- 合法年份范围 1990–2100；非法月/日/时/分/秒返回 `null`。
- 实测字段：`accumulate.updateTime` 为毫秒时间戳；车况 `update_time` 可能为时间戳或字符串，均兼容。

### 3.3 趋势日期（`_dayDate`）

- 优先按**字面日历日**取：`YYYYMMDD`、`YYYY-MM-DD`、`YYYY/MM/DD`、带时间的 `YYYY-MM-DDTHH:mm:ss...` 的日期部分；
- 纯时间戳（10/13 位）才换算为本地日历日；
- 这样带时区的 `2026-12-01T00:30:00+08:00` 不会被换算成前一天。

## 4. 能耗 / 驾驶 / 充电归一化

方法签名严格按 `TEAM_SPEC.md` §3.3。`month` 参数：

- `energySummary` / `drivingBehavior` / `chargingBehavior`：写入模型 `month` 字段（不校验上游返回的月份）；
- `energyTrend`：作为**日期窗口**过滤 `dayInfo`（`YYYY-MM`；不合法格式时不过滤）；
- `energyBreakdown`：保留签名参数，当前不参与计算。

### 4.1 `EnergyConfig` — `Normalize.energyConfig`

| 模型字段 | 主要候选键（按优先级，完整列表见 `_k*` 常量） | 说明 |
|---|---|---|
| `energyType` | `energyType`、`energy_type`、`energyTypeCode`、`energyCode`、`energyTypeValue`、`powertrainType`、`powerType`、`powerTrainType`、`powerTypeCode`、`vehicleEnergyType`、`carEnergyType` | 数值 `0` / `"0"` / `"0.0"` 归一为 `"0"`；未知类型保留原字符串 |
| `energyTypeLabel` | 由 `energyType` 推导 | 仅 `"0"` → `"AP4EM · 纯电"`；未知 → `null`（不猜） |
| `isAiSmartDriving` | `isAiSmartDriving`、`aiSmartDriving`、`isAiSmartDrive`、`aiSmartDrive`、`isAiDrive`、`aiDriving`、`isAiDriving`、`aiDrivingEnabled`、`smartDrivingEnabled`、`isSmartDriving`、`aiDrivingSwitch` | 布尔宽容解析（`true/false`、`1/0`、`"true"/"false"`、`"1"/"0"`、`on/off`、`yes/no`、中文开关词）；缺失默认 `false`（模型非空 bool） |
| `dataSource` | `dataSource`、`data_source`、`dataSourceType`、`dataSourceCode`、`dataFrom`、`sourceType`、`dataSrc`、`source` | 转字符串；`1` → `"1"`（README 实测 `dataSource=1`） |
| `hasData` | 载荷非空且未显式 `isHasData == 0` | 成功返回但不含业务字段时为 `true`，字段为 null |
| `raw` | 解包后的 data 载荷 | 含未知字段与 `isHasData` |

### 4.2 `EnergyAccumulate` — `Normalize.energyAccumulate`

| 模型字段 | 主要候选键 | 单位/校验 |
|---|---|---|
| `totalDistanceKm` | `totalDistanceKm`、`totalDistance`、`totalMileage`、`totalMileageKm`、`accumulatedMileage`、`accumulateMileage`、`sumMileage`、`mileage`、`odometer`、`totalOdometer` 等 | km；非负 |
| `totalEnergyKwh` | `totalEnergyKwh`、`totalEnergy`、`totalElc`、`totalElcKwh`、`sumElc`、`totalElectricity`、`accumulatedEnergy`、`totalConsumption`、`totalPowerConsumption` 等 | kWh；非负 |
| `totalChargeKwh` | `totalChargeKwh`、`totalChargedKwh`、`totalCharge`、`totalChargeEnergy`、`sumCharge`、`chargeTotal`、`accumulatedCharge` 等 | kWh；非负 |
| `avgConsumptionKwhPer100Km` | `ecPer100kmAvg`、`avgConsumptionKwhPer100Km`、`avgConsumption`、`avgEnergyConsumption`、`avgElcPer100km`、`ecPer100km` 等 | kWh/100km；非负 |
| `updatedAt` | `updatedAt`、`updateTime`、`updateDate`、`lastUpdateTime`、`dataUpdateTime`、`reportTime`、`timestamp`、`time` 等 | 日期解析（含毫秒/秒时间戳、紧凑时间） |
| `hasData` / `raw` | 同 config | `raw` 保留未知字段 |

> 实测 accumulate 的 `updateTime` 是毫秒时间戳（demo 亦按此形态）；`sumCharge` 等别名是对未知字段的宽容候选。

### 4.3 `EnergySummary` — `Normalize.energySummary(envelope, month: ...)`

载荷存在且至少解析出一个业务字段才返回对象；否则 `null`（仅未知字段或全空不返回“全 null 的对象”，避免 UI 误判有数据）。

| 模型字段 | 主要候选键 | 单位 / 校验 / 备注 |
|---|---|---|
| `distanceKm` | `sumMileage`、`sumMileageKm`、`mileageSum`、`totalMileage`、`totalMileageKm`、`monthMileage`、`monthMileageKm`、`monthlyMileage`、`totalDistance`、`totalDistanceKm`、`drivingMileage`、`driveMileage`、`distanceKm`、`mileage`、`sumDistance`、`runMileage` 等 | km；非负；混动且普通字段全缺时回退 `dmhMileage` 等（§4.8） |
| `energyKwh` | `sumElc`、`sumElcKwh`、`totalElc`、`energyKwh`、`energy`、`totalEnergyKwh`、`totalEnergy`、`monthEnergy`、`sumEnergy`、`totalConsumption`、`totalPowerConsumption` 等 | kWh；非负；混动回退 `dmhElc` 等 |
| `chargeKwh` | `chargeMonth`、`chargeMonthKwh`、`chargeKwh`、`chargedKwh`、`chargeEnergy`、`monthCharge`、`totalChargeKwh`、`totalChargedKwh`、`chargeAmount`、`sumCharge`、`chargeElc` 等 | kWh；非负。**不含 `chargeDay`**（`chargeDay` 是日充电量，只在 dayInfo 使用，避免把单日值当月值） |
| `avgConsumptionKwhPer100Km` | `ecPer100kmAvg`、`avgConsumptionKwhPer100Km`、`avgConsumption`、`avgEnergyConsumption`、`avgElcPer100km`、`ecPer100km`、`avgElc` 等 | kWh/100km；非负；混动回退 `dmhEcPer100kmAvg` 等 |
| `avgSpeedKmh` | `commSpeed`、`avgSpeedKmh`、`avgSpeed`、`averageSpeed`、`meanSpeed`、`avgSpeedValue`、`commSpeedAvg` 等 | km/h；非负；README 实测字段为 `commSpeed` |
| `maxSpeedKmh` | `maxSpeedKmh`、`maxSpeed`、`topSpeed`、`highestSpeed`、`maxVehicleSpeed` 等 | km/h；非负 |
| `rapidAccelCount` | `rapAccelsCnt`、`rapidAccelCount`、`rapidAccelsCnt`、`rapidAccelCnt`、`rapidAccelerationCount`、`rapidAccelTimes`、`rapidAccelNum`、`rapidAccel`、`sharpAccelCnt`、`fastAccelCnt` 等 | 次；非负整数（四舍五入） |
| `rapidDecelCount` | `rapDecelsCnt`、`rapidDecelCount`、`rapidDecelsCnt`、`rapidDecelCnt`、`rapidBrakeCount`、`rapidBrakeCnt`、`sharpDecelCnt` 等 | 次；非负整数 |
| `rapidTurnCount` | `rapTurnsCnt`、`rapidTurnCount`、`rapidTurnsCnt`、`rapidTurnCnt`、`sharpTurnCnt` 等 | 次；非负整数 |
| `activeDays` | `activeDays`、`activeDayCount`、`activeDaysCnt`、`driveDays`、`drivingDays`、`travelDays`、`usedDays` 等 | 天；非负整数 |
| `chargeDurationHours` | `chargeDuring`（README 实测：小时）、`chargeDurationHours`、`chargeDuration`、`chargingDurationHours`、`chargeHours`、`chargingHours`、`chargeDuringHours`、`chargeTotalDuring` 等；显式分钟/秒键换算（见下） | 小时；非负；> 744h 拒绝 |
| `chargeCount` | `chargeCount`、`chargeTimes`、`chargeCnt`、`chargeNum`、`chargingCount`、`totalChargeCount`、`monthChargeCount`、`chargeFrequency` 等 | 次；非负整数 |
| `aiDrivingKm` | `aiDrivingKm`、`aiDrivingMileage`、`aiDriveMileage`、`aiMileage`、`aiDrivingDistance`、`aiDriveKm`、`intelligentDrivingMileage`、`smartDrivingMileage`、`noaMileage` 等 | km；非负 |
| `drivingDurationMinutes` | 显式分钟键（`drivingDurationMinutes`、`drivingMinutes`、`driveMinutes`、`drivingDurationMin` 等）→ 原值；显式秒键 → `/60`；显式小时键（`driveDurationHours`、`drivingHours`、`driveDuring`、`drivingDuring` 等）→ `×60`；模糊键（`drivingDuration`、`drivingTime`、`driveTime`、`travelTime` 等）按分钟 | 分钟；非负；> 31 天拒绝 |
| `oilLiters` | `oilLiters`、`oilMass`、`oilConsume`、`oilConsumption`、`oilUsage`、`fuelLiters`、`fuelConsumption`、`dmhOil`、`dmhOilMass`、`dmhOilConsume`、`dmhFuel` 等 | 仅混动载荷读取（§4.8）；纯电强制 `null` |
| `raw` | 解包后载荷 | 含 `dayInfo` 等未知字段 |

**充电时长/驾驶时长的单位处理**（实现：`_kChargeDurationFactors` / `_kDrivingDurationFactors`）：

- 键名/路径含 `minute`/`min`/`mins` → 分钟；含 `second`/`sec`/`secs` → 秒；含 `hour`/`hr`/`hrs` 或字段语义为小时（`chargeDuring`、`chargeHours`、`driveDuring` 等）→ 小时。
- 优先级：`chargeDuring`（README 实测小时）→ 显式分钟键 → 显式秒键 → 显式小时键 → 模糊键（`chargeDuration`、`chargingDuration` 等按小时）。
- 驾驶：显式分钟键 → 显式秒键 → 显式小时键（含 `driveDuring`）→ 模糊键（`drivingDuration`、`driveTime` 等按分钟）。
- 目标值分别保留 2 位（小时）/ 1 位（分钟）小数。

> 说明：`driveTime` 在 demo raw 与 summary raw 中为**分钟**（与 model `drivingDurationMinutes` 对齐）；`driveDuring` 借鉴 `chargeDuring` 的小时语义。若真实上游的 `driveTime` 实际是小时，会放大 60 倍——这是已知不确定点（§9）。

### 4.4 `EnergyTrend` — `Normalize.energyTrend(envelope, month: ...)`

**dayInfo 来源**（按顺序）：

1. `envelope['data']` 本身为 `List` → 直接作为 day 列表；
2. 载荷顶层 `dayInfo`（README 实测字段；也支持 `dayInfos`、`dailyInfo`、`dailyList`、`dayList`、`dailyData`、`days`、`dayInfoList`、`energyDayInfo`、`trendInfo`、`trendList`）；
3. 载荷下 `trend` / `energyTrend` / `dailyTrend` / `trendData` 容器内的上述键；
4. `dayInfo` 为 JSON 字符串、或“日期 → 对象”的 Map（key 补为 `pt`）也兼容。

- 因此同一套方法既能解 `trend` 响应（`data.dayInfo`），也能解 `summary` 响应里的 `dayInfo`。demo 的 `rawResponses['trend']` 带 `dayInfo`，`rawResponses['summary']` 不带（见 §8）。
- 加载了 `isHasData == 0` / 空数据 → 空 `EnergyTrend`。

**日期与排序**：

- 日期候选：`pt`（首选）、`date`、`day`、`dayKey`、`statDate`、`statisticDate`、`statisticsDate`、`dataDate`、`calendarDate`、`recordDate`、`dt`、`time`、`timestamp`、`updateTime`；值类型见 §3.3。
- 无日期、或日期不在 `month` 窗口内的条目丢弃。
- 输出 `days` 按日期**升序**；同一天**去重**：保留解析出非空指标更多的一条；完整度相同保留**后出现**的一条（后写覆盖）。
- 只有日期、无任何指标（`distanceKm/energyKwh/chargeKwh/avgConsumption/avgSpeed/chargeDuration/rapidAccel/rapidDecel/aiDrivingKm` 全 null）的条目丢弃；不可解析日期丢弃。
- 输出列表不可变（`List.unmodifiable`）。

**逐日字段映射**（均为非负校验；混动键 `dmhMileage`/`dmhElc` 置于候选末尾）：

| `EnergyDay` 字段 | 主要候选键 | 单位 |
|---|---|---|
| `date` | `pt` / `date` / ... | 日历日 |
| `distanceKm` | `sumMileage`、`mileage`、`distanceKm`、`totalMileage`、`dayMileage`、`dailyMileage`、`runMileage`、`distance` 等 | km |
| `energyKwh` | `sumElc`、`elc`、`energyKwh`、`energy`、`dayElc`、`dayEnergy`、`totalElc` 等 | kWh |
| `chargeKwh` | `chargeDay`（README 实测，kWh）、`chargeDayKwh`、`chargeKwh`、`chargedKwh`、`chargeEnergy`、`dayCharge`、`chargeElc` 等 | kWh |
| `avgConsumptionKwhPer100Km` | `ecPer100kmAvg`、`avgConsumption`、`ecPer100km`、`energyConsumptionAvg` 等 | kWh/100km |
| `avgSpeedKmh` | `commSpeed`、`avgSpeedKmh`、`avgSpeed`、`averageSpeed` 等 | km/h |
| `chargeDurationHours` | `chargeDuring`（README 实测，小时）+ 分钟/秒/小时别名（同 §4.3） | 小时 |
| `rapidAccelCount` | `rapAccelsCnt` 等 | 次 |
| `rapidDecelCount` | `rapDecelsCnt` 等 | 次 |
| `aiDrivingKm` | `aiMileage`、`aiDrivingMileage`、`aiDriveMileage`、`aiDrivingKm` 等 | km |
| `raw` | 该日原始 Map | — |

> `EnergyDay` 模型没有 `rapidTurnCount`/`overspeedCount`/`drivingDuration` 字段；这些只出现在 summary / driving 聚合中。

### 4.5 `EnergyBreakdown` — `Normalize.energyBreakdown(summaryEnvelope, month: ...)`

**只在存在显式分项字段时生成 segments；否则 `hasData:false, segments:[]`。** 不按总量拆分、不用占比×总量反推、不把 `dayInfo` 当分项。

判定顺序：

1. **结构化容器**（优先）：载荷顶层（解包后）的
   `energyBreakdown`、`energyBreakdowns`、`breakdown`、`energyComposition`、`energyDistribution`、`energySegments`、`energySplit`、`energyStructure`、`energyDetail(s)`、`consumptionBreakdown`、`powerBreakdown`、`powerConsumptionBreakdown`、`subEnergy`、`subEnergyList`、`energyList`、`energyItems`、`*List`、`energyParts`、`parts`（完整见 `_kBreakdownContainers`）。容器可接受：
   - **List**：元素为 `{label|name|type|itemName|title|category|key|code|..., value|energy|energyKwh|elc|kwh|sumElc|amount|val|...}`。标签归一后映射：`driving/drive/驱动/行驶/驾驶/行车` → `驱动/colorIndex 0`；`ac/airCondition*/hvac/climate/空调/暖风/制冷/制热` → `空调/1`；`other(s)/misc/其他/其它/附件/低压` → `其他/2`。**未知标签**原样保留，`colorIndex = 3 + 未知序号`。只带 `ratio/percent` 而没有绝对值的条目被忽略。
   - **Map**：`{driving: 90, ac: 10, other: 5}` 或 `{driving: {energy: 90, ratio: 0.9}, ...}`；按 `驱动、空调、其他` 固定顺序输出；`total/unit/ratio` 等非分项键忽略；未知键忽略（不猜）。
   - **单条 Map**：`{name:'driving', value:90}`。
   - 包装 Map：`{items|list|segments|data|values: [...]}`。
2. **平铺绝对值字段**（结构化未产出 segments 时）：
   - 驱动：`drivingEnergy`、`drivingEnergyKwh`、`drivingElc`、`drivingElcKwh`、`driveEnergy`、`driveEnergyKwh`、`driveElc`、`driveKwh`、`drivingKwh`、`drivingConsumption`、`driveConsumption`、`sumDriveElc`、`drivePower` 等；
   - 空调：`acEnergy`、`acEnergyKwh`、`acElc`、`acElcKwh`、`acKwh`、`airConditionEnergy`、`airConditionerEnergy`、`airConditionElc`、`airConditionerElc`、`airConditioningEnergy`、`airConditionKwh`、`airConditionerKwh`、`acConsumption`、`acPower`、`hvacEnergy`、`climateEnergy` 等；
   - 其他：`otherEnergy`、`otherEnergyKwh`、`otherElc`、`otherElcKwh`、`otherKwh`、`otherConsumption`、`othersEnergy`、`otherPower`、`miscEnergy` 等。
   - 只输出**存在且可解析**的分项（缺失不补 0）；至少一个才 `hasData:true`。
3. `estimated` 恒为 `false`（normalizer 不推导）；`EnergySegment.unit` 使用默认 `kWh`。
4. `month` 参数保留但当前不参与计算；`summaryEnvelope` 支持 `data` / `data.result` / `isHasData==0` / `null`（空 → 空态）。

> 真实上游是否真的返回分项字段、字段名叫什么，README 未确认。若真实响应没有分项，界面必须展示「接口未提供分项数据」，不能拿总量凑比例。demo 的 `breakdown` 是示例层估算（`estimated:true`），见 §8。

### 4.6 `DrivingBehavior` — `Normalize.drivingBehavior(envelope, month: ...)`

载荷存在且至少一个业务字段可解析才返回对象（否则 `null`）。`month` 写入模型。

| 模型字段 | 主要候选键 | 单位 / 备注 |
|---|---|---|
| `distanceKm` | `mileage`、`sumMileage`、`monthMileage`、`totalMileage`、`totalDistance`、`distanceKm`、`drivingMileage`、`driveMileage`、`drivingDistance`、`distance` 等；混动回退 dmh | km |
| `avgSpeedKmh` | `commSpeed`、`avgSpeedKmh`、`avgSpeed`、`averageSpeed`、`meanSpeed`、`avgSpeedValue` 等 | km/h |
| `maxSpeedKmh` | `maxSpeedKmh`、`maxSpeed`、`topSpeed`、`highestSpeed` 等 | km/h |
| `rapidAccelCount` | 同 summary `_kRapidAccel` | 次 |
| `rapidDecelCount` | 同 summary `_kRapidDecel` | 次 |
| `rapidTurnCount` | 同 summary `_kRapidTurn` | 次 |
| `overspeedCount` | `overspeedCount`、`overspeedCnt`、`overSpeedCnt`、`speedingCount`、`overspeedTimes`、`exceedSpeedCnt` 等 | 次 |
| `aiDrivingKm` | 同 summary `_kAiDrivingKm` | km |
| `aiDrivingRatio` | `aiDrivingRatio`、`aiDriveRatio`、`aiDrivingPercent`、`aiDrivePercent`、`aiDrivingRate`、`aiDrivingProportion`、`aiMileageRatio`、`aiDrivingShare` 等 | 0..1；>1 且 ≤100 视为百分数 `/100`；>100 或负数 → 不采用；上游未给时用 `aiDrivingKm / distanceKm` 推导（两者存在、distance>0、比值 ≤1；微超 1 截到 1） |
| `drivingDurationMinutes` | 同 summary 时长规则（`driveDuring` 小时；`driveTime`/`drivingDuration` 按分钟） | 分钟 |
| `energyKwh` | 同 summary `_kSummaryEnergy`；混动回退 dmh | kWh |
| `raw` | 解包后载荷 | — |

### 4.7 `ChargingBehavior` — `Normalize.chargingBehavior(envelope, month: ...)`

载荷存在且至少一个业务字段可解析才返回对象（否则 `null`）。

| 模型字段 | 主要候选键 | 单位 / 备注 |
|---|---|---|
| `chargeCount` | `chargeCount`、`chargeTimes`、`chargeCnt`、`chargeNum`、`chargingCount`、`totalChargeCount`、`chargeFrequency` 等 | 次；非负整数；**没有**由 `fastCount+slowCount` 推导（缺失为 null） |
| `chargedKwh` | `chargeMonth`（README 实测月充电量，kWh）、`chargeMonthKwh`、`chargeKwh`、`chargedKwh`、`chargeEnergy`、`monthCharge`、`totalChargeKwh`、`chargeAmount`、`sumCharge` 等 | kWh；非负；不取 `chargeDay` |
| `chargeDurationHours` | `chargeDuring`（小时）及分钟/秒/小时别名 | 小时；非负；> 744h 拒绝 |
| `fastCount` | `fastChargeCount`、`fastChargeCnt`、`fastChargingCount`、`rapidChargeCount`、`quickChargeCnt`、`dcCount`、`dcChargeCount`、`dcChargeCnt`、`fastChargeTimes`、`fastCount` 等 | 次；非负整数 |
| `slowCount` | `slowChargeCount`、`slowChargeCnt`、`slowChargingCount`、`acCount`、`acChargeCount`、`acChargeCnt`、`slowChargeTimes`、`slowCount` 等 | 次；非负整数 |
| `chargeDays` | `chargeDays`、`chargeDayCount`、`chargeDayCnt`、`chargingDays`、`chargeDayNum`、`chargeDaysCount` 等 | 天；非负整数；**不含 `chargeDay`**（那是 kWh） |
| `avgPowerKw` | `avgPowerKw`、`avgChargePower`、`avgChargingPower`、`avgChargePowerKw`、`chargeAvgPower`、`avgPower`、`averageChargePower` 等 | kW；非负；见功率单位规则 |
| `maxPowerKw` | `maxPowerKw`、`maxChargePower`、`maxChargingPower`、`maxChargePowerKw`、`peakPower`、`maxPower` 等 | kW；非负；见功率单位规则 |
| `raw` | 解包后载荷 | — |

- 模型 getter `derivedAvgPowerKw = chargedKwh / chargeDurationHours` 由 UI/模型自行使用；normalizer 不把推导值写进 `avgPowerKw`（避免把推导伪装成上游字段）。若 raw 提供 `avgChargePower`/`avgPowerKw` 则原样解析。
- **功率单位规则（`_powerKw`）**：
  - 候选键/路径含 `kw` → 视为 kW；
  - 含 `watt`、`powerw` 或以 `w` 结尾 → 视为 W，`/1000`；
  - 否则按数值启发式：`> 500` 视为 W（`/1000`），其余视为 kW；
  - 合理范围 0..400 kW；超范围则尝试下一个候选键。
  - 例：`chargingPower: 7000` → 7.0 kW；`chargingPower: 7.2` → 7.2 kW；`maxPowerKw: "7.2"` → 7.2；`chargingPowerW: "11000"` → 11.0。

### 4.8 纯电 / 混动判定（`_powertrainOf`）

README：`energyType="0"`（AP4EM）为纯电；`dmh*`/`oil*` 仅混动分支使用；**纯电响应也会返回这些字段，不能用它们判车型**。

判定顺序（仅用于是否读 `dmh*/oil*` 与混动回退键）：

1. 显式混动标志为真：`isHybrid`、`hybrid`、`isPhev`、`isDmh`、`isPlugInHybrid`、`hasEngine` → **hybrid**；若这些字段明确为假 → 记 `explicitNotHybrid`。
2. 类型字段（`energyType`、`energy_type`、`energyTypeCode`、`energyTypeValue`、`powertrainType`、`powerType`、`powerTrainType`、`vehicleEnergyType`、`carEnergyType`、`fuelType`、`vehicleType`、`carType`、`powerSource`）：
   - `"0"` / `"0.0"` / `ap4em` / 含 `electric` / `纯电` / `ev` / `bev` / `battery` → **pure**；
   - 含 `hybrid` / `dmh` / `phev` / `hev` / `混动` / `插混` / `油电` → **hybrid**。
3. `explicitNotHybrid` → **pure**。
4. 否则若任一 `oil*/dmhOil*` 字段或 `dmhElc` 等 dmh 能量字段为**正数** → **hybrid**（无类型信息时按有燃油/混动数据推断）。
5. 否则 **unknown**（按纯电展示，不读燃油字段）。

行为差异：

| 场景 | 普通字段 | dmh 回退 | `oilLiters` |
|---|---|---|---|
| pure（如 `energyType:"0"`） | 读取 | **不读取** | 强制 `null`（即使 raw 里有 `oilMass`/`dmhOilMass`） |
| hybrid | 读取（优先） | 普通字段缺失时回退 `dmhMileage`/`dmhElc`/`dmhEcPer100kmAvg` 等 | 读取 `oil*/dmhOil*` |
| unknown（无任何线索） | 读取 | 不读取 | `null` |

- 纯电响应仅含 dmh 字段、没有普通字段时，summary 返回 `null`（不会把 `dmhElc` 当纯电月耗电）。
- 注意：若 `energyType` 用未文档化的数字（如 `"1"`）且无 oil/dmh 正值，不会被判为 hybrid；这类响应的 dmh 字段不会进入纯电指标。真实混动字段编码未在 README 给出，属于已知不确定点。
- 已知不确定：纯电响应里若出现正数 `oil*` 而 `energyType` 缺失（没有 `"0"` 或任何类型字段），第 4 步会把它判成 hybrid 并展示油量。真实纯电响应带 `energyType`（README 实测为 `"0"`），正常不会触发；如后续实测发现纯电响应没有 `energyType` 却带正值 oil 字段，需要调整启发式（见 §9）。

## 5. 车况 `VehicleStatus` — `Normalize.vehicleStatus`

### 5.1 总体思路

README 仅确认 Zone 车况 `data` 为 `VehicleMappingDateBean`，**未给出完整字段名**。因此车况解析比能耗更宽容：

1. 解包 envelope（同 §2；`isHasData==0` / `data==null` → 空车况，保留 raw）。
2. 对载荷做有限深度（5 层）**扁平化**：记录每个键的归一化路径、归一化键名、原始值；同时记录 Map 条目本身（便于容器模式）。
3. 每个字段按**候选键优先级**查找：先按候选键名（大小写/下划线/连字符无关，如 `battery_percent` ≈ `BatteryPercent`），支持点分路径（如 `battery.percent`、`temperature.exterior`）匹配路径后缀；命中但无法解析时**继续尝试下一个候选键**。
4. 对布尔/门/窗/胎压/温度等再尝试**容器模式**：
   - `{lock: {status: 'locked'}}`、`{ac: {status: 'on'}}`、`{online: {status: 'online'}}`、`{charging: {status: 'charging'}}`；
   - `{temperature: {exterior: 9, interior: 21}}`；
   - `{doors: {frontLeft: 'closed', ...}}`、`{windows: [{position:'FL', status:'closed'}, ...]}`、`{trunk: {status: 'open'}}`；
   - `{tirePressure: {frontLeft: 240, ...}}`、`{tirePressure: {frontLeft: {pressure: 240}}}`、`{tyreList: [{position:'FL', pressure: 240}, ...]}`。
5. 不认识的字段原样保留在 `raw`；不认识的枚举/状态码不会硬猜成布尔（如 `lockStatus: "2"`、`chargeState: "3"` → 对应布尔 null，`chargeStateRaw` 保留 `"3"`）。

### 5.2 字段候选键（主要；完整常量在 `status_parser.dart`）

| 模型字段 | 主要候选键（含嵌套路径/容器示例） | 单位 / 换算 |
|---|---|---|
| `batteryPercent` | `soc`、`socPercent`、`socValue`、`batterySoc`、`batteryPercent`、`batteryPercentage`、`batteryLevel`、`batteryLevelPercent`、`batteryChargePercent`、`batteryCapacityPercent`、`batteryRemain`、`batteryRemaining`、`remainingBattery`、`remainingPower`、`powerPercent`、`powerBatteryPercent`、`powerBatterySoc`、`elecPercent`、`electricityPercent`、`chargePercent`、`batteryRatio`、`battery`（标量）；路径 `battery.percent/level/value/soc/remaining`、`batteryInfo.*`、`batteryData.*`、`batteryManagement.soc`、`bms.soc/percent/level`、`powerBattery.*`、`ev.battery.*`、`vehicle.battery.*`、`status.*`、`power.battery.*` 等 | `%`；0..100 原样；`>100 且 ≤1000` → `/10`（千分比，如 `"780"`→78，`"1000"`→100）；`>1000`/负数/非数值 → `null`；`0` 有效。不识别 0..1 小数制。 |
| `rangeKm` | `rangeKm`、`remainingRange`、`enduranceMileage`、`rangeMileage`、`batteryRange`、`electricRange`、`pureElectricRange`、`remainingMileage`、`remainRange`、`residualRange`、`availableRange`、`drivingRange`、`cruisingRange`、`batteryEndurance`、`endurance`、`continueMileage`、`evRange`、`displayRange`、`rangeValue`、`range`、`totalRange`；路径 `battery.range/endurance`、`rangeInfo.*`、`vehicle.range`、`status.range` 等 | km；0..3000；非负 |
| `odometerKm` | `odometerKm`、`odometer`、`odometerMileage`、`totalMileage`、`totalMileageKm`、`totalOdometer`、`mileage`、`totalDistance`、`totalTravelMileage`、`accumulatedMileage`、`accumMileage`、`totalKm`、`vehicleMileage`、`odo`、`odoKm`、`sumMileage` 等；路径 `odometer.value/totalMileage/mileage`、`mileage.total/value`、`mileageInfo.*`、`vehicle.odometer/totalMileage/mileage`、`vehicleData.*` 等 | km；0..3,000,000；非负 |
| `frontLeftTireBar` / `frontRightTireBar` / `rearLeftTireBar` / `rearRightTireBar` | 组合生成：`frontLeft/leftFront/fl/左前/左前轮` × `TirePressure/TyrePressure/TirePressureBar/TirePressureKpa/Tire/Tyre/WheelPressure/Wheel/Pressure/TirePressureValue/Bar/Kpa/胎压/轮胎压`，前缀式 `tirePressureFrontLeft`、`tyrePressureFrontLeft`、`tirePressureFL`、`tireFL`、`wheelPressureFrontLeft` 等；容器 `tirePressure`/`tyrePressure`/`tyres`/`wheels`/`tpms`/`胎压` 等 + 位置 token（`frontLeft/FL/左前/1`…）；容器下再嵌 `pressure/value/bar/kpa`；列表 `tyreList`/`tireList`/`tires`/`tpms` 等（`{position|name|wheel|..., pressure|value|bar|kpa|...}`） | bar；见 §5.3 |
| `exteriorTempC` | `exteriorTempC`、`exteriorTemperature`、`exteriorTemp`、`outsideTemperature`、`outsideTemp`、`outdoorTemperature`、`outdoorTemp`、`externalTemperature`、`externalTemp`、`ambientTemperature`、`ambientTemp`、`envTemperature`、`environmentTemperature`、`outTemp`、`carExteriorTemperature`、`车外温度`、`外部温度`、`室外温度`、`环境温度`；路径 `temperature.exterior/outside/outdoor/external/ambient`、`temperatureInfo.*`、`climate.outsideTemp`、`environment.temperature`；容器 `temperature`/`temp`/`environment`/`ambient`/`climate`/`weather` 等 | °C；-60..100；不识别 °F |
| `interiorTempC` | `interiorTempC`、`interiorTemperature`、`interiorTemp`、`insideTemperature`、`insideTemp`、`indoorTemperature`、`indoorTemp`、`inTemperature`、`inTemp`、`innerTemperature`、`innerTemp`、`cabinTemperature`、`cabinTemp`、`cabTemperature`、`vehicleInteriorTemperature`、`车内温度`、`内部温度`、`车厢温度`、`座舱温度`；路径 `temperature.interior/inside/indoor/cabin/in`、`temperatureInfo.*`、`climate.insideTemp`、`cabin.temperature`；容器同上 | °C；-60..100 |
| `isLocked` | `isLocked`、`locked`、`lockStatus`、`lockState`、`doorLockStatus`、`doorLockState`、`centralLock`、`centralLockStatus`、`carLockStatus`、`vehicleLockStatus`、`lockStatusValue`、`lockSts`、`lockFlag`、`doorLock`、`doorLockFlag`、`isDoorLocked`、`isCarLocked`、`carLocked`、`vehicleLocked`、`lock`、`车门锁状态`、`车锁状态`、`锁车状态`、`门锁状态`、`中控锁状态`、`是否锁车`；容器 `lock`/`lockInfo`/`doorLock`/`centralLock`/`carLock`/`vehicleLock`/`lockData` 等 + `status/state/value/locked/isLocked/lockStatus/lockState/flag/closed/sts` | 布尔；`locked/closed/"1"/true` → true；`unlocked/open/"0"/false` → false；未知码 null |
| `doorsClosed` | `doorsClosed`、`doorClosed`、`isDoorsClosed`、`allDoorsClosed`、`doorClosedState`、`doorsClosedState`、`doorClosedStatus`、`doorClosedFlag`、`allDoorClosed`、`doorStatus`、`doorsStatus`、`doorState`、`doorsState`、`doorStates`、`车门状态`、`车门关闭状态`、`四门状态`、`车门`、`四门`；反向键 `doorsOpen`、`doorOpen`、`isDoorsOpen`、`anyDoorOpen`、`doorOpened`、`doorOpenStatus` 等（取反）；容器 `door`/`doors`/`doorInfo`/`doorStatus`/`doorState`/`carDoor`/`vehicleDoor` 等（Map 或 List；`{frontLeft:'closed',...}`、`[{position:'FL', status:'closed'}]`、`{frontLeft:{status:'closed'}}`） | 布尔；open/closed 语义见 §5.4；容器内同时出现锁车字段不会当作“门已关” |
| `windowsClosed` | `windowsClosed`、`windowClosed`、`isWindowsClosed`、`allWindowsClosed`、`windowClosedState`、`windowsClosedState`、`windowClosedStatus`、`windowCloseStatus`、`windowStatus`、`windowsStatus`、`windowState`、`windowsState`、`车窗状态`、`车窗关闭状态`、`车窗`、`四窗状态`；反向键 `windowsOpen`、`windowOpen`、`isWindowOpen` 等；容器 `window`/`windows`/`windowInfo`/`windowStatus`/`windowState`/`carWindow`/`vehicleWindow` 等 | 布尔；同上 |
| `trunkClosed` | `trunkClosed`、`trunkClose`、`isTrunkClosed`、`trunkClosedState`、`trunkCloseStatus`、`trunkClosedStatus`、`trunkClosedFlag`、`trunkState`、`trunkStatus`、`trunkDoorClosed`、`trunkDoorState`、`trunkDoorStatus`、`tailgateClosed`、`tailgateState`、`tailgateStatus`、`backDoorClosed`、`backDoorStatus`、`后备箱状态`、`后备箱关闭状态`、`尾门状态`、`行李箱状态`、`后备箱`、`尾门`；反向键 `trunkOpen`、`isTrunkOpen`、`tailgateOpen`、`trunkDoorOpen` 等；容器 `trunk`/`trunkInfo`/`trunkStatus`/`tailgate`/`backDoor`/`后备箱`/`尾门`/`行李箱` 等 | 布尔；同上 |
| `isOnline` | `isOnline`、`online`、`onlineStatus`、`onlineState`、`onlineFlag`、`onlineSts`、`vehicleOnline`、`vehicleOnlineStatus`、`carOnline`、`isVehicleOnline`、`tboxOnline`、`terminalOnline`、`deviceOnline`、`isConnected`、`connected`、`connectStatus`、`connectionStatus`、`networkStatus`、`netStatus`、`linkStatus`、`onlineDesc`、`在线状态`、`是否在线`、`车辆在线状态`；容器 `online`/`network`/`connect`/`connection`/`tbox` 等 + `status/state/value/online/isOnline/flag/connected/netStatus` | 布尔；online/connected/1/true/在线 → true；offline/disconnected/0/false/离线 → false；未知码 null |
| `isCharging` | `isCharging`、`charging`、`isCharge`、`chargeFlag`、`chargingFlag`、`chargeStatus`、`chargingStatus`、`chargeState`、`chargingState`、`chargingSts`、`chargeSts`、`carCharging`、`vehicleCharging`、`isChargingStatus`、`chargeStatusValue`、`chargeStateValue`、`充电状态`、`是否充电`、`充电中`、`正在充电`；容器 `charging`/`charge`/`chargeInfo`/`chargeData`/`chargeStatus`/`chargeState` 等 + `status/state/value/charging/isCharging/chargeStatus/flag/...`；电池容器 `battery`/`batteryInfo`/`bms`/`ev`/`powerBattery` + `charging/isCharging/chargeStatus/...` | 布尔；charging/CHARGING/充电中/1/true → true；not_charging/idle/off/0/false/未充电/充电完成/已充满 → false；未知码（如 `"2"`、`"3"`）→ null，raw 保留 |
| `acOn` | `isAcOn`、`acOn`、`acStatus`、`acState`、`acFlag`、`acSwitch`、`acSwitchStatus`、`acPowerStatus`、`acPower`、`airConditioningStatus`、`airConditioningOn`、`airConditionerStatus`、`airConditionerOn`、`airConditionStatus`、`airConditionOn`、`climateStatus`、`hvacStatus`、`acWorkingStatus`、`acRunStatus`、`空调状态`、`空调开关`、`空调是否开启`、`ac`；容器 `ac`/`airCondition`/`airConditioner`/`airConditioning`/`climate`/`hvac` 等 + `status/state/value/on/isOn/power/powerStatus/switch/switchStatus/running/open/...` | 布尔；on/open/开启/1/true → true；off/closed/关闭/0/false → false；未知码 null |
| `chargingRemainingMinutes` | 显式分钟：`chargingRemainingMinutes`、`remainingChargingMinutes`、`chargeRemainingMinutes`、`chargingRemainingMin`、`remainingTimeMinutes` 等；小时：`chargingRemainingHours` 等（×60）；秒：`chargingRemainingSeconds` 等（÷60）；通用：`chargingRemainingTime`、`remainingChargingTime`、`chargeRemainingTime`、`chargingTimeRemaining`、`chargingRemainTime`、`timeToFullCharge`、`timeToFull`、`remainingTime`、`remainTime` 等；容器 `charging`/`charge`/`chargeInfo`/`chargeData` 等 + `remainingTime/remainingMinutes/timeRemaining/remainTime/timeToFull/duration/remainingHours/remainingSeconds` | 分钟；非负；≤ 7 天；通用键数值 > 1440（24h）时按秒处理（`/60`） |
| `chargingPowerKw` | `chargingPowerKw`、`chargingPower`、`chargePowerKw`、`chargePower`、`chargingKw`、`chargeKw`、`chargingRateKw`、`chargeRateKw`、`chargingRate`、`chargeRate`、`chargingPowerNow`、`currentChargingPower`、`acChargingPower`、`dcChargingPower`、`chargingWatt`、`chargingPowerW`、`chargePowerW`；路径 `charging.power`、`charge.power`、`charging.powerKw`、`chargingInfo.power` 等；容器 `charging`/`charge`/`charger` 等 + `power/powerKw/powerValue/kw/watt/rate` | kW；W→kW 规则同 §4.7；0..400 kW；非负 |
| `chargeStateRaw` | `chargeState`、`chargeStateRaw`、`chargeStatus`、`chargingState`、`chargingStatus`、`chargeSts`、`chargingSts`、`chargeStateCode/Name/Desc`、`chargeStatusName/Desc`、`chargeStateValue`、`充电状态`、`充电状态值` | **原值字符串**（未知码不猜含义）；数字/布尔转字符串；Map/List 跳过 |
| `powerModeRaw` | `powerMode`、`powerModeRaw`、`powerModeCode/Name/Desc/Status/Sts`、`powerState`、`powerStatus`、`powerStateRaw`、`powerSts`、`vehiclePowerMode/State/Status`、`carPowerMode/State`、`ignitionState/Status`、`accStatus`、`runningState`、`startState`、`电源模式`、`车辆电源模式`、`电源状态`、`车辆电源状态`、`上电状态` | **原值字符串**；同上 |
| `updatedAt` | `updatedAt`、`updateTime`、`updateAt`、`updateDate`、`lastUpdateTime`、`lastUpdatedAt`、`lastUpdateDate`、`dataUpdateTime`、`statusUpdateTime`、`reportTime`、`reportedAt`、`collectTime`、`sampleTime`、`refreshTime`、`syncTime`、`modifyTime`、`vehicleTime`、`carTime`、`eventTime`、`dataTime`、`createTime`、`updateTimestamp`、`timestamp`、`time`；路径 `update.value/time/timestamp`、`updateInfo.time`、`status.updateTime`、`vehicleStatus.updateTime`、`baseInfo.updateTime` 等；容器 `update`/`updateInfo`/`time`/`timestamp` 等 + `time/value/timestamp/updateTime/updatedAt/date/ts` | 日期解析（§3.2）；兼容 ISO、空格日期、斜杠、紧凑时间、秒/毫秒时间戳 |
| `raw` | 解包后的 data 载荷 | 含未知字段 |

> 候选键是**按优先级排列**的；同一字段只要前面候选键能解析出合法值就采用，后面的不覆盖。因此如果真实响应同时含多个同义字段（如既有 `soc` 又有 `batteryLevel`），以列表靠前的为准。

### 5.3 胎压换算（`_tireBar`）

1. 数值必须 > 0（`0` 视为缺失/无传感器）。
2. 单位判定优先级：
   - 原始字符串包含 `kpa`（如 `"240 kPa"`）→ kPa；包含 `bar`（如 `"2.4 bar"`）→ bar；
   - 命中的键/路径包含 `kpa` → kPa；包含 `bar` → bar；
   - 否则按数值启发式：`> 20` → kPa（`/100`）；`<= 10` → bar；`10 < v <= 20` → **无法判断，返回 null**（既不是合理 bar 也不是合理 kPa 的 10~20 区间）。
3. 换算后合理范围 **0.5..8.0 bar**，保留 2 位小数；超范围返回 null（如 `2400` → 24 bar 拒绝；`2400 kPa` 同理）。
4. 文本如 `"240kPa"`、`"2.45bar"` 由 `_num` + 字符串单位检测处理。

示例：`240` → 2.4；`245` → 2.45；`2.4` → 2.4；`2.4 bar` → 2.4；`235 kPa` → 2.35；`15` → null；`0` → null；`2400` → null。

### 5.4 布尔词表（`_parseBool`）

通用（所有类型）：

- 数值：`1` → true，`0` → false；其他数字（如 `2`、`-1`）→ null。
- 字符串：先去空白，若整体可解析为数字则按数值规则（`"1"`/`"1.0"` → true，`"0"` → false，`"2"` → null）；再归一化（小写、去分隔符）。
- 通用词：`true/yes/y/是` → true；`false/no/n/否` → false。

按语义追加：

| 类型 | true 追加词 | false 追加词 |
|---|---|---|
| lock（锁车） | `lock`、`locked`、`close`、`closed`、`shut`、`已锁`、`锁车`、`上锁`、`已锁定`、`锁止`、`关闭`、`锁上` | `unlock`、`unlocked`、`open`、`opened`、`ajar`、`未锁`、`解锁`、`未锁定`、`打开`、`开启`、`未上锁`、`开锁`、`未关` |
| closed（门/窗/后备箱关闭） | `closed`、`close`、`shut`、`已关闭`、`关闭`、`关`、`全关`、`关好` | `open`、`opened`、`ajar`、`打开`、`开启`、`未关闭`、`未关`、`开`、`开启状态` |
| online | `online`、`connected`、`connect`、`on`、`active`、`在线`、`已在线`、`已连接`、`连接`、`在线状态` | `offline`、`disconnected`、`disconnect`、`off`、`inactive`、`离线`、`未在线`、`断开`、`未连接`、`离线状态` |
| charging | `charging`、`charge`、`ischarging`、`incharging`、`on`、`started`、`start`、`active`、`充电中`、`充电`、`正在充电` | `notcharging`、`nocharging`、`uncharged`、`idle`、`discharging`、`off`、`stopped`、`stop`、`finished`、`complete`、`completed`、`full`、`charged`、`chargefull`、`未充电`、`停止充电`、`充电完成`、`已充满`、`已结束`、`放电中`、`未在充电`、`充电结束` |
| ac（空调） | `on`、`open`、`opened`、`started`、`start`、`running`、`active`、`enabled`、`enable`、`开启`、`打开`、`运行中`、`运行`、`已开启` | `off`、`closed`、`close`、`stopped`、`stop`、`inactive`、`disabled`、`disable`、`关闭`、`停止`、`未开启` |
| flag（`isAiSmartDriving` 等开关） | `on`、`started`、`start`、`running`、`active`、`enabled`、`enable`、`开启`、`打开`、`运行中`、`已开启` | `off`、`stopped`、`stop`、`inactive`、`disabled`、`disable`、`关闭`、`停止`、`未开启` |

- **反向键**（`doorOpen`/`windowsOpen`/`trunkOpen` 等）用 `ac` 词表解析“open=true”后取反；因此 `doorOpen: true`/`"open"`/`"1"` → `doorsClosed=false`，`doorOpen: false`/`"closed"`/`"0"` → `doorsClosed=true`。
- 未知字符串（`"unknown"`、`"fault"`、`"2"` 等）→ null，不猜。
- 对容器 Map/List 的“全部关闭”判断：只采集**位置键**（`frontLeft`、`left`、`左前`、`fl` 等）或**状态键**（`status/state/value/closed/isClosed/open/isOpen/...`）的标量值；`lockStatus: "locked"` 之类锁车字段不会被算作“门已关”。任一采集值为 false → 整体 false；至少采集到一个值才返回（否则 null）。

### 5.5 空数据与原始值

- `data == null` / 空对象 → `VehicleStatus(raw: {})`，`hasAnyData == false`。
- `isHasData == 0` → 所有业务字段 null（包括 `batteryPercent`、`updatedAt`），`raw` 保留该载荷（如 `{'isHasData': 0, ...}`）。
- 只有未知字段 → 业务字段全 null，`raw` 保留未知字段，`hasAnyData == false`。
- `hasAnyData` 由模型定义：`batteryPercent`、`rangeKm`、`odometerKm`、`frontLeftTireBar`、`isLocked`、`isCharging`、`updatedAt` 任一非空即为 true（其余字段非空但上述全空时模型 getter 仍为 false，属模型既有定义）。

## 6. 示例数据 `DemoData`（`lib/services/demo/demo_data.dart`）

> 仅示例模式使用；所有示例页面/记录必须标注「示例数据」。不使用真实 VIN、车牌、手机号或真实响应。

### 6.1 固定信息

| 项 | 值 |
|---|---|
| `demoAccountPhoneMasked` | `'138****0707'` |
| `vehicles[0]` | VIN `LSJDEM07A0A000001`，车牌 `沪A·D0707`，`MG07 620 长续航版`，`relation:'1'`，`source:'demo'`，`seriesName:'MG07'` |
| `vehicles[1]` | VIN `LSJDEM07A0A000002`，车牌 `沪A·D0708`，`MG07 540 标准版`，`relation:'1'`，`source:'demo'`，`seriesName:'MG07'` |
| `demoVin` | `'LSJDEM07A0A000001'`（`DemoData` 额外提供的常量） |
| warnings | `['示例数据，非真实车辆数据']`（测试断言包含「示例数据」） |
| `partial` | 恒 `false`（示例数据不是“部分缓存 + 空数据补齐”） |

### 6.2 `statusFor(vin, {now})`

- 第一辆：电量 **78%**、续航 **486 km**、总里程 **12486.4 km**、胎压 **2.4 / 2.45 / 2.35 / 2.4 bar**、车外 18°C、车内 22.5°C、锁车/门窗后备箱关闭/在线、未充电、空调关、`chargeStateRaw:'未充电'`、`powerModeRaw:'READY'`。
- 第二辆：电量 **64%**、续航 **392 km**、总里程 **8231.7 km**、胎压 **2.35 / 2.4 / 2.3 / 2.35 bar**、车外 18°C、车内 21.5°C，其余状态同上。
- `updatedAt = (now ?? DateTime.now()) - 4 分钟`（示例“最近同步”时间）。
- `raw = {'demo': true, 'note': '示例数据，非真实车辆', 'vehicleName': ...}`。
- 未知 VIN：按第二辆以外处理（即使用第一辆配置），不抛异常。
- 确定性：相同 `vin` + 相同 `now` → 结果完全相同（仅 `updatedAt` 随 `now` 变化）。

### 6.3 `energyBundle({vin, month, now})` 生成方式（当前实现）

- **支持范围**：`month` 为 `YYYY-MM` 且不晚于 `now` 所在月份 → 生成；未来月份、非法月份（格式/月数非法）→ 空包（`hasData:false`、`rawResponses:{}`、`config/accumulate` 为默认空对象、`warnings` 仍含示例标记、`fetchedAt: now`）。
- **覆盖月份**：最近 6 个有数据月份（当前月 + 前 5 个月）一定生成；当前实现中**任意更早的过去月份也生成**（不限于 6 个月；README 对外描述为“覆盖最近 6 个月以上”）。测试只锁定最近 6 个月有数据、未来/非法月份为空。
- **当前月 vs 历史月**：当前月只生成 1 日..`now.day`（含今天）；历史月生成整月 1..`daysInMonth`。不出现未来日期。
- **确定性随机**：`seed = FNV-1a(vin + '|' + month)`（31 位，非线性混合 `h ^ (h >> 13)`，0 则置 1）；RNG 为 LCG：`state = (state * 1103515245 + 12345) & 0x7fffffff`；不依赖 `dart:math Random`。相同 `vin+month` 的月度数据恒定；`now` 只影响当前月截止日、`updatedAt/fetchedAt/raw updateTime`。在 Dart VM（Android/iOS/桌面）上确定；不是为 Web 数值精度设计的随机源。
- **里程/电耗/电量**：
  - 先按 `baseConsumption`（620 版 14.1、540 版 14.9 kWh/100km）及每日随机电耗生成每日里程/耗电；
  - 工作日里程 26–66 km、周末 18–72 km（540 版 ×0.92），约 7% 工作日 / 24% 周末停驶；
  - 每日电耗 = `base + [-1.0, 1.2] + (周末 -0.15)`，下限 11.8；`日耗电 = 日里程 × 日电耗 / 100`；
  - 实测最近 6 个月（`now=2026-12-30`）：月度里程约 **979–1487 km**、平均电耗约 **14.0–15.1 kWh/100km**、月耗电约 **146–213 kWh**。注意：原建议区间“电量 180–260 kWh”在当前实现中部分月份低于 180（VIN001 2026-09/11/12 = 166.18/159.11/176.37；VIN002 2026-08/09/10/11/12 也低于 180）；月度里程均在 800–1600 内；当前月为 30 天时接近整月。
- **趋势**：`EnergyDay` 每个自然日一条（停驶日 `distanceKm=0`，`avgConsumption/avgSpeed=null`，`rapid*=0`，`aiDrivingKm=0`，`chargeKwh=0`，`chargeDurationHours=0`）；日里程/耗电按日四舍五入（1/2 位）；`aiDrivingKm` 为里程的 4%–38%（工作日 12–38%、周末 4–20%）；急加速/急减速/急转弯分别约为每 100 km 1.2–3.6 / 0.8–2.4 / 1.6–4.2 次；`activeDays` = 里程 >0 的天数。
- **充电**：
  - 充电日从 2 日..`lastDay` 按 16% 概率抽取；若为空且 `lastDay>=3` 补 `round(lastDay/2)`；`lastDay>=14` 至少 2 次、否则至少 1 次（`lastDay<3` 可能 0 次）；最多 6 次；最近的 6 个月均为 **2–6 次**；
  - 月充电量 = 月耗电 × `[0.62, 0.84]`（无充电日时为 0），按权重分到各充电日；恒 ≤ 月耗电；
  - **每次充电序列的最后一次为快充**（38–52 kW），其余为慢充（6.6–11.2 kW）；故有充电的月份 `fastCount=1`、`slowCount=count-1`；
  - 充电时长 = 该次充电量 / 功率，合计为月充电时长；`avgPowerKw = 月充电量 / 月充电时长`，`maxPowerKw = 最大单次功率`；`chargeDays = chargeCount`；
  - 当前月为 1–2 日时可能没有充电日：`chargeCount=0`、`chargedKwh=0`、`chargeKwh=0`（不再出现“0 次充电却有充电量”的旧边界）。
- **驾驶行为**：`summary` 与 `driving` 的里程/电耗/均速/最高速/急加速/急减速/急转弯/AI 里程/AI 占比/驾驶时长一致；`overspeedCount = round(月里程/100 × [0.15, 0.50])`；`aiDrivingRatio = round4(AI 里程 / 总里程)`；`driving` 的 `energyKwh = 月耗电`。
- **分项分布（示例层估算）**：`驱动 = round1(总耗电 × 0.82)`、`空调 = round1(总耗电 × 0.12)`、`其他 = round1(总耗电 - 驱动 - 空调)`；`hasData:true`、`estimated:true`。这是**示例数据自身的估算**，不经过 `Normalize.energyBreakdown`。
- **累计数据**：`baseKm`（620 版 12486.4 / 540 版 8231.7）+ 当前目标月里程；`totalEnergyKwh = totalKm × per100 / 100`（620 版 per100=13.9、540 版 14.6）；`totalChargeKwh = totalEnergy × 0.86`；`avgConsumptionKwhPer100Km = round1(当前月平均电耗 ?? per100)`；`updatedAt = now`。累计值只覆盖“演示基准里程 + 目标月”，不是真实生命周期数据，也不随 6 个月窗口累加。
- **配置**：`energyType:'0'`、`energyTypeLabel:'AP4EM · 纯电'`、`isAiSmartDriving:true`、`dataSource:'1'`、`hasData:true`。
- `fetchedAt = now`；`warnings = _demoWarnings`；`partial = false`。

### 6.4 `rawResponses` 形态（六个 envelope）

`rawResponses` 键固定为 `config / accumulate / summary / trend / driving / charging`，每个是 `{code: 200, data: {...}}`，带 `demo: true` 标记。均体现真实数据形态：

- **数字字符串**：`sumMileage: "1388.0"`、`sumElc: "196.60"`、`ecPer100kmAvg: "14.2"`、`chargeMonth: "162.27"`、`chargeDuring: "15.72"`、`avgChargePower: "10.32"` 等；
- **整数计数**：`rapAccelsCnt: 34`、`chargeCnt: 4`、`fastChargeCnt: 1` 等；
- **dayInfo 乱序**：`trend.data.dayInfo` 由升序列表反转后再首位移到末尾（元素数 >2 时确保非升序）；`pt` 为 `YYYYMMDD` 字符串；
- **时间戳**：`accumulate.data.updateTime` 为毫秒时间戳；`demo` 标记保留；
- 字段名覆盖：`sumMileage`、`sumElc`、`sumCharge`、`ecPer100kmAvg`、`chargeMonth`、`chargeCnt`、`chargeDuring`、`commSpeed`、`maxSpeed`、`rapAccelsCnt`/`rapDecelsCnt`/`rapTurnsCnt`、`activeDays`、`aiMileage`、`driveTime`、`fastChargeCnt`/`slowChargeCnt`/`chargeDays`、`maxChargePower`、`avgChargePower`、`overSpeedCnt` 等；
- 当前 `rawResponses['summary']` **不含 `dayInfo`**（只在 `trend` 响应中）；`rawResponses['summary']` **不含分项字段**；
- `rawResponses['accumulate']` 的数值由 `bundle.accumulate` 派生（与模型一致）；
- `rawResponses['driving']` 的 `overSpeedCnt` 与模型 `overspeedCount` 同源；
- `rawResponses['charging']` 包含 `avgChargePower`，与模型 `avgPowerKw` 一致。

> raw 响应是“代表性示例”，demo 模型是直接生成的，不通过 Normalize 回填；测试分别验证模型自洽性与 raw→Normalize 对齐（见 §7/§8）。

### 6.5 与 Normalize 的已知差异（重要）

| 项 | demo 模型 | Normalize(raw) | 说明 |
|---|---|---|---|
| 分项分布 | `breakdown` 有 3 段（82%/12%/其余），`estimated:true` | `rawResponses['summary']` 无分项字段 → `hasData:false, segments:[]` | 有意保留：normalizer 不凭空拆分；示例层用 `estimated:true` 明示是示例估算。UI 在示例模式展示 demo.breakdown；真实模式若上游无分项则显示空态 |
| `dayInfo` 位置 | `bundle.trend` 直接生成 | 只从 `rawResponses['trend']` 的 `data.dayInfo` 取（summary raw 无 dayInfo） | Normalize 也支持 summary envelope 带 dayInfo（真实上游可能如此）；demo raw 未放 |
| 累计/充电/驾驶字段 | 直接生成 | raw 由同一批值格式化而来（accumulate/charging/driving 与模型一致；`activeDays` 在示例中非 0） | 测试已校验 raw→Normalize 与模型对齐 |
| 当前月部分字段 | 按 `now.day` 截断 | 同日窗口过滤；示例 trend 只含 1..`now.day` | 无未来日期 |

### 6.6 示例数据质量备注（不改 demo_data.dart，记录供后续优化）

1. **电量区间**：原建议“电量 180–260 kWh”；当前最近 6 个月中部分月份为 146–179 kWh（见 §6.3 实测）。如需严格落在 180–260，可提高 `baseConsumption` 或月里程下限（当前里程 979–1487 已满足 800–1600）。
2. **快充次数**：当前每月固定 1 次快充（最后一天），慢充 `count-1`；VIN001 也有快充（早期版本曾只有 VIN002 有快充）。如希望更真实，可按月份/车型让部分月份无快充（当前“有充电即有 1 次快充”是简化）。
3. **累计数据**：`accumulate` 仅基于基准里程 + 当月里程，不是 6 个月累计；`avgConsumptionKwhPer100Km` 取当前月均电耗；与“最近 6 个月总里程/总耗电”不是同一口径。若希望累计严格等于 6 个月合计，可改为累加最近 6 个月（将改变示例数值与测试容差）。
4. **`rawResponses['summary']` 无 `dayInfo`/分项**：若希望 summary raw 与 trend raw 都带 dayInfo，可把 `shuffledDayInfo` 同时放入 summary；当前按 lead 确认的现状保留。
5. **Warnings 文案**：现为 `['示例数据，非真实车辆数据']`，而 TEAM_SPEC/任务描述示例为 `['示例数据']`；当前测试用“包含‘示例数据’”而非精确相等，UI 只要展示该 warning 即可。
6. **任意过去月份**：当前实现不限制 6 个月，旧月份也能生成；README 需按“覆盖最近 6 个月以上”描述；若产品要求“更早月份空态”，需改 demo 并同步测试/文档。

## 7. 测试覆盖

运行：

```bash
cd mg_go
/Users/yanjunjie/.toolchains/flutter/bin/flutter test test/normalize
```

文件与覆盖点：

- `test/normalize/normalize_energy_test.dart`
  - 字符串数值（逗号、空格、单位、全角、Unicode 负号、`--`/`N/A`）、0 与缺失区分；
  - envelope 解包（`data`、`data.result`、JSON 字符串、直接载荷、空信封、`data:null`、`isHasData` 的 `0`/`"0"`/`false`）、raw 保留未知字段；
  - config（`energyType` 归一与标签、`isAiSmartDriving`/`dataSource`/`hasData`）；
  - accumulate（候选键、时间戳/紧凑时间、非法时间）；
  - trend（乱序→升序、重复去重规则、日期窗口、`pt` 的 `YYYYMMDD`/`YYYY-MM-DD`/10/13 位时间戳/带时区、Map-of-days、`data` 为 List、summary 与 trend 两个来源、空数据、缺指标条目丢弃、逐日充电时长分钟/秒换算）；
  - breakdown（无分项不拆分、平铺/列表/映射/未知标签/仅比例不拆分/dayInfo 不误判）；
  - driving（候选键、比例推导与百分数、`driveDuring` 小时与 `driveTime` 分钟、空数据）；
  - charging（候选键、时长分钟/秒、功率 W→kW、不推导总次数、空数据）；
  - 混动分支（纯电 `"0"` 忽略 `dmh*/oil*` 且仅 dmh 字段时为 null；显式 hybrid 读取并回退；无类型但正数燃油字段推断；普通字段优先）。
- `test/normalize/normalize_status_test.dart`
  - `data` 直接对象、`data.result`、嵌套容器、直接载荷；
  - 电量千分比/边界/0/负值/非法与嵌套路径；
  - 胎压：kPa/bar/单位提示、10–20 歧义、0、超范围、平铺/容器/两层容器/列表；
  - 布尔：lock/closed/online/charging/ac 的 true/false、`"1"/"0"`、open/closed、中英文词、未知码 null、候选键回退、反向 open 键、容器映射/列表、锁车字段不污染门状态；
  - 充电剩余时间（分钟/小时/秒/通用键/容器）、功率（kW/W/启发式/容器）；
  - 更新时间（ISO、空格、斜杠、紧凑、秒/毫秒时间戳、非法）；
  - 空数据（`data:null`、空对象、`isHasData:0`、仅未知字段）与 raw 保留。
- `test/normalize/demo_data_test.dart`
  - 固定车辆/账号信息；`statusFor` 两车数值、差异、`updatedAt`、确定性；
  - 最近 6 个有数据月份：`rawResponses` 六键、config/accumulate/summary/trend/driving/charging/breakdown 全量自洽（日合计≈月、平均电耗、activeDays、急加速/急减速日合计、AI 里程与占比、充电量≤耗电、快慢充合计、平均/最大功率、分项和≈月耗电、累计口径）；
  - 当前月截止今天（12-30/12-15/12-01 场景）、历史月整月、升序去重、无未来日期；月初 1 日无充电日时 `chargeCount=0` 且 `chargedKwh=0`；
  - 未来月份/非法月份空包且不生成 raw；
  - 确定性与差异性（同参数相同、不同 vin/month 不同、不同 now 同日只改同步时间）；
  - raw 形态（乱序 dayInfo、数字字符串、整数计数）与 raw→Normalize 对齐（summary/driving/charging/accumulate；breakdown 为空态）。

当前（2026-12-30，`flutter test test/normalize`）：**87 个测试全部通过**；`flutter analyze test/normalize lib/services/normalize lib/services/demo` 无 issue。

## 8. 已知不确定点 / 未验证项

1. **Zone 车况字段名**：早期按常见命名整理的候选集合已在 2026-12-30 真实响应后补充：`bmsPackSOCDsp`、`vehElecRng`、`vehOdo`、`flTirePrs/frTirePrs/rlTirePrs/rrTirePrs`、`acAmbtTem/acInCarTem`、`flDoorOpenSts/...`、`flWndOpenSts/...`、`IsOnLine`、`bmsChrgSts`、`chrgngRmnngTime`、`UpdateTime`（详见第五章与 `docs/VERIFICATION.md` §3.2）。未知语义字段（如 `vehLckSts`）仍保持 null；其它车型若字段不同，会显示「接口未提供」，不会显示错误数值。
2. **分项能耗字段**：README 未列出 driving/ac/other 的分项键；`_kBreakdown*`、`_kBreakdownContainers` 为候选猜测；若真实接口不返回分项，`energyBreakdown` 按设计返回空态。**不要**为了“好看”改成按比例估算。
3. **充电/驾驶时长字段单位**：README 仅明确 `chargeDuring` 为小时；`driveDuring` 按小时类推、`driveTime`/`drivingDuration` 等按分钟处理；若真实字段单位不同会成倍偏差。显式带 `Minutes/Seconds/Hours` 的键已按名换算。
4. **功率字段单位**：真实接口的充电功率单位未在 README 明确；当前按键名 + `>500` 启发式判定 W/kW；若真实值恰好是 300–500 kW（本车型不可能）或 kW 但 >500（不可能）才会误判。
5. **温度单位**：仅按 °C；不识别 °F 键/值。`-60..100` 之外判为无效候选。
6. **里程/续航单位**：按 km 原样；若某上游字段实际是米/mile，会数值偏大；`rangeKm > 3000`、`odometerKm > 3,000,000` 会被拒绝。
7. **电量归一**：仅 `>100 且 ≤1000` 视为千分比；0..1 小数制（如 0.78）不转换；`>1000` 拒绝。`0` 视为有效 0%。
8. **混动判定**：`energyType` 只有 `"0"`（AP4EM）被 README 确认为纯电；其它数字编码、无类型字段但带正数 oil/dmh 值的组合为启发式；纯电响应若缺少 `energyType` 且带正数 `oil*` 可能被误判为混动并展示油量（当前真实字段含 `energyType:"0"`，风险低）。混动字段语义（`dmh*`、`oilMass` 等单位）未实测。
9. **分项/汇总的 `chargeCnt` 等字段名**：README 只给出 `rapAccelsCnt`、`sumElc`、`chargeDay`、`chargeMonth`、`chargeDuring`、`commSpeed`、`ecPer100kmAvg` 等；`chargeCnt`、`aiMileage`、`driveTime`、`fastChargeCnt` 等来自 demo 示例与常见命名，真实上游可能使用 `chargeCount`/`aiDrivingMileage` 等别名（已同时支持）。
10. **trend `month` 窗口**：只保留请求月份内日期；若上游一次性返回跨月 `dayInfo`（如趋势接口返回多月），按 `month` 过滤是正确的；若上游的 `pt` 为 UTC 时间戳且本地时区跨日，日历日按本地换算可能与上游日历日相差一天（README 的 `pt` 是 `YYYYMMDD`，无此问题）。
11. **demo 数值**：纯示例，非真实车辆/能耗；电量、充电次数等与原始“建议区间”的偏差见 §6.6；覆盖任意过去月份（≥6 个月）而非仅 6 个月。
12. **真实端到端**：本机没有真实 MG Live 账号，未做真实车况/能耗响应的端到端验证；本层验证范围为单元测试 + demo raw 自洽 + 结构校验。

## 9. 维护约定

- 不修改 `lib/models/**`、`lib/core/**`、`pubspec.yaml` 来迁就本层；如模型字段确实不足，先与 lead 对齐。
- 新增候选键时：能耗/车况分别加到对应的 `_k*` 常量或路径列表，并补一条单测（至少覆盖一个真实形态 + 空态）。
- 保持“未知 → null / 空态”和“分项不凭空拆分”两条底线；demo 若调整生成算法，需同步 `test/normalize/demo_data_test.dart` 的容差与 `docs/DATA_MODEL.md`。
