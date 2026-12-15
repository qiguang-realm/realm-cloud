📁 realm-gateway 📁 详细包结构全景

realm-gateway/
└── src/main/java/cn/realm/cloud/gateway/
│
├── package-info.java                     # [必须] 模块定位与架构红线声明（见文末红线清单）
│
├── GatewayApplication.java               # [必须] @SpringBootApplication 启动类
│
├── autoconfigure/                        # 网关自身的自动配置（非 starter 分发）
│   ├── GatewayRouteAutoConfiguration.java      # 路由装配（Nacos 动态路由 / YAML 静态路由）
│   ├── GatewaySecurityAutoConfiguration.java   # WebFlux 安全配置（ServerHttpSecurity）
│   └── GatewayFilterAutoConfiguration.java     # GlobalFilter 链的条件装配
│                                               # 全局过滤器 Bean 的 @Order 必须引用
│                                               # GatewayFilterOrder 常量，禁止独立数字
│
├── filter/                               # GlobalFilter（按关注点单一职责拆分）
│   ├── order/
│   │   └── GatewayFilterOrder.java       # 过滤器顺序常量（禁止硬编码魔数）
│   │                                     # 作为 @Order 的唯一数值来源，与 Bean 注册同源
│   │
│   ├── auth/
│   │   ├── JwtAuthGlobalFilter.java      # Token 合法性校验 + 白名单放行
│   │   ├── StripTrustedHeadersFilter.java  # [新增] 先剥离客户端传入的全部可信头
│   │   │                                   # （X-User-Id / X-Tenant-Id / X-User-Roles 等）
│   │   │                                   # 必须在 Inject 之前执行，消除头伪造路径
│   │   └── InjectTrustedHeadersFilter.java # 原 TrustedHeaderGlobalFilter，重命名
│   │                                       # 在剥离之后，注入经 JWT 验证的身份上下文
│   │                                       # 剥离与注入顺序相邻，中间不得插入其他过滤器
│   │
│   ├── trace/
│   │   └── TraceContextGlobalFilter.java # W3C traceparent 提取与回写
│   │
│   ├── logging/
│   │   └── AccessLogGlobalFilter.java    # 记录路径、方法、耗时、状态码（不修改 body）
│   │
│   └── ratelimit/
│       ├── RateLimitGlobalFilter.java    # 基于 Redis 的令牌桶限流（ReactiveRedisTemplate）
│       └── keyresolver/                  # [新增] 限流键解析策略（与 RateLimiter 分离）
│           ├── RemoteAddrKeyResolver.java  # 按客户端 IP 限流
│           ├── UserKeyResolver.java        # 按 JWT 主体限流
│           └── ApiKeyKeyResolver.java      # 按 API Key 限流
│                                           # 限流规则通过 SpEL 引用（如 #{@remoteAddrKeyResolver}）
│                                           # 与 Spring Cloud Gateway 官方 KeyResolver 模式一致
│
├── route/                                # 路由管理
│   ├── DynamicRouteService.java          # 从 Nacos 配置中心监听路由变更
│   ├── RouteDefinitionConverter.java     # 外部路由配置（JSON/YAML）→ Spring RouteDefinition
│   └── RouteRefreshNotifier.java         # [新增] RouteDefinitionWriter.save() +
│                                         # publishEvent(new RefreshRoutesEvent(this))
│                                         # 动态路由唯一的生效路径，禁止直接操作
│                                         # RouteLocator 内部结构
│
├── exception/                            # WebFlux 错误处理（不是 @RestControllerAdvice）
│   ├── GlobalErrorWebExceptionHandler.java # 实现 ErrorWebExceptionHandler
│   │                                       # @Order 必须低于所有业务过滤器（数值更小）
│   │                                       # 确保过滤器链任意阶段异常都落入统一契约
│   └── ProblemDetailFactory.java         # 构造 RFC 9457 ProblemDetail（WebFlux 适配）
│
├── security/                             # WebFlux 安全配置（仅做网关层校验）
│   ├── GatewaySecurityConfig.java        # ServerHttpSecurity 配置，禁止引入 SecurityFilterChain
│   └── ReactiveJwtDecoder.java           # 响应式 JWT 解码（原在 support/，移入）
│                                         # 与 GatewaySecurityConfig 同包，安全基础设施内聚
│
├── support/                              # 支撑工具（仅保留通用、与安全无关的工具）
│   └── ResponseWriter.java               # 非阻塞错误响应写入（Mono<Void>）
│
└── properties/                           # 配置属性类
├── GatewayAuthProperties.java        # 白名单路径、JWT 公钥/密钥
├── GatewayTraceProperties.java       # 追踪头名称、排除路径
└── GatewayRateLimitProperties.java   # 限流规则（仅配置持有，不含 KeyResolver 逻辑）
# 规则中通过 SpEL 引用 keyresolver/ 下的 Bean
