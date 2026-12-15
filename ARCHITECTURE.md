# Realm Cloud 架构文档

- **License**: Apache 2.0 (https://www.apache.org/licenses/LICENSE-2.0)
- **Java**: 17+ (https://adoptium.net/)
- **Spring Boot**: 3.x (https://spring.io/projects/spring-boot)
- **Spring Modulith**: 1.4.x (https://spring.io/projects/spring-modulith)

Realm Cloud — 以模块化单体为默认姿态、以量化阈值为演进约束的 SaaS 后端平台。
目标是成为世界级工程标准的 Java 系统架构参考实现。

> **本次修订**：按 ISO/IEC/IEEE 42010:2022 与 arc42 的架构描述要求，补充了三块结构性内容：
> 2.4 节 ADR-001 完整记录（Nygard 模板）、2.5 节 C4 分层视图、第 9 节 质量属性场景。
> 4.4 节补齐了 `GatewayFilterOrder` 的完整排序表，使网关安全语义不再依赖代码注释。

---

## 1. 项目愿景与定位

Realm Cloud 不是一个"又一个后台管理系统"。它的目标是在架构形态、命名规范、
边界契约、技术标准四个维度上，同时对齐可验证的国际工程共识，成为可供其他团队
直接参照的世界级 Java 模块化单体架构样板。

"世界级"不意味着使用最多的技术热词，而意味着：每一个结构性决策都可以被追溯到
公开规范、被自动化工具验证、被同行在不依赖团队记忆的情况下理解。本项目在以下
方面贯彻这一原则：

- 架构形态有显式的 ADR 声明，而不是"默认微服务"或"先写代码再说"；
- 模块命名有国际术语依据，而不是技术分类标签或空泛缩写；
- 模块边界有构建期强制的契约（Spring Modulith `verify()`），而不是口头约定；
- 技术依赖有标准编号可查（RFC、W3C、NIST、OWASP），而不是"社区都这么用"。

---

## 2. 架构形态：模块化单体，按需提取微服务

### 2.1 决策

默认姿态是模块化单体（Modular Monolith）；微服务是受量化阈值约束的提取动作，
不是默认起点。

这一决策不是折中，而是对 2014—2021 年"默认微服务"趋势的工程纠正。公开的生产
案例已经反复证明：在组织规模尚未达到微服务阈值时，过早的物理分布带来的协调税、
运维成本和网络延迟，会超过"独立部署"带来的收益。

- Amazon Prime Video 的 Video Quality Analysis 团队公开记录：将一个分布式
  serverless 流水线合并回单一进程后，运营成本降低约 90%。
- Shopify 从未将核心系统拆分为微服务，而是持续投资于 2.8M 行 Ruby 单体的
  模块化（通过 Packwerk 强制边界），并以此支撑每年黑色星期五的流量峰值。
- Sam Newman（《Monolith to Microservices》作者）在多次公开演讲中明确表达：
  "单体不是敌人"，"微服务不应该是默认选择"，并主张以模块化单体作为大多数
  系统的起点。

**工程共识的完整论据**：模块化单体不是某一家公司的孤立选择，而是 2026 年 Java
生态中，从 Shopify（2.8M 行 Ruby 单体 + Packwerk 强制边界）到 KakaoBank
（金融级生产案例），从 Spring 官方（Spring Modulith 1.4）到 JetBrains 工具链
（IntelliJ 对 Spring Modulith 的原生支持）共同指向的工程共识。这些组织与工具链
在完全不同的业务规模和监管环境下，独立收敛到了同一套架构姿态。

**ADR-001 与方案选型**：架构决策记录 ADR-001（模块分包方案）是本节决策的正式
载体，其中记录了明确的推荐倾向——以 Spring Modulith 1.4.x 为核心、ArchUnit 作为
补充的模块化单体方案。它不是某一条 ISO 条文，但它是被上述领先工程组织以公开
文档、架构决策记录和生产案例反复验证的默认演进方向。ADR-001 的完整内容见 2.4 节。

该方案同时具备五项能力，这是它区别于其他方案的关键：

1. **一等模块抽象**：模块是代码结构的一等公民，而非事后通过命名约定模拟；
2. **声明式依赖白名单**：`@ApplicationModule(allowedDependencies)` 在代码中
   显式声明模块允许依赖哪些其他模块，而非依赖 code review 的自觉性；
3. **运行时事件基础设施**：模块间通过进程内领域事件协作，避免同步耦合；
4. **构建门禁强制**：`ApplicationModules.verify()` 在 CI 中自动验证边界，
   违反则构建失败；
5. **大规模企业生产验证**：已被 Shopify、KakaoBank 等组织在生产环境中采用。

五项能力中，任何一项单独存在都不足以构成"边界契约"；它们共同作用，才使
"边界"从文档中的文字变为构建期可验证的工程现实。

### 2.2 部署拓扑

```
┌─────────────────────────────────────────────────────────┐
│                     realm-gateway                        │
│              （独立部署的 WebFlux API 网关）              │
└───────────────────────┬─────────────────────────────────┘
                        │
        ┌───────────────┴───────────────┐
        │                               │
┌───────▼───────┐               ┌───────▼───────┐
│ realm-server  │               │ 未来提取的     │
│ （模块化单体   │               │ -server 微服务 │
│   唯一可运行   │               │ （按阈值触发） │
│   入口）       │               │               │
└───────────────┘               └───────────────┘
```

- **当前阶段**：生产环境部署 `realm-server`（模块化单体）+ `realm-gateway`（网关）。
- **演进阶段**：当一个业务模块满足可验证的提取阈值时，将其从 `realm-server` 中提取
  为独立的 `-server` 应用；`realm-server` 继续承载尚未提取的模块，不会消失。
- **完全微服务阶段**：只有当所有业务模块都提取完毕，`realm-server` 才退役。这不是
  默认终点，也不是大多数项目会到达的状态。

更细粒度的系统上下文与容器视图见 2.5 节。

### 2.3 提取阈值（可验证信号，非主观感觉）

| 信号 | 阈值 | 说明 |
|---|---|---|
| 团队规模 | 负责该模块的团队 ≥ 2 个披萨团队（5–9 人以上） | 独立部署的收益来自团队自治；单团队不需要物理隔离 |
| 变更频率冲突 | 该模块的发布节奏与其他模块持续冲突 | 如果每次发布都需要协调多个模块，物理隔离的收益开始显现 |
| 独立伸缩需求 | 该模块的负载曲线与系统其他部分显著不同 | 例如会员服务在促销期间负载激增，而管理后台负载平稳 |
| 组织规模 | 工程团队总规模接近或超过 100 人 | 单体代码库的协调开销开始超过分布式系统的运维开销 |

**阈值来源说明**：

- **团队规模"2 个披萨团队（5–9 人以上）"**：来自 Amazon 的 two-pizza team 实践，
  后被 Team Topologies 采纳为团队认知负荷的边界条件。当一个模块需要多个团队
  共同维护时，代码所有权和发布协调的成本开始超过独立部署的收益。
- **组织规模"接近或超过 100 人"**：对应 Dunbar 数在工程组织中的经验阈值——
  超过此规模后，非正式协调机制（"喊一声就能对齐"）失效，协调开销开始超过
  分布式系统的运维开销。
- **变更频率冲突与独立伸缩需求**：可参考 DORA 的 *Software Delivery Performance*
  指标（部署频率、变更前置时间、变更失败率、恢复时间）——当某模块的 DORA 指标
  显著偏离系统整体时，是提取的量化信号。

### 2.4 ADR-001 完整记录

本节按 Michael Nygard 的 ADR 模板（Title / Status / Context / Decision /
Consequences）完整记录 ADR-001。ADR 的目的不是"证明决策正确"，而是让未来的
维护者理解决策当时面对的真实约束，以及在什么条件下应当推翻它。

#### ADR-001：模块分包方案

**Status**：Accepted（2026-08）

**Context**：

Realm Cloud 的初始团队规模为 5–10 人，业务域覆盖身份、客户、支付、分析、平台、
研发工具、智能共 7 个限界上下文。在这个规模下，面临三个真实约束：

1. **团队规模尚未达到微服务阈值**。2.3 节的四个阈值（2 个披萨团队、发布节奏
   冲突、独立伸缩需求、总工程团队 ≥ 100 人）在项目启动时均未满足。过早的物理
   分布带来的协调税、运维成本和网络延迟，会超过独立部署的收益。

2. **边界需要构建期强制，而非口头约定**。传统的包结构约定（如 `controller` /
   `service` / `repository` 分层）无法阻止跨模块的隐式 import。code review 能
   发现一部分违规，但无法阻止"为了赶进度先 import 再说"的累积。

3. **未来需要可预测地提取微服务**。如果未来某个模块满足了 2.3 节的阈值，提取
   动作必须是机械性的、不需要重写业务逻辑的。这要求模块在单体阶段就已经具备
   清晰的对外契约（facade + DTO + events）和私有的内部实现。

**Decision**：

采用 **Spring Modulith 1.4.x 为核心、ArchUnit 作为补充的模块化单体方案**，
具体包含：

- 每个业务模块在 `package-info.java` 中用 `@ApplicationModule(allowedDependencies = {...})`
  显式声明允许依赖的其他模块；
- 在 CI 中执行 `ApplicationModules.of(Application.class).verify()`，任何违反
  `allowedDependencies`、引用 `internal/` 包、或形成循环依赖的代码均导致构建失败；
- 跨模块契约通过 `@NamedInterface` 限定在具名接口（如 `events`）上，实现细粒度暴露；
- `realm-test` 提供 ArchUnit 依赖（optional），补充 Modulith 未覆盖的规则
  （禁止 Controller 直接依赖 Repository、禁止 domain 层出现 Web 或 Persistence 注解）。

**Consequences**：

*正面*：

- **边界可验证**：`verify()` 在每次 CI 构建中强制执行边界契约，违规即失败。
  边界从"文档中的文字"变为"构建期可复现的断言"。
- **协调开销低**：单体部署、单一进程、单一数据库连接池，运维成本远低于分布式系统。
- **提取可预测**：当一个模块满足 2.3 节的阈值时，`-api` / `-server` 拆分是机械性的
  ——把根包下的 Facade / Dto / events/ 提取到 `-api` 子模块，业务逻辑不需要重写。
- **生产验证充分**：Spring Modulith 已被 Shopify、KakaoBank 等组织在生产环境中采用，
  不是实验性方案。

*负面*：

- **Spring Modulith 1.4.x 的生命周期绑定 Spring Boot 3.5**。当 Spring Boot 4 发布后，
  升级到 Modulith 2.x 需要整体评估 Spring Cloud / Alibaba / AI 生态的兼容性。
  这是一个有意识的锁定，不是疏忽。
- **`-api` / `-server` 拆分会引入 Maven 模块间依赖方向的管理成本**。`-api` 不能依赖
  `-server`，其他模块只能依赖 `-api`，很容易产生模块间 `-api` 的循环依赖。因此
  默认不拆，只有 API 被 2+ 业务模块依赖时才拆（见第 5 节）。
- **事件驱动协作需要额外的可观测性**。模块间通过进程内领域事件协作，避免了同步耦合，
  但事件的发布与消费需要 `@ApplicationModuleListener` 和事件表（event publication
  registry）来保证一致性。这部分基础设施的维护成本高于同步调用。
- **单体进程的故障域不隔离**。一个模块的内存泄漏或死循环会影响整个进程。这要求
  每个模块在实现时自觉遵守资源使用约束，而这些约束无法被 `verify()` 自动检查。

**Alternatives considered**：

- **传统分层包结构（controller / service / repository）**：无法阻止跨模块的隐式
  import，边界完全依赖 code review。被否决。
- **Maven 模块级拆分（每个业务模块一个 Maven 模块，但不使用 Spring Modulith）**：
  Maven 的依赖管理能强制模块间依赖，但无法在包级别强制"只能通过 API 包访问"。
  且 Maven 模块数量会随业务模块线性增长，构建时间显著增加。被否决。
- **直接采用微服务**：在 5–10 人团队规模下，协调税、运维成本、网络延迟超过独立
  部署的收益。被否决，但作为演进方向保留（见 2.3 节）。
- **直接采用 Spring Modulith 2.x**：2.x 基于 Spring Boot 4 / Framework 7，属于下一代
  基线，当前 Spring Cloud / Alibaba / AI 生态尚未整体就绪。被推迟，ADR-002 将记录
  升级评估。

**Supersedes / Superseded by**：无。若未来升级到 Spring Boot 4 / Modulith 2.x，
本 ADR 状态改为 `Superseded by ADR-00X`，新 ADR 记录升级的约束与代价。

### 2.5 C4 分层视图

本节按 C4 模型（Context / Container / Component / Code）提供两级视图。Context
面向非技术利益相关者，Container 面向技术决策者。Component 级视图在模块内部实现
稳定后再补充，Code 级视图由 IDE 和代码本身承载，不在架构文档中重复。

#### Level 1：System Context

```
                    ┌──────────────┐
                    │  Admin 用户   │
                    │  （B 端后台）  │
                    └──────┬───────┘
                           │ HTTPS
                    ┌──────▼───────┐
                    │  App 用户     │
                    │  （C 端 App）  │
                    └──────┬───────┘
                           │ HTTPS
                    ┌──────▼───────┐
                    │ 第三方开发者   │
                    │（开放平台）    │
                    └──────┬───────┘
                           │ HTTPS
                    ┌──────▼───────┐        ┌──────────────────┐
                    │              │◄──────►│  Identity        │
                    │  Realm Cloud │        │  Provider (IdP)  │
                    │              │  OIDC  │  Keycloak 等     │
                    └──┬───┬───┬───┘        └──────────────────┘
                       │   │   │
         ┌─────────────┘   │   └─────────────┐
         │                 │                 │
  ┌──────▼──────┐   ┌──────▼──────┐   ┌──────▼──────┐
  │  Nacos      │   │  Redis      │   │  对象存储    │
  │ 注册/配置    │   │  缓存/限流   │   │  S3 兼容     │
  └─────────────┘   └─────────────┘   └─────────────┘
```

**外部 actor**：

| Actor | 交互方式 | 关注点 |
|---|---|---|
| Admin 用户 | HTTPS，B 端管理后台 | 业务操作、权限、审计 |
| App 用户 | HTTPS，C 端 App / 小程序 | 低延迟、稳定性 |
| 第三方开发者 | HTTPS，开放平台 | API 契约、限流、错误语义 |

**外部系统**：

| 系统 | 协议 | 用途 |
|---|---|---|
| Identity Provider（Keycloak 等） | OIDC / OAuth2 | 令牌签发、JWKS 公钥 |
| Nacos | HTTP / gRPC | 服务注册、配置中心 |
| Redis | RESP | 缓存、限流令牌桶、Token 黑名单 |
| 对象存储（S3 兼容） | S3 协议 | 文件存储 |

#### Level 2：Container

```
┌─────────────────────────────────────────────────────────────────┐
│                          Realm Cloud                             │
│                                                                  │
│  ┌──────────────────────┐        ┌──────────────────────────┐   │
│  │   realm-gateway      │        │   realm-server           │   │
│  │   （WebFlux）         │  HTTP  │   （模块化单体，Servlet）  │   │
│  │                      │───────►│                          │   │
│  │ · JWT 验证           │        │ · realm-workforce-identity│   │
│  │ · 粗粒度授权          │        │ · realm-customer         │   │
│  │ · 动态路由           │        │ · realm-payment          │   │
│  │ · 限流（Redis 令牌桶） │        │ · realm-analytics        │   │
│  │ · 可信头传播          │        │ · realm-platform         │   │
│  │ · 可观测性入口        │        │ · realm-devtools         │   │
│  └──────────┬───────────┘        │ · realm-intelligence     │   │
│             │                    │ · 所有 framework starter   │   │
│             │                    └──┬────────┬────────┬──────┘   │
│             │                       │        │        │          │
└─────────────┼───────────────────────┼────────┼────────┼──────────┘
              │                       │        │        │
       ┌──────▼──────┐         ┌──────▼──┐ ┌───▼────┐ ┌─▼─────────┐
       │   Nacos     │         │  Redis  │ │ 数据库  │ │对象存储     │
       │ 注册/配置    │         │ 缓存/限流│ │PostgreSQL│ │S3 兼容     │
       └─────────────┘         └─────────┘ └─────────┘ └───────────┘
```

**Realm Cloud 自身的容器**：

| 容器 | 技术栈 | 职责 | 协议 |
|---|---|---|---|
| `realm-gateway` | Spring Cloud Gateway（WebFlux / Netty） | 南北向唯一入口，JWT 验证、粗粒度授权、动态路由、限流、可信头传播、可观测性入口 | HTTP / HTTPS |
| `realm-server` | Spring Boot（Servlet / Tomcat） | 模块化单体唯一可运行入口，承载 7 个业务模块与所有 framework starter | HTTP（内部） |

**容器间通信**：`realm-gateway` 通过 `lb://realm-server` 将请求转发到 `realm-server`。
在模块化单体阶段，所有业务域共享同一个 `realm-server` 进程；当一个业务模块
满足 2.3 节的提取阈值并部署为独立 `-server` 应用后，网关路由改为 `lb://<module>-server`。

**为什么网关和单体是两个容器而不是一个**：网关是 WebFlux（响应式），单体是
Servlet（阻塞）。两者的线程模型、依赖栈、故障域都不同。合并会导致 Spring Boot
在 Servlet 和 WebFlux 之间静默选择其中之一，网关的路由能力或单体的业务能力
必然有一方失效。拆为两个容器是唯一能同时保证两者正确性的部署形态。

---

## 3. 模块命名规范与依据

### 3.1 核心原则

模块名必须揭示限界上下文（Bounded Context）的业务意图，使用无处不在的语言
（Ubiquitous Language），避免技术分类标签（`module`、`system`、`infra`）和空泛缩写。

DDD 对模块命名的根本要求是：模块名应当来自团队在讨论业务时实际使用的词，
而不是技术分层或营销名称。Eric Evans 在《Domain-Driven Design》中将 Module
定义为"传达模型中有意义的部分"，其名称应承载无处不在的语言，而不是技术角色。

Spring Modulith 的模块发现机制同样遵循这一原则：主应用类所在的包是"主包"，
主包下的直接子包就是模块；模块名直接来自包名，不需要额外的分类前缀。
`ApplicationModules.of(Application.class).verify()` 验证的正是包结构与声明约束
的一致性。

### 3.2 为什么去掉 module 前缀

`realm-module-*` 中的 `module` 完成的是"业务 vs 技术"的分类功能。但这个功能已经
由 `-spring-boot-starter` 后缀承担：所有技术组件带该后缀，所有业务应用不带。

在模块化单体的语境中，`module` 另有特定含义——指限界上下文内部的逻辑模块，而不是
"可部署的业务应用"。用 `module` 作为业务应用的分类前缀，会造成语义混淆。因此，
业务模块直接使用领域名（`realm-customer`、`realm-payment`），技术组件保留
`-spring-boot-starter` 后缀。

### 3.3 技术组件命名：严格遵循 Spring Boot 官方规范

Spring Boot 官方文档对 starter 命名有明确且唯一的规则：

> "All official starters follow a similar naming pattern; `spring-boot-starter-*`,
> where `*` is a particular type of application. Third party starters should not
> start with `spring-boot-starter` as it is reserved for official starters. A
> third-party starter for acme will be typically named `acme-spring-boot-starter`."

本项目的所有技术组件严格遵循 `{project}-{module}-spring-boot-starter` 格式，例如：

| 本项目命名 | 对应官方格式 |
|---|---|
| `realm-web-spring-boot-starter` | `{project}-{module}-spring-boot-starter` |
| `realm-data-access-spring-boot-starter` | 同上 |
| `realm-openfeign-spring-boot-starter` | 同上 |

不使用 `realm-spring-boot-starter-web` 这类模仿官方前缀的格式，因为它违反了
"第三方 starter 不以 `spring-boot-starter` 开头"的规则。

### 3.4 业务模块命名：对齐国际术语与领先实践

| 模块 | 命名 | 依据 |
|---|---|---|
| `realm-workforce-identity` | Workforce Identity | Microsoft Azure Well-Architected Framework 明确区分 Workforce tenant（员工身份）与 External tenant / CIAM（客户身份），两者应使用不同的用户存储、策略和身份提供者。Workforce IAM 是这一上下文的国际标准术语。 |
| `realm-customer` | Customer (CIAM) | Shopify、Stripe 等领先 SaaS 系统使用 Customer 指代外部付费/使用主体；Customer 是 CIAM 领域的标准名词，无"会员等级"等歧义。 |
| `realm-payment` | Payment | DDD 要求使用领域名词（Payment）而非动词（Pay）；Payment 是支付处理上下文的通用标准术语。 |
| `realm-analytics` | Analytics / Reporting | DDD 中只读分析上下文的常用术语；Analytics 比 Report 更具包容性，覆盖仪表盘、数据投影等更广泛的只读分析能力。 |
| `realm-platform` | Platform | Gartner 将 Platform Engineering 定义为"构建和运营自助式 Internal Developer Platform (IDP) 的学科"。Platform 对齐这一术语，承载运维管理能力（定时任务等），而非底层基础设施（infra）。 |
| `realm-devtools` | Developer Tools | Developer Tools / DevEx 是主流工程组织中对代码生成器、数据源管理等研发效率工具的标准归类；`devtools` 不暗示底层基础设施。 |
| `realm-intelligence` | Intelligence | 以领域而非技术缩写命名。AI 是使能技术，Intelligence 是更稳定的领域名称，不会随技术热词过时。 |

**关于 infra 的拆分**：`infra` 在国际实践中指向计算、存储、网络等底层资源，而本项目的
`realm-platform`（定时任务管理）和 `realm-devtools`（代码生成器、数据源管理）是面向
运维和研发的内部平台能力，属于 Platform Engineering / IDP 范畴，不是底层基础设施。
拆分为两个模块，分别对齐"Platform Team 交付物"和"Developer Tooling"的术语。

**关于 system 的修正**：`system` 是空泛的技术词，不承载任何业务意图。本项目中该模块的
实际职责是内部员工的身份与访问管理，因此命名为 `realm-workforce-identity`，与
`realm-customer`（外部客户身份）形成清晰的 CIAM vs Workforce IAM 二元结构。

---

## 4. 模块职责与边界

### 4.1 框架组件（`-spring-boot-starter`）

#### 职责（做什么）

| 模块 | 职责 |
|---|---|
| `realm-core` | 纯技术契约：`PageResult`、`BusinessException`、`SubjectContext`、通用枚举 |
| `realm-utils` | 通用工具类：日期、字符串、ID、JSON 辅助 |
| `realm-web-spring-boot-starter` | HTTP 入站横切：RFC 9457 `ProblemDetail` 异常映射、W3C Trace Context、日志脱敏、分页绑定、CORS |
| `realm-websocket-spring-boot-starter` | WebSocket 连接治理与跨节点中继 |
| `realm-openfeign-spring-boot-starter` | OpenFeign 客户端治理：超时/幂等性感知重试、上下文传播、指标埋点 |
| `realm-authorization-spring-boot-starter` | 授权决策：权限模型评估、方法级/URL 级授权拦截、拒绝响应格式化 |
| `realm-audit-logging-spring-boot-starter` | 操作审计：`@AuditLog` 切面、异步事件、SPI 持久化 |
| `realm-data-access-spring-boot-starter` | 数据访问基础设施：连接池、多数据源路由、事务管理器基础（ORM 无关） |
| `realm-mybatis-plus-spring-boot-starter` | MyBatis-Plus 适配：`SqlSessionFactory`、拦截器、Mapper 扫描 |
| `realm-data-jpa-spring-boot-starter` | Spring Data JPA 适配：`EntityManagerFactory`、Repository 扫描、`JpaTransactionManager` |
| `realm-data-redis-spring-boot-starter` | Redis 数据访问抽象：`RedisTemplate` 序列化、`RedisCacheManager`、Redisson 连接工厂 |
| `realm-distributed-transaction-spring-boot-starter` | 分布式事务：Seata 客户端接入、多数据源协同、统一异常转换 |
| `realm-messaging-spring-boot-starter` | 传输中立的消息抽象与 Binder SPI |
| `realm-scheduling-spring-boot-starter` | 调度基础设施抽象：引擎 SPI、执行器生命周期、可观测性 |
| `realm-stability-spring-boot-starter` | 可观测性（metrics/tracing/logging）+ 稳定性保护（限流/熔断/幂等/分布式锁） |
| `realm-file-spring-boot-starter` | 文件数据交换抽象：注解模型、流式默认值、导入校验、异步任务骨架 |
| `realm-object-storage-spring-boot-starter` | 对象存储统一抽象 + S3 协议默认实现 |
| `realm-config-client-spring-boot-starter` | 配置中心客户端接入：SPI、解密钩子、变更事件 |
| `realm-feature-env-spring-boot-starter` | 特性环境流量染色与标签路由 |
| `realm-multitenancy-spring-boot-starter` | 租户上下文生命周期管理：解析 SPI、线程安全上下文、请求边界清理 |
| `realm-biz-data-scope-spring-boot-starter` | 数据范围（行级过滤）：解析用户上下文并织入 MyBatis 查询 |
| `realm-biz-location-spring-boot-starter` | 位置信息：IP 定位 + 城市数据查询 |
| `realm-test` | 测试资产总括：JUnit 5/AssertJ/Mockito 聚合、realm 契约断言、ArchUnit/Testcontainers 可选扩展 |

#### 不做什么（边界）

| 模块 | 不做什么 |
|---|---|
| `realm-core` | 不含工具类、不含 Web 运行时逻辑、不含业务语义 |
| `realm-utils` | 不含技术契约、不含业务语义、不含 Web 运行时 |
| `realm-web-spring-boot-starter` | 不含认证授权（`realm-workforce-identity`）、不含出站调用（`realm-openfeign`）、不强制 OpenAPI 文档 |
| `realm-websocket-spring-boot-starter` | 不含业务消息处理逻辑；不含认证授权（由 `realm-authorization` 消费其连接元数据） |
| `realm-openfeign-spring-boot-starter` | 不重复声明式客户端、负载均衡、服务发现（由官方 starter 提供） |
| `realm-authorization-spring-boot-starter` | 不含用户登录、令牌签发、审计记录写入 |
| `realm-audit-logging-spring-boot-starter` | 不含授权决策、不含审计查询/分析界面 |
| `realm-data-access-spring-boot-starter` | 不含任何 ORM 适配（MyBatis-Plus 和 JPA 是平行的适配器） |
| `realm-mybatis-plus-spring-boot-starter` | 不含连接池与多数据源路由（由 `realm-data-access` 提供）；不绑定具体业务实体 |
| `realm-data-jpa-spring-boot-starter` | 不含连接池与多数据源路由（由 `realm-data-access` 提供）；不绑定具体业务实体 |
| `realm-data-redis-spring-boot-starter` | 不含业务缓存策略；不含分布式锁语义（分布式锁在 `realm-stability`） |
| `realm-distributed-transaction-spring-boot-starter` | 不替代本地事务；不绑定单一注册中心或存储后端 |
| `realm-messaging-spring-boot-starter` | 不含任何 Broker 客户端；Broker 适配器以独立模块存在 |
| `realm-scheduling-spring-boot-starter` | 不重复 `@Scheduled` 基础能力；Quartz/XXL-JOB 为 optional 引擎 |
| `realm-stability-spring-boot-starter` | 不含发布、容量、成本、混沌工程等 ops 能力 |
| `realm-file-spring-boot-starter` | 不含文件存储（`realm-object-storage`）、不含业务数据来源 |
| `realm-object-storage-spring-boot-starter` | 不含文件格式解析（`realm-file`）；厂商特有 SDK 为 optional |
| `realm-config-client-spring-boot-starter` | 不实现配置中心服务端；不绑定单一产品（Nacos/Apollo/Consul 为 optional） |
| `realm-feature-env-spring-boot-starter` | 不含服务发现/负载均衡算法；不含 MQ/数据隔离 |
| `realm-multitenancy-spring-boot-starter` | 不实现任何具体隔离策略（共享表/Schema/独立库）；隔离模型由应用通过 SPI 注入 |
| `realm-biz-data-scope-spring-boot-starter` | 不定义权限模型（由 `realm-authorization` 提供）；不绑定具体实体 |
| `realm-biz-location-spring-boot-starter` | 不含用户身份管理；不依赖外部付费地理服务（离线数据优先） |
| `realm-test` | 不含任何 `src/main` 生产级自动配置；下游必须以 test 作用域引入 |

#### 依据

| 模块 | 依据 | 标准条款 |
|---|---|---|
| `realm-core` | 技术契约与实现分离；`realm-core` 的编译依赖只有 Jackson | — |
| `realm-utils` | 工具类与技术契约分离，避免所有模块被动继承工具库 | — |
| `realm-web-spring-boot-starter` | ADR-002 | RFC 9457 §3、§5 |
| `realm-websocket-spring-boot-starter` | 连接生命周期与跨节点中继是独立关注点；不与 HTTP 入站横切耦合 | — |
| `realm-openfeign-spring-boot-starter` | 仅幂等方法可安全自动重试 | RFC 9110 §9.2.2 |
| `realm-authorization-spring-boot-starter` | 权限模型评估、方法级/URL 级授权拦截 | NIST SP 800-53 AC-2、AC-3、AC-6 |
| `realm-audit-logging-spring-boot-starter` | 审计事件与授权决策分离；AC 与 AU 是独立的控制族 | NIST SP 800-53 AU-2、AU-6 |
| `realm-data-access-spring-boot-starter` | 数据访问基础与 ORM 适配分层交付 | Spring Boot 将 `spring-boot-starter-jdbc` 与 `spring-boot-starter-data-jpa` 分层交付的惯例 |
| `realm-mybatis-plus-spring-boot-starter` | ORM 适配器与数据访问基础分离；MyBatis-Plus 与 JPA 是平行可替换选择 | — |
| `realm-data-jpa-spring-boot-starter` | 同上 | — |
| `realm-data-redis-spring-boot-starter` | Redis 数据访问与分布式锁是两个关注点；锁语义在 `realm-stability` | — |
| `realm-distributed-transaction-spring-boot-starter` | Seata 客户端接入是独立横切能力；不污染本地事务管理器 | — |
| `realm-messaging-spring-boot-starter` | 核心抽象与具体中间件解耦 | Spring Cloud Stream 的 Binder SPI 设计 |
| `realm-scheduling-spring-boot-starter` | 调度引擎与执行器生命周期分离 | Spring `TaskScheduler` 术语体系；Quartz 的 Job/Trigger/Scheduler 三层分离 |
| `realm-stability-spring-boot-starter` | 可观测性与保护共享同一指标基础设施和运维消费者，合并是内聚的 | — |
| `realm-file-spring-boot-starter` | 不信任客户端提供的内容；流式默认值消除 OOM 风险 | OWASP File Upload Cheat Sheet |
| `realm-object-storage-spring-boot-starter` | S3 协议已成为对象存储事实标准；统一抽象 + 可替换实现 | — |
| `realm-config-client-spring-boot-starter` | 配置中心客户端接入通过 `PropertySourceLocator` 实现 | Spring Cloud `PropertySourceLocator` 机制 |
| `realm-feature-env-spring-boot-starter` | 标签路由通过 LoadBalancer 的 Supplier 实现 | Spring Cloud LoadBalancer 的 `HintBasedServiceInstanceListSupplier` 机制 |
| `realm-multitenancy-spring-boot-starter` | 租户上下文的生命周期与数据隔离策略是两个关注点；隔离模型是按组件决定的决策 | AWS / Azure Well-Architected 多租户隔离指南 |
| `realm-biz-data-scope-spring-boot-starter` | 行级过滤是业务支撑横切能力，与权限模型评估（`realm-authorization`）分离 | — |
| `realm-biz-location-spring-boot-starter` | IP 定位与城市数据查询是独立业务支撑能力；离线数据避免外部依赖 | — |
| `realm-test` | 测试资产与生产代码分离；作用域由下游 POM 控制 | — |

#### 依据条款详注

以下对引用了外部标准的条目展开条款语义与原文：

- **`realm-web` — RFC 9457 §3、§5**：§3 定义 Problem Details 的五个标准成员
  （`type`、`title`、`status`、`detail`、`instance`）；§5 是 Security Considerations，
  明确要求 `instance` 可解引用时不得暴露堆栈、SQL、内部主机名、密钥或授权规则。
- **`realm-openfeign` — RFC 9110 §9.2.2**：PUT、DELETE 和 safe 方法是幂等的，
  可安全自动重试；非幂等请求 MUST NOT 自动重试。`realm-openfeign` 只对幂等方法
  启用自动重试，POST 不自动重试。
- **`realm-authorization` — NIST SP 800-53 AC 控制族**：AC-2 账户管理、AC-3
  访问执行、AC-6 最小权限。三者共同构成"谁可以做什么"的授权决策边界。
- **`realm-audit-logging` — NIST SP 800-53 AU 控制族**：AU-2 审计事件（确保记录
  与特权账户使用相关的适当事件）、AU-6 审计审查（审查审计记录以识别不当或异常
  活动）。AC 与 AU 是独立控制族，不应混在同一模块中。
- **`realm-file` — OWASP File Upload Cheat Sheet**：客户端提供的 `Content-Type`
  和文件名不可信；流式大小限制必须在缓冲整个请求体之前执行；文件应存储在 webroot
  之外。`realm-file` 的流式默认值和导入校验直接对应这些要求。

### 4.2 业务模块

#### 职责

| 模块 | 职责 |
|---|---|
| `realm-workforce-identity` | 内部员工的身份与访问管理：用户、部门、角色、菜单、OAuth 客户端与令牌 |
| `realm-customer` | 外部客户身份与会员管理：客户资料、等级、积分、签到、地址、标签 |
| `realm-payment` | 支付处理、交易流水、对账 |
| `realm-analytics` | 只读分析：报表、仪表盘、数据投影 |
| `realm-platform` | 运维管理：定时任务管理、服务器信息等 |
| `realm-devtools` | 研发工具：代码生成器、数据源管理、参数配置 |
| `realm-intelligence` | AI 能力编排：Agent 管理、智能决策、推理集成 |

#### 不做什么

| 模块 | 不做什么 |
|---|---|
| `realm-workforce-identity` | 不含外部客户身份（`realm-customer`）；不含授权决策执行（`realm-authorization` 消费其数据） |
| `realm-customer` | 不含内部员工身份；不承担 CIAM 之外的业务逻辑 |
| `realm-payment` | 不承载订单/交易模块的业务逻辑 |
| `realm-analytics` | 不写入业务数据；不做事务性操作 |
| `realm-platform` | 不含代码生成器、数据源管理等研发工具（`realm-devtools`）；不含底层基础设施（连接池、消息队列在 framework 层） |
| `realm-devtools` | 不含运维管理（`realm-platform`）；只在开发/管理场景使用 |
| `realm-intelligence` | 不实现模型推理本身；不绑定单一模型提供商 |

### 4.3 独立应用

#### 职责

| 模块 | 职责 |
|---|---|
| `realm-gateway` | API 网关：动态路由、JWT 验证、粗粒度授权、流量治理、可观测性入口 |
| `realm-server` | 模块化单体的唯一可运行入口：组装所有未提取的业务模块，触发 Spring Modulith 边界验证 |

#### 部署形态

| 模块 | 部署形态 |
|---|---|
| `realm-gateway` | 独立部署（WebFlux）；不与 Servlet 栈的 `realm-web` / `realm-authorization` 混用 |
| `realm-server` | 当前阶段的生产部署单元；部分模块提取后承载剩余模块 |

### 4.4 网关安全语义

`realm-gateway` 作为南北向唯一入口，其安全语义由过滤器顺序的强约束保证。
本节把这一约束从实现细节提升为架构契约，使 `ARCHITECTURE.md` 能完整覆盖
网关最关键的实现决策，而不依赖代码注释。

#### 4.4.1 三件套顺序

**剥离 → JWT 认证 → 注入**，三者之间不得插入任何可能重新引入可信头或修改身份
上下文的过滤器。

| 顺序 | 过滤器 | order | 职责 |
|---|---|---|---|
| 1 | `StripTrustedHeadersFilter` | **-100** | 删除客户端传入的全部可信头（`X-User-Id`、`X-Tenant-Id`、`X-User-Roles` 等），消除 header smuggling 伪造身份的路径 |
| 2 | `JwtAuthGlobalFilter` | 200 | 提取 Spring Security 已验证的 `Jwt`，放入 exchange attribute；不重复验签 |
| 3 | `InjectTrustedHeadersFilter` | 300 | 读取 exchange attribute 中的已验证身份，写入下游请求头 |

**为什么剥离放在负数区间**：OWASP Identity Propagation Patterns 要求剥离必须在
**任何可能写入响应或处理身份的逻辑之前**完成。`NettyWriteResponseFilter` 的
order 是 `-1`，是响应写回的起点；`-100` 严格早于它，满足"先于响应写回"的
安全前提。同时 `-100` 与框架最底层的 `RemoveCachedBodyFilter`
（`Integer.MIN_VALUE`）留有充足距离，不会误碰请求体缓存基础设施。

**为什么认证和注入放在正数区间**：Spring Cloud Gateway 的 `1 ~ 9999` 是官方预留、
默认不与内置值冲突的自定义区间。认证和注入没有必须侵入负数核心区的理由——
它们只需在 `RouteToRequestUrlFilter`（10000）之前完成，1~9999 区间完全满足。
将非安全关键的过滤器移入该区间，可以显著降低未来升级 Spring Cloud Gateway 时
与内置过滤器数值冲突的风险。

#### 4.4.2 完整排序表（`GatewayFilterOrder`）

以下排序值全部集中在 `cn.realm.cloud.gateway.filter.order.GatewayFilterOrder`
常量类中，任何 `GlobalFilter` 的 `getOrder()` 或 `@Order` 注解必须引用该类的常量，
禁止硬编码数字。

**Realm 自定义过滤器**：

| 常量 | 值 | 说明 |
|---|---|---|
| `ERROR_HANDLER` | `Integer.MIN_VALUE` | `GlobalErrorWebExceptionHandler` 的 `@Order`，不是 `GlobalFilter`。必须以最高优先级注册，才能覆盖 Spring Boot 默认的 `DefaultErrorWebExceptionHandler`，使过滤器链任意阶段抛出的异常都落入 RFC 9457 统一契约 |
| `ACCESS_LOG` | **1** | `AccessLogGlobalFilter`。请求最先进入、`doFinally` 最后退出，记录完整耗时。放在 `1~9999` 区间起始位置，既包裹全链路，又不侵入框架的负数核心区 |
| `TRACE_CONTEXT` | 100 | `TraceContextGlobalFilter`。从入站请求提取 W3C `traceparent` / `tracestate`，缺失时生成新的 trace context。位于访问日志之后、安全处理之前，使后续所有日志携带 trace id |
| `STRIP_TRUSTED_HEADERS` | **-100** | `StripTrustedHeadersFilter`。**唯一留在负数区间的自定义过滤器**，理由见 4.4.1 |
| `JWT_AUTH` | 200 | `JwtAuthGlobalFilter`。解析 `Authorization: Bearer ...`，白名单路径放行。使用正数区间，不侵入框架的响应写回与路径预处理区域 |
| `INJECT_TRUSTED_HEADERS` | 300 | `InjectTrustedHeadersFilter`。将 JWT 验证后的身份上下文写入下游请求头。严格晚于 `JWT_AUTH`，与 `STRIP_TRUSTED_HEADERS` 构成"先剥离、后注入"的配对关系 |
| `RATE_LIMIT` | 400 | `RateLimitGlobalFilter`。基于 `ReactiveRedisTemplate` 的令牌桶兜底限流。位于认证与注入之后，使按用户维度的限流能拿到已验证的身份 |

**Spring Cloud Gateway 内置 `GlobalFilter` 排序值（引用常量）**：

以下值来自 Spring Cloud Gateway 4.x 的运行时常量，以常量形式固化在
`GatewayFilterOrder` 中，供自定义过滤器在需要"相对于某个内置节点"定位时引用，
避免在代码中再次出现字面量。升级 Spring Cloud Gateway 时需对照官方文档核对。

| 常量 | 值 | 内置过滤器 | 用途 |
|---|---|---|---|
| `SCG_REMOVE_CACHED_BODY` | `Integer.MIN_VALUE` | `RemoveCachedBodyFilter` | 请求体缓存清理，框架最先执行 |
| `SCG_ADAPT_CACHED_BODY` | `Integer.MIN_VALUE + 1000` | `AdaptCachedBodyGlobalFilter` | 适配缓存 body |
| `SCG_WRITE_RESPONSE` | **-1** | `NettyWriteResponseFilter` / `WebClientWriteResponseFilter` | 响应写回客户端 |
| `SCG_FORWARD_PATH` | **0** | `ForwardPathFilter` | 处理 `forward:` 协议路由 |
| `SCG_METRICS` | **0** | `GatewayMetricsFilter` | 采集网关指标 |
| `SCG_ROUTE_TO_REQUEST_URL` | **10000** | `RouteToRequestUrlFilter` | 将 route URI 转为真实请求 URL，路由解析起点 |
| `SCG_LOAD_BALANCER` | **10150** | `ReactiveLoadBalancerClientFilter` / `NoLoadBalancerClientFilter` | `lb://` 负载均衡 |
| `SCG_WEBSOCKET_ROUTING` | `2147483646` | `WebsocketRoutingFilter` | WebSocket 转发 |
| `SCG_ROUTING` | `Integer.MAX_VALUE` | `NettyRoutingFilter` / `ForwardRoutingFilter` | 实际执行转发 |

**请求阶段执行顺序（完整链路）**：

```
ACCESS_LOG(1)
  → TRACE_CONTEXT(100)
    → STRIP_TRUSTED_HEADERS(-100)   ← 唯一负数，安全前提
      → JWT_AUTH(200)
        → INJECT_TRUSTED_HEADERS(300)
          → RATE_LIMIT(400)
            → SCG_ROUTE_TO_REQUEST_URL(10000)
              → SCG_LOAD_BALANCER(10150)
                → SCG_ROUTING(Integer.MAX_VALUE)
```

注意：`STRIP_TRUSTED_HEADERS(-100)` 虽然数值最小，但在请求阶段**不是最先执行**的
——`ACCESS_LOG(1)` 和 `TRACE_CONTEXT(100)` 的数值更大，但因为它们是正数，
在 Spring Cloud Gateway 的 `Ordered` 排序中排在 `-100` **之后**。这个顺序是
有意为之：访问日志和追踪上下文不涉及可信头或身份写入，放在剥离之前不会削弱
剥离的效果；而剥离必须先于认证和注入，这是安全契约的强约束。

**响应阶段执行顺序（`doFinally`）**：与请求阶段相反。`ACCESS_LOG(1)` 最后退出，
因此在 `doFinally` 中记录的耗时包含整个过滤器链。

#### 4.4.3 依据

| 标准 | 条款 | 语义 |
|---|---|---|
| OWASP Identity Propagation Patterns | — | 可信头必须在边缘先剥离、后注入；header smuggling of identity 是反复出现的严重缺陷 |
| OWASP ASVS 5.0 | V7.2.1 | 在单一阻断点（如网关）验证，下游依赖该结果 |
| RFC 8725 (JWT BCP) | §3.1、§3.2 | 验证算法必须来自己方配置，不得从令牌头部 `alg` 动态选择；`iss` 与 `aud` 必须绑定 |
| Spring Cloud Gateway | Global Filters 文档 | 内置过滤器的 order 约定；`1~9999` 是官方预留的自定义区间 |

---

## 5. `-api` / `-server` 拆分策略

### 5.1 默认不拆

默认不拆分 `-api` / `-server`。在模块化单体中，Spring Modulith 的隔离应在包级别
完成，而不是用 Maven 模块级拆分模拟微服务。

`-api` / `-server` 是"已经确定要提取微服务"时的预置结构，不是模块化单体的默认形态。
拆分成本不在"多写两个 POM"，而在依赖方向的管理：`-api` 不能依赖 `-server`，其他
模块只能依赖 `-api`，很容易产生模块间 `-api` 的循环依赖。

### 5.2 判断标准

如果某个模块的 API 被两个或以上其他业务模块依赖，就拆 `-api`；否则保持单 Maven
模块，用 `facade + internal` 包结构。

### 5.3 当前状态：`realm-workforce-identity` 是唯一已拆分的模块

当前架构中，`realm-workforce-identity` 是唯一一个已按 `-api` / `-server` 拆分的业务模块：

```
realm-workforce-identity/                 # 父模块（packaging=pom，仅聚合）
├── realm-workforce-identity-api/         # 对外契约
│   └── src/main/java/cn/realm/cloud/identity/api/
│       ├── IdentityFacade.java
│       ├── UserDto.java
│       ├── RoleDto.java
│       └── events/
└── realm-workforce-identity-server/      # 业务实现
    └── src/main/java/cn/realm/cloud/identity/internal/
        ├── domain/
        ├── application/
        ├── infrastructure/
        └── api/
```

**拆分理由**：`IdentityFacade` / `UserDto` / `RoleDto` 及领域事件被 `realm-customer`、
`realm-payment`、`realm-authorization` 等多个业务模块消费，满足 5.2 的判断标准
（API 被 2+ 个其他业务模块依赖）。其他业务模块依赖 `realm-workforce-identity-api`，
`realm-server` 依赖 `realm-workforce-identity-server`。

其余业务模块（`realm-customer`、`realm-payment`、`realm-analytics`、`realm-platform`、
`realm-devtools`、`realm-intelligence`）保持单 Maven 模块，内部用：

```
realm-{module}/
└── src/main/java/cn/realm/cloud/{module}/
    ├── {Module}Facade.java      # 对外门面（如有）
    ├── {Module}Dto.java         # 跨模块 DTO（如有）
    ├── package-info.java        # @ApplicationModule(allowedDependencies = {...})
    ├── events/                  # 对外事件（@NamedInterface("events")）
    └── internal/                # 以下全部私有
        ├── domain/
        ├── application/
        ├── infrastructure/
        └── api/
```

如果未来某个模块满足 5.2 的判断标准，再将其拆分为 `-api` / `-server`，不需要
重写业务逻辑——只是把根包下的 Facade / Dto / events/ 机械地提取到 `-api` 子模块。

### 5.4 关于 Spring Modulith 版本

本项目当前使用 Spring Modulith 1.4.x，与 Spring Boot 3.5.x 配套。
Spring Modulith 2.x 基于 Spring Boot 4 / Spring Framework 7，属于下一代基线。
本项目暂不升级到 Spring Boot 4 / Modulith 2.x，ADR-001 的 Consequences 一节记录了
当前锁定在 1.4.x 的决策与代价，待 Spring Cloud / Alibaba / AI 生态整体就绪后
再评估迁移。

---

## 6. 技术标准与依赖依据

| 标准 | 条款/章节 | 原文关键句 | 本项目落点 |
|---|---|---|---|
| IETF RFC 9457 | §3、§5 | "defines a 'problem detail' to carry machine-readable details of errors in HTTP response content to avoid the need to define new error response formats for HTTP APIs" | `realm-web` / `realm-gateway` 的默认错误响应格式 |
| W3C Trace Context Level 3 | §3.3、§6.2 | "defines standard HTTP headers and a value format to propagate context information that enables distributed tracing scenarios"；隐私约束要求不得在 `tracestate` 中包含个人可识别信息 | `realm-web` / `realm-stability` 的跨服务追踪传播 |
| NIST SP 800-53 | AC-2、AC-3、AC-5、AC-6 | AC 族涵盖账户管理、访问执行、职责分离、最小权限、远程访问等 | `realm-authorization` 的职责边界 |
| NIST SP 800-53 | AU-2、AU-6 | AU 族涵盖审计事件记录、审计审查、监控、审计记录留存；AC 与 AU 是独立的控制族，不应混在同一模块中 | `realm-audit-logging` 的职责边界 |
| OWASP ASVS 5.0 | V2（认证） | V2 要求认证机制抵抗凭证填充、暴力破解和绕过攻击 | `realm-workforce-identity` / `realm-customer` 的登录与凭证处理 |
| OWASP ASVS 5.0 | V7（错误处理与日志记录） | V7 要求错误消息不泄漏敏感信息，安全事件被记录 | `realm-web` 的异常映射、`realm-audit-logging` 的日志脱敏 |
| Microsoft Azure Well-Architected — SaaS Identity | — | "在 SaaS 工作负载的上下文中，有两种不同的身份识别类型"；Workforce tenant 用于员工，External tenant 用于客户 | `realm-workforce-identity` 与 `realm-customer` 的分离 |
| Gartner — Platform Engineering / IDP | — | "Platform engineering is the discipline of building and operating self-service internal developer platforms (IDPs) for software delivery and life cycle management." | `realm-platform` 的命名与定位 |
| Spring Modulith `verify()` | — | "An application module can optionally define allowed dependencies via `@ApplicationModule(allowedDependencies = …)`. If those are configured, dependencies to other application modules are rejected." | 所有业务模块的 CI 门禁 |
| Spring Modulith `@NamedInterface` | — | "By default, an application module's base package is considered the API package and thus is the only package to allow incoming dependencies. To expose additional packages, use `@NamedInterface`." | 每个模块的 `package-info.java` |

**边界应成为契约，而非软约定**（boundaries become contracts rather than soft
conventions）。

这句话是社区在讨论 Spring Modulith 时形成的工程共识表述，并非 Spring 官方文档的
逐字原文。本项目的技术实现直接依赖 Spring Modulith 的以下机制，使这一表述成为
可执行的工程现实：

- `@ApplicationModule(allowedDependencies = {...})`：在代码中显式声明模块允许依赖
  哪些其他模块；
- `ApplicationModules.of(Application.class).verify()`：在 CI 中自动验证代码结构是否
  遵守声明，违反则构建失败；
- `@NamedInterface`：将跨模块契约限定在具名接口（如 `events`）上，实现细粒度暴露。

这些机制共同使"边界"从文档中的文字，变为构建期可验证的契约。

---

## 7. 边界契约与自动化验证

### 7.1 每个模块的 `package-info.java`

```java
@org.springframework.modulith.ApplicationModule(
        allowedDependencies = {
                "realm-core",                     // 技术契约（OPEN，通常无需列出）
                "realm-workforce-identity :: api", // 依赖其具名接口
                "realm-audit-logging :: events"    // 仅消费事件，不调用 API
        }
)
package cn.realm.cloud.customer;
```

`allowedDependencies` 是显式白名单：未列出的模块依赖将被 `verify()` 拒绝。这使模块间
的耦合从"隐式 import"变为"显式声明"。

### 7.2 验证的硬性规则

`ApplicationModules.verify()` 执行以下规则，任何违反均导致构建失败：

1. **模块间无循环依赖**：依赖必须形成有向无环图。
2. **只能通过 API 包访问**：对 `internal/` 包中类型的任何引用被拒绝。
3. **`allowedDependencies` 之外的外部依赖被拒绝**（如果配置了 `allowedDependencies`）。

### 7.3 补充：ArchUnit 规则

Spring Modulith 可选集成 jMolecules ArchUnit 库，自动触发 DDD 验证规则。本项目在
`realm-test` 中提供 ArchUnit 依赖（optional），用于补充 Modulith 未覆盖的规则，例如：

- 禁止 Controller 直接依赖 Repository；
- 禁止 domain 层出现 Web 或 Persistence 注解；
- 验证 `facade + internal` 包结构。

---

## 8. 参考标准与原文索引

| # | 标准 / 来源 | 关键条款 | 原文关键句 / 说明 | 链接 |
|---|---|---|---|---|
| 1 | Spring Boot — Creating Your Own Starter | — | "Third party starters should not start with `spring-boot-starter` as it is reserved for official starters. A third-party starter for acme will be typically named `acme-spring-boot-starter`." | https://docs.spring.io/spring-boot/docs/current/reference/html/features.html#features.developing-auto-configuration.custom-starter |
| 2 | Spring Modulith — Verifying Application Module Structure | — | "We can verify whether our code arrangement adheres to the intended constraints by calling the `verify()` method on our `ApplicationModules` instance." | https://docs.spring.io/spring-modulith/reference/verification.html |
| 3 | Spring Modulith — `@ApplicationModule` / `@NamedInterface` | — | "`allowedDependencies` — List the names of modules that the module is allowed to depend on… `NamedInterfaces` need to be separated by a double colon `::`." | https://docs.spring.io/spring-modulith/reference/fundamentals.html#modules.explicit-dependencies |
| 4 | IETF RFC 9457 — Problem Details for HTTP APIs | §3、§5 | "This document defines a 'problem detail' to carry machine-readable details of errors in HTTP response content to avoid the need to define new error response formats for HTTP APIs."；§5 Security Considerations 要求 `instance` 不得暴露内部信息 | https://datatracker.ietf.org/doc/rfc9457/ |
| 5 | W3C Trace Context Level 3 | §3.3、§6.2 | "This specification defines standard HTTP headers and a value format to propagate context information that enables distributed tracing scenarios."；§6.2 隐私约束 | https://w3c.github.io/trace-context/ |
| 6 | NIST SP 800-53 — AC / AU Control Families | AC-2、AC-3、AC-5、AC-6；AU-2、AU-6 | AC 族：Access Control（账户管理、最小权限、职责分离）；AU 族：Audit and Accountability（日志记录、监控、审计记录留存）。两族独立。 | https://csrc.nist.gov/publications/detail/sp/800-53/rev-5/final |
| 7 | OWASP ASVS 5.0 — V2 / V7 | V2、V7 | V2 Authentication："authentication mechanisms resist credential stuffing, brute force, and bypass attacks"；V7 Error Handling and Logging："error messages do not leak sensitive information and that security events are logged" | https://owasp.org/www-project-application-security-verification-standard/ |
| 8 | Microsoft Azure Well-Architected — SaaS Identity | — | "在 SaaS 工作负载的上下文中，有两种不同的身份识别类型"；Workforce tenant 用于员工，External tenant（CIAM）用于客户 | https://learn.microsoft.com/en-us/azure/well-architected/saas/identity-access |
| 9 | Gartner — Platform Engineering / IDP | — | "Platform engineering is the discipline of building and operating self-service internal developer platforms (IDPs) for software delivery and life cycle management."；定义引自 CNCF 博客（Mia-Platform 客座文章），原文明确标注 "According to Gartner's definition" | https://www.cncf.io/blog/2022/11/02/is-platform-engineering-putting-an-end-to-devops-and-sre/ |
| 10 | Amazon Prime Video — 从分布式合并回单体 | — | Video Quality Analysis 团队将分布式 serverless 流水线合并回单一进程，运营成本降低约 90% | https://www.primevideotech.com/video-quality-analysis |
| 11 | Shopify — 模块化单体 | — | 2.8M 行 Ruby 单体通过 Packwerk 强制模块边界，支撑黑色星期五流量峰值 | https://shopify.engineering/ |
| 12 | Sam Newman — Monolith to Microservices | — | "The monolith is not the enemy"；"microservices should not be the default choice"；主张以模块化单体作为大多数系统的起点 | O'Reilly, 2019 |
| 13 | Eric Evans — Domain-Driven Design | — | Module 应承载无处不在的语言（Ubiquitous Language）；Bounded Context 拥有独立的模型和语言 | Addison-Wesley, 2003 |
| 14 | Spring Modulith 1.4 GA 发布说明 | — | 1.4 版本包含对 Spring Boot 3.5 和 Spring Framework 6.2 的升级 | https://spring.io/blog/2025/05/28/spring-modulith-1-4-1-3-6-and-1-2-13-released |
| 15 | Spring Modulith 2.0 M1 发布说明 | — | 2.0 基于 Spring Boot 4 M1 和 Spring Framework 7.0 M7，属于下一代基线 | https://springframework.org.cn/blog/2025/07/26/spring-modulith-2-0-M1-released/ |
| 16 | ISO/IEC/IEEE 42010:2022 — Architecture Description | §5、§6 | 架构描述必须识别利益相关者及其关注点，并用架构视图回应这些关注点 | https://www.iso.org/standard/74393.html |
| 17 | arc42 — Architecture Communication Template | §10 质量需求 | 用质量树与质量场景表达"架构在什么条件下算成功" | https://arc42.org/ |
| 18 | Michael Nygard — Documenting Architecture Decisions | — | ADR 模板：Title / Status / Context / Decision / Consequences；每个决策一个文件、顺序编号、不重用编号 | https://cognitect.com/blog/2011/11/15/documenting-architecture-decisions |
| 19 | C4 model — Simon Brown | — | 四个层级：Context / Container / Component / Code；Context 面向非技术利益相关者，Container 面向技术决策者 | https://c4model.com/ |

---

## 9. 质量属性场景

本节按 arc42 §10 与 ISO/IEC/IEEE 42010:2022 的要求，用**可验证的质量场景**
表达"架构在什么条件下算成功"。每个场景采用 arc42 的场景格式：**刺激源 → 刺激 →
制品 → 环境 → 响应 → 响应度量**。场景是可测试的断言，不是修辞。

### 9.1 质量属性总览

| 质量属性 | 架构回应 | 验证手段 |
|---|---|---|
| 模块边界完整性 | `ApplicationModules.verify()` + `@ApplicationModule(allowedDependencies)` | CI 构建门禁 |
| 提取可行性 | `-api` / `-server` 拆分策略 + `facade + internal` 包结构 | 提取演练（见 9.3） |
| 错误契约一致性 | RFC 9457 + `realm-web` / `ProblemDetailFactory` | 契约测试 |
| 可信头不可伪造性 | 剥离(-100) → 认证(200) → 注入(300) | 安全测试 |
| 可观测性 | W3C Trace Context + Actuator 最小暴露面 | 追踪链路验证 |
| 可演进性 | ADR + 量化提取阈值 + 版本锁定 | 架构评审 |

### 9.2 模块边界完整性

**场景**：开发者在一个业务模块中 import 了 `allowedDependencies` 之外的类型。

| 维度 | 内容 |
|---|---|
| 刺激源 | 开发者提交代码 |
| 刺激 | 在 `realm-customer` 中 `import cn.realm.cloud.payment.internal.PaymentEntity` |
| 制品 | `realm-customer` 模块 |
| 环境 | CI 构建 |
| 响应 | `ApplicationModules.verify()` 抛出 `IllegalStateException`，构建失败，错误信息指出违规的模块、被引用的类型、以及 `allowedDependencies` 中允许的依赖列表 |
| 响应度量 | 构建在 5 分钟内失败；错误信息可直接定位到文件与行号；无需人工排查 |

**架构回应**：`@ApplicationModule(allowedDependencies = {...})` 在 `package-info.java`
中显式声明白名单；`verify()` 在 CI 中执行，违规即失败。见第 7 节。

### 9.3 提取可行性

**场景**：`realm-payment` 满足 2.3 节的"独立伸缩需求"阈值，需要提取为独立服务。

| 维度 | 内容 |
|---|---|
| 刺激源 | 架构评审决定提取 `realm-payment` |
| 刺激 | 将 `realm-payment` 从 `realm-server` 提取为 `realm-payment-server` |
| 制品 | `realm-payment` 模块 |
| 环境 | 重构窗口 |
| 响应 | 在**不修改其他业务模块代码**的前提下完成提取：<br>1. 将根包下的 `PaymentFacade` / `PaymentDto` / `events/` 提取到 `realm-payment-api` 子模块；<br>2. 将业务逻辑保留在 `realm-payment-server`；<br>3. 其他依赖方改为依赖 `realm-payment-api`；<br>4. 网关路由从 `lb://realm-server` 改为 `lb://realm-payment-server` |
| 响应度量 | 1 人日内完成；业务逻辑零重写；其他模块的代码变更仅限 POM 依赖声明；提取后 `verify()` 仍然通过 |

**架构回应**：第 5 节的 `-api` / `-server` 拆分策略；其余模块的 `facade + internal`
包结构使提取是机械性的。

### 9.4 错误契约一致性

**场景**：任意业务服务返回 4xx 或 5xx。

| 维度 | 内容 |
|---|---|
| 刺激源 | 客户端发起非法请求 |
| 刺激 | `POST /identity/v1/admin/users` 缺少必填字段 |
| 制品 | `realm-server` 的任意 Controller |
| 环境 | 生产 |
| 响应 | 返回 `Content-Type: application/problem+json`，body 包含 `type`、`title`、`status`、`detail`，字段级错误额外包含 `errors` 数组 |
| 响应度量 | 契约测试断言媒体类型与必填字段；网关与业务服务的错误体结构一致；`detail` 不包含堆栈、SQL、内部主机名 |

**架构回应**：`realm-web` 的 RFC 9457 `ProblemDetail` 异常映射；网关的
`ProblemDetailFactory` 与 `GlobalErrorWebExceptionHandler`。见第 6 节 RFC 9457 条目。

### 9.5 可信头不可伪造性

**场景**：客户端伪造身份头。

| 维度 | 内容 |
|---|---|
| 刺激源 | 恶意客户端 |
| 刺激 | 发送请求，携带 `X-User-Id: admin`、`X-Tenant-Id: tenant-a`、`X-User-Roles: ROLE_ADMIN`，同时携带合法的 JWT（普通用户） |
| 制品 | `realm-gateway` → `realm-server` 的转发链路 |
| 环境 | 生产 |
| 响应 | 1. `StripTrustedHeadersFilter(-100)` 删除客户端传入的全部可信头；<br>2. `JwtAuthGlobalFilter(200)` 验证 JWT，提取已验证的身份；<br>3. `InjectTrustedHeadersFilter(300)` 写入经 JWT 验证的身份头 |
| 响应度量 | 下游服务收到的 `X-User-Id` 必须是 JWT 中的 `sub`，而不是客户端传入的 `admin`；`X-User-Roles` 必须是 JWT 中的 roles，而不是客户端的 `ROLE_ADMIN` |

**架构回应**：4.4 节的三件套顺序；`GatewayFilterOrder` 的完整排序表。依据：
OWASP Identity Propagation Patterns、ASVS 5.0 V7.2.1、RFC 8725。

### 9.6 可观测性

**场景**：一次跨网关与业务服务的请求需要被完整追踪。

| 维度 | 内容 |
|---|---|
| 刺激源 | 客户端发起请求 |
| 刺激 | 请求不携带 `traceparent` |
| 制品 | `realm-gateway` → `realm-server` |
| 环境 | 生产 |
| 响应 | 1. `TraceContextGlobalFilter(100)` 生成新的 W3C trace context；<br>2. 写入请求头 `traceparent` / `tracestate`；<br>3. 下游服务通过 `realm-web` 的 W3C Trace Context 支持继承同一 trace id；<br>4. 响应头回写 `traceparent` |
| 响应度量 | 网关与业务服务的日志中 `trace_id` 一致；追踪系统中可看到完整的跨服务调用链；`tracestate` 不包含个人可识别信息（W3C §6.2 隐私约束） |

**架构回应**：`TraceContextGlobalFilter`；`realm-web` 的 W3C Trace Context 支持。
见第 6 节 W3C Trace Context 条目。

### 9.7 可演进性

**场景**：Spring Boot 4 / Spring Modulith 2.x 发布，需要评估是否升级。

| 维度 | 内容 |
|---|---|
| 刺激源 | Spring 官方发布新版本 |
| 刺激 | 评估从 Spring Boot 3.5.15 / Modulith 1.4.13 升级到 Spring Boot 4 / Modulith 2.x |
| 制品 | 整个 Realm Cloud |
| 环境 | 规划周期 |
| 响应 | 1. 检查 ADR-001 的 Consequences 一节记录的锁定理由；<br>2. 检查 Spring Cloud / Alibaba / AI 生态的兼容性矩阵；<br>3. 若生态整体就绪，新增 ADR-002 记录升级决策；<br>4. 若生态未就绪，保持锁定，ADR-001 状态不变 |
| 响应度量 | 升级决策有 ADR 记录；不出现"社区都升级了所以我们也升级"这类无依据的决策；升级评估的结论可被外部评审者追溯 |

**架构回应**：ADR-001 的 Consequences 明确记录锁定理由；2.3 节的量化提取阈值
同样适用于版本升级评估；第 8 节的标准索引提供外部依据。

---

## 10. 一句话总结

Realm Cloud 的架构目标是：以模块化单体为默认姿态，以 Spring Modulith `verify()`
为边界契约的强制手段，以 DDD 限界上下文和 CIAM/Workforce 国际术语为命名依据，
以 RFC / W3C / NIST / OWASP 为技术依赖的可追溯来源，以 ADR、C4 视图和质量属性
场景为架构描述的完整性保障，成为"每一个决策都可被外部标准验证"的世界级 Java
系统架构参考。
