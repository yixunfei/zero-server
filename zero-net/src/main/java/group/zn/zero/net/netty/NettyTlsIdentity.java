package group.zn.zero.net.netty;

import io.netty.handler.ssl.SslContext;
import io.netty.handler.ssl.SslContextBuilder;
import io.netty.handler.ssl.SslProvider;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.CharBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.cert.X509Certificate;
import java.time.Instant;
import java.util.Arrays;
import java.util.Objects;
import javax.net.ssl.KeyManagerFactory;

/**
 * 组合根启动前加载单个 PKCS12 服务身份；不可变、线程安全，无监听、线程或写文件副作用。
 * 仅提供 JDK TLS 1.3/1.2 服务上下文；不处理客户端信任、业务身份、自动轮换或明文回退。
 * 外部材料权限由部署方管理；临时输入数组清零不代表 JDK 内部密钥立即擦除。
 * @author zn
 */
public final class NettyTlsIdentity {
    /** 有界材料读取；包括证书链和私钥，不接收任意大小文件。 */
    private static final int STORE_BYTES = 1024 * 1024;
    /** UTF-8 密码文件预算，不是字符数预算。 */
    private static final int PASSWORD_BYTES = 1024;
    /** 固定 JDK 实现，没有需由调用方释放的本机引用计数。 */
    private final SslContext context;
    /** 链上最早到期时间，不承诺启动后自动撤销已建立连接。 */
    private final Instant expiresAt;

    private NettyTlsIdentity(final SslContext context, final Instant expiresAt) {
        this.context = context; this.expiresAt = expiresAt;
    }

    /** @return 已预检的服务上下文；可被多个监听器借用，无额外资源取得。 */
    public SslContext context() { return context; }

    /** @return 证书链最早到期时间；不可变，监控或重新装配由调用方负责。 */
    public Instant expiresAt() { return expiresAt; }

    /** 已校验的 PKCS12 身份。供不同 TLS 传输构建各自的上下文。 */
    public record KeyMaterial(KeyManagerFactory factory, Instant expiresAt) { }

    /**
     * 严格加载恰好一个私钥身份，全部 X.509 链必须当前有效，不读取其他配置或业务凭据。
     * @param storeFile 最大 1 MiB 的 PKCS12，使用同一密码解锁文件和私钥。
     * @param passwordFile 最大 1024 字节的严格 UTF-8 单行，至少 12 个 UTF-16 字符；
     *        可有一个末尾 LF/CRLF，不允许控制字符或全空白，不裁剪有效首尾空格。
     * @return 独立启动快照；不缓存路径、密码或原始文件，不暴露秘密到消息。
     * @throws IOException 文件无法读取、预算/格式不合法、密码错误或无法构建 TLS 上下文。
     * @throws GeneralSecurityException 密钥/证书无效或密码无法解锁私钥。
     * @throws NullPointerException 路径为空；取得资源之前拒绝。
     */
    public static NettyTlsIdentity loadPkcs12(final Path storeFile, final Path passwordFile)
            throws IOException, GeneralSecurityException {
        var material = loadKeyManagers(storeFile, passwordFile);
        return new NettyTlsIdentity(serverContext(material.factory()), material.expiresAt());
    }

    /**
     * 加载与 loadPkcs12 相同的单一身份；返回标准 JSSE 密钥管理器，供 HTTP/2 等传输使用。
     * @param storeFile 外部 PKCS12 路径。 @param passwordFile 外部 UTF-8 口令文件路径。
     * @return 已验证的密钥管理器与链有效期；调用方只读借用。
     * @throws IOException 文件或材料格式无效。
     * @throws GeneralSecurityException 密钥或证书无效。
     */
    public static KeyMaterial loadKeyManagers(final Path storeFile, final Path passwordFile)
            throws IOException, GeneralSecurityException {
        Objects.requireNonNull(storeFile, "storeFile"); Objects.requireNonNull(passwordFile, "passwordFile");
        char[] password = password(passwordFile);
        byte[] encoded = null;
        try {
            encoded = read(storeFile, STORE_BYTES);
            var store = KeyStore.getInstance("PKCS12");
            store.load(new ByteArrayInputStream(encoded), password);
            Instant expiry = identityExpiry(store, password);
            var keys = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
            keys.init(store, password);
            return new KeyMaterial(keys, expiry);
        } finally {
            Arrays.fill(password, '\0');
            if (encoded != null) Arrays.fill(encoded, (byte) 0);
        }
    }

