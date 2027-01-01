# MG-Go 文档索引

> 项目：**MG-Go**（应用显示名 **MG Go**）— 面向名爵 MG 07 车主的只读车况与能耗台账。  
> 更新：2026-12-31；对应版本 **1.3.0+5**。  
> 仓库为**私有**：文档不含真实账号、VIN、令牌、手机号、坐标或签名密钥；所有示例为占位符/合成数据。

## 第一次接手：推荐阅读顺序

1. **[DEVELOPER_GUIDE.md](DEVELOPER_GUIDE.md)** — 开发者总指南：密码登录 → 交换令牌 → 签名 → 车辆 → 车况 → 六个能耗接口 → 响应参数、错误处理、实测边界、高德结论、验证台与常见坑。**先读这一份。**
2. **[QUERY_MAPPING_DATA_FIELDS.md](QUERY_MAPPING_DATA_FIELDS.md)** — `queryMappingData` 149 个字段逐项字典与官方枚举（车锁、充电、胎压、车窗、尾门、空调、预约充电、定位等）。接车况字段时必查。
3. **[PROTOCOL.md](PROTOCOL.md)** — 完整协议契约：签名、请求头、接口、成功码、错误分类、401 刷新、安全与测试。
4. **[VERIFICATION.md](VERIFICATION.md)** — 真实验证记录、环境、构建与**未验证边界**。
5. **[DATA_MODEL.md](DATA_MODEL.md)** — 原始 envelope → 领域模型的归一化规则、单位、空态与已知不确定点。
6. **[ARCHITECTURE.md](ARCHITECTURE.md)** / **[DESIGN.md](DESIGN.md)** — App 分层、状态机与界面设计。

## 协议与数据

| 文档 | 内容 |
|---|---|
| [DEVELOPER_GUIDE.md](DEVELOPER_GUIDE.md) | 面向其他开发者的完整开发指南（推荐入口） |
| [PROTOCOL.md](PROTOCOL.md) | 只读协议层契约、Banma/Zone 签名、12 个接口、成功码、错误、刷新与安全 |
| [QUERY_MAPPING_DATA_FIELDS.md](QUERY_MAPPING_DATA_FIELDS.md) | MG07 `queryMappingData` 149 字段字典、枚举、真实样本解读、`_updateTime` 名单 |
| [DATA_MODEL.md](DATA_MODEL.md) | 归一化与能耗/车况字段映射、单位换算、候选键、demo 差异与不确定点 |
| [VERIFICATION.md](VERIFICATION.md) | 真实账号只读链路、自动化测试、构建环境、已知限制 |
| [LOGIN_FIX.md](LOGIN_FIX.md) | `loginV2` 账号字段由 `mobilePhone` 修正为 `mobile` 的定位过程 |
| [WEB_VERIFY.md](WEB_VERIFY.md) | 本机 MG 网页验证台（端口 8791）的能力、安全边界与用法 |

## 应用架构与设计

| 文档 | 内容 |
|---|---|
| [ARCHITECTURE.md](ARCHITECTURE.md) | 分层、状态机、同步流程、只读边界 |
| [STORAGE.md](STORAGE.md) | SQLite 缓存、安全存储、备份/清理与数据保留 |
| [DESIGN.md](DESIGN.md) | UI 设计语言、主题、页面与交互 |
| [TEAM_SPEC.md](TEAM_SPEC.md) | 团队内部接口与交付契约（历史工程规格） |
| [LEAPMORE_REPLICA_STUDY.md](LEAPMORE_REPLICA_STUDY.md) | LeapMore 视觉复刻研究 |
| [leapmore-ui-spec.md](leapmore-ui-spec.md) | LeapMore UI 细项分析 |
| [leapmore-arch-license.md](leapmore-arch-license.md) | LeapMore 架构与许可证研究 |

## 验证、质量与发布

| 文档 | 内容 |
|---|---|
| [QA_REPORT.md](QA_REPORT.md) | v1.3.0+5 QA 报告：自动化、构建、截图、真实账号/车图结论 |
| [VERIFICATION.md](VERIFICATION.md) | 真实验证与未验证边界（同样适用于 QA 参考） |
| [../web-verify/README.md](../web-verify/README.md) | MG 本机验证台：Node 20+、零 npm 依赖、仅本机 |
| [../amap-verify/README.md](../amap-verify/README.md) | 高德验证台：扫码登录、路线规划历史、分享链接还原 |

## 高德行程 / 足迹研究

| 文档 | 内容 |
|---|---|
| [AMAP_FOOTPRINT_RESEARCH.md](AMAP_FOOTPRINT_RESEARCH.md) | 高德个人足迹/轨迹获取研究：官方数据副本、路线规划历史、分享链接、截图二维码与实测结论 |

## 归档

- [archive/QA_REPORT_1.0.1.md](archive/QA_REPORT_1.0.1.md)
- [archive/QA_REPORT_1.1.0.md](archive/QA_REPORT_1.1.0.md)
- [archive/QA_REPORT_1.2.0.md](archive/QA_REPORT_1.2.0.md)

## 关键事实速记

- **只读**：无门锁/空调/车窗/后备箱/充电控制等写接口；`queryMappingData` 位置只是当前快照，不是历史轨迹。
- **登录字段**：`loginV2` 账号字段是 `mobile`，不是 `mobilePhone`。
- **令牌交换**：`POST /app-mp/user/1.1/getOutSideServiceToken`，表单 `data` 带 `types:[1,2]`、`deviceId`、`token`（登录令牌）、`brandCode`。
- **Zone 默认**：`MG_APP` 预设 + `raw` token；真实验证车辆、车况、六个能耗全部成功。
- **车况**：`queryMappingData` 是扁平字段（149 业务字段 + 126 个 `*_updateTime`）；锁 `vehLckSts 0/1` 解锁、其余已锁；预约小时为 UTC；胎压 `/100` 转 bar。
- **能耗**：真实 `summary` 只有 `sumMileage`/`ecPer100kmAvg`；总耗电 `sumElc`、充电量 `chargeMonth`、分项 `sumElcDriving`/`elcPark` 在 `trend` 中；`code==200` 才成功。
- **实测边界**：旧版车辆列表 14102 回退 Zone；车图接口 14106 未取得；App 内真实账号 UI E2E、真机、其它车型、401 自动刷新未验证。
- **高德**：用户当前 APP 版本没有“复制链接/行程报告”；优先官方数据副本/客服导出，路线规划历史需标明非实际导航轨迹。

## 维护约定

- 新增/修改接口后，同步更新 [PROTOCOL.md](PROTOCOL.md)、[DEVELOPER_GUIDE.md](DEVELOPER_GUIDE.md)、相关测试与 [VERIFICATION.md](VERIFICATION.md)。
- 新字段先收集脱敏键名/类型并更新 [QUERY_MAPPING_DATA_FIELDS.md](QUERY_MAPPING_DATA_FIELDS.md)，再改解析器与回归测试。
- 文档和测试中使用占位符/合成数据；绝不提交真实账号、VIN、令牌、签名密钥、OSS 签名链接或未脱敏截图。
- 本仓库保持私有；协议常量与车型素材不要公开分发。
