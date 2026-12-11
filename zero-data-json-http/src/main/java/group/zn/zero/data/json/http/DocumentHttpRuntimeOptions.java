package group.zn.zero.data.json.http;

import group.zn.zero.core.error.ZeroException;
import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Properties;
import java.util.Set;

/**
 * 单一文档 HTTP 入口的不可变启动预算；不持有凭据、线程或 provider。
 * 全部期限单位为毫秒、均为正数；执行超时不表示写入未执行，不允许隐式重试。
 * @param maxInflight 执行名额，1..65536，操作真正结束才释放。
 * @param maxConnections 物理连接名额，1..65536，关闭实际完成才释放。
 * @param executionTimeoutMillis 执行响应期限，1..300000。
 * @param transportTimeoutMillis HTTP 输入与响应分别使用的阶段期限，1..300000且不少于执行期限，不是全程总期限。
 * @param drainMillis 停准入后的排空预算，1..300000。
 * @param closeMillis 每个资源阶段的关闭预算，1..300000；不是进程总退出期限。
 * @author zn
 */
public record DocumentHttpRuntimeOptions(int maxInflight, int maxConnections, int executionTimeoutMillis,
        int transportTimeoutMillis, int drainMillis, int closeMillis) {
    /** 六字段完整快照；未知项不能静默忽略。 */
    private static final Set<String> KEYS = Set.of("runtime.documentHttp.maxInflight",
            "runtime.documentHttp.maxConnections", "runtime.documentHttp.executionTimeoutMillis",
            "runtime.documentHttp.transportTimeoutMillis", "runtime.documentHttp.drainMillis",
            "runtime.documentHttp.closeMillis");

    /** 所有不变量在取得身份、执行器、存储和监听资源之前验证。 */
    public DocumentHttpRuntimeOptions {
        bounded(maxInflight, 65_536);
        bounded(maxConnections, 65_536);
        bounded(executionTimeoutMillis, 300_000);
        bounded(transportTimeoutMillis, 300_000);
        bounded(drainMillis, 300_000);
        bounded(closeMillis, 300_000);
        if (transportTimeoutMillis < executionTimeoutMillis) throw invalid();
    }

    /** @return 有名有界默认快照；线程安全，不取得资源。 */
    public static DocumentHttpRuntimeOptions defaults() {
        return new DocumentHttpRuntimeOptions(64, 256, 3000, 10000, 5000, 5000);
    }

    /**
     * 读取完整必需的 classpath UTF-8 配置，最多16KiB；关闭输入流，不回退到默认。
     * @param resource 以/开头的资源路径。
     * @return 非秘密不可变快照；线程安全，无运行资源取得。
     * @throws ZeroException 缺失、超预算或非法内容；不附带原配置或底层秘密。
     */
    public static DocumentHttpRuntimeOptions loadResource(final String resource) {
        if (resource == null || !resource.startsWith("/")) throw invalid();
        try (var input = DocumentHttpRuntimeOptions.class.getResourceAsStream(resource)) {
            if (input == null) throw invalid();
            byte[] bytes = input.readNBytes(16_385);
            if (bytes.length > 16_384) throw invalid();
            return parse(StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString());
        } catch (IOException | RuntimeException failure) {
            throw invalid();
        }
    }

    /**
     * 严格解析完整非秘密 properties；拒绝未知、重复、缺失及不规范数字。
     * @param text 最多16Ki字符的配置文本；调用方保留所有权。
     * @return 完整不可变快照；线程安全，不启动运行资源。
     * @throws ZeroException 输入非法，错误不包含原文或底层异常。
     */
    public static DocumentHttpRuntimeOptions parse(final String text) {
        if (text == null || text.length() > 16_384) throw invalid();
        try {
            Properties values = new UniqueProperties();
            values.load(new StringReader(text));
            if (!values.stringPropertyNames().equals(KEYS)) throw invalid();
            return new DocumentHttpRuntimeOptions(number(values, "maxInflight"), number(values, "maxConnections"),
                    number(values, "executionTimeoutMillis"), number(values, "transportTimeoutMillis"),
                    number(values, "drainMillis"), number(values, "closeMillis"));
        } catch (IOException | RuntimeException failure) {
            throw invalid();
        }
    }

    private static int number(final Properties values, final String name) {
        String value = values.getProperty("runtime.documentHttp." + name);
        if (!value.matches("[1-9][0-9]{0,8}")) throw invalid();
        return Integer.parseInt(value);
    }

    private static void bounded(final int value, final int maximum) {
        if (value < 1 || value > maximum) throw invalid();
    }

    private static ZeroException invalid() {
        return ZeroException.of(DocumentHttpErrorCode.INVALID_REQUEST, "invalid document HTTP runtime configuration", null);
    }

    /** Properties 默认覆盖重复键，此处保留唯一声明的不变量。 */
    private static final class UniqueProperties extends Properties {
        private static final long serialVersionUID = 1L;
        @Override public synchronized Object put(final Object key, final Object value) {
            if (containsKey(key)) throw invalid();
            return super.put(key, value);
        }
    }
}