    /**
     * 为通过预检的身份构建 JDK 服务上下文。没有监听、线程或额外材料读取。
     * @param factory 已初始化的 JSSE 密钥管理器工厂。
     * @return 可共享的服务端 TLS 1.3/1.2 上下文。
     * @throws javax.net.ssl.SSLException 上下文无法构建。
     */
    public static SslContext serverContext(final KeyManagerFactory factory) throws javax.net.ssl.SSLException {
        return SslContextBuilder.forServer(factory).sslProvider(SslProvider.JDK)
                .protocols("TLSv1.3", "TLSv1.2").build();
    }

    private static Instant identityExpiry(final KeyStore store, final char[] password)
            throws GeneralSecurityException, IOException {
        String identity = null;
        var aliases = store.aliases();
        while (aliases.hasMoreElements()) {
            String alias = aliases.nextElement();
            if (store.isKeyEntry(alias)) {
                if (identity != null) throw new IOException("exactly one TLS identity required");
                identity = alias;
            }
        }
        if (identity == null || !(store.getKey(identity, password) instanceof PrivateKey)) {
            throw new IOException("TLS private identity missing");
        }
        var chain = store.getCertificateChain(identity);
        if (chain == null || chain.length == 0) throw new IOException("TLS certificate chain missing");
        Instant expiry = Instant.MAX;
        for (var certificate : chain) {
            if (!(certificate instanceof X509Certificate x509)) throw new IOException("X509 TLS certificate required");
            x509.checkValidity();
            Instant end = x509.getNotAfter().toInstant();
            if (end.isBefore(expiry)) expiry = end;
        }
        return expiry;
    }

    private static char[] password(final Path file) throws IOException {
        byte[] bytes = read(file, PASSWORD_BYTES);
        // 固定容量确保即使严格解码在中途失败，也能在 finally 清零部分输出。
        CharBuffer decoded = CharBuffer.allocate(PASSWORD_BYTES);
        try {
            var decoder = StandardCharsets.UTF_8.newDecoder()
                    .onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT);
            var result = decoder.decode(ByteBuffer.wrap(bytes), decoded, true);
            if (result.isError()) result.throwException();
            if (result.isOverflow()) throw new IOException("TLS password exceeds character budget");
            result = decoder.flush(decoded);
            if (result.isError()) result.throwException();
            int length = decoded.position();
            if (length > 0 && decoded.get(length - 1) == '\n') {
                length--;
                if (length > 0 && decoded.get(length - 1) == '\r') length--;
            }
            if (length < 12) throw new IOException("TLS password must contain at least 12 characters");
            boolean nonblank = false;
            for (int i = 0; i < length; i++) {
                char value = decoded.get(i);
                if (Character.isISOControl(value) || value == '\u2028' || value == '\u2029') {
                    throw new IOException("TLS password must be a single line without control characters");
                }
                nonblank |= !Character.isWhitespace(value);
            }
            if (!nonblank) throw new IOException("TLS password must not be blank");
            return Arrays.copyOf(decoded.array(), length);
        } finally { Arrays.fill(bytes, (byte) 0); Arrays.fill(decoded.array(), '\0'); }
    }

    private static byte[] read(final Path file, final int limit) throws IOException {
        try (var input = Files.newInputStream(file)) {
            byte[] bytes = input.readNBytes(limit + 1);
            if (bytes.length > limit) {
                Arrays.fill(bytes, (byte) 0);
                throw new IOException("TLS material file exceeds budget");
            }
            return bytes;
        }
    }
}
