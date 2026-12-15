-- =============================================================
-- 网络货运平台 MySQL 8.0 DDL
-- 版本: V2.0.0
-- 最低要求: MySQL 8.0.13+（函数索引支持）；建议 8.0.16+（CHECK 约束强制执行）
-- 排序规则: utf8mb4_0900_ai_ci（MySQL 8.0 默认 Unicode 9.0）
-- 命名规范: nf_{域}_{实体}，全小写 snake_case，表名单数
-- 时间规范: 时刻 *_at datetime(3) 存 UTC；纯日期 *_date date（ISO 8601 / RFC 3339）
-- 审计规范: created_by/at, updated_by/at, deleted_by/at, version；0 = 系统自动操作
-- 监管对齐: 字段注释引用《部网络货运信息交互系统数据交换接口规范与代码集》
-- =============================================================

-- Flyway 环境请移除 CREATE DATABASE / USE，由 flyway.schemas 配置目标库。
CREATE DATABASE IF NOT EXISTS `network_freight`
  DEFAULT CHARACTER SET utf8mb4
  DEFAULT COLLATE utf8mb4_0900_ai_ci;

USE `network_freight`;
SET NAMES utf8mb4;

-- ------------------------------------------------------------
-- 域: nf_iam_ 身份与访问管理
-- ------------------------------------------------------------

