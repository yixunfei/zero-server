package group.zn.zero.net.probe;

import group.zn.zero.security.AuthenticationProvider;
import group.zn.zero.net.netty.NettyTlsIdentity;
import io.netty.handler.ssl.SslContext;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.cert.CertificateFactory;
import java.util.Objects;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManagerFactory;

/** 外部安全材料装载，仅在组合根调用；不写文件、不记录秘密。 @author zn */
public final class KcpProbeSettings {
    private KcpProbeSettings() { }

    /** 服务启动配置；资源由调用方持有。 @param tls 服务端 TLS @param identity 摘要身份 */
    public record Server(SslContext tls, AuthenticationProvider identity, group.zn.zero.security.TlsMaterialProvider materials) {
        /** 校验安全依赖，禁止缺省或客户端 TLS 上下文。 */
        public Server {
            Objects.requireNonNull(tls); Objects.requireNonNull(identity); Objects.requireNonNull(materials);
            if (tls.isClient()) { throw new IllegalArgumentException("server TLS required"); }
        }
    }
    /** 客户端信任与外部 token 引用，实例不保存原始 token。
     * @param tls 已初始化信任上下文 @param tokenFile 原始 token 文件 */
    public record Client(SSLContext tls, Path tokenFile) {
        /** 无 IO，拒绝缺失配置。 */
        public Client { Objects.requireNonNull(tls); Objects.requireNonNull(tokenFile); }
    }

    /** 从环境读取服务材料；启动失败不降级。@return 服务配置 @throws Exception 材料无效 */
    public static Server serverFromEnvironment() throws Exception {
        return server(path("ZERO_PROBE_KEYSTORE"), path("ZERO_PROBE_KEYSTORE_PASSWORD_FILE"), path("ZERO_PROBE_AUTH_FILE"));
    }
    /** 从环境读取客户端材料。@return 客户端配置 @throws Exception 信任材料无效 */
    public static Client clientFromEnvironment() throws Exception {
        return client(path("ZERO_PROBE_TRUST_CERT"), path("ZERO_PROBE_TOKEN_FILE"));
    }
    /** 加载 PKCS12 与身份；文件最大 1 MiB，密码文件 UTF-8 单行，线程安全。
     * @param storeFile PKCS12 @param passwordFile 外部密码 @param authFile 摘要配置
     * @return 服务配置 @throws Exception 文件/密码/密钥错误，不返回材料内容 */
    public static Server server(final Path storeFile, final Path passwordFile, final Path authFile) throws Exception {
        NettyTlsIdentity material = NettyTlsIdentity.loadPkcs12(storeFile, passwordFile);
        var snapshot = new group.zn.zero.security.TlsMaterialProvider.TlsMaterialSnapshot("probe-startup",
                java.time.Instant.now(), material.expiresAt(), "external-pkcs12");
        return new Server(material.context(), ProbeServiceIdentity.load(authFile), () -> snapshot);
    }
    /** 加载单个受信 X.509 证书，不使用 trust-all。@param certificate 信任证书 @param tokenFile token 引用
     * @return 客户端配置 @throws Exception 证书无效；无写入、线程安全 */
    public static Client client(final Path certificate, final Path tokenFile) throws Exception {
        KeyStore trust = KeyStore.getInstance(KeyStore.getDefaultType());
        trust.load(null, null);
        var cert = CertificateFactory.getInstance("X.509").generateCertificate(
                new java.io.ByteArrayInputStream(read(certificate, 1024 * 1024)));
        trust.setCertificateEntry("probe", cert);
        TrustManagerFactory factory = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        factory.init(trust);
        SSLContext tls = SSLContext.getInstance("TLS");
        tls.init(null, factory.getTrustManagers(), null);
        return new Client(tls, tokenFile);
    }
    static byte[] read(final Path file, final int limit) throws IOException {
        try (var input = Files.newInputStream(file)) {
            byte[] bytes = input.readNBytes(limit + 1);
            if (bytes.length > limit) { throw new IOException("configuration file exceeds budget"); }
            return bytes;
        }
    }
    private static Path path(final String name) {
        String value = System.getenv(name);
        if (value == null || value.isBlank()) { throw new IllegalArgumentException("missing environment variable: " + name); }
        return Path.of(value);
    }
}
