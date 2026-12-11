package group.zn.zero.ownership.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipResource;
import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Properties;
import java.util.Set;

/** 两种有主资源原型共享的严格外部配置；不会在 toString 中暴露材料。 @author zn */
public final class OwnerPrototypeSettings {
    /** 两种组合共用的精确字段，未知键拒绝。 */
    private static final Set<String> KEYS = Set.of("bootstrap", "namespace", "role", "processId", "processes",
            "databaseUrl", "databaseUser", "databasePasswordFile", "tablePrefix", "kafkaPropertiesFile",
            "hmacKeyFile", "subject", "allowedSubject", "expiresAt", "resourceType", "resourceId", "generation",
            "leaseMillis", "requestMillis", "discovery", "claim");
    /** 不可变外部快照；只包含路径，不加载 secret 到报告。 */
    private final Map<String, String> values;
    /** 硬部署期限，重启不刷新。 */
    private final Instant expiresAt;
    /** 精确资源身份。 */
    private final OwnershipResource resource;

    private OwnerPrototypeSettings(final Map<String, String> values) {
        this.values = Map.copyOf(values);
        expiresAt = Instant.parse(value("expiresAt"));
        resource = new OwnershipResource(value("resourceType"), value("resourceId"), Long.parseLong(value("generation")));
    }

    /**
     * 启动阶段读取配置，拒绝重复/未知键、非法预算和不符生成模式的发现配置。
     * @param path 外部绝对路径；不可空。
     * @param mode 生成工程固定的 static 或 nacos；不可由配置偷偷切换。
     * @return 不可变线程安全配置；不修改文件。
     * @throws ZeroException 配置不可用或非法；错误保留安全固定说明。
     */
    public static OwnerPrototypeSettings load(final Path path, final String mode) {
        try {
            Map<String, String> values = readProperties(path);
            var keys = new HashSet<>(KEYS);
            if (mode.equals("nacos")) keys.add("nacosPropertiesFile");
            if (!Set.of("static", "nacos").contains(mode) || !values.keySet().equals(keys)
                    || !mode.equals(values.get("discovery"))) throw invalid();
            var settings = new OwnerPrototypeSettings(values);
            settings.validate();
            return settings;
        } catch (IOException | RuntimeException failure) { throw invalid(); }
    }

    private void validate() {
        if (!Set.of("provider", "caller").contains(role())
                || !Set.of("true", "false").contains(value("claim"))) throw invalid();
        match("namespace", "zero[.]owner[.][a-z0-9-]{1,32}");
        match("processId", "[a-zA-Z0-9-]{1,32}");
        match("subject", "[a-zA-Z0-9-]{1,64}"); match("allowedSubject", "[a-zA-Z0-9-]{1,64}");
        match("resourceType", "[a-zA-Z0-9-]{1,64}"); match("resourceId", "[a-zA-Z0-9-]{1,128}");
        match("tablePrefix", "[a-zA-Z][a-zA-Z0-9_]{0,31}");
        match("databaseUser", "[a-zA-Z0-9_]{1,64}");
        match("bootstrap", "(127[.]0[.]0[.]1|localhost):[0-9]{1,5}");
        match("databaseUrl", "jdbc:postgresql://(127[.]0[.]0[.]1|localhost):[0-9]{1,5}/[a-zA-Z0-9_]+");
        int port = Integer.parseInt(value("bootstrap").substring(value("bootstrap").lastIndexOf(':') + 1));
        if (port < 1 || port > 65535) throw invalid();
        Set<String> processes = processes();
        if (processes.isEmpty() || processes.size() > 16 || (role().equals("provider") && !processes.contains(value("processId")))) {
            throw invalid();
        }
        for (String process : processes) if (!process.matches("[a-zA-Z0-9-]{1,32}")) throw invalid();
        if (processes.size() != value("processes").split(",", -1).length) throw invalid();
        if (leaseDuration().toMillis() < 5000 || leaseDuration().toMillis() > 300000
                || requestTimeout().toMillis() < 100 || requestTimeout().toMillis() > 30000) throw invalid();
        Instant now = Instant.now();
        if (!expiresAt.isAfter(now) || expiresAt.isAfter(now.plus(Duration.ofHours(24)))) throw invalid();
        for (String key : Set.of("databasePasswordFile", "kafkaPropertiesFile", "hmacKeyFile")) absolute(key);
        if (value("discovery").equals("nacos")) absolute("nacosPropertiesFile");
    }

    private void match(final String key, final String pattern) { if (!value(key).matches(pattern)) throw invalid(); }
    private void absolute(final String key) { if (!Path.of(value(key)).isAbsolute()) throw invalid(); }

    /** @return 指定非空字段；线程安全，无 IO；缺失键明确拒绝。 */
    public String value(final String key) {
        String result = values.get(key);
        if (result == null || result.isBlank()) throw invalid();
        return result;
    }
    /** @return provider 或 caller；线程安全，无变更。 */
    public String role() { return value("role"); }
    /** @return 精确资源身份；线程安全，无变更。 */
    public OwnershipResource resource() { return resource; }
    /** @return 正租约预算；线程安全，无变更。 */
    public Duration leaseDuration() { return Duration.ofMillis(Long.parseLong(value("leaseMillis"))); }
    /** @return 发送阶段期限；线程安全，无变更。 */
    public Duration requestTimeout() { return Duration.ofMillis(Long.parseLong(value("requestMillis"))); }
    /** @return 不可变无序进程白名单，非空，线程安全。 */
    public Set<String> processes() { return Set.copyOf(Arrays.asList(value("processes").split(",", -1))); }
    /** @return 部署身份期限；线程安全，无变更。 */
    public Instant expiresAt() { return expiresAt; }
    /** @return 不含路径或秘密的安全说明。 */
    @Override public String toString() { return "OwnerPrototypeSettings[external]"; }

    /** 严格读取有限 UTF-8 properties；返回私有可变无序 map，可能为空，只供启动线程使用。 */
    public static Map<String, String> readProperties(final Path path) throws IOException {
        if (path == null || !path.isAbsolute()) throw invalid();
        Properties properties = new UniqueProperties();
        String text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(read(path, 65536))).toString();
        properties.load(new StringReader(text));
        var result = new HashMap<String, String>();
        for (String key : properties.stringPropertyNames()) result.put(key, properties.getProperty(key));
        return result;
    }

    /** 读取有限字节；返回私有可变有序数组，可能为空；仅启动 IO，异常上抛。 */
    public static byte[] read(final Path path, final int maximum) throws IOException {
        try (var input = Files.newInputStream(path)) {
            byte[] bytes = input.readNBytes(maximum + 1);
            if (bytes.length > maximum) throw invalid();
            return bytes;
        }
    }

    static ZeroException invalid() { return ZeroException.of(OwnershipErrorCode.INVALID_REQUEST, "invalid owner prototype configuration", null); }

    /** 禁止配置重复键隐式覆盖。 */
    private static final class UniqueProperties extends Properties {
        /** 序列化版本；本类不输出到文件。 */
        private static final long serialVersionUID = 1L;
        /** 校验后插入，线程安全；重复键拒绝，不输出原文。 */
        @Override public synchronized Object put(final Object key, final Object value) {
            if (containsKey(key)) throw invalid();
            return super.put(key, value);
        }
    }
}
