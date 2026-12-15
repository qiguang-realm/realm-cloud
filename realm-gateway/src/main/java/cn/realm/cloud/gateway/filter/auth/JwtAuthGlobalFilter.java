package cn.realm.cloud.gateway.filter.auth;

import cn.realm.cloud.gateway.exception.ProblemDetailFactory;
import cn.realm.cloud.gateway.filter.order.GatewayFilterOrder;
import cn.realm.cloud.gateway.properties.GatewayAuthProperties;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.cloud.gateway.filter.GatewayFilterChain;
import org.springframework.cloud.gateway.filter.GlobalFilter;
import org.springframework.core.Ordered;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.server.reactive.ServerHttpResponse;
import org.springframework.security.core.context.ReactiveSecurityContextHolder;
import org.springframework.security.core.context.SecurityContext;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.stereotype.Component;
import org.springframework.util.AntPathMatcher;
import org.springframework.util.StringUtils;
import org.springframework.web.server.ServerWebExchange;
import reactor.core.publisher.Mono;

import java.nio.charset.StandardCharsets;
import java.util.Optional;

/**
 * 网关层 JWT 认证过滤器。
 *
 * <p><b>职责边界（与 Spring Security 的分工）：</b>
 * 本过滤器<strong>不执行密码学层面的 JWT 验证</strong>。签名校验、算法固定、
 * 过期检查、{@code iss}/{@code aud} 绑定由 Spring Security OAuth2 Resource Server
 * 的 {@code ReactiveJwtDecoder} 在 {@code SecurityWebFilterChain} 中完成。
 * 本过滤器只负责两件事：
 * <ol>
 *     <li>在 Security 验证通过后，从 {@code ReactiveSecurityContextHolder} 中提取
 *         已验证的 {@link Jwt}，为下游可信头注入准备身份上下文；</li>
 *     <li>对白名单路径放行，对认证失败场景施加 RFC 9457 统一错误契约。</li>
 * </ol>
 *
 * <p><b>为什么用 {@code Optional} 包装 SecurityContext：</b>
 * {@code ReactiveSecurityContextHolder.getContext()} 返回
 * {@code Mono<SecurityContext>}，而 {@code unauthorized(...)} 返回
 * {@code Mono<Void>}。{@code switchIfEmpty(Mono<? extends T>)} 要求参数与
 * 上游类型一致，{@code Void} 不满足。此外，即使把 {@code switchIfEmpty}
 * 放在 {@code flatMap} 之后，{@code Mono<Void>} 从不发出 {@code onNext}，
 * 会被误判为“空”，导致每条成功请求都再次触发 {@code unauthorized}。
 * 用 {@code map(Optional::of).defaultIfEmpty(Optional.empty())} 保证整条链
 * 始终发出一个 {@code Optional}，{@code flatMap} 只执行一次，语义确定。
 *
 * <p><b>执行顺序：</b>
 * {@link GatewayFilterOrder#JWT_AUTH}（200），位于
 * {@link GatewayFilterOrder#STRIP_TRUSTED_HEADERS}（-100）之后、
 * {@link GatewayFilterOrder#INJECT_TRUSTED_HEADERS}（300）之前。
 * Spring Security 的 {@code WebFilter} 在 {@code GlobalFilter} 链之前执行，
 * 因此进入本过滤器时 Security 上下文已经就绪。
 *
 * <p><b>安全依据：</b>
 * <ul>
 *     <li>OWASP JWT Cheat Sheet：验证必须绑定 {@code iss}、{@code aud} 与密钥；</li>
 *     <li>RFC 8725 / BCP 225：验证算法必须来自己方配置；</li>
 *     <li>OWASP ASVS V2 / V3：令牌型会话管理必须实施强验证，错误响应不得泄漏敏感信息；</li>
 *     <li>RFC 9457：认证失败响应使用 {@code application/problem+json}。</li>
 * </ul>
 *
 * @author QI Guang
 */
@Component
public class JwtAuthGlobalFilter implements GlobalFilter, Ordered {

    private static final Logger log = LoggerFactory.getLogger(JwtAuthGlobalFilter.class);

    /** RFC 6750 Bearer Token 认证方案。 */
    private static final String BEARER_PREFIX = "Bearer ";

    /** Ant 风格路径匹配器，用于白名单匹配。 */
    private static final AntPathMatcher PATH_MATCHER = new AntPathMatcher();

    private final GatewayAuthProperties authProperties;
    private final ProblemDetailFactory problemDetailFactory;

