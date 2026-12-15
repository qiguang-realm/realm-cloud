# AGENTS.md — Realm Cloud 项目上下文简报

> 用途：本文件是 AI 工具（Cursor / Codex / Claude Code 等）自动读取的项目上下文。
> 当对话上下文丢失时，也可手动把本文件粘贴给 AI，使其在 3000 字内重建对项目的完整认知。
> 本文件是 `ARCHITECTURE.md` 的压缩补充，不是替代。冲突时以 `ARCHITECTURE.md` 为准。
>
> **阅读策略**：本文件第 1–4 节只保留 AI 必须直接知道的硬约束；完整论证、案例、标准原文引用在 `ARCHITECTURE.md` 对应章节，第 9 节提供章节映射。第 5–9 节是 `AGENTS.md` 独有的操作性内容，`ARCHITECTURE.md` 中没有。
>
> **同步说明**：`ARCHITECTURE.md` 已按 ISO/IEC/IEEE 42010:2022 与 arc42 补齐 ADR-001（第 2.4 节）、C4 分层视图（第 2.5 节）、网关完整排序表（第 4.4.2 节）、质量属性场景（第 9 节）。本文件第 5.3、5.4 节的精简表与 `ARCHITECTURE.md` 存在有意复制，修改时需两处同步。

---

## 1. 定位与核心约束

Realm Cloud 是**模块化单体（Modular Monolith）**的 SaaS 后端平台参考实现。
完整愿景与架构形态论证见 `ARCHITECTURE.md` 第 1–2 节。AI 只需记住三条红线：

1. **默认单体**。微服务是阈值触发的提取动作，不是起点。不要建议“拆微服务”“引入 Kafka 替代 Spring 事件”“每模块独立数据库”。
2. **模块边界是构建期契约**。`ApplicationModules.verify()` 在 CI 中强制，违反即构建失败。不要用命名约定“模拟”边界。
3. **标准可追溯**。每条依赖必须能指向 RFC / W3C / NIST / OWASP 条款，不接受“社区都这么用”。

---

## 2. 技术栈锁定（精确版本）

| 组件 | 版本 |
|---|---|
| JDK | 17 |
| Spring Boot | **3.5.15** |
| Spring Cloud | **2025.0.1** |
| Spring Cloud Alibaba | **2025.0.0.0** |
| Spring Modulith | **1.4.13** |
| Spring AI | 1.1.8 |
| Maven | 多模块 + `${revision}` + flatten-maven-plugin |
| 构建命令 | `mvn -pl <module> -am` |

**关键约束**：
- Spring Modulith **1.4.13**，不是 2.x。2.x 基于 Spring Boot 4 / Framework 7，本项目不升级。
- 网关 artifact 是 `spring-cloud-starter-gateway-server-webflux`（Spring Cloud 2025.0 起的新坐标）。
- `spring-modulith.version` 的唯一真相源是 `realm-dependencies/pom.xml`。如果代码里写“Modulith 2.x”，那是错误，必须纠正为 1.4.x。

版本锁定理由与生态配套见 `ARCHITECTURE.md` 第 5.4 节、第 8 节第 14–15 条。ADR-001 的 Consequences 一节记录了锁定的代价与推翻条件。

---

## 3. 模块命名与全景

### 3.1 命名规则（硬约束）

- **技术组件**：`{project}-{module}-spring-boot-starter`。**不**用 `realm-spring-boot-starter-*`（违反 Spring Boot 官方第三方 starter 命名规则）。
- **业务模块**：直接用 DDD 限界上下文名（`realm-customer`、`realm-payment`）。**不**用 `module` / `system` / `infra` 等技术分类词。

命名依据（Azure WAF、Gartner、Eric Evans）见 `ARCHITECTURE.md` 第 3 节。

### 3.2 顶层模块清单

```
realm-dependencies          ← BOM，唯一版本源
realm-framework-parent      ← 所有 starter 的聚合
realm-gateway               ← 独立部署的 WebFlux 网关
realm-workforce-identity    ← 业务模块（已拆 -api / -server）
realm-customer
realm-payment
realm-intelligence
realm-platform
realm-devtools
realm-analytics
realm-server                ← 模块化单体唯一可运行入口
```

