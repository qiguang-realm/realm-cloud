package cn.realm.cloud.gateway.filter.ratelimit;

import org.springframework.cloud.gateway.filter.ratelimit.KeyResolver;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Primary;
import org.springframework.util.StringUtils;
import reactor.core.publisher.Mono;

import java.net.InetSocketAddress;
import java.util.Optional;

/**
 * 限流键解析器配置。
 *
 * <p>RequestRateLimiter 不提供生产可用的默认 KeyResolver：
 * {@code PrincipalNameKeyResolver} 在未认证请求上返回空 Mono，
 * 会导致限流静默跳过。本类为身份域、支付域、外部开放平台提供
 * 三个显式 KeyResolver，均保证在无法解析时回退到稳定的兜底键，
 * 使限流在匿名流量下仍然生效。
 *
 * <p><b>与 YAML 的对应关系：</b>
 * <ul>
 *     <li>{@code "#{@remoteAddrKeyResolver}"} → {@link #remoteAddrKeyResolver()}</li>
 *     <li>{@code "#{@userKeyResolver}"}       → {@link #userKeyResolver()}</li>
 *     <li>{@code "#{@apiKeyKeyResolver}"}     → {@link #apiKeyKeyResolver()}</li>
 * </ul>
 *
 * <p><b>前提依赖：</b>
 * 本类本身不引入 Redis；RequestRateLimiter 的 RedisRateLimiter 依赖
 * {@code spring-boot-starter-data-redis-reactive}。缺少该依赖时，
 * {@code RequestRateLimiter} 过滤器工厂不会注册，路由启动即失败。
 * 必须使用 reactive starter，不得使用阻塞式
 * {@code spring-boot-starter-data-redis}。
 *
 * @author QI Guang
 */
@Configuration(proxyBeanMethods = false)
public class RateLimitConfiguration {

    /** 远程地址不可解析时的兜底键，避免空 Mono 导致限流被跳过。 */
    private static final String UNKNOWN_REMOTE = "unknown-remote";

    /** 未认证用户与缺失 API Key 的兜底键。 */
    private static final String ANONYMOUS = "anonymous";

    /** 外部开放平台 API Key 请求头名称，与网关契约保持一致。 */
    private static final String API_KEY_HEADER = "X-Api-Key";

    /**
     * 按客户端 IP 限流。
     *
     * <p>用于身份域登录接口（防凭证填充）与支付域匿名入口。
     * 优先使用 {@code remoteAddress}；在 {@code trusted-proxies}
     * 配置正确的前提下，Spring Cloud Gateway 已根据可信代理
     * 解析出真实客户端地址，此处无需自行解析 X-Forwarded-For
     * （自行解析会引入头伪造风险）。
     *
     * @return 以客户端 IP 为键的 KeyResolver
     */
    @Bean
    @Primary   // 新增：作为 RequestRateLimiterGatewayFilterFactory 的默认 KeyResolver
    public KeyResolver remoteAddrKeyResolver() {
        return exchange -> Mono.justOrEmpty(exchange.getRequest().getRemoteAddress())
                .map(InetSocketAddress::getAddress)
                .map(java.net.InetAddress::getHostAddress)
                .defaultIfEmpty(UNKNOWN_REMOTE);
    }

    /**
     * 按认证主体限流。
     *
     * <p>用于支付域已认证的用户维度限流。{@code exchange.getPrincipal()}
     * 在 JWT 校验通过后返回主体名称；匿名请求回退到 {@code anonymous}，
     * 使未认证流量共享同一个令牌桶，而不是绕过限流。
     *
     * <p>注意：匿名流量共享同一个桶意味着攻击者可以通过未认证请求
     * 耗尽 anonymous 桶，但不影响已认证用户的独立桶。这正是网关
     * 在「限流不能因匿名而失效」与「已认证用户不应被匿名流量牵连」
     * 之间的预期权衡。
     *
     * @return 以 principal 名称为键的 KeyResolver
     */
    @Bean
    public KeyResolver userKeyResolver() {
        return exchange -> exchange.getPrincipal()
                .map(java.security.Principal::getName)
                .filter(StringUtils::hasText)
                .defaultIfEmpty(ANONYMOUS);
    }

    /**
     * 按外部开放平台 API Key 限流。
     *
     * <p>从 {@code X-Api-Key} 请求头提取键。缺失或空白时回退到
     * {@code anonymous}，确保未携带 API Key 的流量仍受匿名桶约束，
     * 而不是无限流。
     *
     * <p>该 KeyResolver 仅负责键提取，不负责 API Key 的有效性校验。
     * API Key 的签发、吊销与作用域校验属于身份域
     * （{@code realm-workforce-identity}）的职责，由网关的
     * JWT / API Key 认证过滤器在限流之前完成。
     *
     * @return 以 API Key 为键的 KeyResolver
     */
    @Bean
    public KeyResolver apiKeyKeyResolver() {
        return exchange -> Mono.justOrEmpty(
                        exchange.getRequest().getHeaders().getFirst(API_KEY_HEADER))
                .filter(StringUtils::hasText)
                .defaultIfEmpty(ANONYMOUS);
    }
}
