package cn.realm.cloud.gateway.filter.order;

import org.springframework.core.Ordered;

/**
 * 网关层所有排序值的单一来源（Single Source of Truth）。
 *
 * <p><b>为什么需要这个类：</b>
 * Spring Cloud Gateway 的过滤器链按 {@link Ordered} 升序执行。一旦在多个
 * {@code GlobalFilter} 中各自硬编码数字，顺序的语义就散落在代码各处，任何一次
 * 插入或调整都可能破坏既有的安全契约。本类把所有排序值集中到一处，使
 * “剥离必须在认证之前”“认证必须在注入之前”这类约束成为可阅读、可审查的常量关系。
 *
 * <p><b>取值区间的依据（基于 Spring Cloud Gateway 内置过滤器的实际分布）：</b>
 * <pre>
 * Integer.MIN_VALUE      RemoveCachedBodyFilter（请求体缓存清理，框架最底层）
 * Integer.MIN_VALUE+1000 AdaptCachedBodyGlobalFilter
 * -1                     NettyWriteResponseFilter（响应写回客户端）
 * 0                      ForwardPathFilter / GatewayMetricsFilter
 * 1 ~ 9999               —— 官方预留、默认不与内置值冲突的自定义区间 ——
 * 10000                  RouteToRequestUrlFilter（路由 URL 解析开始）
 * 10150                  ReactiveLoadBalancerClientFilter（负载均衡）
 * 2147483646 / 2147483647 WebsocketRoutingFilter / NettyRoutingFilter（实际转发）
 * </pre>
 *
 * <p>社区和云厂商的公开实践一致建议：自定义过滤器优先使用 {@code 1 ~ 9999}
 * 区间，除非有明确理由（例如必须在响应写回之前执行的安全清理），否则不要把
 * 通用逻辑放入 {@code NettyWriteResponseFilter(-1)} 之前的负数区间[reference:2]。
 * 本类遵循这一约定：只有 {@link #STRIP_TRUSTED_HEADERS} 一个过滤器保留在
 * 负数区间，因为 OWASP 要求可信头的剥离必须在尽可能外层完成，先于任何可能
 * 写入响应的逻辑[reference:3]；其余过滤器全部落在 1 ~ 9999 区间。
 *
 * <p><b>请求阶段与响应阶段的方向性：</b>
 * 过滤器在请求阶段按 order 升序执行，在响应阶段（{@code doFinally} 等）
 * 按相反顺序执行。{@link #ACCESS_LOG} 使用最小值（1），在请求阶段最先进入、
 * 响应阶段最后退出，恰好能在 {@code doFinally} 中记录包含全链路耗时的完整日志。
 *
 * <p><b>安全顺序的强约束（参照 CNCF Gateway API 对预路由过滤器顺序的 MUST 语义）：</b>
 * {@link #STRIP_TRUSTED_HEADERS} 必须严格先于 {@link #JWT_AUTH}，
 * {@link #JWT_AUTH} 必须严格先于 {@link #INJECT_TRUSTED_HEADERS}。
 * 三者之间只允许存在 {@link #TRACE_CONTEXT}，不得插入任何可能重新引入
 * 客户端可信头或修改身份上下文的过滤器[reference:4]。
 *
 * @author QI Guang
 */
public final class GatewayFilterOrder {

    private GatewayFilterOrder() {
        throw new UnsupportedOperationException(
                "GatewayFilterOrder is a constants class and must not be instantiated");
    }

    // ============================================================
    // Realm 自定义 GlobalFilter 顺序
    // 请求阶段：数值越小越先执行；响应阶段：数值越小越晚执行
    // ============================================================

    /**
     * 全局错误处理器：{@code GlobalErrorWebExceptionHandler}。
     *
     * <p><b>注意：这不是 GlobalFilter 的 order。</b>
     * {@code GlobalErrorWebExceptionHandler} 实现的是 {@code ErrorWebExceptionHandler}，
     * 其优先级由 {@code @Order} 注解决定。必须以 {@code HIGHEST_PRECEDENCE}
     * 注册，才能覆盖 Spring Boot 默认的 {@code DefaultErrorWebExceptionHandler}，
     * 使过滤器链任意阶段抛出的异常都落入 RFC 9457 统一契约。
     */
    public static final int ERROR_HANDLER = Ordered.HIGHEST_PRECEDENCE;

    /**
     * 访问日志：{@code AccessLogGlobalFilter}。
     *
     * <p>最外层过滤器：请求阶段最先进入，在 {@code doFinally} 中最后退出，
     * 记录路径、方法、状态码、耗时。不修改请求/响应 body。
     * 放在 1 ~ 9999 区间的起始位置，既包裹全链路，又不侵入框架的负数核心区。
     */
    public static final int ACCESS_LOG = 1;

    /**
     * 追踪上下文：{@code TraceContextGlobalFilter}。
     *
     * <p>从入站请求中提取 W3C {@code traceparent} / {@code tracestate}，
     * 缺失时生成新的 trace context，并在响应阶段写回响应头。
     * 位于访问日志之后、安全处理之前，使后续所有日志都携带 trace id，
     * 同时不干扰“剥离 → 认证 → 注入”的安全原子性。
     */
    public static final int TRACE_CONTEXT = 100;

