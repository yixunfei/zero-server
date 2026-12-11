package group.zn.zero.discovery.nacos;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.discovery.DiscoveryErrorCode;
import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Properties;
import java.util.Set;

/**
 * 发现客户端的非秘密启动快照；不创建客户端、线程或连接。
 * @param requestTimeoutMillis Naming gRPC单次请求及适配器等待预算，非整个SDK生命周期硬期限。
 * @param notificationCapacity 同时保留的订阅/本地通知名额；满额在SDK操作前拒绝。
 * @author zn
 */
public record NacosDiscoveryTuning(int requestTimeoutMillis, int notificationCapacity) {
    /** 完整生成配置只接受这两个字段，不忽略未知或缺失项。 */
    private static final Set<String> KEYS = Set.of("runtime.discovery.requestTimeoutMillis",
            "runtime.discovery.notificationCapacity");

    /** 在取得任何资源前拒绝非法范围；0不表示默认、关闭或无限。 */
    public NacosDiscoveryTuning {
        if (requestTimeoutMillis < 1 || requestTimeoutMillis > 300_000
                || notificationCapacity < 1 || notificationCapacity > 65_536) throw invalid();
    }

    /** @return 不可变默认值；不读取环境，不取得资源。 */
    public static NacosDiscoveryTuning defaults() { return new NacosDiscoveryTuning(3000, 1024); }

    /**
     * 从classpath读取必需的完整UTF-8快照，最多4KiB；流在返回前关闭。
     * @param resource 以/开头的绝对资源路径。
     * @return 不可变配置；缺失或非法时抛安全配置错误，无外部配置回退。
     */
    public static NacosDiscoveryTuning loadResource(final String resource) {
        if (resource == null || !resource.startsWith("/")) throw invalid();
        try (var input = NacosDiscoveryTuning.class.getResourceAsStream(resource)) {
            if (input == null) throw invalid();
            byte[] bytes = input.readNBytes(4097);
            if (bytes.length > 4096) throw invalid();
            return parse(StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString());
        } catch (IOException | RuntimeException failure) { throw invalid(); }
    }

    /**
     * 解析两字段完整快照，拒绝重复、未知、缺失及非规范正整数；错误不含输入。
     * @param text 最多4Ki字符的properties文本，调用者保留所有权。
     * @return 不可变启动快照；线程安全，无资源取得。
     */
    public static NacosDiscoveryTuning parse(final String text) {
        if (text == null || text.length() > 4096) throw invalid();
        try {
            Properties values = new UniqueProperties();
            values.load(new StringReader(text));
            if (!values.stringPropertyNames().equals(KEYS)) throw invalid();
            return new NacosDiscoveryTuning(number(values, "requestTimeoutMillis"), number(values, "notificationCapacity"));
        } catch (IOException | RuntimeException failure) { throw invalid(); }
    }

    private static int number(final Properties values, final String key) {
        String value = values.getProperty("runtime.discovery." + key);
        if (!value.matches("[1-9][0-9]{0,5}")) throw invalid();
        return Integer.parseInt(value);
    }

    private static ZeroException invalid() {
        return ZeroException.of(DiscoveryErrorCode.NACOS_CONFIGURATION_ERROR, "invalid discovery runtime configuration", null);
    }

    /** Properties默认覆盖重复键；启动快照明确拒绝重复声明。 */
    private static final class UniqueProperties extends Properties {
        private static final long serialVersionUID = 1L;
        @Override public synchronized Object put(final Object key, final Object value) {
            if (containsKey(key)) throw invalid();
            return super.put(key, value);
        }
    }
}
