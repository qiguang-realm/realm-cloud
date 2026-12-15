package cn.realm.cloud.gateway.exception;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;

import java.net.URI;
import java.util.List;
import java.util.Map;

/**
 * RFC 9457 {@code ProblemDetail} 的唯一构造入口。
 *
 * <p>本工厂提供两类方法：
 * <ul>
 *     <li>{@code create(...)}：返回 {@link ProblemDetail} 对象，供需要进一步
 *         操作字段的调用方使用（如 {@code GlobalErrorWebExceptionHandler}）；</li>
 *     <li>{@code build(...)}：返回序列化后的 JSON 字符串，供直接写入
 *         响应体的调用方使用（如 {@code JwtAuthGlobalFilter}）。</li>
 * </ul>
 *
 * <p><b>为什么需要 {@code build}：</b>
 * {@link ProblemDetail} 是 Spring 的领域对象，不是 String。过滤器直接写
 * 响应体时需要字节或字符串。把序列化集中在工厂内，避免每个过滤器各自
 * 注入 {@code ObjectMapper} 并重复处理序列化异常。
 *
 * <p><b>序列化与 {@code ProblemDetailJacksonMixin}：</b>
 * Spring Boot 3.x 的自动配置 {@code ObjectMapper} 注册了
 * {@code ProblemDetailJacksonMixin}，会把 {@code ProblemDetail} 的
 * {@code properties} Map 展开为顶层 JSON 属性。本工厂注入的正是这个
 * 自动配置的 {@code ObjectMapper}，因此 {@code build} 的输出符合 RFC 9457
 * 的扁平结构（扩展字段与标准字段平级，而非嵌套在 {@code properties} 下）。
 *
 * @author QI Guang
 */
@Component
public class ProblemDetailFactory {

    /** RFC 9457 规定的 JSON 媒体类型。 */
    public static final String PROBLEM_JSON_MEDIA_TYPE = "application/problem+json";

    /** 扩展成员键：稳定的机器可读错误码。 */
    public static final String PROPERTY_CODE = "code";

    /** 扩展成员键：追踪标识。 */
    public static final String PROPERTY_TRACE_ID = "traceId";

    /** 扩展成员键：字段级错误列表。 */
    public static final String PROPERTY_ERRORS = "errors";

    private final String baseUri;
    private final ObjectMapper objectMapper;

    public ProblemDetailFactory(
            @Value("${realm.gateway.problem.base-uri:}") String baseUri,
            @Autowired ObjectMapper objectMapper) {
        this.baseUri = StringUtils.trimTrailingCharacter(baseUri, '/');
        this.objectMapper = objectMapper;
    }

    /**
     * 构造一个标准的 RFC 9457 {@link ProblemDetail}（不写入扩展字段）。
     */
    public ProblemDetail create(HttpStatus status,
                                String type,
                                String title,
                                String detail,
                                String instance) {
        if (status == null) {
            throw new IllegalArgumentException("status must not be null");
        }
        if (!StringUtils.hasText(type)) {
            throw new IllegalArgumentException("type must not be blank");
        }
        if (!StringUtils.hasText(title)) {
            throw new IllegalArgumentException("title must not be blank");
        }
        if (detail == null) {
            throw new IllegalArgumentException("detail must not be null");
        }

        ProblemDetail problem = ProblemDetail.forStatus(status);
        problem.setType(resolveType(type));
        problem.setTitle(title);
        problem.setDetail(detail);

        if (StringUtils.hasText(instance)) {
            problem.setInstance(URI.create(instance));
        }

        return problem;
    }

    /**
     * 构造并序列化为 JSON 字符串。
     *
     * <p>返回的字符串可直接用作 {@code application/problem+json} 响应体。
     * 序列化失败（理论上不应发生，除非 ObjectMapper 配置损坏）抛出
     * {@link IllegalStateException}，因为此时继续写响应已无意义。
     */
    public String build(HttpStatus status,
                        String typePath,
                        String title,
                        String detail,
                        String instance) {
        return build(status, typePath, title, detail, instance, null, null);
    }

    /**
     * 构造并序列化为 JSON 字符串，带 {@code code} 与 {@code traceId} 扩展字段。
     */
    public String build(HttpStatus status,
                        String typePath,
                        String title,
                        String detail,
                        String instance,
                        String code,
                        String traceId) {
        ProblemDetail problem = create(status, typePath, title, detail, instance);
        if (StringUtils.hasText(code)) {
            problem.setProperty(PROPERTY_CODE, code);
        }
        if (StringUtils.hasText(traceId)) {
            problem.setProperty(PROPERTY_TRACE_ID, traceId);
        }
        try {
            return objectMapper.writeValueAsString(problem);
        } catch (JsonProcessingException e) {
            throw new IllegalStateException("Failed to serialize ProblemDetail", e);
        }
    }

    /**
     * 构造字段级验证失败的 RFC 9457 响应（返回 {@link ProblemDetail}）。
     */
    public ProblemDetail validationFailed(HttpStatus status,
                                          String instance,
                                          List<FieldError> fieldErrors,
                                          String traceId) {
        if (fieldErrors == null) {
            throw new IllegalArgumentException("fieldErrors must not be null");
        }

        ProblemDetail problem = create(
                status,
                "/problems/validation-failed",
                "Request validation failed",
                "One or more fields did not pass validation",
                instance
        );
        if (StringUtils.hasText(traceId)) {
            problem.setProperty(PROPERTY_TRACE_ID, traceId);
        }
        problem.setProperty(PROPERTY_CODE, "VALIDATION_FAILED");

        List<Map<String, String>> errors = fieldErrors.stream()
                .map(fe -> Map.of(
                        "field", fe.field(),
                        "code", fe.code(),
                        "message", fe.message()
                ))
                .toList();

        problem.setProperty(PROPERTY_ERRORS, errors);
        return problem;
    }

    /**
     * 将相对 {@code type} 路径解析为符合 RFC 9457 的 URI 引用。
     */
    private URI resolveType(String type) {
        String resolved;
        if (type.contains("://")) {
            resolved = type;
        } else if (StringUtils.hasText(baseUri)) {
            resolved = baseUri + (type.startsWith("/") ? type : "/" + type);
        } else {
            resolved = type;
        }
        try {
            return URI.create(resolved);
        } catch (IllegalArgumentException ex) {
            throw new IllegalArgumentException("Invalid type URI: " + resolved, ex);
        }
    }

    /**
     * 字段级错误的不可变载体。
     */
    public record FieldError(String field, String code, String message) {
    }
}
