package cn.realm.cloud.gateway;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

/**
 * Realm 网关启动类。
 *
 * <p><b>职责边界：</b>
 * 本类是应用的组合根（composition root），<strong>只</strong>承载
 * {@link SpringBootApplication} 这一个注解。该注解已经组合了
 * {@code @Configuration}、{@code @EnableAutoConfiguration} 和
 * {@code @ComponentScan}，任何额外的 {@code @Enable*} 注解
 * （{@code @EnableScheduling}、{@code @EnableAsync}、
 * {@code @EnableConfigurationProperties} 等）都不应出现在本类上。
 * 特性配置必须放在独立的 {@code @Configuration} 类中。
 * 依据：Spring Boot Core Guidelines Example 1——
 * “The main class is the composition root, not a feature-configuration class.
 * Keep it minimal and stable.”
 *
 * <p><b>为什么显式声明 {@code scanBasePackages}：</b>
 * 默认扫描范围是主类所在包及其子包。网关的过滤器、配置、属性类全部位于
 * {@code cn.realm.cloud.gateway} 之下，默认行为已经正确。
 * 但网关与 {@code realm-server} 共享父 POM 的依赖树，未来若某个
 * {@code realm-*} 依赖被意外引入，其包下的 {@code @Component} 可能被
 * 默认扫描误加载，违反“网关只承载网关职责”的边界。显式限定扫描范围
 * 是 {@code @SpringBootApplication} 上<strong>允许</strong>的属性和
 * 正当理由之一——{@code scanBasePackages} 和 {@code exclude} 是仅有的
 * 两个被许可的属性，且仅在默认扫描不足或有明确排除需求时使用。
 *
 * <p><b>部署形态：</b>
 * 本类由 {@code spring-boot-maven-plugin} 的 {@code repackage} 目标
 * 打包为可执行 fat jar，独立部署。不与 {@code realm-server} 的
 * Servlet 栈共享进程，不引入任何 Servlet 栈依赖。
 *
 * @author QI Guang
 */
@SpringBootApplication(scanBasePackages = "cn.realm.cloud.gateway")
public class GatewayApplication {

    public static void main(String[] args) {
        SpringApplication.run(GatewayApplication.class, args);
    }
}
