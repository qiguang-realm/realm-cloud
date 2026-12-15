package cn.realm.cloud.gateway.filter.trace;

import cn.realm.cloud.gateway.filter.order.GatewayFilterOrder;
import io.micrometer.tracing.Span;
import io.micrometer.tracing.Tracer;
import io.micrometer.tracing.propagation.Propagator;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.cloud.gateway.filter.GatewayFilterChain;
import org.springframework.cloud.gateway.filter.GlobalFilter;
import org.springframework.core.Ordered;
import org.springframework.http.HttpHeaders;
import org.springframework.http.server.reactive.ServerHttpRequest;
import org.springframework.http.server.reactive.ServerHttpResponse;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ServerWebExchange;
import reactor.core.publisher.Mono;

import java.util.HashMap;
import java.util.Map;

/**
 * 网关层 W3C Trace Context 传播过滤器。
 *
 * <p><b>职责边界：</b>
 * 本过滤器<strong>不生成新的 trace context</strong>。trace context 的创建或
 * 提取由 Micrometer Tracing 的自动配置在 {@code WebFilter} 链中完成，结果
 * 存放在 Reactor Context 与 {@code ServerWebExchange} 属性中。本过滤器只负责：
 * <ol>
 *     <li>从入站请求头中提取 W3C {@code traceparent} / {@code tracestate}，
 *         并启动对应的 {@link Span.Builder}；</li>
 *     <li>将它们注入到转发给下游的请求头中，确保即使 Micrometer 的自动
 *         注入因自定义路由或错误路径被绕过，下游仍能收到合法的追踪头；</li>
 *     <li>在响应阶段将 {@code traceparent} 写回响应头，便于客户端或边缘
 *         调试工具直接读取 trace id。</li>
 * </ol>
 *
 * <p><b>为什么使用 {@link Propagator} 而不是手动拼接字符串：</b>
 * W3C Trace Context Level 3 对 {@code traceparent} 的格式有严格的版本、
 * trace-id 长度、parent-id 长度和 flags 约束；{@code tracestate} 还涉及
 * 多供应商键值对、隐私约束和长度截断。手动拼接无法可靠处理这些规则。
 * Micrometer 的 {@code Propagator} 是这些规则的官方实现。
 *
 * <p><b>{@code extract()} 返回 {@link Span.Builder} 而不是 {@link Span}：</b>
 * Micrometer Tracing 的 {@code Propagator.extract()} 签名返回
 * {@code Span.Builder}，允许调用方在启动 span 前配置 kind、remote service
 * name 等属性。必须显式调用 {@code builder.start()} 才能得到可用的
 * {@link Span}。根据接口契约，{@code extract()} 本身<strong>不会返回
 * {@code null}</strong>，但 {@code builder.start()} 在极端桥接实现下可能
 * 返回 {@code null}，因此需要做防御性回退。
 *
 * <p><b>执行顺序：</b>
 * {@link GatewayFilterOrder#TRACE_CONTEXT}（100）。Micrometer Tracing 的
 * {@code WebFilter} 在 {@code GlobalFilter} 链之前执行，因此进入本过滤器时
 * trace context 已经可用。
 *
 * <p><b>安全与隐私：</b>
 * W3C Trace Context Level 3 §6.2 要求 {@code tracestate} 不得包含个人可识别
 * 信息。本过滤器只传播来自受信任上游或 Micrometer 生成的 trace context，
 * 不对 {@code tracestate} 的内容做任何修改或追加。
 *
 * @author QI Guang
 * @see <a href="https://www.w3.org/TR/trace-context/">W3C Trace Context Level 3</a>
 * @see <a href="https://docs.micrometer.io/tracing/reference/">Micrometer Tracing</a>
 */
@Component
public class TraceContextGlobalFilter implements GlobalFilter, Ordered {

    private static final Logger log = LoggerFactory.getLogger(TraceContextGlobalFilter.class);

    /** W3C Trace Context 的标准请求头名称。 */
    private static final String TRACEPARENT = "traceparent";
    private static final String TRACESTATE = "tracestate";

    private final Tracer tracer;
    private final Propagator propagator;

    public TraceContextGlobalFilter(Tracer tracer, Propagator propagator) {
        this.tracer = tracer;
        this.propagator = propagator;
    }

    @Override
    public Mono<Void> filter(ServerWebExchange exchange, GatewayFilterChain chain) {
        ServerHttpRequest request = exchange.getRequest();
        HttpHeaders inboundHeaders = request.getHeaders();

        // 1. 从入站请求头提取 Span.Builder。
        //    接口契约保证不返回 null；即使没有有效 traceparent，
        //    也会返回一个表示空/无效上下文的 Builder。
        Span.Builder extractedSpanBuilder = propagator.extract(
                inboundHeaders,
                (carrier, key) -> carrier.getFirst(key)
        );

        // 2. 启动 Builder 得到 Span；防御性处理 start() 可能返回 null 的情况。
        Span extractedSpan = extractedSpanBuilder != null
                ? extractedSpanBuilder.start()
                : null;

        // 3. 回退到当前 active span（由 Micrometer WebFilter 创建）。
        //    在响应式上下文中，currentSpan() 可能为 null，这是第二道防线。
        Span currentSpan = extractedSpan != null ? extractedSpan : tracer.currentSpan();

        if (currentSpan == null) {
            // tracing 基础设施未就绪，或当前上下文无法获取 span。
            // 不阻断请求——追踪是横切能力，不应成为业务流量的单点故障。
            log.warn("No active span available for trace context propagation. "
                    + "Check that micrometer-tracing and reactor context propagation are enabled.");
            return chain.filter(exchange);
        }

        // 4. 将当前 trace context 注入到下游请求头。
        Map<String, String> outboundTraceHeaders = new HashMap<>();
        propagator.inject(currentSpan.context(), outboundTraceHeaders,
                (carrier, key, value) -> carrier.put(key, value));

        // 5. 构建带有 trace 头的下游请求。
        ServerHttpRequest mutatedRequest = request.mutate()
                .headers(headers -> {
                    String tp = outboundTraceHeaders.get(TRACEPARENT);
                    if (tp != null) {
                        headers.set(TRACEPARENT, tp);
                    }
                    String ts = outboundTraceHeaders.get(TRACESTATE);
                    if (ts != null) {
                        headers.set(TRACESTATE, ts);
                    }
                })
                .build();

        // 6. 响应阶段将 traceparent 写回响应头。
        //    使用 doFinally 确保即使下游处理失败，trace id 仍可被客户端读取。
        ServerHttpResponse response = exchange.getResponse();
        return chain.filter(exchange.mutate().request(mutatedRequest).build())
                .doFinally(signal -> {
                    String tp = outboundTraceHeaders.get(TRACEPARENT);
                    if (tp != null && !response.isCommitted()) {
                        response.getHeaders().set(TRACEPARENT, tp);
                    }
                });
    }

    @Override
    public int getOrder() {
        return GatewayFilterOrder.TRACE_CONTEXT;
    }
}
