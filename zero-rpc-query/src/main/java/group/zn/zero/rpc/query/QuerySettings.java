package group.zn.zero.rpc.query;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.kafka.KafkaRpcSettings;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityMetadataAssertion;
import group.zn.zero.security.SecurityMetadataVerifier;
import java.io.IOException;
import java.io.StringReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.Map;
import java.util.Properties;
import java.util.Set;

/** 外部材料启动快照；只支持已审查 SASL_SSL 参数，不接受任意 Kafka 属性覆盖。 @author zn */
public final class QuerySettings {
    /** 外部配置允许的精确字段。 */
    private static final Set<String> KEYS = Set.of("bootstrap", "namespace", "role", "username", "password",
            "trustCertificate", "hmacKeyFile", "expiresAt", "subject", "allowedSubject", "permission");
    /** 不可变配置，只保存在受控组合层。 */
    private final Map<String, String> values;
    /** HMAC 提供者不输出密钥；密钥只为本地原型测试域使用。 */
    private final SecurityMetadataAssertion assertion;
    /** 部署身份绝对期限，不能通过重复启动刷新。 */
    private final Instant expiresAt;
    /** 由非秘密生成配置解析的启动参数，与身份材料分离。 */
    private final QueryRuntimeOptions options;

    private QuerySettings(final Map<String, String> values, final byte[] key, final Instant expiresAt,
            final QueryRuntimeOptions options) {
        this.values = Map.copyOf(values);
        this.assertion = SecurityMetadataAssertion.digest(key);
        this.expiresAt = expiresAt;
        this.options = options;
    }

    /**
     * 从外部绝对路径读取受限配置和密钥；启动 IO，不得在 Actor/Netty 回调调用。
     * @param path 外部 properties 路径，不可为空。
     * @param role caller 或 provider，必须与文件相同。
     * @return 不可变安全快照；线程安全，不改变文件。
     * @throws ZeroException 缺失/未知配置、过期或 IO 失败；不保留敏感异常正文。
     */
    public static QuerySettings load(final Path path, final String role) {
        return load(path, role, QueryRuntimeOptions.defaults());
    }

