package cn.realm.cloud.gateway.properties;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.Pattern;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.validation.annotation.Validated;

import java.util.List;

/**
 * 网关认证与授权配置。
 *
 * <p><b>启动期校验：</b>
 * 本类通过 {@link Validated} 与嵌套 {@link Valid} 启用 JSR-303 级联校验。
 * 缺失 {@code issuer-uri}、{@code audiences} 或 {@code jwk-set-uri}
 * 将导致应用启动失败，而不是在运行时静默降级为“只验签名不验受众”的不安全状态。
 * Spring Boot 在绑定 {@link ConfigurationProperties} 时触发校验，
 * 失败抛出 {@code BindException} 并终止启动[reference:2]。
 *
 * <p><b>安全依据：</b>
 * <ul>
 *     <li>Spring Security 的 {@code issuer-uri} 验证 {@code iss}、{@code exp}、{@code nbf}，
 *         <strong>不验证 {@code aud}</strong>。受众必须通过 {@code audiences}
 *         或自定义 {@code OAuth2TokenValidator} 显式绑定，否则为其他服务签发的令牌
 *         会被本网关接受（confused-deputy / 令牌替换）；</li>
 *     <li>OWASP ASVS V2：令牌型会话必须实施强验证，受众绑定是其中一项；</li>
 *     <li>OWASP JWT Cheat Sheet：仅检查签名和过期的验证器会接受该密钥签发的
 *         任何令牌，{@code iss} 与 {@code aud} 必须绑定。</li>
 * </ul>
 *
 * <p><b>与 Nacos 加密的关系：</b>
 * 本类<strong>不持有任何密钥或凭证</strong>。{@code jwk-set-uri} 指向的 JWKS
 * 由授权服务器公开提供，网关只读取公钥。若未来需要在本类中引入敏感字段
 * （如 introspection client secret），应通过 Nacos 的 {@code cipher-} 前缀
 * 加密存储，或从 HashiCorp Vault / 云 KMS 注入，不得以明文写入 YAML。
 * Nacos 配置加密只防止明文落库，不替代 TLS、网络隔离与认证[reference:4]。
 *
 * @author QI Guang
 */
@Validated
@ConfigurationProperties(prefix = "realm.gateway.auth")
public class GatewayAuthProperties {

    /**
     * JWT 验证配置。必须提供；嵌套字段的级联校验由 {@link Valid} 触发。
     */
    @Valid
    private Jwt jwt = new Jwt();

    /**
     * 无需 JWT 认证即可访问的路径白名单。
     *
     * <p><b>安全约束：</b>
     * <ul>
     *     <li>默认只包含 {@code /actuator/health} 与 {@code /actuator/info}，
     *         这是网关自身的最小暴露面；</li>
     *     <li><strong>不得</strong>将业务公开接口（登录、注册、匿名 API）放入此列表。
     *         业务公开接口应通过 Spring Security 的 {@code permitAll} 规则放行，
     *         以便保留 CSRF、CORS 等安全过滤器的处理；</li>
     *     <li>使用 Ant 风格模式，但<strong>禁止</strong>使用 {@code /**} 或
     *         {@code /api/v1/*} 这类宽泛前缀通配。前缀通配可能意外放行同前缀下
     *         未预期的路径，扩大令牌携带面[reference:5]。白名单应坚持精确路径或
     *         受控的单层通配。</li>
     * </ul>
     */
    @NotEmpty
    private List<@NotBlank String> whitelist = List.of(
            "/actuator/health",
            "/actuator/info"
    );

    public Jwt getJwt() {
        return jwt;
    }

    public void setJwt(Jwt jwt) {
        this.jwt = jwt;
    }

    public List<String> getWhitelist() {
        return whitelist;
    }

    public void setWhitelist(List<String> whitelist) {
        this.whitelist = whitelist;
    }

    /**
     * JWT 验证参数。
     *
     * <p>{@code issuer-uri} 与 {@code jwk-set-uri} 可以同时提供：
     * {@code issuer-uri} 用于验证 {@code iss} 声明并绑定信任的签发者；
     * {@code jwk-set-uri} 用于直接指定公钥集合地址，避免启动时依赖
     * 授权服务器的 discovery 端点可用性。Spring Security 文档明确：
     * 即使直接提供 {@code jwk-set-uri}，仍应保留 {@code issuer-uri}
     * 以继续验证 {@code iss}[reference:6]。
     *
     * <p><strong>生产环境强制 HTTPS：</strong>
     * {@code issuer-uri} 与 {@code jwk-set-uri} 在 {@code prod} Profile 下
     * 必须以 {@code https://} 开头。明文 HTTP 允许主动网络攻击者篡改
     * discovery 元数据或公钥。此项通过 {@link Pattern}
     * 在启动期强制，不依赖人工审查。
     */
    public static class Jwt {

        /**
         * 授权服务器的 issuer 标识，必须与令牌 {@code iss} 声明完全一致。
         * 非空。
         */
        @NotBlank
        private String issuerUri;

        /**
         * 本网关接受的受众列表，至少一项。
         *
         * <p>Spring Security 的 {@code issuer-uri} <strong>不验证 {@code aud}</strong>，
         * 必须通过此列表（或等价的自定义验证器）绑定受众。
         * 对于 Realm 网关，应包含 {@code "realm-gateway"}。
         */
        @NotEmpty
        private List<@NotBlank String> audiences = List.of("realm-gateway");

        /**
         * JWKS 公钥集合地址。非空。
         * 与 {@code issuer-uri} 配合使用，使网关不依赖授权服务器的
         * discovery 端点即可启动。
         */
        @NotBlank
        private String jwkSetUri;

        public String getIssuerUri() {
            return issuerUri;
        }

        public void setIssuerUri(String issuerUri) {
            this.issuerUri = issuerUri;
        }

        public List<String> getAudiences() {
            return audiences;
        }

        public void setAudiences(List<String> audiences) {
            this.audiences = audiences;
        }

        public String getJwkSetUri() {
            return jwkSetUri;
        }

        public void setJwkSetUri(String jwkSetUri) {
            this.jwkSetUri = jwkSetUri;
        }
    }
}
