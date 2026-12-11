package group.zn.zero.rpc.kafka;

import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.security.RpcRequestAssertion;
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

/**
 * 通用服务组合根的外部Kafka部署材料；与业务名称、玩法和QueryService无关。
 * 仅载入显式文件，不连接broker；身份签名器只交由可信组合根使用，不能交给请求JSON。
 * 当前安全契约为SASL_SSL/PLAIN/PEM和短期部署委托，保持主机名校验，无明文回退。
 * @author zn
 */
public final class KafkaRpcDeployment {
    private static final Set<String> KEYS = Set.of("bootstrap", "username", "password", "trustCertificate", "hmacKeyFile", "expiresAt");
    private final Map<String, String> values;
    private final SecurityMetadataAssertion assertion;
    private final Instant expiresAt;
    private final String trustedCertificates;

    private KafkaRpcDeployment(final Map<String, String> values, final byte[] key, final Instant expiresAt, final String trustedCertificates) {
        this.values = Map.copyOf(values); this.assertion = SecurityMetadataAssertion.digest(key); this.expiresAt = expiresAt;
        this.trustedCertificates = trustedCertificates;
    }

    /**
     * 载入受保护的绝对路径文件，重复/未知键、过期材料和非法证书在取得资源前拒绝。
     * @param path properties绝对路径；六个字段见类契约和生成工程说明。
     * @return 不可变材料快照，线程安全；无后台线程，不输出秘密。
     * @throws IllegalArgumentException 配置不可读/非法/过期；异常不带原文或秘密路径。
     */
    public static KafkaRpcDeployment load(final Path path) {
        try {
            if (path == null || !path.isAbsolute()) throw invalid();
            var properties = new UniqueProperties();
            properties.load(new StringReader(StandardCharsets.UTF_8.newDecoder().decode(
                    java.nio.ByteBuffer.wrap(read(path, 16384))).toString()));
            if (!properties.stringPropertyNames().equals(KEYS)) throw invalid();
            var values = new HashMap<String, String>();
            for (String key : KEYS) values.put(key, properties.getProperty(key));
            if (!values.get("username").matches("[A-Za-z0-9_-]{1,64}")
                    || !values.get("password").matches("[A-Za-z0-9_-]{32,128}")) throw invalid();
            validateBootstrap(values.get("bootstrap"));
            Instant expires = Instant.parse(values.get("expiresAt"));
            Instant now = Instant.now();
            if (!expires.isAfter(now) || expires.isAfter(now.plus(Duration.ofHours(24)))) throw invalid();
            Path keyPath = Path.of(values.get("hmacKeyFile"));
            Path certificate = Path.of(values.get("trustCertificate"));
            if (!keyPath.isAbsolute() || !certificate.isAbsolute()) throw invalid();
            byte[] certificateBytes = read(certificate, 65536);
            var certificates = java.security.cert.CertificateFactory.getInstance("X.509")
                    .generateCertificates(new java.io.ByteArrayInputStream(certificateBytes));
            if (certificates.isEmpty()) throw invalid();
            var trusted = new StringBuilder();
            for (var cert : certificates) {
                ((java.security.cert.X509Certificate) cert).checkValidity();
                trusted.append("-----BEGIN CERTIFICATE-----\n").append(java.util.Base64.getMimeEncoder(64, new byte[]{10})
                        .encodeToString(cert.getEncoded())).append("\n-----END CERTIFICATE-----\n");
            }
            byte[] key = read(keyPath, 32);
            try {
                if (key.length != 32) throw invalid();
                return new KafkaRpcDeployment(values, key, expires, trusted.toString());
            } finally { java.util.Arrays.fill(key, (byte) 0); }
        } catch (IOException | RuntimeException | java.security.cert.CertificateException failure) { throw invalid(); }
    }

    /** 显式broker列表，不限回环；TLS证书主机名仍须匹配，不接受URI、空条目或任意属性注入。 */
    private static void validateBootstrap(final String bootstrap) {
        if (bootstrap.length() > 2048) throw invalid();
        String[] entries = bootstrap.split(",", -1);
        if (entries.length > 16) throw invalid();
        for (String entry : entries) {
            if (!entry.matches("[A-Za-z0-9][A-Za-z0-9.-]{0,252}:[0-9]{1,5}")) throw invalid();
            int port = Integer.parseInt(entry.substring(entry.lastIndexOf(':') + 1));
            if (port < 1 || port > 65535) throw invalid();
        }
    }

    /**
     * 仅供可信组合根在验证本地身份、源服务和链路后签署请求；不提供自动重试。
     * @param request 完整未签请求；期限须来自原请求剩余预算且最多300秒。
     * @param subject 已经入口认证的主体；不能来自业务载荷。
     * @param permission 固定生成链路权限；不能来自业务载荷。
     * @return 与路由/载荷/期限绑定的新请求。
     */
    public RpcRequest sign(final RpcRequest request, final String subject, final String permission) {
        Instant now = Instant.now();
        if (!expiresAt.isAfter(now) || request.timeoutAt().isAfter(expiresAt)
                || request.timeoutAt().isAfter(now.plusSeconds(300))) throw invalid();
        return RpcRequestAssertion.sign(request, new SecurityContext(subject, now, request.timeoutAt(),
                "kafka", "service-delegation", "service-delegation", request.traceId(), request.correlationId(),
                Set.of(permission), Map.of()), assertion);
    }