### 3.3 framework 的 starter（23 个）

`realm-core`、`realm-utils`、`realm-test`、
`realm-web`、`realm-websocket`、`realm-openfeign`、
`realm-authorization`、`realm-audit-logging`、
`realm-data-access`、`realm-mybatis-plus`、`realm-data-jpa`、`realm-data-redis`、`realm-distributed-transaction`、
`realm-messaging`、`realm-scheduling`、
`realm-stability`、
`realm-file`、`realm-object-storage`、
`realm-config-client`、`realm-feature-env`、
`realm-multitenancy`、`realm-biz-data-scope`、`realm-biz-location`。

各 starter 的职责、边界、依据三张表见 `ARCHITECTURE.md` 第 4.1 节。

---

## 4. 五条架构决策（红线摘要）

1. **默认模块化单体**。提取微服务的阈值：团队≥2 披萨团队、发布节奏冲突、独立伸缩需求、总工程团队≥100 人。任一满足才考虑提取。
2. **模块边界构建期强制**。`ApplicationModules.of(Application.class).verify()` 在 CI 中执行，违反即构建失败。
3. **技术组件带 `-spring-boot-starter`，业务模块不带**。模块名用 DDD 业务语言，不用技术分类词。
4. **`-api` / `-server` 拆分有条件**：API 被 2+ 业务模块依赖才拆。当前只有 `workforce-identity` 满足。
5. **标准可追溯**。每个依赖必须能指向 RFC / W3C / NIST / OWASP 条款。

完整论证、生产案例、原文引用见 `ARCHITECTURE.md` 第 2、5 节。ADR-001 的完整记录（Nygard 模板：Status / Context / Decision / Consequences / Alternatives）见第 2.4 节。

---

## 5. realm-gateway 当前状态（最近对话的全部产出）

### 5.1 定位

南北向唯一入口，只做：动态路由、JWT 验证、粗粒度授权、流量治理、可观测性入口、可信头传播。
**不做**：业务逻辑、数据聚合、对象级授权、WAF、服务发现实现、任何 Servlet 栈的事。

### 5.2 包结构（已定稿）

```
cn.realm.cloud.gateway/
├── GatewayServerApplication
├── autoconfigure/          # GatewayRoute/Security/FilterAutoConfiguration
├── filter/
│   ├── order/GatewayFilterOrder.java      # 排序常量唯一来源
│   ├── auth/
│   │   ├── JwtAuthGlobalFilter.java
│   │   ├── StripTrustedHeadersFilter.java   # 先剥离
│   │   └── InjectTrustedHeadersFilter.java  # 后注入
│   ├── trace/TraceContextGlobalFilter
│   ├── logging/AccessLogGlobalFilter
│   └── ratelimit/
│       ├── RateLimitGlobalFilter
│       └── keyresolver/{RemoteAddr,User,ApiKey}KeyResolver
├── route/{DynamicRouteService,RouteDefinitionConverter,RouteRefreshNotifier}
├── exception/{GlobalErrorWebExceptionHandler,ProblemDetailFactory}
├── security/{GatewaySecurityConfig,ReactiveJwtDecoder}
├── support/ResponseWriter
└── properties/{GatewayAuthProperties,GatewayTraceProperties,GatewayRateLimitProperties}
```

### 5.3 GatewayFilterOrder 的排序约定（精简版）

> 完整排序表（含 Spring Cloud Gateway 内置过滤器 order 引用、请求阶段完整链路、响应阶段语义）见 `ARCHITECTURE.md` 第 4.4.2 节。本表只保留 AI 必须直接知道的核心取值。

| 常量 | 值 | 说明 |
|---|---|---|
| `ERROR_HANDLER` | `Integer.MIN_VALUE` | `ErrorWebExceptionHandler` 的 @Order，不是 GlobalFilter |
| `ACCESS_LOG` | **1** | 请求最先、响应最后 |
| `TRACE_CONTEXT` | 100 | |
| `STRIP_TRUSTED_HEADERS` | **-100** | **唯一留在负数区间的自定义过滤器**（OWASP 要求剥离在响应写回 -1 之前） |
| `JWT_AUTH` | 200 | |
| `INJECT_TRUSTED_HEADERS` | 300 | |
| `RATE_LIMIT` | 400 | |

