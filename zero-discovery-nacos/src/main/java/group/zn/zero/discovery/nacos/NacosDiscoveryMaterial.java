package group.zn.zero.discovery.nacos;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.discovery.DiscoveryErrorCode;
import group.zn.zero.discovery.ServiceDiscoveryConstants;
import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.cert.CertificateException;
import java.security.cert.CertificateFactory;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Properties;
import java.util.Set;
import java.util.regex.Pattern;

/** 外部 Nacos 部署材料的有界解析。只创建配置，由组合根管理客户端。 @author zn */
public final class NacosDiscoveryMaterial {
    private static final Set<String> KEYS = Set.of("serverAddr", "namespace", "username", "passwordFile");
    private static final Set<String> TLS_KEYS =
            Set.of("serverAddr", "namespace", "username", "passwordFile", "trustCertificate");
    private static final Pattern LOOPBACK = Pattern.compile("(?:127[.]0[.]0[.]1|localhost):([0-9]{1,5})");
    private static final Pattern ENDPOINT = Pattern.compile("[a-zA-Z0-9][a-zA-Z0-9.-]{0,252}:([0-9]{1,5})");

    private NacosDiscoveryMaterial() { }

    /**
     * 读取旧部署材料的四个字段，使用显式作用域和启动预算。
     * @param path 工程外的绝对材料路径。
     * @param group 本次装配的服务分组。
     * @param tuning 已校验的非秘密预算。
     * @param freshLookups 是否关闭适配器的短时快照缓存。
     * @return 不可变客户端配置，无资源取得。
     * @throws ZeroException 材料非法，错误不含路径和材料内容。
     */
    public static NacosDiscoverySettings load(final Path path, final String group,
            final NacosDiscoveryTuning tuning, final boolean freshLookups) {
        return load(path, group, tuning, freshLookups, null);
    }

    /** 读取显式选中的地址列表。材料必须完整匹配设计，既有无节点绑定入口仍限制回环。 */
    public static NacosDiscoverySettings load(final Path path, final String group,
            final NacosDiscoveryTuning tuning, final boolean freshLookups, final String selectedAddresses) {
        return load(path, group, tuning, freshLookups, selectedAddresses, false);
    }

    /** TLS 路径使用指定 CA 验证 gRPC 服务端，登录 URL 使用 HTTPS。 */
    public static NacosDiscoverySettings load(final Path path, final String group,
            final NacosDiscoveryTuning tuning, final boolean freshLookups, final String selectedAddresses,
            final boolean tls) {
        try {
            Properties values = new UniqueProperties();
            values.load(new StringReader(decode(read(path, 65536))));
            if (!values.stringPropertyNames().equals(tls ? TLS_KEYS : KEYS)) throw invalid();
            String address = values.getProperty("serverAddr");
            if (!validAddress(address, selectedAddresses)
                    || values.getProperty("namespace").isBlank() || values.getProperty("username").isBlank()) throw invalid();
            byte[] passwordBytes = read(Path.of(values.getProperty("passwordFile")), 512);
            String password;
            try { password = decode(passwordBytes).strip(); }
            finally { Arrays.fill(passwordBytes, (byte) 0); }
            if (password.isBlank()) throw invalid();
            String slots = Integer.toString(tuning.notificationCapacity());
            var properties = new LinkedHashMap<String, String>();
            properties.put(NacosDiscoveryConfigKeys.NOTIFICATION_CAPACITY, slots);
            if (freshLookups) properties.put("zero.discovery.nacos.lookup-cache-ttl-millis", "0");
            if (tls) {
                Path trust = checkedTrust(values.getProperty("trustCertificate"));
                properties.put("nacos.remote.client.rpc.tls.enable", "true");
                properties.put("nacos.remote.client.rpc.tls.trustAll", "false");
                properties.put("nacos.remote.client.rpc.tls.trustCollectionChainPath", trust.toUri().toASCIIString());
                address = String.join(",", Arrays.stream(address.split(",")).map(peer -> "https://" + peer).toList());
            }
            return new NacosDiscoverySettings(address, values.getProperty("namespace"),
                    values.getProperty("username"), password, "", "", group,
                    ServiceDiscoveryConstants.DEFAULT_CLUSTER_NAME, tuning.requestTimeoutMillis(), false,
                    NacosHealthUpdateMode.REREGISTER, properties);
        } catch (IOException | CertificateException | RuntimeException failure) { throw invalid(); }
    }

    private static Path checkedTrust(final String value) throws IOException, CertificateException {
        var path = Path.of(value);
        var bytes = read(path, 1024 * 1024);
        try (var stream = new java.io.ByteArrayInputStream(bytes)) {
            if (CertificateFactory.getInstance("X.509").generateCertificates(stream).isEmpty()) throw invalid();
        }
        return path;
    }

    private static boolean validAddress(final String address, final String selectedAddresses) {
        if (address == null || address.length() > 2048) return false;
        if (selectedAddresses != null && !selectedAddresses.equals(address)) return false;
        var entries = address.split(",", -1);
        if (entries.length > (selectedAddresses == null ? 1 : 16)) return false;
        var pattern = selectedAddresses == null ? LOOPBACK : ENDPOINT;
        for (var entry : entries) {
            var endpoint = pattern.matcher(entry);
            if (!endpoint.matches()) return false;
            int port = Integer.parseInt(endpoint.group(1));
            if (port < 1 || port > 65535) return false;
        }
        return true;
    }

    private static byte[] read(final Path path, final int limit) throws IOException {
        if (path == null || !path.isAbsolute()) throw invalid();
        try (var input = Files.newInputStream(path)) {
            byte[] bytes = input.readNBytes(limit + 1);
            if (bytes.length > limit) throw invalid();
            return bytes;
        }
    }

    private static String decode(final byte[] bytes) throws IOException {
        return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
    }

    private static ZeroException invalid() {
        return ZeroException.of(DiscoveryErrorCode.NACOS_CONFIGURATION_ERROR, "invalid external Nacos discovery material", null);
    }

    private static final class UniqueProperties extends Properties {
        private static final long serialVersionUID = 1L;
        @Override public synchronized Object put(final Object key, final Object value) {
            if (containsKey(key)) throw invalid();
            return super.put(key, value);
        }
    }
}
