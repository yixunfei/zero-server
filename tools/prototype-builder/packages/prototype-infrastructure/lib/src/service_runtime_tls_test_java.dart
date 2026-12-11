/// 只在生成测试源码使用JDK工具创建单用材料，不打包证书或默认秘密。
const serviceTlsTestSupportJava = r'''package group.zn.zero.prototype;

import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManagerFactory;

/** JUnit临时目录中的单用材料；不进入生产资源/发行包，只信任本次证书。 @author zn */
final class ServiceTestTls {
    private ServiceTestTls() { }
    /** 仅为当前测试选中的TLS入口提供材料；测试绑定随机回环端口，不改变安全模式。 */
    static void configure(final Map<String, String> values, final Path temporary, final List<ServiceSpec> services) throws Exception {
        var encrypted = new ArrayList<String>();@DIRECT_FIXTURE@
        for (var spec : services) if (spec.remote()) {
            for (String prefix : ServiceEndpoints.forService(spec.id())) {
                values.put(prefix + ".host", "127.0.0.1"); values.put(prefix + ".port", "0");@KCP_PORT@
                if (ServiceEndpoints.tls(prefix)) encrypted.add(prefix);
            }
        }
        if (encrypted.isEmpty()) return;
        var identity = identity(temporary);
        for (String prefix : encrypted) {
            values.put(prefix + ".tls.keyStoreFile", identity.store().toString());
            values.put(prefix + ".tls.passwordFile", identity.password().toString());
        }
    }

    record Fixture(Path store, Path password) {
        java.security.cert.Certificate certificate() throws Exception {
            char[] chars = Files.readString(password).toCharArray();
            try (var input = Files.newInputStream(store)) {
                var contents = KeyStore.getInstance("PKCS12");
                contents.load(input, chars);
                return contents.getCertificate("fixture");
            } finally { java.util.Arrays.fill(chars, '\0'); }
        }
    }

    static Fixture identity(final Path temporary) throws Exception {
        var store = temporary.resolve("tls-test.p12");
        var password = temporary.resolve("tls-test.password");
        if (!Files.exists(store)) {
            byte[] bytes = new byte[32]; new java.security.SecureRandom().nextBytes(bytes);
            try { Files.writeString(password, java.util.Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)); }
            finally { java.util.Arrays.fill(bytes, (byte) 0); }
            Path keytool = Path.of(System.getProperty("java.home"), "bin", "keytool");
            if (!Files.exists(keytool)) keytool = keytool.resolveSibling("keytool.exe");
            var process = new ProcessBuilder(keytool.toString(), "-genkeypair", "-alias", "fixture", "-keyalg", "EC",
                    "-groupname", "secp256r1", "-dname", "CN=localhost", "-ext", "SAN=dns:localhost,ip:127.0.0.1",
                    "-validity", "1", "-storetype", "PKCS12", "-keystore", store.toString(), "-storepass:file", password.toString())
                    .redirectErrorStream(true).redirectOutput(temporary.resolve("tls-test-keytool.log").toFile()).start();
            try {
                if (!process.waitFor(15, TimeUnit.SECONDS)) throw new IllegalStateException("test certificate tool timed out");
                if (process.exitValue() != 0) throw new IllegalStateException("test certificate creation failed");
            } finally {
                if (process.isAlive()) {
                    process.destroyForcibly();
                    if (!process.waitFor(3, TimeUnit.SECONDS)) throw new IllegalStateException("test certificate tool did not terminate");
                }
            }
        }
        return new Fixture(store, password);
    }
    /** @return 明文为null；TLS仅信任测试自己的叶证书，客户端仍验证目标名称。 */
    static SSLContext client(final ServiceSettings settings, final String prefix) throws Exception {
        if (!ServiceEndpoints.tls(prefix)) return null;
        var identity = new Fixture(Path.of(settings.text(prefix + ".tls.keyStoreFile")),
                Path.of(settings.text(prefix + ".tls.passwordFile")));
        var trust = KeyStore.getInstance("PKCS12"); trust.load(null, null);
        trust.setCertificateEntry("fixture", identity.certificate());
        var factory = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()); factory.init(trust);
        var context = SSLContext.getInstance("TLS"); context.init(null, factory.getTrustManagers(), null); return context;
    }
}
''';