    /** @return 短期部署验证器；请求绑定和具体权限仍由RpcRequestGate核对。 */
    public SecurityMetadataVerifier verifier() {
        var verifier = SecurityMetadataAssertion.verifier(assertion);
        return (snapshot, now) -> {
            if (!expiresAt.isAfter(now) || snapshot == null || snapshot.expiresAt().isAfter(expiresAt)
                    || snapshot.expiresAt().isAfter(snapshot.issuedAt().plusSeconds(300))) {
                return java.util.concurrent.CompletableFuture.completedFuture(null);
            }
            return verifier.verify(snapshot, now);
        };
    }

    /**
     * 将同一连接预算用于Admin/producer/consumer；返回私有可变map，含秘密，禁止记录或交付。
     * @param options 已验证的共享连接预算。
     * @return 仅用于客户端工厂的私有属性；调用方负责资源生命周期。
     */
    public Map<String, Object> clientProperties(final KafkaRpcConnectionOptions options) {
        java.util.Objects.requireNonNull(options, "options");
        if (!expiresAt.isAfter(Instant.now())) throw invalid();
        var result = new HashMap<String, Object>();
        result.put("bootstrap.servers", values.get("bootstrap")); result.put("security.protocol", "SASL_SSL");
        result.put("sasl.mechanism", "PLAIN"); result.put("ssl.truststore.type", "PEM");
        result.put("sasl.jaas.config", "org.apache.kafka.common.security.plain.PlainLoginModule required username=\""
                + values.get("username") + "\" password=\"" + values.get("password") + "\";");
        // 使用已验公钥证书快照；客户端不重新读取可能已被替换的路径。
        result.put("ssl.truststore.certificates", trustedCertificates);
        result.put("ssl.endpoint.identification.algorithm", "https");
        result.put("request.timeout.ms", options.brokerRequestTimeoutMillis());
        result.put("default.api.timeout.ms", options.startupTimeoutMillis());
        result.put("socket.connection.setup.timeout.ms", options.connectTimeoutMillis());
        result.put("socket.connection.setup.timeout.max.ms", options.connectTimeoutMillis());
        return result;
    }

    /**
     * 创建显式路由配置；没有默认业务topic，未调用adapter前不取得资源。
     * @param namespace 已生成部署命名空间。
     * @param instance 当前进程独占标识，32位小写十六进制。
     * @param options 已验证连接预算。
     * @param pendingCapacity 调用方等待预算，1..65536。
     * @param closeMillis 资源关闭预算，1..300000毫秒。
     * @param envelopeBytes 编码消息上限，16384..1048576字节，须包含元数据。
     * @return 不可变安全诊断快照；生产者协议幂等不等于业务去重。
     */
    public KafkaRpcSettings settings(final String namespace, final String instance, final KafkaRpcConnectionOptions options,
            final int pendingCapacity, final int closeMillis, final int envelopeBytes) {
        if (!namespace.matches("[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}") || !instance.matches("[a-f0-9]{32}")
                || pendingCapacity < 1 || pendingCapacity > 65536 || closeMillis < 1 || closeMillis > 300000
                || envelopeBytes < 16384 || envelopeBytes > 1048576 || options.bufferBytes() < envelopeBytes) throw invalid();
        var producer = clientProperties(options);
        producer.put("max.block.ms", options.publishWaitMillis()); producer.put("delivery.timeout.ms", options.deliveryTimeoutMillis());
        producer.put("linger.ms", 0); producer.put("max.request.size", envelopeBytes); producer.put("buffer.memory", options.bufferBytes());
        producer.put("enable.idempotence", true); producer.put("acks", "all"); producer.put("max.in.flight.requests.per.connection", 5);
        var consumer = clientProperties(options);
        consumer.put("auto.offset.reset", "earliest"); consumer.put("allow.auto.create.topics", false);
        consumer.put("max.poll.records", options.maxPollRecords()); consumer.put("fetch.max.bytes", envelopeBytes);
        consumer.put("max.partition.fetch.bytes", envelopeBytes);
        return new KafkaRpcSettings(values.get("bootstrap"), "service-" + instance, namespace + ".group." + instance,
                namespace, namespace + ".reply." + instance, pendingCapacity, Duration.ofMillis(options.pollMillis()),
                Duration.ofMillis(closeMillis), producer, consumer);
    }

    private static byte[] read(final Path path, final int limit) throws IOException {
        try (var input = Files.newInputStream(path)) {
            byte[] bytes = input.readNBytes(limit + 1); if (bytes.length > limit) throw invalid(); return bytes;
        }
    }
    private static IllegalArgumentException invalid() { return new IllegalArgumentException("invalid or expired external Kafka deployment"); }
    /** @return 不含属性/身份/路径的安全诊断。 */
    @Override public String toString() { return "KafkaRpcDeployment[external-materials-configured]"; }

    /** 拒绝重复键，禁止隐式覆盖凭据。 */
    private static final class UniqueProperties extends Properties {
        private static final long serialVersionUID = 1L;
        @Override public synchronized Object put(final Object key, final Object value) {
            if (containsKey(key)) throw invalid(); return super.put(key, value);
        }
    }
}
