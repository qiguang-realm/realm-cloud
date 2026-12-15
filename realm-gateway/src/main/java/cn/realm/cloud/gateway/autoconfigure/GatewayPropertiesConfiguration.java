package cn.realm.cloud.gateway.autoconfigure;

import cn.realm.cloud.gateway.properties.GatewayAuthProperties;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Configuration;

/**
 * 注册网关的 {@code @ConfigurationProperties} 类为 Bean。
 *
 * <p>{@code @ConfigurationProperties} 本身只声明“绑定目标”，不会自动注册为 Bean。
 * 必须通过 {@code @EnableConfigurationProperties} 显式注册，否则注入时找不到。
 *
 * <p>不使用在属性类上加 {@code @Component} 的方式，原因：
 * <ul>
 *     <li>{@code @ConfigurationProperties} 与 {@code @Component} 混用会绕过
 *         Spring Boot 的属性绑定生命周期，某些校验（如 {@code @Validated} 级联）
 *         可能不按预期触发；</li>
 *     <li>组件扫描会把它加载到测试上下文，而属性绑定在测试中未必生效。</li>
 * </ul>
 *
 * @author QI Guang
 */
@Configuration(proxyBeanMethods = false)
@EnableConfigurationProperties(GatewayAuthProperties.class)
public class GatewayPropertiesConfiguration {
}