内置值：`SCG_WRITE_RESPONSE=-1`、`SCG_ROUTE_TO_REQUEST_URL=10000`、`SCG_LOAD_BALANCER=10150`、`SCG_ROUTING=Integer.MAX_VALUE`。
**不要再建议把所有过滤器放负数区间**，那会违反社区约定。只有剥离是例外，因为它有 OWASP 要求的安全前提。

### 5.4 安全语义（三件套）

**剥离(-100) → JWT 认证(200) → 注入(300)**，三者之间不得插入任何可能重新引入可信头或修改身份上下文的过滤器。
依据：OWASP Identity Propagation Patterns、ASVS 5.0 V7.2.1、RFC 8725。完整的依据条款与语义展开见 `ARCHITECTURE.md` 第 4.4.3 节。

### 5.5 application.yml 已实施的安全基线

- `trusted-proxies` 显式声明（CVE-2025-41235 修复后默认关闭 X-Forwarded-*）
- Knife4j `enabled: false`（主配置默认关，local/dev Profile 覆盖）
- Actuator 仅暴露 `health,info`，`endpoint.gateway.enabled: false`
- `globalcors` 白名单 + `allow-credentials: true` 时用 `allowed-origin-patterns`
- 敏感路由接 `RequestRateLimiter`（身份域/IP、支付域/用户、外部平台/API Key）
- `RequestSize` 过滤器 10MB（返回 413 而非编解码异常）
- 移除 `allow-circular-references`、移除硬编码 `profiles.active: local`（由部署环境注入）

### 5.6 已修复的启动问题（**不要重复建议**）

| 现象 | 根因 | 修复 | 状态 |
|---|---|---|---|
| `Failed to start bean 'webServerStartStop'` | 未激活 profile，`application-local.yml` 未加载，Nacos fail-fast=true | IDEA 加 `-Dspring.profiles.active=local`；`application-local.yml` 设 `register-enabled=false` + `fail-fast=false` | ✅ |
| `Unable to find GatewayFilterFactory with name RequestRateLimiter` | 缺少 `spring-boot-starter-data-redis-reactive` | POM 加入该依赖 | ✅ |
| `required a single bean, but 3 were found: KeyResolver` | 三个 KeyResolver 同名类型 | `remoteAddrKeyResolver` 加 `@Primary` | ✅ |
| `Unable to find GatewayFilterFactory with name RewriteResponseBody` | 该过滤器不存在，`ModifyResponseBody` 只能 Java DSL | YAML 中删除 fallback 路由；改用 Java DSL `RouteLocator` 或交给 `GlobalErrorWebExceptionHandler` | ✅ |
| `Mono<Void> switchIfEmpty` 泛型错误 | `switchIfEmpty` 返回类型无法统一；且 `Mono<Void>` 从不发 `onNext`，会被误判为空 | 用 `map(Optional::of).defaultIfEmpty(Optional.empty()).flatMap(...)` | ✅ |
| `Redis health check failed` | 本地无 Redis，Actuator 探针告警 | **不影响启动**；要限流生效就 `docker run redis`，不关心就 `management.health.redis.enabled: false`（仅 local） | ⚠️ 已知 |
| `Nacos register failed: Client not connected` | gRPC 9848 不可达 / Nacos 未启动 | 同上，local 关闭注册 | ✅ |

**关键教训**：Spring Cloud Gateway 的 YAML 过滤器 `name:` 必须是**已注册的 `GatewayFilterFactory`**。不存在的一律启动失败，不会静默跳过。`ModifyResponseBody` 官方明确只能 Java DSL。

### 5.7 已产出的关键类

- `GatewayFilterOrder`（常量类，含 SCG 内置值引用）
- `JwtAuthGlobalFilter`（依赖 Security 已完成验证，只提取 `Jwt` 放 exchange attribute；不重复验签）
- `ProblemDetailFactory`（RFC 9457，`create` / `validationFailed`，`errors` 扩展）
- `GatewayAuthProperties`（`@Validated` + `@Valid`，强制 `issuer-uri`/`audiences`/`jwk-set-uri` 非空）
- `RateLimitConfiguration`（三个 KeyResolver，`remoteAddr` 加 `@Primary`）

