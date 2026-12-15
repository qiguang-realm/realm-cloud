# 网络货运平台数据库设计 V2.0

## 1. 文档说明

| 项目 | 内容 |
| :--- | :--- |
| 系统名称 | 网络货运平台 |
| 数据库 | MySQL 8.0.13+（函数索引支持） |
| 字符集 | `utf8mb4` / `utf8mb4_general_ci` |
| 时间存储 | 业务时刻统一存 **UTC**，字段名以 `_at` 结尾 |
| 金额存储 | `decimal(19,4)`；监管资金流水对齐监管口径使用 `decimal(18,3)` |
| 设计目标 | 监管报送合规、四流合一可稽核、资金流水可追溯、身份体系统一可扩展、OLTP 保持 3NF、报表在读侧解决 |
| 依据 | OAuth 2.0 / OIDC、RBAC / ABAC、Zero Trust、ISO 4217、RFC 5322、E.164、GB/T 2260、OneID/OneMeta/OneService、CQRS、Oracle/AWS/SAP 数据库设计指南、网络货运监管规范 |
| 对应 DDL | `V2.0.0__init_network_freight.sql` |

---

## 2. 设计依据与核心原则

### 2.1 国际标准与领先实践

| 领域 | 采用的标准/实践 | 在本设计中的落地 |
| :--- | :--- | :--- |
| 身份认证 | OAuth 2.0 / OpenID Connect | 登录凭据与用户主表分离；`auth_provider + provider_subject` 作为第三方身份唯一键 |
| 授权模型 | RBAC + ABAC | `nf_iam_role`、`nf_iam_permission`、`nf_iam_user_role` 构成 RBAC 骨架；资源级 ABAC 由应用层策略引擎判定 |
| 安全架构 | Zero Trust / 情境感知 | 登录日志与会话表持久化端、平台、设备、IP、时间等上下文；不污染用户主表 |
| 身份理念 | OneID / OneMeta / OneService | 一个自然人一条 `nf_iam_user`；登录方式只插 `nf_iam_auth_identity` 行，不改表结构 |
| 数据建模 | OLTP 3NF + 读侧反范式 | 核心业务表保持规范化；监管上报、四流合一核验独立成表，不在运单表堆监管字段 |
| 金额/币种 | ISO 4217 | `currency_code char(3)` |
| 邮箱/电话 | RFC 5322 / E.164 | `primary_email`、`primary_phone` 注释明确格式 |
| 行政区划 | GB/T 2260 | `region_code varchar(12)` |
| 命名 | Oracle 命名指南、业界通用规范 | 全小写蛇形、表名单数、业务域前缀、同义字段跨表同名、禁止保留字 |
| 审计 | 国际工程通用基线 | 统一 `created_by/at`、`updated_by/at`、`deleted_by/at`、`version` |

### 2.2 核心设计原则

1. **逻辑统一，物理隔离**：用户身份统一在 `nf_iam_user`；登录凭据、角色、组织关系分别物理隔离到关联表。
2. **User Type 只有两个根值**：`INTERNAL`（内部员工）与 `EXTERNAL`（外部会员）。B 端企业归属通过 `nf_iam_user_org` 表达，不引入第三种 `user_type`。
3. **角色是关系，不是标签**：货主、车主、司机、调度员由业务关联动态推导；`nf_md_party` 不枚举“车主/司机”。
4. **凭据与身份分离**：新增微信、Google、Passkey、企业 OIDC 只插入 `nf_iam_auth_identity`，零 DDL 变更。
5. **软删除统一判定**：`deleted_at IS NULL` 表示未删除；不再使用 `is_deleted` 布尔列，避免双字段不同步。
6. **部分唯一索引**：使用 MySQL 8.0.13+ 函数索引，实现“仅未删除行参与唯一性竞争”。
7. **NULL 与空字符串严格区分**：缺失数据用 `NULL`，不存 `''`；未知标识符不参与唯一性竞争。
8. **监管上报独立成表**：`nf_reg_upload_log` 保留每次报文；`nf_reg_fund_flow` 对齐监管资金流水单；`nf_reg_four_flow_check` 承载四流核验。
9. **日志表只追加**：`nf_reg_upload_log`、`nf_sys_operation_log`、`nf_iam_login_log` 不参与软删除和乐观锁。
10. **外键策略**：业务域内部建物理外键；`nf_iam_` 与业务域之间不建物理外键，由应用层维护绑定，避免循环依赖。

---

## 3. 命名规范

### 3.1 表名与字段名

| 规则 | 约定 |
| :--- | :--- |
| 表名 | `<域前缀>_<业务实体>`，实体用单数，全小写蛇形 |
| 字段名 | 单数、全小写蛇形；同一属性跨表同名 |
| 禁止 | MySQL 保留字直接作为表名/字段名；`tbl_`、`sp_` 等描述性前缀 |
| 长度 | 表名、字段名 ≤ 30 字符 |
| 缩写 | 仅用全球公认缩写：`id`、`no`、`code`、`name`、`type`、`status`、`at`、`by`、`url`、`ip`、`os`、`api`、`sso`、`mfa`、`otp` |