    public JwtAuthGlobalFilter(GatewayAuthProperties authProperties,
                               ProblemDetailFactory problemDetailFactory) {
        this.authProperties = authProperties;
        this.problemDetailFactory = problemDetailFactory;
    }

    @Override
    public Mono<Void> filter(ServerWebExchange exchange, GatewayFilterChain chain) {
        String path = exchange.getRequest().getURI().getPath();

        // 1. 白名单放行：路径匹配不涉及身份，但剥离过滤器已在此之前执行，
        //    白名单路径不会获得“绕过剥离”的副作用。
        if (isWhitelisted(path)) {
            return chain.filter(exchange);
        }

        // 2. 从 Authorization 头提取 Bearer Token 的存在性。
        //    注意：此处只做“是否存在”的前置判断，不解析令牌内容。
        //    真正的验证由 Spring Security 的 ReactiveJwtDecoder 完成。
        String authorization = exchange.getRequest().getHeaders()
                .getFirst(HttpHeaders.AUTHORIZATION);

        if (!StringUtils.hasText(authorization)
                || !authorization.startsWith(BEARER_PREFIX)) {
            return unauthorized(exchange, "missing_token",
                    "Bearer token is required");
        }

        // 3. 从响应式安全上下文提取已验证的 Jwt。
        //    用 Optional 包装，规避 switchIfEmpty 的泛型冲突与 Mono<Void> 误判。
        return ReactiveSecurityContextHolder.getContext()
                .map(Optional::of)
                .defaultIfEmpty(Optional.empty())
                .flatMap(maybeContext -> {
                    if (maybeContext.isEmpty()) {
                        return unauthorized(exchange, "invalid_token",
                                "Security context is empty");
                    }

                    SecurityContext securityContext = maybeContext.get();
                    var authentication = securityContext.getAuthentication();

                    if (!(authentication instanceof JwtAuthenticationToken jwtAuth)) {
                        // 白名单未覆盖的匿名请求不应到达此处；
                        // 若到达，说明 Security 配置存在缺口，按未认证处理。
                        return unauthorized(exchange, "invalid_token",
                                "Authentication is not a JWT authentication");
                    }

                    Jwt jwt = jwtAuth.getToken();

                    // 4. 将已验证的 Jwt 放入 exchange attributes，
                    //    供下游 InjectTrustedHeadersFilter 读取。
                    //    不在本过滤器中直接写请求头——注入职责属于 InjectTrustedHeadersFilter，
                    //    保持“先剥离、再认证、后注入”的原子语义。
                    exchange.getAttributes().put(
                            JwtAuthGlobalFilter.class.getName() + ".JWT", jwt);
                    exchange.getAttributes().put(
                            JwtAuthGlobalFilter.class.getName() + ".AUTHENTICATION",
                            jwtAuth);

                    log.debug("JWT authenticated: sub={}, iss={}, aud={}",
                            jwt.getSubject(),
                            jwt.getClaimAsString("iss"),
                            jwt.getAudience());

                    return chain.filter(exchange);
                });
    }

    /**
     * 判断路径是否在白名单中。
     */
    private boolean isWhitelisted(String path) {
        return authProperties.getWhitelist().stream()
                .anyMatch(pattern -> PATH_MATCHER.match(pattern, path));
    }

    /**
     * 返回 RFC 9457 {@code application/problem+json} 格式的 401 响应。
     *
     * <p>通过 {@link ProblemDetailFactory#build} 直接得到序列化后的 JSON，
     * 避免在过滤器中重复注入 {@code ObjectMapper}。
     */
    private Mono<Void> unauthorized(ServerWebExchange exchange,
                                    String errorCode,
                                    String detail) {
        ServerHttpResponse response = exchange.getResponse();

        if (response.isCommitted()) {
            return Mono.error(new IllegalStateException(
                    "Response already committed before JWT authentication failure"));
        }

        response.setStatusCode(HttpStatus.UNAUTHORIZED);
        response.getHeaders().setContentType(MediaType.APPLICATION_PROBLEM_JSON);
        response.getHeaders().set(HttpHeaders.WWW_AUTHENTICATE,
                "Bearer error=\"" + errorCode + "\"");

        byte[] body = problemDetailFactory.build(
                HttpStatus.UNAUTHORIZED,
                "authentication-required",
                "Authentication Failed",
                detail,
                exchange.getRequest().getPath().value()
        ).getBytes(StandardCharsets.UTF_8);

        return response.writeWith(
                Mono.just(response.bufferFactory().wrap(body)));
    }

    @Override
    public int getOrder() {
        return GatewayFilterOrder.JWT_AUTH;
    }
}