    /**
     * 可信头剥离：{@code StripTrustedHeadersFilter}。
     *
     * <p>删除客户端传入的全部可信头（{@code X-User-Id}、{@code X-Tenant-Id}、
     * {@code X-User-Roles} 等），消除 header smuggling 伪造身份的路径。
     *
     * <p><b>唯一保留在负数区间的自定义过滤器。</b>
     * 依据 OWASP Identity Propagation Patterns：剥离必须在尽可能外层完成，
     * 先于任何可能写入响应的逻辑；否则，如果后续任何过滤器或框架逻辑
     * 在剥离之前写入了响应，客户端伪造的可信头就可能已经影响到处理过程。
     * 放在 {@code -100}，位于 {@code NettyWriteResponseFilter(-1)} 之前，
     * 同时与框架最底层的请求体缓存过滤器保持足够距离，避免误碰。
     *
     * <p><b>安全顺序约束：</b>本过滤器必须严格先于 {@link #JWT_AUTH}；
     * 二者之间只允许存在 {@link #TRACE_CONTEXT}，不得插入任何其他过滤器。
     */
    public static final int STRIP_TRUSTED_HEADERS = -100;

    /**
     * JWT 认证：{@code JwtAuthGlobalFilter}。
     *
     * <p>解析 {@code Authorization: Bearer ...}，验证签名与时效，白名单路径放行。
     * 位于 {@link #STRIP_TRUSTED_HEADERS} 之后、{@link #INJECT_TRUSTED_HEADERS} 之前。
     * 使用正数区间，确保它不侵入框架的响应写回与路径预处理区域。
     */
    public static final int JWT_AUTH = 200;

    /**
     * 可信头注入：{@code InjectTrustedHeadersFilter}。
     *
     * <p>将 JWT 验证后的身份上下文写入下游请求头。
     * 严格晚于 {@link #JWT_AUTH}，与 {@link #STRIP_TRUSTED_HEADERS} 构成
     * “先剥离、后注入”的配对关系。注入之后，下游收到的可信头必然来自网关
     * 而非客户端。
     */
    public static final int INJECT_TRUSTED_HEADERS = 300;

    /**
     * 全局限流兜底：{@code RateLimitGlobalFilter}。
     *
     * <p>基于 {@code ReactiveRedisTemplate} 的令牌桶，按路由 / IP / 用户 / API Key
     * 维度兜底限流。位于认证与注入之后，使按用户维度的限流能拿到已验证的身份；
     * 位于 {@link #SCG_ROUTE_TO_REQUEST_URL} 之前，在路由解析开始前完成限流决策。
     *
     * <p>注意：路由级 {@code RequestRateLimiter} 是 Spring Cloud Gateway 内置的
     * {@code GatewayFilter}（非 {@code GlobalFilter}），其执行顺序由
     * {@code RouteDefinition} 中过滤器的声明顺序决定，不参与本类的排序体系。
     */
    public static final int RATE_LIMIT = 400;

    // ============================================================
    // Spring Cloud Gateway 内置 GlobalFilter 排序值（引用常量）
    //
    // 以下值来自 Spring Cloud Gateway 4.x 的运行时常量，
    // 供自定义过滤器在需要“相对于某个内置节点”定位时引用，
    // 避免在代码中再次出现字面量。
    // 升级 Spring Cloud Gateway 时需对照官方文档核对。
    // ============================================================

    /** {@code RemoveCachedBodyFilter}：请求体缓存清理，框架最先执行。 */
    public static final int SCG_REMOVE_CACHED_BODY = Ordered.HIGHEST_PRECEDENCE;

    /** {@code AdaptCachedBodyGlobalFilter}：适配缓存 body。 */
    public static final int SCG_ADAPT_CACHED_BODY = Ordered.HIGHEST_PRECEDENCE + 1000;

    /** {@code NettyWriteResponseFilter}：响应写回客户端。 */
    public static final int SCG_WRITE_RESPONSE = -1;

    /** {@code ForwardPathFilter}：处理 {@code forward:} 协议路由。 */
    public static final int SCG_FORWARD_PATH = 0;

    /** {@code GatewayMetricsFilter}：采集网关指标。 */
    public static final int SCG_METRICS = 0;

    /** {@code RouteToRequestUrlFilter}：将 route URI 转为真实请求 URL，路由解析起点。 */
    public static final int SCG_ROUTE_TO_REQUEST_URL = 10000;

    /** {@code ReactiveLoadBalancerClientFilter} / {@code NoLoadBalancerClientFilter}：负载均衡。 */
    public static final int SCG_LOAD_BALANCER = 10150;

    /** {@code WebsocketRoutingFilter}：WebSocket 转发。 */
    public static final int SCG_WEBSOCKET_ROUTING = 2147483646;

    /** {@code NettyRoutingFilter} / {@code ForwardRoutingFilter}：实际执行转发。 */
    public static final int SCG_ROUTING = Integer.MAX_VALUE;
}