CREATE TABLE nf_iam_user (
                             user_id              bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '用户ID（OneID 全局唯一锚点）',
                             user_type            varchar(20)  NOT NULL COMMENT '用户归属域（INTERNAL-内部员工, EXTERNAL-外部会员），物理路由键，仅此两值',
                             display_name         varchar(128) NOT NULL COMMENT '显示名称',
                             avatar_url           varchar(512) DEFAULT NULL COMMENT '头像地址',
                             primary_email        varchar(256) DEFAULT NULL COMMENT '主邮箱（RFC 5322，仅通知与找回，不作为登录凭据）',
                             primary_phone        varchar(30)  DEFAULT NULL COMMENT '主手机号（E.164，仅通知与找回，不作为登录凭据）',
                             user_status          varchar(20)  NOT NULL DEFAULT 'ACTIVE' COMMENT '用户状态（ACTIVE-活跃, PENDING-待激活, DISABLED-已禁用, LOCKED-已锁定, MERGED-已合并）',
                             merged_to_user_id    bigint unsigned DEFAULT NULL COMMENT '合并目标用户ID（user_status=MERGED时指向存活账户）',
                             created_by           bigint       DEFAULT NULL COMMENT '创建人ID（NULL或0表示系统自动操作）',
                             created_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                             updated_by           bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                             updated_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                             deleted_by           bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                             deleted_at           datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                             version              int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                             PRIMARY KEY (user_id),
                             KEY idx_user_type_status (user_type, user_status),
                             KEY idx_user_merged_to (merged_to_user_id),
                             CONSTRAINT fk_user_merged_to FOREIGN KEY (merged_to_user_id) REFERENCES nf_iam_user (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='用户主表（OneID锚点，不存登录凭据与角色）';

CREATE TABLE nf_iam_org (
                            org_id               bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '组织ID',
                            org_type             varchar(20)  NOT NULL COMMENT '组织类型（ENTERPRISE-企业, DEPARTMENT-部门, TEAM-团队）',
                            org_name             varchar(200) NOT NULL COMMENT '组织名称',
                            parent_org_id        bigint unsigned DEFAULT NULL COMMENT '父组织ID（组织树，顶层为NULL）',
                            created_by           bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                            created_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                            updated_by           bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                            updated_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                            deleted_by           bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                            deleted_at           datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                            version              int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                            PRIMARY KEY (org_id),
                            KEY idx_org_parent (parent_org_id),
                            CONSTRAINT fk_org_parent FOREIGN KEY (parent_org_id) REFERENCES nf_iam_org (org_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='组织表（企业/部门层级结构，B端归属关系真相源）';

CREATE TABLE nf_iam_auth_identity (
                                      auth_identity_id     bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '认证身份ID',
                                      user_id              bigint unsigned NOT NULL COMMENT '关联用户ID',
                                      auth_provider        varchar(30)  NOT NULL COMMENT '认证提供方（LOCAL-本地密码, WECHAT-微信, GOOGLE-Google, GITHUB-GitHub, APPLE-Apple, PASSKEY-通行密钥, OIDC-企业OIDC）',
                                      provider_subject     varchar(255) NOT NULL COMMENT '提供方主体标识（LOCAL为规范化标识，OAuth/OIDC为sub/unionid/openid）',
                                      credential_hash      varchar(255) DEFAULT NULL COMMENT '凭据哈希（LOCAL为bcrypt/argon2哈希；第三方为空）',
                                      is_primary           tinyint(1)   NOT NULL DEFAULT 0 COMMENT '是否主认证方式（0-否, 1-是）',
                                      last_authenticated_at datetime(3) DEFAULT NULL COMMENT '最近一次通过此方式认证成功的时刻（UTC）',
                                      created_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                      updated_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                      deleted_at           datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                      PRIMARY KEY (auth_identity_id),
                                      UNIQUE KEY uk_auth_provider_subject_active (
                                          (CASE WHEN deleted_at IS NULL THEN auth_provider ELSE NULL END),
                                          (CASE WHEN deleted_at IS NULL THEN provider_subject ELSE NULL END)
                                          ) COMMENT '同一提供方下主体标识唯一，仅未删除行参与',
                                      KEY idx_auth_user (user_id),
                                      CONSTRAINT fk_auth_user FOREIGN KEY (user_id) REFERENCES nf_iam_user (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='认证身份表（登录凭据真相源，新增登录方式只插行不改表）';

CREATE TABLE nf_iam_role (
                             role_id              bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '角色ID',
                             role_code            varchar(50)  NOT NULL COMMENT '角色编码（全局唯一，如SHIPPER_ADMIN, CARRIER_DISPATCHER, DRIVER）',
                             role_name            varchar(100) NOT NULL COMMENT '角色名称',
                             role_scope           varchar(20)  NOT NULL DEFAULT 'GLOBAL' COMMENT '角色作用域（GLOBAL-全局, ORG-组织内, TENANT-租户内）',
                             description          varchar(500) DEFAULT NULL COMMENT '角色说明',
                             is_builtin           tinyint(1)   NOT NULL DEFAULT 0 COMMENT '是否内置角色（0-否, 1-是）',
                             created_by           bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                             created_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                             updated_by           bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                             updated_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                             deleted_by           bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                             deleted_at           datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                             version              int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                             PRIMARY KEY (role_id),
                             UNIQUE KEY uk_role_code_active ((CASE WHEN deleted_at IS NULL THEN role_code ELSE NULL END)) COMMENT '仅未删除行的角色编码唯一'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='角色表（RBAC角色骨架）';

CREATE TABLE nf_iam_permission (
                                   permission_id        bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '权限ID',
                                   permission_code      varchar(128) NOT NULL COMMENT '权限编码（资源:操作格式，如load:view, shipment:assign）',
                                   permission_name      varchar(200) NOT NULL COMMENT '权限名称',
                                   resource_type        varchar(50)  NOT NULL COMMENT '资源类型（LOAD-货源, SHIPMENT-运单, SETTLEMENT-结算, USER-用户）',
                                   action_type          varchar(30)  NOT NULL COMMENT '操作类型（VIEW-查看, CREATE-创建, UPDATE-更新, DELETE-删除, ASSIGN-分配, APPROVE-审批）',
                                   created_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                   updated_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                   PRIMARY KEY (permission_id),
                                   UNIQUE KEY uk_permission_code (permission_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='权限原子表（RBAC最小授权单元）';

CREATE TABLE nf_iam_user_org (
                                 user_org_id          bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '用户-组织关联ID',
                                 user_id              bigint unsigned NOT NULL COMMENT '用户ID',
                                 org_id               bigint unsigned NOT NULL COMMENT '组织ID',
                                 org_role             varchar(30)  NOT NULL DEFAULT 'MEMBER' COMMENT '组织内角色（ADMIN-管理员, DISPATCHER-调度员, FINANCE-财务, MEMBER-普通成员）',
                                 joined_at            datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '加入组织时刻（UTC）',
                                 created_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                 updated_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                 deleted_at           datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                 PRIMARY KEY (user_org_id),
                                 UNIQUE KEY uk_user_org_active (
                                     (CASE WHEN deleted_at IS NULL THEN user_id ELSE NULL END),
                                     (CASE WHEN deleted_at IS NULL THEN org_id ELSE NULL END)
                                     ) COMMENT '同一用户在同一组织下仅一条未删除关联',
                                 KEY idx_user_org_user (user_id),
                                 KEY idx_user_org_org (org_id),
                                 CONSTRAINT fk_user_org_user FOREIGN KEY (user_id) REFERENCES nf_iam_user (user_id),
                                 CONSTRAINT fk_user_org_org FOREIGN KEY (org_id) REFERENCES nf_iam_org (org_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='用户-组织关联表（B端企业归属与组织内角色，不改变user_type）';

CREATE TABLE nf_iam_user_role (
                                  user_role_id         bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '用户-角色关联ID',
                                  user_id              bigint unsigned NOT NULL COMMENT '用户ID',
                                  role_id              bigint unsigned NOT NULL COMMENT '角色ID',
                                  scope_type           varchar(20)  NOT NULL DEFAULT 'GLOBAL' COMMENT '授权作用域（GLOBAL-全局, ORG-组织内, TENANT-租户内）',
                                  scope_id             bigint unsigned DEFAULT NULL COMMENT '作用域ID（scope_type=ORG时为org_id；GLOBAL时为NULL）',
                                  granted_by           bigint unsigned DEFAULT NULL COMMENT '授权操作人用户ID（0表示系统自动操作）',
                                  granted_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '授权时刻（UTC）',
                                  expires_at           datetime(3)  DEFAULT NULL COMMENT '授权过期时刻（UTC，NULL表示永久）',
                                  created_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                  updated_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                  deleted_at           datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                  PRIMARY KEY (user_role_id),
                                  UNIQUE KEY uk_user_role_scope_active (
                                      (CASE WHEN deleted_at IS NULL THEN user_id ELSE NULL END),
                                      (CASE WHEN deleted_at IS NULL THEN role_id ELSE NULL END),
                                      (CASE WHEN deleted_at IS NULL THEN scope_type ELSE NULL END),
                                      (CASE WHEN deleted_at IS NULL THEN IFNULL(scope_id, 18446744073709551615) ELSE NULL END)
                                      ) COMMENT '同一用户在同一作用域下同一角色仅一条未删除记录；scope_id哨兵值避免GLOBAL与ORG=0冲突',
                                  KEY idx_user_role_user (user_id),
                                  CONSTRAINT fk_user_role_user FOREIGN KEY (user_id) REFERENCES nf_iam_user (user_id),
                                  CONSTRAINT fk_user_role_role FOREIGN KEY (role_id) REFERENCES nf_iam_role (role_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='用户-角色关联表（多对多，支持组织级授权与授权过期）';

CREATE TABLE nf_iam_role_permission (
                                        role_permission_id   bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '角色-权限关联ID',
                                        role_id              bigint unsigned NOT NULL COMMENT '角色ID',
                                        permission_id        bigint unsigned NOT NULL COMMENT '权限ID',
                                        created_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                        PRIMARY KEY (role_permission_id),
                                        UNIQUE KEY uk_role_permission (role_id, permission_id),
                                        CONSTRAINT fk_role_perm_role FOREIGN KEY (role_id) REFERENCES nf_iam_role (role_id),
                                        CONSTRAINT fk_role_perm_perm FOREIGN KEY (permission_id) REFERENCES nf_iam_permission (permission_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='角色-权限关联表（RBAC授权矩阵）';

CREATE TABLE nf_iam_menu (
                             menu_id              bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '菜单ID',
                             parent_menu_id       bigint unsigned DEFAULT NULL COMMENT '父菜单ID（菜单树，顶层为NULL）',
                             menu_code            varchar(50)  NOT NULL COMMENT '菜单编码（全局唯一）',
                             menu_name            varchar(100) NOT NULL COMMENT '菜单名称',
                             menu_type            varchar(20)  NOT NULL COMMENT '菜单类型（DIRECTORY-目录, MENU-菜单, BUTTON-按钮/权限点）',
                             route_path           varchar(255) DEFAULT NULL COMMENT '前端路由路径',
                             permission_code      varchar(128) DEFAULT NULL COMMENT '关联权限编码（menu_type=BUTTON时指向nf_iam_permission.permission_code）',
                             sort_order           int          NOT NULL DEFAULT 0 COMMENT '同级排序号',
                             is_visible           tinyint(1)   NOT NULL DEFAULT 1 COMMENT '是否可见（0-隐藏, 1-显示）',
                             created_by           bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                             created_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                             updated_by           bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                             updated_at           datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                             deleted_by           bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                             deleted_at           datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                             version              int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                             PRIMARY KEY (menu_id),
                             UNIQUE KEY uk_menu_code_active ((CASE WHEN deleted_at IS NULL THEN menu_code ELSE NULL END)) COMMENT '仅未删除行的菜单编码唯一',
                             KEY idx_menu_parent (parent_menu_id),
                             CONSTRAINT fk_menu_parent FOREIGN KEY (parent_menu_id) REFERENCES nf_iam_menu (menu_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='菜单表（前端导航与按钮级权限元数据，展示层）';

CREATE TABLE nf_iam_login_log (
                                  login_log_id         bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '登录日志ID',
                                  user_id              bigint unsigned DEFAULT NULL COMMENT '用户ID（认证失败且无法定位用户时为NULL）',
                                  auth_provider        varchar(30)  NOT NULL COMMENT '认证提供方（同nf_iam_auth_identity.auth_provider）',
                                  login_result         varchar(20)  NOT NULL COMMENT '登录结果（SUCCESS-成功, FAILED-失败, BLOCKED-已拦截, MFA_REQUIRED-需二次验证）',
                                  failure_reason       varchar(200) DEFAULT NULL COMMENT '失败/拦截原因（如INVALID_CREDENTIAL, ACCOUNT_LOCKED, RISK_BLOCKED）',
                                  client_type          varchar(30)  DEFAULT NULL COMMENT '端类型（APP-移动应用, WEB-Web, MINI_PROGRAM-小程序, ADMIN-管理后台）',
                                  platform             varchar(30)  DEFAULT NULL COMMENT '运行平台（IOS, ANDROID, HARMONYOS, WINDOWS, MACOS, WEB）',
                                  ip_address           varchar(45)  DEFAULT NULL COMMENT '客户端IP地址（IPv4/IPv6）',
                                  user_agent           varchar(512) DEFAULT NULL COMMENT 'User-Agent原始值',
                                  device_fingerprint   varchar(128) DEFAULT NULL COMMENT '设备指纹（用于设备信任度评估）',
                                  geo_region_code      varchar(12)  DEFAULT NULL COMMENT 'IP解析地理区划编码（GB/T 2260）',
                                  logged_at            datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '登录尝试时刻（UTC）',
                                  PRIMARY KEY (login_log_id),
                                  KEY idx_login_log_user_time (user_id, logged_at),
                                  KEY idx_login_log_result (login_result, logged_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='登录日志表（情境感知载体，零信任策略输入源，只追加）';

CREATE TABLE nf_iam_session (
                                session_id           varchar(64)  NOT NULL COMMENT '会话ID（JWT jti或服务器端Session ID）',
                                user_id              bigint unsigned NOT NULL COMMENT '用户ID',
                                auth_identity_id     bigint unsigned NOT NULL COMMENT '本次会话使用的认证身份ID',
                                client_type          varchar(30)  DEFAULT NULL COMMENT '端类型（APP-移动应用, WEB-Web, MINI_PROGRAM-小程序, ADMIN-管理后台）',
                                platform             varchar(30)  DEFAULT NULL COMMENT '运行平台（IOS, ANDROID, HARMONYOS, WINDOWS, MACOS, WEB）',
                                device_fingerprint   varchar(128) DEFAULT NULL COMMENT '设备指纹',
                                ip_address           varchar(45)  DEFAULT NULL COMMENT '建立会话时的客户端IP',
                                issued_at            datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '会话签发时刻（UTC）',
                                expires_at           datetime(3)  NOT NULL COMMENT '会话过期时刻（UTC）',
                                revoked_at           datetime(3)  DEFAULT NULL COMMENT '会话撤销时刻（UTC，NULL表示未撤销）',
                                PRIMARY KEY (session_id),
                                KEY idx_session_user (user_id),
                                KEY idx_session_expiry (expires_at),
                                CONSTRAINT fk_session_user FOREIGN KEY (user_id) REFERENCES nf_iam_user (user_id),
                                CONSTRAINT fk_session_auth FOREIGN KEY (auth_identity_id) REFERENCES nf_iam_auth_identity (auth_identity_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='会话表（Token/会话生命周期管理，支持强制下线与设备级撤销）';

-- ------------------------------------------------------------
-- 域: nf_sys_ 系统公共
-- ------------------------------------------------------------

CREATE TABLE nf_sys_dict_code (
                                  dict_type            varchar(50)  NOT NULL COMMENT '字典类型',
                                  dict_code            varchar(50)  NOT NULL COMMENT '代码值',
                                  dict_name_zh         varchar(100) NOT NULL COMMENT '中文名称',
                                  dict_name_en         varchar(100) DEFAULT NULL COMMENT '英文名称',
                                  sort_order           int          NOT NULL DEFAULT 0 COMMENT '排序号',
                                  is_active            tinyint(1)   NOT NULL DEFAULT 1 COMMENT '是否启用（0-否, 1-是）',
                                  PRIMARY KEY (dict_type, dict_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='通用代码字典（尽量对齐部级监管代码集）';

CREATE TABLE nf_sys_operation_log (
                                      log_id               bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '日志ID',
                                      operator_id          varchar(100) DEFAULT NULL COMMENT '操作人标识（0表示系统自动操作）',
                                      operation_type       varchar(50)  NOT NULL COMMENT '操作类型（DISPATCH_CHANGE, STATUS_CHANGE, SETTLEMENT_CONFIRM, INVOICE_ISSUE, REG_UPLOAD）',
                                      entity_type          varchar(50)  NOT NULL COMMENT '被操作实体类型',
                                      entity_id            bigint unsigned NOT NULL COMMENT '被操作实体ID',
                                      before_state_json    json         DEFAULT NULL COMMENT '变更前状态快照（JSON）',
                                      after_state_json     json         DEFAULT NULL COMMENT '变更后状态快照（JSON）',
                                      operated_at          datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '操作发生时刻（UTC，只追加）',
                                      PRIMARY KEY (log_id),
                                      KEY idx_oplog_entity (entity_type, entity_id),
                                      KEY idx_oplog_time (operated_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='关键操作审计日志（只追加，监管证据链）';

-- ------------------------------------------------------------
-- 域: nf_md_ 主数据
-- ------------------------------------------------------------

CREATE TABLE nf_md_party (
                             party_id                     bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '主体ID（全局唯一）',
                             party_type                   varchar(20)  NOT NULL COMMENT '主体类型（SHIPPER-货主, CARRIER-承运人, PLATFORM-平台）',
                             legal_name                   varchar(200) NOT NULL COMMENT '法定名称（企业全称或个人姓名）',
                             unified_social_credit_code   varchar(18)  DEFAULT NULL COMMENT '统一社会信用代码（企业，18位）',
                             id_number_hash               varchar(128) DEFAULT NULL COMMENT '身份证号哈希（个人，SHA-256，不存明文）',
                             contact_phone                varchar(30)  DEFAULT NULL COMMENT '联系电话（E.164格式）',
                             contact_email                varchar(200) DEFAULT NULL COMMENT '联系邮箱（RFC 5322）',
                             created_by                   bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                             created_at                   datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                             updated_by                   bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                             updated_at                   datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                             deleted_by                   bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                             deleted_at                   datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                             version                      int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                             PRIMARY KEY (party_id),
                             KEY idx_party_type (party_type),
                             UNIQUE KEY uk_party_credit_code_active ((CASE WHEN deleted_at IS NULL THEN unified_social_credit_code ELSE NULL END)) COMMENT '仅未删除行的统一社会信用代码唯一',
                             UNIQUE KEY uk_party_id_hash_active ((CASE WHEN deleted_at IS NULL THEN id_number_hash ELSE NULL END)) COMMENT '仅未删除行的身份证哈希唯一'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='参与主体表（货主/承运人/平台统一，车主与司机由关联动态推导）';

CREATE TABLE nf_md_carrier_profile (
                                       carrier_profile_id               bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '承运人档案ID',
                                       party_id                         bigint unsigned NOT NULL COMMENT '关联主体ID（party_type=CARRIER）',
                                       carrier_category                 varchar(20)  NOT NULL COMMENT '承运人类别（ENTERPRISE-企业, INDIVIDUAL-个体）',
                                       road_transport_license_no        varchar(50)  DEFAULT NULL COMMENT '道路运输经营许可证号',
                                       road_transport_license_expiry    date         DEFAULT NULL COMMENT '道路运输经营许可证有效期',
                                       dot_number                       varchar(20)  DEFAULT NULL COMMENT 'DOT号（美国运输部编号，国际预留）',
                                       mc_number                        varchar(20)  DEFAULT NULL COMMENT 'MC号（美国运营授权号，国际预留）',
                                       vetting_status                   varchar(20)  NOT NULL DEFAULT 'PENDING' COMMENT '准入审核状态（PENDING-待审, APPROVED-通过, REJECTED-拒绝, SUSPENDED-暂停）',
                                       created_by                       bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                                       created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                       updated_by                       bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                                       updated_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                       deleted_by                       bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                                       deleted_at                       datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                       version                          int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                                       PRIMARY KEY (carrier_profile_id),
                                       UNIQUE KEY uk_carrier_party (party_id),
                                       CONSTRAINT fk_carrier_party FOREIGN KEY (party_id) REFERENCES nf_md_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='承运人档案表（道路运输经营资质与准入审核真相源）';

CREATE TABLE nf_md_driver_profile (
                                      driver_profile_id                bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '驾驶员档案ID',
                                      party_id                         bigint unsigned NOT NULL COMMENT '关联主体ID（个人主体）',
                                      driving_license_no               varchar(50)  DEFAULT NULL COMMENT '驾驶证号',
                                      driving_license_class            varchar(20)  DEFAULT NULL COMMENT '准驾车型（如A2、B2）',
                                      driving_license_expiry           date         DEFAULT NULL COMMENT '驾驶证有效期',
                                      qualification_cert_no            varchar(50)  DEFAULT NULL COMMENT '道路运输从业资格证编号（4.5吨及以下普通货运可豁免，需记录豁免状态）',
                                      qualification_expiry             date         DEFAULT NULL COMMENT '从业资格证有效期',
                                      qualification_status             varchar(20)  NOT NULL DEFAULT 'PENDING' COMMENT '从业资格证状态（VERIFIED-已核验, PENDING-待核验, EXEMPTED-豁免（4.5吨及以下普通货运）, REJECTED-核验不通过）',
                                      created_by                       bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                                      created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                      updated_by                       bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                                      updated_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                      deleted_by                       bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                                      deleted_at                       datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                      version                          int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                                      PRIMARY KEY (driver_profile_id),
                                      UNIQUE KEY uk_driver_party (party_id),
                                      CONSTRAINT fk_driver_party FOREIGN KEY (party_id) REFERENCES nf_md_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='驾驶员档案表（驾驶证与从业资格证核验状态真相源）';

CREATE TABLE nf_md_vehicle (
                               vehicle_id                       bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '车辆ID',
                               plate_number                     varchar(20)  NOT NULL COMMENT '车牌号（如京A12345）',
                               plate_color_code                 varchar(10)  DEFAULT NULL COMMENT '车牌颜色代码（对齐部级代码集：1-蓝色, 2-黄色, 3-黑色, 4-白色, 5-绿色）',
                               vehicle_type_code                varchar(20)  DEFAULT NULL COMMENT '车辆类型代码（对齐部级代码集，如11-普通货车, 12-厢式货车, 13-罐式货车）',
                               vin                              varchar(32)  DEFAULT NULL COMMENT '车辆识别代号VIN（监管车辆信息单必填，按行驶证填写）',
                               issuing_organizations            varchar(128) DEFAULT NULL COMMENT '发证机关（监管车辆信息单必填，按行驶证填写）',
                               register_date                    date         DEFAULT NULL COMMENT '注册日期（监管车辆信息单必填）',
                               issue_date                       date         DEFAULT NULL COMMENT '发证日期（监管车辆信息单必填）',
                               vehicle_energy_type_code         varchar(12)  DEFAULT NULL COMMENT '车辆能源类型代码（对齐部级代码集，如10-汽油, 20-柴油, 30-纯电动）',
                               axis_count                       int          DEFAULT NULL COMMENT '车辆轴数（监管校验关注字段）',
                               approved_load_kg                 decimal(10,2) DEFAULT NULL COMMENT '核定载质量（kg）',
                               gross_mass_kg                    decimal(9,2) DEFAULT NULL COMMENT '总质量（kg，监管车辆信息单必填，按行驶证填写）',
                               volume_cbm                       decimal(10,3) DEFAULT NULL COMMENT '容积（m³）',
                               owner_party_id                   bigint unsigned NOT NULL COMMENT '所有权人主体ID（车主判定的核心关联字段）',
                               road_transport_cert_no           varchar(50)  DEFAULT NULL COMMENT '道路运输证号',
                               road_transport_cert_expiry       date         DEFAULT NULL COMMENT '道路运输证有效期（监管高频忽略字段）',
                               gps_device_id                    varchar(50)  DEFAULT NULL COMMENT '北斗/GPS终端编号（轨迹流硬件标识）',
                               created_by                       bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                               created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                               updated_by                       bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                               updated_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                               deleted_by                       bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                               deleted_at                       datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                               version                          int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                               PRIMARY KEY (vehicle_id),
                               KEY idx_vehicle_owner (owner_party_id),
                               UNIQUE KEY uk_vehicle_plate_active ((CASE WHEN deleted_at IS NULL THEN plate_number ELSE NULL END)) COMMENT '仅未删除行的车牌号唯一',
                               CONSTRAINT fk_vehicle_owner FOREIGN KEY (owner_party_id) REFERENCES nf_md_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='车辆档案表（所有权、道路运输证、GPS终端与监管车辆信息单必填字段真相源）';

-- ------------------------------------------------------------
-- 域: nf_od_ 订单与运单
-- ------------------------------------------------------------

CREATE TABLE nf_od_freight_order (
                                     order_id                         bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '货源需求单ID',
                                     order_no                         varchar(40)  NOT NULL COMMENT '需求单号（业务唯一）',
                                     shipper_party_id                 bigint unsigned NOT NULL COMMENT '货主主体ID',
                                     order_status                     varchar(20)  NOT NULL DEFAULT 'DRAFT' COMMENT '需求状态（DRAFT-草稿, PUBLISHED-已发布, MATCHED-已匹配, CANCELLED-已取消, EXPIRED-已过期）',
                                     cargo_name                       varchar(200) DEFAULT NULL COMMENT '货物名称（自由文本描述）',
                                     cargo_type_classification_code   varchar(4)   DEFAULT NULL COMMENT '货物类型分类代码（对齐部级代码集，用于监管运单货物信息映射）',
                                     cargo_weight_kg                  decimal(12,2) DEFAULT NULL COMMENT '货物重量（kg）',
                                     cargo_volume_cbm                 decimal(12,3) DEFAULT NULL COMMENT '货物体积（m³）',
                                     required_vehicle_type_code       varchar(20)  DEFAULT NULL COMMENT '要求车辆类型代码（对齐部级代码集）',
                                     origin_region_code               varchar(12)  DEFAULT NULL COMMENT '起运地区划编码（GB/T 2260）',
                                     destination_region_code          varchar(12)  DEFAULT NULL COMMENT '目的地区划编码（GB/T 2260）',
                                     expected_pickup_at               datetime(3)  DEFAULT NULL COMMENT '期望提货时刻（UTC）',
                                     created_by                       bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                                     created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                     updated_by                       bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                                     updated_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                     deleted_by                       bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                                     deleted_at                       datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                     version                          int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                                     PRIMARY KEY (order_id),
                                     UNIQUE KEY uk_order_no_active ((CASE WHEN deleted_at IS NULL THEN order_no ELSE NULL END)) COMMENT '仅未删除行的需求单号唯一',
                                     KEY idx_order_shipper (shipper_party_id),
                                     CONSTRAINT fk_order_shipper FOREIGN KEY (shipper_party_id) REFERENCES nf_md_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='货源需求单（货主发布的运输需求，不承载承运事实）';

CREATE TABLE nf_od_shipment (
                                shipment_id                      bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '运单ID',
                                shipment_no                      varchar(40)  NOT NULL COMMENT '运单号（监管上传必填，业务唯一）',
                                order_id                         bigint unsigned DEFAULT NULL COMMENT '来源货源需求单ID',
                                shipper_party_id                 bigint unsigned NOT NULL COMMENT '货主主体ID',
                                carrier_profile_id               bigint unsigned NOT NULL COMMENT '承运人档案ID（平台自身或平台内实际承运人）',
                                actual_carrier_party_id          bigint unsigned DEFAULT NULL COMMENT '实际承运人主体ID（监管上报实际承运人名称/信用代码的数据来源）',
                                shipment_status                  varchar(30)  NOT NULL DEFAULT 'CREATED' COMMENT '运单状态（CREATED-已创建, DISPATCHED-已调度, PICKED_UP-已提货, IN_TRANSIT-运输中, DELIVERED-已送达, POD_RECEIVED-已签收, SETTLED-已结算, CANCELLED-已取消）',
                                cargo_type_classification_code   varchar(4)   DEFAULT NULL COMMENT '货物类型分类代码（对齐部级代码集，用于监管运单报文CargoTypeClassificationCode）',
                                total_freight_amount             decimal(19,4) DEFAULT NULL COMMENT '运费总额（币种由currency_code决定）',
                                currency_code                    char(3)      NOT NULL DEFAULT 'CNY' COMMENT '币种代码（ISO 4217字母代码）',
                                planned_pickup_at                datetime(3)  DEFAULT NULL COMMENT '计划提货时刻（UTC）',
                                planned_delivery_at              datetime(3)  DEFAULT NULL COMMENT '计划送达时刻（UTC）',
                                actual_pickup_at                 datetime(3)  DEFAULT NULL COMMENT '实际提货时刻（UTC）',
                                actual_delivery_at               datetime(3)  DEFAULT NULL COMMENT '实际送达时刻（UTC）',
                                reg_upload_status                varchar(20)  NOT NULL DEFAULT 'NOT_UPLOADED' COMMENT '监管上报状态（NOT_UPLOADED-未上报, UPLOADED-已上报, REJECTED-已退回, SUPPLEMENTED-已补报）',
                                reg_uploaded_at                  datetime(3)  DEFAULT NULL COMMENT '最近一次成功上报时刻（UTC）',
                                reg_reject_reason                varchar(500) DEFAULT NULL COMMENT '监管退回原因',
                                created_by                       bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                                created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                updated_by                       bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                                updated_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                deleted_by                       bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                                deleted_at                       datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                version                          int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                                PRIMARY KEY (shipment_id),
                                UNIQUE KEY uk_shipment_no_active ((CASE WHEN deleted_at IS NULL THEN shipment_no ELSE NULL END)) COMMENT '仅未删除行的运单号唯一',
                                KEY idx_shipment_shipper (shipper_party_id),
                                KEY idx_shipment_carrier (carrier_profile_id),
                                KEY idx_shipment_actual_carrier (actual_carrier_party_id),
                                KEY idx_shipment_reg_status (reg_upload_status),
                                CONSTRAINT fk_shipment_shipper FOREIGN KEY (shipper_party_id) REFERENCES nf_md_party (party_id),
                                CONSTRAINT fk_shipment_carrier FOREIGN KEY (carrier_profile_id) REFERENCES nf_md_carrier_profile (carrier_profile_id),
                                CONSTRAINT fk_shipment_actual_carrier FOREIGN KEY (actual_carrier_party_id) REFERENCES nf_md_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='运单表（核心承运事实，四流合一稽核锚点）';

CREATE TABLE nf_od_shipment_stop (
                                     stop_id                          bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '运单节点ID',
                                     shipment_id                      bigint unsigned NOT NULL COMMENT '所属运单ID',
                                     stop_sequence                    int          NOT NULL COMMENT '节点顺序号',
                                     stop_type                        varchar(20)  NOT NULL COMMENT '节点类型（PICKUP-提货, DELIVERY-送达, TRANSFER-中转）',
                                     location_name                    varchar(200) DEFAULT NULL COMMENT '地点名称',
                                     region_code                      varchar(12)  DEFAULT NULL COMMENT '行政区划编码（GB/T 2260）',
                                     address_detail                   varchar(500) DEFAULT NULL COMMENT '详细地址',
                                     planned_arrival_at               datetime(3)  DEFAULT NULL COMMENT '计划到达时刻（UTC）',
                                     actual_arrival_at                datetime(3)  DEFAULT NULL COMMENT '实际到达时刻（UTC）',
                                     PRIMARY KEY (stop_id),
                                     UNIQUE KEY uk_stop_shipment_seq (shipment_id, stop_sequence),
                                     CONSTRAINT fk_stop_shipment FOREIGN KEY (shipment_id) REFERENCES nf_od_shipment (shipment_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='运单节点表（提货/送达/中转节点）';

CREATE TABLE nf_od_contract (
                                contract_id                      bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '合同ID',
                                contract_no                      varchar(50)  NOT NULL COMMENT '合同编号',
                                contract_type                    varchar(20)  NOT NULL COMMENT '合同类型（SHIPPER_PLATFORM-货主与平台, PLATFORM_CARRIER-平台与实际承运人, ELECTRONIC_WAYBILL-电子运单协议）',
                                shipper_party_id                 bigint unsigned DEFAULT NULL COMMENT '货主主体ID',
                                carrier_party_id                 bigint unsigned DEFAULT NULL COMMENT '承运人主体ID',
                                shipment_id                      bigint unsigned DEFAULT NULL COMMENT '关联运单ID（逻辑关联，运单创建后回填；不设物理外键，因合同常先于运单签署）',
                                signed_at                        datetime(3)  DEFAULT NULL COMMENT '签署时刻（UTC）',
                                effective_from                   date         DEFAULT NULL COMMENT '生效日期',
                                effective_to                     date         DEFAULT NULL COMMENT '失效日期',
                                contract_file_ref                varchar(500) DEFAULT NULL COMMENT '合同文件存储引用',
                                created_by                       bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                                created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                updated_by                       bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                                updated_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                deleted_by                       bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                                deleted_at                       datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                version                          int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                                PRIMARY KEY (contract_id),
                                UNIQUE KEY uk_contract_no_active ((CASE WHEN deleted_at IS NULL THEN contract_no ELSE NULL END)) COMMENT '仅未删除行的合同编号唯一',
                                KEY idx_contract_shipment (shipment_id),
                                CONSTRAINT chk_contract_at_least_one_party CHECK (shipper_party_id IS NOT NULL OR carrier_party_id IS NOT NULL)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='运输合同表（合同流，四流合一核验数据来源；shipment_id为逻辑关联）';

-- ------------------------------------------------------------
-- 域: nf_ex_ 运力执行
-- ------------------------------------------------------------

CREATE TABLE nf_ex_dispatch (
                                dispatch_id                      bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '调度分配ID',
                                shipment_id                      bigint unsigned NOT NULL COMMENT '被调度运单ID',
                                vehicle_id                       bigint unsigned NOT NULL COMMENT '执行车辆ID',
                                driver_party_id                  bigint unsigned NOT NULL COMMENT '执行司机主体ID',
                                dispatch_status                  varchar(20)  NOT NULL DEFAULT 'ASSIGNED' COMMENT '调度状态（ASSIGNED-已分配, ACCEPTED-已接受, REJECTED-已拒绝, REVOKED-已撤销, COMPLETED-已完成）',
                                dispatched_by_party_id           bigint unsigned DEFAULT NULL COMMENT '操作人主体ID（调度员/车主/平台；0表示系统自动调度）',
                                dispatched_at                    datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '分配时刻（UTC）',
                                accepted_at                      datetime(3)  DEFAULT NULL COMMENT '司机接受时刻（UTC）',
                                created_by                       bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                                created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                updated_by                       bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                                updated_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                deleted_by                       bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                                deleted_at                       datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                version                          int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                                PRIMARY KEY (dispatch_id),
                                KEY idx_dispatch_shipment (shipment_id),
                                KEY idx_dispatch_driver (driver_party_id),
                                CONSTRAINT fk_dispatch_shipment FOREIGN KEY (shipment_id) REFERENCES nf_od_shipment (shipment_id),
                                CONSTRAINT fk_dispatch_vehicle FOREIGN KEY (vehicle_id) REFERENCES nf_md_vehicle (vehicle_id),
                                CONSTRAINT fk_dispatch_driver FOREIGN KEY (driver_party_id) REFERENCES nf_md_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='调度分配表（保留改派/拒绝/接力历史，实际执行人稽核依据）';

CREATE TABLE nf_ex_tracking_event (
                                      event_id                         bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '轨迹事件ID',
                                      shipment_id                      bigint unsigned NOT NULL COMMENT '所属运单ID',
                                      dispatch_id                      bigint unsigned DEFAULT NULL COMMENT '关联调度记录ID（改派后轨迹归属的具体执行段）',
                                      event_type                       varchar(30)  NOT NULL COMMENT '事件类型（GPS_PING-定位, GEOFENCE_ENTER-入围栏, GEOFENCE_EXIT-出围栏, STATUS_CHANGE-状态变更, EXCEPTION-异常）',
                                      event_at                         datetime(3)  NOT NULL COMMENT '事件发生时刻（UTC）',
                                      latitude                         decimal(10,7) DEFAULT NULL COMMENT '纬度',
                                      longitude                        decimal(10,7) DEFAULT NULL COMMENT '经度',
                                      location_desc                    varchar(500) DEFAULT NULL COMMENT '位置描述',
                                      is_supplemented                  tinyint(1)   NOT NULL DEFAULT 0 COMMENT '是否为离线补传轨迹（0-否, 1-是）',
                                      payload_json                     json         DEFAULT NULL COMMENT '事件附加数据（JSON）',
                                      PRIMARY KEY (event_id),
                                      KEY idx_tracking_shipment_time (shipment_id, event_at),
                                      KEY idx_tracking_dispatch (dispatch_id),
                                      CONSTRAINT fk_tracking_shipment FOREIGN KEY (shipment_id) REFERENCES nf_od_shipment (shipment_id),
                                      CONSTRAINT fk_tracking_dispatch FOREIGN KEY (dispatch_id) REFERENCES nf_ex_dispatch (dispatch_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='运输轨迹事件表（轨迹流，监管时空一致性核验数据源；dispatch_id标识执行段）';

-- ------------------------------------------------------------
-- 域: nf_fi_ 财务
-- ------------------------------------------------------------

CREATE TABLE nf_fi_settlement (
                                  settlement_id                    bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '结算单ID',
                                  settlement_no                    varchar(40)  NOT NULL COMMENT '结算单号（业务唯一）',
                                  settlement_direction             varchar(10)  NOT NULL COMMENT '结算方向（RECEIVABLE-应收, PAYABLE-应付）',
                                  counterparty_party_id            bigint unsigned NOT NULL COMMENT '往来方主体ID（货主或实际承运人）',
                                  period_start                     date         DEFAULT NULL COMMENT '结算周期起',
                                  period_end                       date         DEFAULT NULL COMMENT '结算周期止',
                                  total_amount                     decimal(19,4) NOT NULL DEFAULT 0 COMMENT '结算总额（币种由currency_code决定）',
                                  currency_code                    char(3)      NOT NULL DEFAULT 'CNY' COMMENT '币种代码（ISO 4217字母代码）',
                                  settlement_status                varchar(20)  NOT NULL DEFAULT 'DRAFT' COMMENT '结算状态（DRAFT-草稿, CONFIRMED-已确认, INVOICED-已开票, PAID-已支付, CLOSED-已关闭）',
                                  confirmed_at                     datetime(3)  DEFAULT NULL COMMENT '确认时刻（UTC）',
                                  created_by                       bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                                  created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                  updated_by                       bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                                  updated_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                  deleted_by                       bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                                  deleted_at                       datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                  version                          int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                                  PRIMARY KEY (settlement_id),
                                  UNIQUE KEY uk_settlement_no_active ((CASE WHEN deleted_at IS NULL THEN settlement_no ELSE NULL END)) COMMENT '仅未删除行的结算单号唯一',
                                  KEY idx_settlement_counterparty (counterparty_party_id),
                                  CONSTRAINT fk_settlement_counterparty FOREIGN KEY (counterparty_party_id) REFERENCES nf_md_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='结算单头表（应收/应付汇总与状态）';

CREATE TABLE nf_fi_settlement_line (
                                       settlement_line_id               bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '结算明细ID',
                                       settlement_id                    bigint unsigned NOT NULL COMMENT '所属结算单ID',
                                       shipment_id                      bigint unsigned NOT NULL COMMENT '关联运单ID（资金流与运单流勾稽点）',
                                       charge_type                      varchar(30)  NOT NULL COMMENT '费用类型（BASE_FREIGHT-基础运费, LOADING-装货费, UNLOADING-卸货费, TOLL-路桥费, INSURANCE-保险费, PENALTY-违约金, OTHER-其他）',
                                       charge_amount                    decimal(19,4) NOT NULL COMMENT '费用金额',
                                       tax_rate                         decimal(7,4) DEFAULT NULL COMMENT '税率',
                                       remark                           varchar(500) DEFAULT NULL COMMENT '备注',
                                       created_by                       bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                                       created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                       updated_by                       bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                                       updated_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                       deleted_by                       bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                                       deleted_at                       datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                       version                          int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                                       PRIMARY KEY (settlement_line_id),
                                       KEY idx_settle_line_settlement (settlement_id),
                                       KEY idx_settle_line_shipment (shipment_id),
                                       CONSTRAINT fk_settle_line_settlement FOREIGN KEY (settlement_id) REFERENCES nf_fi_settlement (settlement_id),
                                       CONSTRAINT fk_settle_line_shipment FOREIGN KEY (shipment_id) REFERENCES nf_od_shipment (shipment_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='结算明细行表（费用明细，资金流与运单流勾稽）';

CREATE TABLE nf_fi_reconciliation (
                                      reconciliation_id                bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '对账记录ID',
                                      settlement_id                    bigint unsigned NOT NULL COMMENT '关联结算单ID',
                                      reconciliation_status            varchar(20)  NOT NULL DEFAULT 'PENDING' COMMENT '对账状态（PENDING-待对账, MATCHED-已匹配, DISPUTED-有争议, ADJUSTED-已调整）',
                                      dispute_reason                   varchar(1000) DEFAULT NULL COMMENT '差异原因',
                                      reconciled_by                    bigint unsigned DEFAULT NULL COMMENT '对账操作人用户ID（0表示系统自动对账）',
                                      reconciled_at                    datetime(3)  DEFAULT NULL COMMENT '对账完成时刻（UTC）',
                                      created_by                       bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                                      created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                      updated_by                       bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                                      updated_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                      deleted_by                       bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                                      deleted_at                       datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                      version                          int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                                      PRIMARY KEY (reconciliation_id),
                                      KEY idx_recon_settlement (settlement_id),
                                      CONSTRAINT fk_recon_settlement FOREIGN KEY (settlement_id) REFERENCES nf_fi_settlement (settlement_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='对账记录表（结算单对账状态与差异）';

CREATE TABLE nf_fi_invoice (
                               invoice_id                       bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '发票ID',
                               invoice_no                       varchar(40)  NOT NULL COMMENT '发票号码（业务唯一）',
                               invoice_type                     varchar(20)  NOT NULL COMMENT '发票类型（NORMAL-普票, SPECIAL-专票, AGENT_ISSUED_3PCT-代开3%专票）',
                               invoice_direction                varchar(10)  NOT NULL COMMENT '发票方向（OUTPUT-销项, INPUT-进项）',
                               counterparty_party_id            bigint unsigned NOT NULL COMMENT '往来方主体ID',
                               shipment_id                      bigint unsigned DEFAULT NULL COMMENT '关联运单ID（三单匹配）',
                               settlement_id                    bigint unsigned DEFAULT NULL COMMENT '关联结算单ID',
                               amount_excl_tax                  decimal(19,4) DEFAULT NULL COMMENT '不含税金额',
                               tax_amount                       decimal(19,4) DEFAULT NULL COMMENT '税额',
                               total_amount                     decimal(19,4) NOT NULL COMMENT '价税合计',
                               tax_rate                         decimal(7,4) DEFAULT NULL COMMENT '税率（平台向托运人通常9%；代开个体承运人3%）',
                               issued_at                        datetime(3)  DEFAULT NULL COMMENT '开票时刻（UTC）',
                               invoice_remark                   varchar(1000) DEFAULT NULL COMMENT '备注栏（必须包含起运地、到达地、车种车号、运单号等，按代开规范）',
                               status                           varchar(20)  NOT NULL DEFAULT 'ISSUED' COMMENT '发票状态（ISSUED-已开具, VOIDED-已作废, RED_FLUSHED-已红冲）',
                               created_by                       bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                               created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                               updated_by                       bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                               updated_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                               deleted_by                       bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                               deleted_at                       datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                               version                          int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                               PRIMARY KEY (invoice_id),
                               UNIQUE KEY uk_invoice_no (invoice_no),
                               KEY idx_invoice_shipment (shipment_id),
                               KEY idx_invoice_settlement (settlement_id),
                               CONSTRAINT fk_invoice_shipment FOREIGN KEY (shipment_id) REFERENCES nf_od_shipment (shipment_id),
                               CONSTRAINT fk_invoice_settlement FOREIGN KEY (settlement_id) REFERENCES nf_fi_settlement (settlement_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='发票表（票据流，三单匹配与税务合规备注）';

-- ------------------------------------------------------------
-- 域: nf_reg_ 监管上报
-- ------------------------------------------------------------

CREATE TABLE nf_reg_upload_log (
                                   upload_log_id                    bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '上报日志ID',
                                   upload_type                      varchar(30)  NOT NULL COMMENT '上报类型（WAYBILL-运单, FUND_FLOW-资金流水单, VEHICLE-车辆信息, DRIVER-驾驶员信息, CONTRACT-合同信息, POSITION-位置信息）',
                                   business_key                     varchar(100) NOT NULL COMMENT '业务键（如运单号、资金流水单号）',
                                   shipment_id                      bigint unsigned DEFAULT NULL COMMENT '关联运单ID（如适用）',
                                   request_payload_redacted         json         NOT NULL COMMENT '脱敏后的实际发送报文（应用层必须在写入前完成脱敏，禁止存明文敏感字段）',
                                   response_payload                 json         DEFAULT NULL COMMENT '监管系统返回报文',
                                   upload_status                    varchar(20)  NOT NULL COMMENT '上报状态（SUCCESS-成功, FAILED-失败, REJECTED-已退回）',
                                   error_code                       varchar(50)  DEFAULT NULL COMMENT '监管返回错误码',
                                   error_message                    varchar(1000) DEFAULT NULL COMMENT '监管返回错误信息',
                                   uploaded_at                      datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '上报时刻（UTC，只追加）',
                                   PRIMARY KEY (upload_log_id),
                                   KEY idx_reg_log_business (upload_type, business_key),
                                   KEY idx_reg_log_shipment (shipment_id),
                                   KEY idx_reg_log_status (upload_status, uploaded_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='监管上报日志表（保留每次脱敏报文，排障与履职证据，只追加）';

CREATE TABLE nf_reg_fund_flow (
                                  fund_flow_id                     bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '资金流水单ID',
                                  document_number                  varchar(35)  NOT NULL COMMENT '资金流水单号（监管单证号）',
                                  carrier_name                     varchar(512) NOT NULL COMMENT '实际承运人名称',
                                  actual_carrier_id                varchar(50)  NOT NULL COMMENT '实际承运人统一社会信用代码或证件号码',
                                  vehicle_number                   varchar(35)  DEFAULT NULL COMMENT '车辆牌照号',
                                  vehicle_plate_color_code         varchar(2)   DEFAULT NULL COMMENT '车牌颜色代码（对齐部级代码集）',
                                  total_monetary_amount            decimal(18,3) NOT NULL COMMENT '总金额（含燃油、路桥费和实际支付金额；货币单位人民币，保留3位小数，对齐部级n..18,3格式）',
                                  payment_means_code               varchar(3)   DEFAULT NULL COMMENT '付款方式代码（对齐部级代码集）',
                                  recipient_name                   varchar(512) DEFAULT NULL COMMENT '收款方名称',
                                  receipt_account                  varchar(512) DEFAULT NULL COMMENT '收款账户信息',
                                  sequence_code                    varchar(50)  DEFAULT NULL COMMENT '银行或第三方支付平台流水号',
                                  monetary_amount                  decimal(18,3) DEFAULT NULL COMMENT '实际支付金额（货币单位人民币，保留3位小数，对齐部级n..18,3格式）',
                                  paid_at                          datetime(3)  DEFAULT NULL COMMENT '资金流水实际发生时间（UTC）',
                                  shipment_id                      bigint unsigned DEFAULT NULL COMMENT '关联运单ID',
                                  settlement_id                    bigint unsigned DEFAULT NULL COMMENT '关联平台结算单ID',
                                  upload_status                    varchar(20)  NOT NULL DEFAULT 'NOT_UPLOADED' COMMENT '上报状态（NOT_UPLOADED-未上报, UPLOADED-已上报, REJECTED-已退回）',
                                  created_by                       bigint       DEFAULT NULL COMMENT '创建人ID（0表示系统自动操作）',
                                  created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                  updated_by                       bigint       DEFAULT NULL COMMENT '最后更新人ID（0表示系统自动操作）',
                                  updated_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后更新时间（UTC）',
                                  deleted_by                       bigint       DEFAULT NULL COMMENT '删除人ID（0表示系统自动操作）',
                                  deleted_at                       datetime(3)  DEFAULT NULL COMMENT '删除时间（UTC），NULL表示未删除',
                                  version                          int          NOT NULL DEFAULT 1 COMMENT '乐观锁版本号',
                                  PRIMARY KEY (fund_flow_id),
                                  UNIQUE KEY uk_fund_flow_doc_active ((CASE WHEN deleted_at IS NULL THEN document_number ELSE NULL END)) COMMENT '仅未删除行的资金流水单号唯一',
                                  KEY idx_fund_flow_shipment (shipment_id),
                                  CONSTRAINT fk_fund_flow_shipment FOREIGN KEY (shipment_id) REFERENCES nf_od_shipment (shipment_id),
                                  CONSTRAINT fk_fund_flow_settlement FOREIGN KEY (settlement_id) REFERENCES nf_fi_settlement (settlement_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='监管口径资金流水单（资金流，与运单/结算勾稽）';

CREATE TABLE nf_reg_four_flow_check (
                                        check_id                         bigint unsigned NOT NULL AUTO_INCREMENT COMMENT '四流核验ID',
                                        shipment_id                      bigint unsigned NOT NULL COMMENT '关联运单ID',
                                        contract_matched                 tinyint(1)   DEFAULT NULL COMMENT '合同流是否匹配（0-否, 1-是）',
                                        fund_matched                     tinyint(1)   DEFAULT NULL COMMENT '资金流是否匹配（0-否, 1-是）',
                                        invoice_matched                  tinyint(1)   DEFAULT NULL COMMENT '票据流是否匹配（0-否, 1-是）',
                                        trajectory_matched               tinyint(1)   DEFAULT NULL COMMENT '轨迹流是否匹配（0-否, 1-是）',
                                        check_result                     varchar(20)  NOT NULL DEFAULT 'PENDING' COMMENT '核验结果（PENDING-待核验, PASSED-通过, FAILED-不通过, MANUAL_REVIEW-人工复核）',
                                        failure_detail                   json         DEFAULT NULL COMMENT '各流不匹配的具体差异（JSON）',
                                        checked_at                       datetime(3)  DEFAULT NULL COMMENT '核验完成时刻（UTC）',
                                        created_at                       datetime(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间（UTC）',
                                        PRIMARY KEY (check_id),
                                        KEY idx_four_flow_shipment (shipment_id),
                                        KEY idx_four_flow_result (check_result),
                                        CONSTRAINT fk_four_flow_shipment FOREIGN KEY (shipment_id) REFERENCES nf_od_shipment (shipment_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='四流合一核验记录表（合同流/资金流/票据流/轨迹流）';

-- =============================================================
-- 建表完成
-- =============================================================