### 5.8 当前 application-local.yml 的关键覆盖

```yaml
spring.cloud.nacos.discovery:
  enabled: false
  register-enabled: false    # 关键：单独控制，不能只靠 enabled
  fail-fast: false
  namespace: ${NACOS_NAMESPACE}   # 不设默认值，缺失即失败
realm.gateway.auth.jwt:
  issuer-uri: http://localhost:8080/realms/realm
  audiences: [realm-gateway]
  jwk-set-uri: http://localhost:8080/realms/realm/protocol/openid-connect/certs
```

---

## 6. 其他业务模块的已知边界

- `realm-workforce-identity`：父 POM 已拆 `-api` / `-server`。**description 中曾误写 “realm-audit-logging 依赖此 API”，这是错的**——`realm-audit-logging` 是 framework 层，不能依赖业务层。审计模块应通过 `realm-core` 的 `SubjectContext` 获取当前用户，不依赖 `identity-api`。
- 网关路由 `lb://realm-workforce-identity` 在**模块化单体阶段**应改为 `lb://realm-server`，因为 `workforce-identity` 是模块不是独立服务。提取微服务后再改回。
- 其余业务模块保持单 Maven 模块，内部 `facade + internal` 包结构。包结构模板见 `ARCHITECTURE.md` 第 5.3 节。

---

## 7. AI 回答时的注意事项

1. **版本敏感**：本项目锁定 Spring Boot 3.5.x + Modulith 1.4.x + Cloud 2025.0.x + Alibaba 2025.0.x。**不要建议升级到 Boot 4 / Modulith 2**——那会打破整个生态兼容性。ADR-001 的 Consequences 已记录锁定的代价与推翻条件，不要绕过它直接建议升级。
2. **架构敏感**：不要建议“拆微服务”“引入 Kafka 替代 Spring 事件”“每个模块独立数据库”。默认姿态是模块化单体。ADR-001 的 Alternatives considered 已经评估过这些方案并被否决，不要重复提出。
3. **网关敏感**：`realm-gateway` 是 WebFlux，**禁止建议引入任何 Servlet 栈依赖**（`spring-boot-starter-web`、`realm-web`、`realm-authorization`、`realm-stability`）。
4. **配置敏感**：`spring.data.redis` 用嵌套写法，不用扁平 `spring.data.redis:` 单行。`namespace` 不设默认值。
5. **安全敏感**：剥离→认证→注入的顺序是强保证，不要把 `StripTrustedHeadersFilter` 和 `InjectTrustedHeadersFilter` 合并。`RequestRateLimiter` 必须有 reactive Redis，且三个 KeyResolver 需要一个 `@Primary`。**不要把非安全关键的过滤器也放入负数区间**——只有剥离是例外。
6. **不要重复建议已踩的坑**：见 5.6 表格。如果用户说“启动失败”，先问清楚是哪个错误，对照 5.6 表。
7. **`realm-audit-logging` 不能依赖 `realm-workforce-identity-api`**，这是依赖方向倒置。审计通过 `SubjectContext` 获取用户。
8. **网关路由 URI**：模块化单体阶段用 `lb://realm-server`，不是 `lb://<业务模块名>`。
9. **文档分工**：`ARCHITECTURE.md` 是正式架构文档（人读，含 ADR、C4 视图、质量属性场景）；`AGENTS.md` 是 AI 操作契约（防误判、防重复建议）。不要建议合并两者，也不要建议把 `AGENTS.md` 的操作性内容（5.6 已踩的坑、第 8 节待办）搬进 `ARCHITECTURE.md`。

---

## 8. 当前进行中 / 待办