### 3.2 业务域前缀

| 域 | 前缀 | 说明 |
| :--- | :--- | :--- |
| 身份与访问管理 | `nf_iam_` | Identity and Access Management |
| 系统公共 | `nf_sys_` | System |
| 主数据 | `nf_md_` | Master Data |
| 订单与运单 | `nf_od_` | Order & Delivery |
| 运力执行 | `nf_ex_` | Execution |
| 财务 | `nf_fi_` | Finance |
| 监管上报 | `nf_reg_` | Regulatory Reporting |

### 3.3 公共审计字段标准

除只追加日志表外，所有可变业务表统一包含以下 7 列：

```sql
`created_by` bigint       DEFAULT NULL COMMENT '创建人ID',
`created_at` datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
`updated_by` bigint       DEFAULT NULL COMMENT '最后更新人ID',
`updated_at` datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
`deleted_by` bigint       DEFAULT NULL COMMENT '删除人ID',
`deleted_at` datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
`version`    int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号'
```

只追加表例外：nf_iam_login_log、nf_reg_upload_log、nf_sys_operation_log 只保留创建/发生时刻，不设 updated_*、deleted_*、version。

3.4 注释模板
字段注释：<中文名称>（<英文展开/取值范围>）

状态字段：必须列出全部枚举值

编码字段：注明“对齐监管代码集”

金额字段：注明“币种由 currency_code 决定”

时刻字段：注明“UTC”

表注释：说明实体职责与在合规链路中的定位

4. 业务域与表清单
域	表名	作用
IAM	nf_iam_user	OneID 用户锚点
IAM	nf_iam_auth_identity	登录凭据真相源
IAM	nf_iam_org	企业/部门组织树
IAM	nf_iam_user_org	用户-组织归属与组织内角色
IAM	nf_iam_role	RBAC 角色
IAM	nf_iam_permission	权限原子
IAM	nf_iam_user_role	用户-角色授权
IAM	nf_iam_role_permission	角色-权限矩阵
IAM	nf_iam_menu	菜单与按钮元数据
IAM	nf_iam_login_log	登录日志与情境快照
IAM	nf_iam_session	会话与 Token 生命周期
SYS	nf_sys_dict_code	通用代码字典
SYS	nf_sys_operation_log	关键操作审计
MD	nf_md_party	货主/承运人/平台主体
MD	nf_md_carrier_profile	承运人资质与准入
MD	nf_md_driver_profile	驾驶员资质
MD	nf_md_vehicle	车辆与所有权
OD	nf_od_freight_order	货源需求单
OD	nf_od_shipment	运单核心事实
OD	nf_od_shipment_stop	运单节点
OD	nf_od_contract	运输合同（合同流）
EX	nf_ex_dispatch	调度分配
EX	nf_ex_tracking_event	轨迹事件
FI	nf_fi_settlement	结算单头
FI	nf_fi_settlement_line	结算明细
FI	nf_fi_reconciliation	对账记录
FI	nf_fi_invoice	发票
REG	nf_reg_upload_log	监管上报日志
REG	nf_reg_fund_flow	监管口径资金流水单
REG	nf_reg_four_flow_check	四流合一核验
5. 表关系说明
5.1 用户中心内部关系
text
nf_iam_user (OneID)
  ├── nf_iam_auth_identity      1:N  多登录方式，凭据唯一性在此表
  ├── nf_iam_user_org           1:N  B端组织归属，不改变user_type
  ├── nf_iam_user_role          1:N  RBAC授权，可带ORG作用域
  ├── nf_iam_login_log          1:N  登录尝试与情境快照
  └── nf_iam_session            1:N  会话与Token生命周期

nf_iam_role ── nf_iam_role_permission ── nf_iam_permission
nf_iam_menu.permission_code 可选引用 nf_iam_permission.permission_code（展示层，不参与后端鉴权）
5.2 用户中心与业务域关系
text
nf_iam_user.user_id  ←应用层绑定→  nf_md_party.party_id
INTERNAL 员工通常不对应 nf_md_party，除非其个人同时参与货运业务。

EXTERNAL 用户可关联一个 nf_md_party，但不是强制 1:1。

不在 DDL 层建物理外键，避免 IAM 域与业务主数据域循环依赖。

