
-- =============================================================
-- 网络货运平台 MySQL 8.0 DDL
-- 核心约束：监管报送合规 / 四流合一 / 资金流水可追溯
-- =============================================================
CREATE DATABASE IF NOT EXISTS `network_freight`
  DEFAULT CHARACTER SET utf8mb4
  DEFAULT COLLATE utf8mb4_general_ci;

USE `network_freight`;

SET NAMES utf8mb4;


-- ------------------------------------------------------------
-- 一、用户与主体模块
-- ------------------------------------------------------------

-- nf_party —— 参与主体（货主/承运人统一表）

CREATE TABLE nf_party (
                          party_id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '主体ID',
                          party_type          VARCHAR(20) NOT NULL COMMENT '主体类型: SHIPPER-货主, CARRIER-承运人, PLATFORM-平台',
                          legal_name          VARCHAR(200) NOT NULL COMMENT '法定名称（企业全称或个人姓名）',
                          unified_social_credit_code VARCHAR(18) DEFAULT NULL COMMENT '统一社会信用代码（企业）',
                          id_number_hash      VARCHAR(128) DEFAULT NULL COMMENT '身份证号哈希（个人，不存明文）',
                          contact_phone       VARCHAR(30) DEFAULT NULL COMMENT '联系电话',
                          contact_email       VARCHAR(200) DEFAULT NULL COMMENT '联系邮箱',
                          is_deleted          TINYINT(1) NOT NULL DEFAULT 0 COMMENT '逻辑删除: 0-否, 1-是',
                          deleted_at          DATETIME(3) DEFAULT NULL COMMENT '删除时刻',
                          created_by          VARCHAR(100) DEFAULT NULL,
                          created_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                          updated_by          VARCHAR(100) DEFAULT NULL,
                          updated_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
                          PRIMARY KEY (party_id),
                          KEY idx_party_type (party_type),
                          UNIQUE KEY uk_party_credit_code ((CASE WHEN is_deleted = 0 THEN unified_social_credit_code ELSE NULL END)) COMMENT '仅活跃行的统一社会信用代码唯一',
                          UNIQUE KEY uk_party_id_hash ((CASE WHEN is_deleted = 0 THEN id_number_hash ELSE NULL END))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='参与主体表（货主/承运人统一）';
-- 说明：party_type 只有三类。车主和司机不在此表中作为主体类型出现——车主由车辆所有权关联表达，司机由资质与调度关联表达。这是实现可扩展角色模型的基础，避免因“车主-司机”复合身份而需要枚举爆炸。

-- nf_carrier_profile —— 承运人档案

CREATE TABLE nf_carrier_profile (
                                    carrier_profile_id  BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                                    party_id            BIGINT UNSIGNED NOT NULL COMMENT '关联主体（必须为 CARRIER）',
                                    carrier_category    VARCHAR(20) NOT NULL COMMENT '承运人类别: ENTERPRISE-企业, INDIVIDUAL-个体',
                                    road_transport_license_no VARCHAR(50) DEFAULT NULL COMMENT '道路运输经营许可证号',
                                    road_transport_license_expiry DATE DEFAULT NULL COMMENT '许可证有效期',
                                    dot_number          VARCHAR(20) DEFAULT NULL COMMENT 'DOT号（国际预留）',
                                    mc_number           VARCHAR(20) DEFAULT NULL COMMENT 'MC号（国际预留）',
                                    vetting_status      VARCHAR(20) NOT NULL DEFAULT 'PENDING' COMMENT '准入审核状态: PENDING, APPROVED, REJECTED, SUSPENDED',
                                    is_deleted          TINYINT(1) NOT NULL DEFAULT 0,
                                    created_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                                    updated_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
                                    PRIMARY KEY (carrier_profile_id),
                                    UNIQUE KEY uk_carrier_party (party_id),
                                    CONSTRAINT fk_carrier_party FOREIGN KEY (party_id) REFERENCES nf_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='承运人档案表';

-- nf_driver_profile —— 驾驶员档案

CREATE TABLE nf_driver_profile (
                                   driver_profile_id   BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                                   party_id            BIGINT UNSIGNED NOT NULL COMMENT '关联主体（个人）',
                                   driving_license_no  VARCHAR(50) DEFAULT NULL COMMENT '驾驶证号',
                                   driving_license_class VARCHAR(20) DEFAULT NULL COMMENT '准驾车型',
                                   driving_license_expiry DATE DEFAULT NULL COMMENT '驾驶证有效期',
                                   qualification_cert_no VARCHAR(50) DEFAULT NULL COMMENT '从业资格证编号（4.5吨及以下普通货运可豁免，但字段仍需保留以支持监管核验）',
                                   qualification_expiry DATE DEFAULT NULL COMMENT '从业资格证有效期',
                                   qualification_verified TINYINT(1) NOT NULL DEFAULT 0 COMMENT '从业资格证是否已核验',
                                   is_deleted          TINYINT(1) NOT NULL DEFAULT 0,
                                   created_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                                   updated_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
                                   PRIMARY KEY (driver_profile_id),
                                   UNIQUE KEY uk_driver_party (party_id),
                                   CONSTRAINT fk_driver_party FOREIGN KEY (party_id) REFERENCES nf_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='驾驶员档案表';
-- 说明：qualification_cert_no 和 qualification_expiry 是监管上报的必填字段（4.5 吨及以下普通货运车辆豁免，但系统必须能够记录豁免状态）。将资质信息放在独立的驾驶员档案表中，而不是每次调度时重复录入，保证了“人”的资质在运输发生时可以被追溯核验。

-- nf_vehicle —— 车辆档案

CREATE TABLE nf_vehicle (
                            vehicle_id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                            plate_number        VARCHAR(20) NOT NULL COMMENT '车牌号',
                            plate_color_code    VARCHAR(10) DEFAULT NULL COMMENT '车牌颜色代码（对齐监管代码集）',
                            vehicle_type_code   VARCHAR(20) DEFAULT NULL COMMENT '车辆类型',
                            axis_count          INT DEFAULT NULL COMMENT '车辆轴数（监管校验关注）',
                            approved_load_kg    DECIMAL(10,2) DEFAULT NULL COMMENT '核定载质量（kg）',
                            volume_cbm          DECIMAL(10,3) DEFAULT NULL COMMENT '容积（m³）',
                            owner_party_id      BIGINT UNSIGNED NOT NULL COMMENT '所有权人主体ID（车主判定的核心字段）',
                            road_transport_cert_no VARCHAR(50) DEFAULT NULL COMMENT '道路运输证号',
                            road_transport_cert_expiry DATE DEFAULT NULL COMMENT '道路运输证有效期（监管高频忽略字段）',
                            gps_device_id       VARCHAR(50) DEFAULT NULL COMMENT '北斗/GPS终端编号',
                            is_deleted          TINYINT(1) NOT NULL DEFAULT 0,
                            created_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                            updated_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
                            PRIMARY KEY (vehicle_id),
                            KEY idx_vehicle_owner (owner_party_id),
                            UNIQUE KEY uk_vehicle_plate_active ((CASE WHEN is_deleted = 0 THEN plate_number ELSE NULL END)),
                            CONSTRAINT fk_vehicle_owner FOREIGN KEY (owner_party_id) REFERENCES nf_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='车辆档案表';
-- owner_party_id 是动态判定车主身份的字段：一个 party 是否“车主”，取决于是否存在以其为所有权人的活跃车辆记录，而非静态角色标签。road_transport_cert_expiry 和 gps_device_id 是监管对接中容易被遗漏但校验严格的字段。



-- ------------------------------------------------------------
-- 二、货源与运单模块
-- ------------------------------------------------------------

-- nf_freight_order —— 货源需求单

CREATE TABLE nf_freight_order (
                                  order_id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                                  order_no            VARCHAR(40) NOT NULL COMMENT '需求单号',
                                  shipper_party_id    BIGINT UNSIGNED NOT NULL COMMENT '货主主体ID',
                                  order_status        VARCHAR(20) NOT NULL DEFAULT 'DRAFT' COMMENT 'DRAFT, PUBLISHED, MATCHED, CANCELLED, EXPIRED',
                                  cargo_name          VARCHAR(200) DEFAULT NULL,
                                  cargo_weight_kg     DECIMAL(12,2) DEFAULT NULL,
                                  cargo_volume_cbm    DECIMAL(12,3) DEFAULT NULL,
                                  required_vehicle_type VARCHAR(20) DEFAULT NULL,
                                  origin_region_code  VARCHAR(12) DEFAULT NULL COMMENT '起运地区划编码',
                                  destination_region_code VARCHAR(12) DEFAULT NULL COMMENT '目的地区划编码',
                                  expected_pickup_at  DATETIME(3) DEFAULT NULL,
                                  is_deleted          TINYINT(1) NOT NULL DEFAULT 0,
                                  created_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                                  updated_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
                                  PRIMARY KEY (order_id),
                                  UNIQUE KEY uk_order_no_active ((CASE WHEN is_deleted = 0 THEN order_no ELSE NULL END)),
                                  KEY idx_order_shipper (shipper_party_id),
                                  CONSTRAINT fk_order_shipper FOREIGN KEY (shipper_party_id) REFERENCES nf_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='货源需求单';

-- nf_shipment —— 运单（核心承运事实）

CREATE TABLE nf_shipment (
                             shipment_id         BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                             shipment_no         VARCHAR(40) NOT NULL COMMENT '运单号（监管上传必填）',
                             order_id            BIGINT UNSIGNED DEFAULT NULL COMMENT '来源货源需求单',
                             shipper_party_id    BIGINT UNSIGNED NOT NULL COMMENT '货主主体ID',
                             carrier_profile_id  BIGINT UNSIGNED NOT NULL COMMENT '承运人档案ID（平台自身或平台内实际承运人）',
                             actual_carrier_party_id BIGINT UNSIGNED DEFAULT NULL COMMENT '实际承运人主体ID（用于监管上报“实际承运人名称/信用代码”）',
                             shipment_status     VARCHAR(30) NOT NULL DEFAULT 'CREATED' COMMENT 'CREATED, DISPATCHED, PICKED_UP, IN_TRANSIT, DELIVERED, POD_RECEIVED, SETTLED, CANCELLED',
                             total_freight_amount DECIMAL(19,4) DEFAULT NULL,
                             currency_code       CHAR(3) NOT NULL DEFAULT 'CNY',
                             planned_pickup_at   DATETIME(3) DEFAULT NULL,
                             planned_delivery_at DATETIME(3) DEFAULT NULL,
                             actual_pickup_at    DATETIME(3) DEFAULT NULL,
                             actual_delivery_at  DATETIME(3) DEFAULT NULL,
                             reg_upload_status   VARCHAR(20) NOT NULL DEFAULT 'NOT_UPLOADED' COMMENT '监管上报状态: NOT_UPLOADED, UPLOADED, REJECTED, SUPPLEMENTED',
                             reg_uploaded_at     DATETIME(3) DEFAULT NULL COMMENT '最近一次成功上报时刻',
                             reg_reject_reason   VARCHAR(500) DEFAULT NULL COMMENT '监管退回原因',
                             is_deleted          TINYINT(1) NOT NULL DEFAULT 0,
                             created_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                             updated_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
                             PRIMARY KEY (shipment_id),
                             UNIQUE KEY uk_shipment_no_active ((CASE WHEN is_deleted = 0 THEN shipment_no ELSE NULL END)),
                             KEY idx_shipment_shipper (shipper_party_id),
                             KEY idx_shipment_carrier (carrier_profile_id),
                             KEY idx_shipment_actual_carrier (actual_carrier_party_id),
                             KEY idx_shipment_reg_status (reg_upload_status),
                             CONSTRAINT fk_shipment_shipper FOREIGN KEY (shipper_party_id) REFERENCES nf_party (party_id),
                             CONSTRAINT fk_shipment_carrier FOREIGN KEY (carrier_profile_id) REFERENCES nf_carrier_profile (carrier_profile_id),
                             CONSTRAINT fk_shipment_actual_carrier FOREIGN KEY (actual_carrier_party_id) REFERENCES nf_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='运单表（核心承运事实）';
-- 关键设计：reg_upload_status 和 reg_uploaded_at 不用于替代监管上报单据本身，它们只是运单主表上的状态标记，便于运营筛选“未上报/被退回”的运单。真正的上报报文与逐字段核验结果，放在后续的 nf_reg_upload_log 中，保留完整历史。

-- nf_shipment_stop —— 运单节点

CREATE TABLE nf_shipment_stop (
                                  stop_id             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                                  shipment_id         BIGINT UNSIGNED NOT NULL,
                                  stop_sequence       INT NOT NULL COMMENT '节点顺序',
                                  stop_type           VARCHAR(20) NOT NULL COMMENT 'PICKUP, DELIVERY, TRANSFER',
                                  location_name       VARCHAR(200) DEFAULT NULL,
                                  region_code         VARCHAR(12) DEFAULT NULL,
                                  address_detail      VARCHAR(500) DEFAULT NULL,
                                  planned_arrival_at  DATETIME(3) DEFAULT NULL,
                                  actual_arrival_at   DATETIME(3) DEFAULT NULL,
                                  PRIMARY KEY (stop_id),
                                  UNIQUE KEY uk_stop_shipment_seq (shipment_id, stop_sequence),
                                  CONSTRAINT fk_stop_shipment FOREIGN KEY (shipment_id) REFERENCES nf_shipment (shipment_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='运单节点表';


-- ------------------------------------------------------------
-- 三、运力与调度模块
-- ------------------------------------------------------------

-- nf_dispatch —— 调度分配

CREATE TABLE nf_dispatch (
                             dispatch_id         BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                             shipment_id         BIGINT UNSIGNED NOT NULL,
                             vehicle_id          BIGINT UNSIGNED NOT NULL,
                             driver_party_id     BIGINT UNSIGNED NOT NULL,
                             dispatch_status     VARCHAR(20) NOT NULL DEFAULT 'ASSIGNED' COMMENT 'ASSIGNED, ACCEPTED, REJECTED, REVOKED, COMPLETED',
                             dispatched_by_party_id BIGINT UNSIGNED DEFAULT NULL COMMENT '操作人（调度员/车主/平台）',
                             dispatched_at       DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                             accepted_at         DATETIME(3) DEFAULT NULL,
                             is_deleted          TINYINT(1) NOT NULL DEFAULT 0,
                             PRIMARY KEY (dispatch_id),
                             KEY idx_dispatch_shipment (shipment_id),
                             KEY idx_dispatch_driver (driver_party_id),
                             CONSTRAINT fk_dispatch_shipment FOREIGN KEY (shipment_id) REFERENCES nf_shipment (shipment_id),
                             CONSTRAINT fk_dispatch_vehicle FOREIGN KEY (vehicle_id) REFERENCES nf_vehicle (vehicle_id),
                             CONSTRAINT fk_dispatch_driver FOREIGN KEY (driver_party_id) REFERENCES nf_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='调度分配表';
-- 调度分配独立成表，而不是在运单上直接写 driver_id，原因在于一票运单可能经历改派、拒绝后重新分配或分段接力。保留每一次调度记录，是“谁在实际时刻执行了运输”的稽核依据。

-- nf_tracking_event —— 轨迹事件

CREATE TABLE nf_tracking_event (
                                   event_id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                                   shipment_id         BIGINT UNSIGNED NOT NULL,
                                   dispatch_id         BIGINT UNSIGNED DEFAULT NULL,
                                   event_type          VARCHAR(30) NOT NULL COMMENT 'GPS_PING, GEOFENCE_ENTER, GEOFENCE_EXIT, STATUS_CHANGE, EXCEPTION',
                                   event_at            DATETIME(3) NOT NULL COMMENT '事件发生时刻（存储UTC或带偏移规范时间）',
                                   latitude            DECIMAL(10,7) DEFAULT NULL,
                                   longitude           DECIMAL(10,7) DEFAULT NULL,
                                   location_desc       VARCHAR(500) DEFAULT NULL,
                                   is_supplemented     TINYINT(1) NOT NULL DEFAULT 0 COMMENT '是否为离线补传轨迹',
                                   payload_json        JSON DEFAULT NULL,
                                   PRIMARY KEY (event_id),
                                   KEY idx_tracking_shipment_time (shipment_id, event_at),
                                   CONSTRAINT fk_tracking_shipment FOREIGN KEY (shipment_id) REFERENCES nf_shipment (shipment_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='运输轨迹事件表';
-- is_supplemented 字段用于区分实时轨迹与离线补传。监管系统对补传轨迹有单独的时间窗口限制，且补传轨迹被判定无效是常见退回原因之一，保留该标记使平台能够在提交前自行过滤或说明。




-- ------------------------------------------------------------
-- 四、监管上报模块（网络货运合规核心）
-- ------------------------------------------------------------

-- 这一模块是区别于一般 TMS 的核心。监管上报不是业务表的附属字段，而是一组独立的“单据快照 + 核验日志”表。

-- nf_reg_upload_log —— 监管上报日志

CREATE TABLE nf_reg_upload_log (
                                   upload_log_id       BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                                   upload_type         VARCHAR(30) NOT NULL COMMENT '上报类型: WAYBILL-运单, FUND_FLOW-资金流水单, VEHICLE-车辆信息, DRIVER-驾驶员信息, CONTRACT-合同信息, POSITION-位置信息',
                                   business_key        VARCHAR(100) NOT NULL COMMENT '业务键（如运单号、资金流水单号）',
                                   shipment_id         BIGINT UNSIGNED DEFAULT NULL COMMENT '关联运单（如适用）',
                                   request_payload     JSON NOT NULL COMMENT '实际发送的报文JSON（脱敏后或加密前）',
                                   response_payload    JSON DEFAULT NULL COMMENT '监管系统返回报文',
                                   upload_status       VARCHAR(20) NOT NULL COMMENT 'SUCCESS, FAILED, REJECTED',
                                   error_code          VARCHAR(50) DEFAULT NULL COMMENT '监管返回错误码',
                                   error_message       VARCHAR(1000) DEFAULT NULL,
                                   uploaded_at         DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                                   PRIMARY KEY (upload_log_id),
                                   KEY idx_reg_log_business (upload_type, business_key),
                                   KEY idx_reg_log_shipment (shipment_id),
                                   KEY idx_reg_log_status (upload_status, uploaded_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='监管上报日志表（保留完整上报历史）';
-- 设计理由：监管接口版本会迭代，字段校验规则会变化。将每次上报的实际报文持久化，才能在事后回答“当时上报的是什么值、监管返回了什么错误”。这既是运营排障的需要，也是应对监管核查时证明平台已履行上报义务的证据。

-- nf_reg_fund_flow —— 资金流水单（监管口径）

CREATE TABLE nf_reg_fund_flow (
                                  fund_flow_id        BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                                  document_number     VARCHAR(35) NOT NULL COMMENT '资金流水单号（监管单证号）',
                                  carrier_name        VARCHAR(512) NOT NULL COMMENT '实际承运人名称',
                                  actual_carrier_id   VARCHAR(50) NOT NULL COMMENT '实际承运人统一社会信用代码或证件号码',
                                  vehicle_number      VARCHAR(35) DEFAULT NULL COMMENT '车辆牌照号',
                                  vehicle_plate_color_code VARCHAR(2) DEFAULT NULL,
                                  total_monetary_amount DECIMAL(18,3) NOT NULL COMMENT '总金额（含燃油、路桥费和实际支付金额）',
                                  payment_means_code  VARCHAR(3) DEFAULT NULL COMMENT '付款方式代码（对齐监管代码集）',
                                  recipient_name      VARCHAR(512) DEFAULT NULL COMMENT '收款方名称',
                                  receipt_account     VARCHAR(512) DEFAULT NULL COMMENT '收款账户信息',
                                  sequence_code       VARCHAR(50) DEFAULT NULL COMMENT '银行或第三方支付平台流水号',
                                  monetary_amount     DECIMAL(18,3) DEFAULT NULL COMMENT '实际支付金额',
                                  paid_at             DATETIME(3) DEFAULT NULL COMMENT '资金流水实际发生时间',
                                  shipment_id         BIGINT UNSIGNED DEFAULT NULL COMMENT '关联运单',
                                  settlement_id       BIGINT UNSIGNED DEFAULT NULL COMMENT '关联平台结算单',
                                  upload_status       VARCHAR(20) NOT NULL DEFAULT 'NOT_UPLOADED',
                                  is_deleted          TINYINT(1) NOT NULL DEFAULT 0,
                                  created_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                                  PRIMARY KEY (fund_flow_id),
                                  UNIQUE KEY uk_fund_flow_doc ((CASE WHEN is_deleted = 0 THEN document_number ELSE NULL END)),
                                  KEY idx_fund_flow_shipment (shipment_id),
                                  CONSTRAINT fk_fund_flow_shipment FOREIGN KEY (shipment_id) REFERENCES nf_shipment (shipment_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='监管口径资金流水单';
-- 字段直接对齐省级监测系统资金流水单规范中的必填项（单证号、实际承运人、车辆牌照、总金额、收款账户、支付流水号、支付时间等）。shipment_id 和 settlement_id 使监管资金流水能够与平台内部结算勾稽，支撑“资金流与运单流一致”的核验。

-- nf_reg_four_flow_check —— 四流合一核验记录

CREATE TABLE nf_reg_four_flow_check (
                                        check_id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                                        shipment_id         BIGINT UNSIGNED NOT NULL,
                                        contract_matched    TINYINT(1) DEFAULT NULL COMMENT '合同流: 是否有对应运输合同/电子协议',
                                        fund_matched        TINYINT(1) DEFAULT NULL COMMENT '资金流: 资金流水是否与运单金额匹配',
                                        invoice_matched     TINYINT(1) DEFAULT NULL COMMENT '票据流: 发票是否与运单/资金匹配',
                                        trajectory_matched  TINYINT(1) DEFAULT NULL COMMENT '轨迹流: GPS轨迹与运单起止地/时长是否一致',
                                        check_result        VARCHAR(20) NOT NULL DEFAULT 'PENDING' COMMENT 'PENDING, PASSED, FAILED, MANUAL_REVIEW',
                                        failure_detail      JSON DEFAULT NULL COMMENT '各流不匹配的具体差异',
                                        checked_at          DATETIME(3) DEFAULT NULL,
                                        created_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                                        PRIMARY KEY (check_id),
                                        KEY idx_four_flow_shipment (shipment_id),
                                        KEY idx_four_flow_result (check_result),
                                        CONSTRAINT fk_four_flow_shipment FOREIGN KEY (shipment_id) REFERENCES nf_shipment (shipment_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='四流合一核验记录表';
-- “四流合一”的核验结果不应只存在于监管上报的瞬间。平台需要在运单生命周期中持续或定期进行内部核验，提前发现轨迹与运单时空不一致、资金金额与运单金额不符等问题，而不是等到监管退回后再补救。failure_detail 以 JSON 存储各流的具体差异，便于运营定位。



-- ------------------------------------------------------------
-- 五、结算、对账与开票模块
-- ------------------------------------------------------------

-- nf_settlement —— 结算单（头）

CREATE TABLE nf_settlement (
                               settlement_id       BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                               settlement_no       VARCHAR(40) NOT NULL,
                               settlement_direction VARCHAR(10) NOT NULL COMMENT 'RECEIVABLE-应收, PAYABLE-应付',
                               counterparty_party_id BIGINT UNSIGNED NOT NULL COMMENT '往来方（货主或实际承运人）',
                               period_start        DATE DEFAULT NULL,
                               period_end          DATE DEFAULT NULL,
                               total_amount        DECIMAL(19,4) NOT NULL DEFAULT 0,
                               currency_code       CHAR(3) NOT NULL DEFAULT 'CNY',
                               settlement_status   VARCHAR(20) NOT NULL DEFAULT 'DRAFT' COMMENT 'DRAFT, CONFIRMED, INVOICED, PAID, CLOSED',
                               confirmed_at        DATETIME(3) DEFAULT NULL,
                               is_deleted          TINYINT(1) NOT NULL DEFAULT 0,
                               created_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                               updated_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
                               PRIMARY KEY (settlement_id),
                               UNIQUE KEY uk_settlement_no_active ((CASE WHEN is_deleted = 0 THEN settlement_no ELSE NULL END)),
                               KEY idx_settlement_counterparty (counterparty_party_id),
                               CONSTRAINT fk_settlement_counterparty FOREIGN KEY (counterparty_party_id) REFERENCES nf_party (party_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='结算单头表';

-- nf_settlement_line —— 结算明细行

CREATE TABLE nf_settlement_line (
                                    settlement_line_id  BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                                    settlement_id       BIGINT UNSIGNED NOT NULL,
                                    shipment_id         BIGINT UNSIGNED NOT NULL COMMENT '关联运单（资金流与运单流的勾稽点）',
                                    charge_type         VARCHAR(30) NOT NULL COMMENT 'BASE_FREIGHT, LOADING, UNLOADING, TOLL, INSURANCE, PENALTY, OTHER',
                                    charge_amount       DECIMAL(19,4) NOT NULL,
                                    tax_rate            DECIMAL(7,4) DEFAULT NULL,
                                    remark              VARCHAR(500) DEFAULT NULL,
                                    PRIMARY KEY (settlement_line_id),
                                    KEY idx_settle_line_settlement (settlement_id),
                                    KEY idx_settle_line_shipment (shipment_id),
                                    CONSTRAINT fk_settle_line_settlement FOREIGN KEY (settlement_id) REFERENCES nf_settlement (settlement_id),
                                    CONSTRAINT fk_settle_line_shipment FOREIGN KEY (shipment_id) REFERENCES nf_shipment (shipment_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='结算明细行表';

-- nf_reconciliation —— 对账记录

CREATE TABLE nf_reconciliation (
                                   reconciliation_id   BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                                   settlement_id       BIGINT UNSIGNED NOT NULL,
                                   reconciliation_status VARCHAR(20) NOT NULL DEFAULT 'PENDING' COMMENT 'PENDING, MATCHED, DISPUTED, ADJUSTED',
                                   dispute_reason      VARCHAR(1000) DEFAULT NULL,
                                   reconciled_by       VARCHAR(100) DEFAULT NULL,
                                   reconciled_at       DATETIME(3) DEFAULT NULL,
                                   created_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                                   PRIMARY KEY (reconciliation_id),
                                   KEY idx_recon_settlement (settlement_id),
                                   CONSTRAINT fk_recon_settlement FOREIGN KEY (settlement_id) REFERENCES nf_settlement (settlement_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='对账记录表';

-- nf_invoice —— 发票

CREATE TABLE nf_invoice (
                            invoice_id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                            invoice_no          VARCHAR(40) NOT NULL COMMENT '发票号码',
                            invoice_type        VARCHAR(20) NOT NULL COMMENT 'NORMAL-普票, SPECIAL-专票, AGENT_ISSUED_3PCT-代开3%专票',
                            invoice_direction   VARCHAR(10) NOT NULL COMMENT 'OUTPUT-销项, INPUT-进项',
                            counterparty_party_id BIGINT UNSIGNED NOT NULL,
                            shipment_id         BIGINT UNSIGNED DEFAULT NULL COMMENT '关联运单（三单匹配）',
                            settlement_id       BIGINT UNSIGNED DEFAULT NULL,
                            amount_excl_tax     DECIMAL(19,4) DEFAULT NULL,
                            tax_amount          DECIMAL(19,4) DEFAULT NULL,
                            total_amount        DECIMAL(19,4) NOT NULL,
                            tax_rate            DECIMAL(7,4) DEFAULT NULL COMMENT '平台向托运人通常9%；代开个体承运人3%',
                            issued_at           DATE DEFAULT NULL,
                            invoice_remark      VARCHAR(1000) DEFAULT NULL COMMENT '备注栏：必须包含起运地、到达地、车种车号、运单号等（按代开规范）',
                            status              VARCHAR(20) NOT NULL DEFAULT 'ISSUED' COMMENT 'ISSUED, VOIDED, RED_FLUSHED',
                            created_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                            PRIMARY KEY (invoice_id),
                            UNIQUE KEY uk_invoice_no (invoice_no),
                            KEY idx_invoice_shipment (shipment_id),
                            KEY idx_invoice_settlement (settlement_id),
                            CONSTRAINT fk_invoice_shipment FOREIGN KEY (shipment_id) REFERENCES nf_shipment (shipment_id),
                            CONSTRAINT fk_invoice_settlement FOREIGN KEY (settlement_id) REFERENCES nf_settlement (settlement_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='发票表';
invoice_type 中的 AGENT_ISSUED_3PCT 对应平台为符合条件的个体承运人代开 3% 征收率增值税专用发票的场景。invoice_remark 是税务合规的硬性要求：代开专票的备注栏必须注明会员的纳税人名称、纳税人识别号、起运地、到达地、车种车号以及运输货物信息，内容较多可附清单。将备注栏作为必填字段在数据模型中强制，可以避免开票环节遗漏。

-- nf_contract —— 运输合同（合同流）

CREATE TABLE nf_contract (
                             contract_id         BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                             contract_no         VARCHAR(50) NOT NULL,
                             contract_type       VARCHAR(20) NOT NULL COMMENT 'SHIPPER_PLATFORM-货主与平台, PLATFORM_CARRIER-平台与实际承运人, ELECTRONIC_WAYBILL-电子运单协议',
                             shipper_party_id    BIGINT UNSIGNED DEFAULT NULL,
                             carrier_party_id    BIGINT UNSIGNED DEFAULT NULL,
                             shipment_id         BIGINT UNSIGNED DEFAULT NULL COMMENT '如合同对应具体运单',
                             signed_at           DATETIME(3) DEFAULT NULL,
                             effective_from      DATE DEFAULT NULL,
                             effective_to        DATE DEFAULT NULL,
                             contract_file_ref   VARCHAR(500) DEFAULT NULL COMMENT '合同文件存储引用',
                             is_deleted          TINYINT(1) NOT NULL DEFAULT 0,
                             created_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                             PRIMARY KEY (contract_id),
                             UNIQUE KEY uk_contract_no_active ((CASE WHEN is_deleted = 0 THEN contract_no ELSE NULL END)),
                             KEY idx_contract_shipment (shipment_id),
                             CONSTRAINT fk_contract_shipment FOREIGN KEY (shipment_id) REFERENCES nf_shipment (shipment_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='运输合同表（合同流）';
-- 合同流是“四流合一”中被部分平台忽视的一流。nf_contract 的存在使 nf_reg_four_flow_check.contract_matched 有可核验的数据来源，而不是空对空。



-- ------------------------------------------------------------
-- 六、字典与审计
-- ------------------------------------------------------------
-- nf_dict_code

CREATE TABLE nf_dict_code (
                              dict_type           VARCHAR(50) NOT NULL COMMENT '字典类型',
                              dict_code           VARCHAR(50) NOT NULL COMMENT '代码值',
                              dict_name_zh        VARCHAR(100) NOT NULL,
                              dict_name_en        VARCHAR(100) DEFAULT NULL,
                              sort_order          INT NOT NULL DEFAULT 0,
                              is_active           TINYINT(1) NOT NULL DEFAULT 1,
                              PRIMARY KEY (dict_type, dict_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='通用代码字典（尽量对齐监管代码集）';

-- nf_operation_log —— 关键操作审计

CREATE TABLE nf_operation_log (
                                  log_id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                                  operator_id         VARCHAR(100) DEFAULT NULL,
                                  operation_type      VARCHAR(50) NOT NULL COMMENT 'DISPATCH_CHANGE, STATUS_CHANGE, SETTLEMENT_CONFIRM, INVOICE_ISSUE, REG_UPLOAD',
                                  entity_type         VARCHAR(50) NOT NULL,
                                  entity_id           BIGINT UNSIGNED NOT NULL,
                                  before_state_json   JSON DEFAULT NULL,
                                  after_state_json    JSON DEFAULT NULL,
                                  operated_at         DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
                                  PRIMARY KEY (log_id),
                                  KEY idx_oplog_entity (entity_type, entity_id),
                                  KEY idx_oplog_time (operated_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='关键操作审计日志（只追加）';
-- 监管稽查要求平台记录并保存交易信息（含订单日志、款项结算、含时空信息的轨迹数据等），保存时间不少于三年，涉税资料不少于十年。nf_operation_log 与 nf_reg_upload_log 共同构成“操作—上报”的完整证据链，建议按时间范围分区或归档，而不是在主库无限增长。