- [x] `realm-gateway` 启动通过，无阻塞错误
- [ ] 补齐 `InjectTrustedHeadersFilter`（读取 `JwtAuthGlobalFilter` 放入的 `.JWT` attribute，写入 `X-User-Id` / `X-Tenant-Id` / `X-User-Roles`）
- [ ] 补齐 `StripTrustedHeadersFilter`（删除客户端传入的同名头）
- [ ] 补齐 `TraceContextGlobalFilter`、`AccessLogGlobalFilter`
- [ ] 补齐 `GlobalErrorWebExceptionHandler`（RFC 9457 兜底，覆盖无路由匹配的 404）
- [ ] `GatewaySecurityConfig` 中 `/actuator/**` 的认证保护
- [ ] 本地 Keycloak 或 mock IdP 接入验证 JWT 链路
- [ ] `realm-workforce-identity-api` / `-server` 子模块的实际 POM 与包结构（父 POM 已就位）
- [ ] `realm-server` 的启动类与 Modulith `verify()` 门禁
- [ ] 按 `ARCHITECTURE.md` 第 9 节的质量属性场景，为 `realm-gateway` 补充契约测试（错误契约一致性、可信头不可伪造性、可观测性）

---

## 9. 信息索引

### 9.1 关键文件路径

```
ARCHITECTURE.md                           ← 正式架构文档（人读）
AGENTS.md                                 ← 本文件（AI 自动读取）
pom.xml                                   ← 顶层 parent
realm-dependencies/pom.xml                ← BOM，版本唯一源
realm-framework-parent/pom.xml            ← 23 个 starter 聚合
realm-gateway/pom.xml                     ← 含 spring-boot-starter-data-redis-reactive
realm-gateway/src/main/resources/application.yml
realm-gateway/src/main/resources/application-local.yml
realm-gateway/src/main/java/cn/realm/cloud/gateway/filter/order/GatewayFilterOrder.java
realm-gateway/src/main/java/cn/realm/cloud/gateway/filter/auth/JwtAuthGlobalFilter.java
realm-gateway/src/main/java/cn/realm/cloud/gateway/exception/ProblemDetailFactory.java
realm-gateway/src/main/java/cn/realm/cloud/gateway/properties/GatewayAuthProperties.java
realm-workforce-identity/pom.xml          ← 父聚合，packaging=pom
```

### 9.2 `ARCHITECTURE.md` 章节映射

当 AI 需要以下信息时，去 `ARCHITECTURE.md` 对应章节查找，不要在 `AGENTS.md` 中凭空推断：

| 需要的信息 | 章节 |
|---|---|
| 项目愿景、为什么不做微服务、生产案例 | 第 1–2 节 |
| 提取微服务的量化阈值（完整表格 + DORA / Team Topologies 依据） | 第 2.3 节 |
| ADR-001 完整记录（Nygard 模板：Status / Context / Decision / Consequences / Alternatives） | 第 2.4 节 |
| C4 分层视图（System Context / Container，含外部 actor 与外部系统清单） | 第 2.5 节 |
| 模块命名的完整依据（Azure WAF / Gartner / Eric Evans） | 第 3 节 |
| 23 个 starter 的职责 / 不做什么 / 依据三张表 | 第 4.1 节 |
| 业务模块的职责边界 | 第 4.2 节 |
| 网关三件套顺序与完整排序表（含 SCG 内置值引用、请求/响应阶段链路） | 第 4.4 节（4.4.1 / 4.4.2 / 4.4.3） |
| `-api` / `-server` 拆分标准与包结构模板 | 第 5 节 |
| Spring Modulith 1.4.x 锁定的完整理由 | 第 5.4 节 + ADR-001 Consequences |
| RFC / W3C / NIST / OWASP 标准编号与原文引用 | 第 6 节 |
| `verify()` 的硬性规则、ArchUnit 补充规则 | 第 7 节 |
| 19 条参考标准的完整出处与链接（含 ISO 42010、arc42、Nygard ADR、C4 model） | 第 8 节 |
| 质量属性场景（可验证的成功条件，含模块边界完整性、提取可行性、错误契约一致性、可信头不可伪造性、可观测性、可演进性） | 第 9 节 |
| 一句话总结 | 第 10 节 |

---

**最后一条给 AI 的话**：本项目所有决策都有可追溯的依据。当你不确定时，优先问用户“这条建议对应的 RFC/规范/NIST 条款是什么”，而不是直接给出“社区最佳实践”。用户明确要求“国际标准 + 全球领先企业公开规范”，空泛的“最佳实践”会被视为无效建议。