5.3 货运业务关系
text
nf_md_party (货主) 1:N nf_od_freight_order
nf_od_freight_order 1:N nf_od_shipment
nf_md_party (承运人) 1:1 nf_md_carrier_profile
nf_od_shipment N:1 nf_md_carrier_profile
nf_od_shipment 1:N nf_od_shipment_stop
nf_od_shipment 1:N nf_ex_dispatch
nf_ex_dispatch N:1 nf_md_vehicle / nf_md_party (司机)
nf_od_shipment 1:N nf_ex_tracking_event
nf_od_shipment 1:N nf_fi_settlement_line
nf_fi_settlement 1:N nf_fi_settlement_line
nf_fi_settlement 1:N nf_fi_reconciliation
nf_od_shipment 1:N nf_fi_invoice
nf_od_shipment 1:N nf_od_contract
nf_od_shipment 1:N nf_reg_fund_flow / nf_reg_four_flow_check
车主与司机的判定：一个 nf_md_party 是否“车主”，取决于 nf_md_vehicle.owner_party_id 是否存在活跃车辆记录；是否“司机”，取决于 nf_md_driver_profile 是否存在有效资质，以及 nf_ex_dispatch.driver_party_id 的调度历史。nf_md_party 不枚举“车主/司机”，避免复合身份枚举爆炸。

6. 设计初衷、原则与作用
设计决策	初衷	作用
user_type 仅 INTERNAL / EXTERNAL	用户归属域只有两个父级；B端/C端不是用户类型	避免枚举膨胀；B端企业归属由 nf_iam_user_org 表达
登录凭据拆到 nf_iam_auth_identity	不为每种登录方式建表；凭据与身份分离	新增微信、Google、Passkey、OIDC 只插行，零 DDL 变更
角色拆到 nf_iam_user_role	角色是关系而非静态标签	同一用户可同时是货主管理员、司机、调度员
菜单与权限分离	菜单是展示层，权限是授权层	后端鉴权只认 nf_iam_permission，不认菜单
登录日志承载情境感知	位置、时间、网络、设备是请求时快照，不污染用户主表	为零信任策略引擎提供输入
业务表 3NF	核心交易要求强一致	改一个司机手机号只改一处，不产生历史运单不一致
监管上报独立成表	监管接口版本会迭代，字段校验会变化	保留每次报文与核验历史，排障与履职证据完整
四流合一独立核验表	核验不应只发生在上报瞬间	运单生命周期内持续发现合同/资金/票据/轨迹不一致
软删除统一 deleted_at IS NULL	避免 is_deleted 与 deleted_at 双字段不同步	所有表软删除口径一致；函数索引实现部分唯一
只追加表不设 updated/deleted	审计与上报日志不可篡改	证据链可信，便于监管稽查
7. 落地顺序与运维建议
7.1 建表顺序
nf_iam_user

nf_iam_org

nf_iam_auth_identity

nf_iam_role

nf_iam_permission

nf_iam_user_org

nf_iam_user_role

nf_iam_role_permission

nf_iam_menu

nf_iam_login_log

nf_iam_session

nf_sys_dict_code

nf_sys_operation_log

nf_md_party

nf_md_carrier_profile

nf_md_driver_profile

nf_md_vehicle

nf_od_freight_order

nf_od_shipment

nf_od_shipment_stop

nf_od_contract

nf_ex_dispatch

nf_ex_tracking_event

nf_fi_settlement

nf_fi_settlement_line

nf_fi_reconciliation

nf_fi_invoice

nf_reg_upload_log

nf_reg_fund_flow

nf_reg_four_flow_check

7.2 运维建议
nf_ex_tracking_event 按 event_at 做月度范围分区；nf_reg_upload_log、nf_sys_operation_log、nf_iam_login_log 按时间归档或分区。

监管数据保存不少于 3 年，涉税资料不少于 10 年；主库只保留热数据，历史归档到冷存储。

报表需求通过 CDC 同步到分析库或使用物化视图/汇总表，不在 OLTP 主库上直接跑复杂跨表统计。

Flyway 迁移脚本中建议移除 CREATE DATABASE 与 USE，由 flyway.schemas 配置目标库；本地手动初始化可保留。

所有 DDL 要求 MySQL 8.0.13+；若目标环境低于该版本，需将函数索引改为“墓碑字段 + 联合唯一索引”方案。

8. 与 V1.0.0 的差异摘要
类别	V1.0.0	V2.0.0
表名前缀	nf_ + 部分二级前缀，不完整	统一 nf_<域>_，全部表有明确业务域
软删除	is_deleted + deleted_at 双字段	统一 deleted_at IS NULL，移除 is_deleted
审计字段	仅 created_*、updated_*，created_by 为字符串	统一 7 列，created_by/updated_by/deleted_by 为 bigint
乐观锁	无	所有可变表增加 version
唯一索引	函数索引基于 is_deleted = 0	函数索引基于 deleted_at IS NULL
用户体系	无	新增 nf_iam_ 全量（用户、认证身份、组织、RBAC、菜单、日志、会话）
菜单权限	无	nf_iam_menu + nf_iam_permission，展示层与授权层分离
情境感知	无	nf_iam_login_log + nf_iam_session
合同表	nf_contract 无域前缀	nf_od_contract
财务表	nf_settlement 等无域前缀	nf_fi_settlement 等
监管资金流水外键	仅 shipment_id	增加 settlement_id 外键，双向勾稽