    /**
     * 显式组合身份材料与已验证非秘密运行参数；不会将两者合并输出。
     * @param path 原外部身份配置绝对路径。
     * @param role caller或provider。
     * @param options 不可为空的启动快照，在文件和provider IO前验证。
     * @return 线程安全不可变快照。
     */
    public static QuerySettings load(final Path path, final String role, final QueryRuntimeOptions options) {
        if (options == null) throw invalid();
        try {
            if (path == null || !path.isAbsolute() || !Set.of("caller", "provider").contains(role)) throw invalid();
            Properties properties = new UniqueProperties();
            byte[] content = readBounded(path, 16384);
            String decoded = StandardCharsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(content)).toString();
            properties.load(new StringReader(decoded));
            if (!properties.stringPropertyNames().equals(KEYS)) throw invalid();
            Map<String, String> values = new HashMap<>();
            for (String key : KEYS) values.put(key, properties.getProperty(key));
            validate(values, role);
            Instant expiresAt = Instant.parse(values.get("expiresAt"));
            Instant now = Instant.now();
            if (!expiresAt.isAfter(now) || expiresAt.isAfter(now.plus(Duration.ofHours(24)))) throw invalid();
            Path keyPath = Path.of(values.get("hmacKeyFile"));
            Path certificate = Path.of(values.get("trustCertificate"));
            if (!keyPath.isAbsolute() || !certificate.isAbsolute() || !Files.isRegularFile(certificate)) throw invalid();
            byte[] key = readBounded(keyPath, 32);
            if (key.length != 32) throw invalid();
            try { return new QuerySettings(values, key, expiresAt, options); }
            finally { java.util.Arrays.fill(key, (byte) 0); }
        } catch (IOException | RuntimeException failure) {
            throw invalid();
        }
    }

    private static void validate(final Map<String, String> values, final String role) {
        if (!values.get("role").equals(role)
                || !values.get("bootstrap").matches("(localhost|127\\.0\\.0\\.1):[0-9]{1,5}")
                || !values.get("namespace").matches("zero\\.rpc\\.query\\.[a-z0-9-]{1,32}")
                || !values.get("password").matches("[A-Za-z0-9_-]{32,128}")) throw invalid();
        int port = Integer.parseInt(values.get("bootstrap").split(":")[1]);
        if (port < 1 || port > 65535) throw invalid();
        for (String name : Set.of("username", "subject", "allowedSubject")) {
            if (!values.get(name).matches("[a-zA-Z0-9_-]{1,64}")) throw invalid();
        }
        if (!values.get("permission").equals(QueryGuard.PERMISSION)) throw invalid();
    }

    /** 读取时限制字节数，避免文件增长绕过预检。 */
    private static byte[] readBounded(final Path file, final int maximum) throws IOException {
        try (var input = Files.newInputStream(file)) {
            byte[] bytes = input.readNBytes(maximum + 1);
            if (bytes.length > maximum) throw invalid();
            return bytes;
        }
    }

    /** @return 受控 topic 前缀；不可变、线程安全，无变更。 */
    public String namespace() { return values.get("namespace"); }
    /** @return 当前进程角色；不可变、线程安全，无变更。 */
    public String role() { return values.get("role"); }
    /** @return 已验证的非秘密参数；只读、无IO，不泄漏身份材料。 */
    public QueryRuntimeOptions options() { return options; }
    /** @return 本次允许 caller 主体；不可变、线程安全，无变更。 */
    String allowedSubject() { return values.get("allowedSubject"); }
    /** @return 应用签名器；线程安全，禁止将其暴露到业务配置报告。 */
    SecurityMetadataAssertion assertion() { return assertion; }

    /** 构造当前调用的短期身份，最多 60 秒，受外部绝对期限约束；无状态变更。 */
    SecurityContext context(final String trace) {
        Instant now = Instant.now();
        if (!expiresAt.isAfter(now)) throw invalid();
        Instant expiry = expiresAt.isBefore(now.plusSeconds(60)) ? expiresAt : now.plusSeconds(60);
        return new SecurityContext(values.get("subject"), now, expiry, "kafka", "local-broker", "local-broker",
                trace, trace, Set.of(QueryGuard.PERMISSION), Map.of());
    }

    /** 验证部署期限与最多 60 秒签名寿命；真正方法权限由 QueryGuard 验证。 */
    SecurityMetadataVerifier verifier() {
        SecurityMetadataVerifier verifier = SecurityMetadataAssertion.verifier(assertion);
        return (snapshot, now) -> {
            if (!expiresAt.isAfter(now) || snapshot == null || snapshot.expiresAt().isAfter(expiresAt)
                    || snapshot.expiresAt().isAfter(snapshot.issuedAt().plusSeconds(60))) {
                return java.util.concurrent.CompletableFuture.completedFuture(null);
            }
            return verifier.verify(snapshot, now);
        };
    }

    /** 构造受控客户端属性；返回可变私有 map，只允许组合根使用。 */
    Map<String, Object> clientProperties() {
        Map<String, Object> result = new HashMap<>();
        result.put("bootstrap.servers", values.get("bootstrap"));
        result.put("security.protocol", "SASL_SSL");
        result.put("sasl.mechanism", "PLAIN");
        result.put("sasl.jaas.config", "org.apache.kafka.common.security.plain.PlainLoginModule required username=\""
                + values.get("username") + "\" password=\"" + values.get("password") + "\";");
        result.put("ssl.truststore.type", "PEM");
        result.put("ssl.truststore.location", values.get("trustCertificate"));
        result.put("ssl.endpoint.identification.algorithm", "https");
        result.put("request.timeout.ms", Integer.toString(options.connection().brokerRequestTimeoutMillis()));
        result.put("default.api.timeout.ms", Integer.toString(options.connection().startupTimeoutMillis()));
        result.put("socket.connection.setup.timeout.ms", Integer.toString(options.connection().connectTimeoutMillis()));
        result.put("socket.connection.setup.timeout.max.ms", Integer.toString(options.connection().connectTimeoutMillis()));
        return result;
    }

    /** 创建所选预算快照；无 IO，实例 reply/group 独占；线程安全。 */
    KafkaRpcSettings kafka(final String instance) {
        Map<String, Object> producer = clientProperties();
        producer.put("max.block.ms", Integer.toString(options.connection().publishWaitMillis()));
        producer.put("delivery.timeout.ms", Integer.toString(options.connection().deliveryTimeoutMillis()));
        producer.put("linger.ms", "0");
        producer.put("max.request.size", "16384");
        producer.put("buffer.memory", Integer.toString(options.connection().bufferBytes()));
        // 固定原Kafka4.2默认协议幂等边界；内部重发受delivery期限约束，不等于业务自动重试。
        producer.put("enable.idempotence", "true");
        producer.put("acks", "all");
        producer.put("max.in.flight.requests.per.connection", "5");
        Map<String, Object> consumer = clientProperties();
        consumer.put("auto.offset.reset", "earliest");
        consumer.put("allow.auto.create.topics", "false");
        consumer.put("max.poll.records", Integer.toString(options.connection().maxPollRecords()));
        consumer.put("fetch.max.bytes", "262144");
        consumer.put("max.partition.fetch.bytes", "16384");
        return new KafkaRpcSettings(values.get("bootstrap"), "query-" + role() + "-" + instance,
                namespace() + ".group." + role() + (role().equals("caller") ? "." + instance : ""),
                namespace(), namespace() + ".reply." + role() + "." + instance,
                options.maxInflight(), Duration.ofMillis(options.connection().pollMillis()),
                Duration.ofMillis(options.closeMillis()), producer, consumer);
    }

    /** @return 安全诊断，禁止输出材料原值；线程安全。 */
    @Override public String toString() { return "QuerySettings[external-materials-configured]"; }

    /** @return 无敏感原文的配置错误。 */
    static ZeroException invalid() {
        return ZeroException.of(RpcErrorCode.INVALID_REQUEST, "invalid or expired external query configuration", null);
    }

    /** 不允许重复 properties 键隐式覆盖。 */
    private static final class UniqueProperties extends Properties {
        /** Java 序列化版本；配置从不序列化到文件。 */
        private static final long serialVersionUID = 1L;
        /** 校验重复再插入，线程安全，不暴露键值。 */
        @Override public synchronized Object put(final Object key, final Object value) {
            if (containsKey(key)) throw invalid();
            return super.put(key, value);
        }
    }
}
