package group.zn.zero.net.probe;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Instant;
import java.util.Base64;
import java.util.HexFormat;
import java.util.concurrent.TimeUnit;

/** 外部文件材料的测试夹具，keytool 密码通过文件传入，绝不输出秘密。 @author zn */
final class KcpProbeFixture {
    /** 服务端配置。 */
    final KcpProbeSettings.Server server;
    /** 客户端配置。 */
    final KcpProbeSettings.Client client;
    /** 原始 token 仅用于测试原始认证帧。 */
    final String token;
    /** 证书路径。 */
    final Path certificate;

    KcpProbeFixture(final Path root, final String san) throws Exception {
        Files.createDirectories(root);
        byte[] random = new byte[32]; new SecureRandom().nextBytes(random);
        token = Base64.getUrlEncoder().withoutPadding().encodeToString(random);
        Path password = root.resolve("password");
        Files.writeString(password, token);
        Path store = root.resolve("server.p12");
        certificate = root.resolve("server.cer");
        String keytool = Path.of(System.getProperty("java.home"), "bin", "keytool.exe").toString();
        if (!Files.exists(Path.of(keytool))) { keytool = Path.of(System.getProperty("java.home"), "bin", "keytool").toString(); }
        run(root, keytool, "-genkeypair", "-alias", "probe", "-keyalg", "EC", "-groupname", "secp256r1",
                "-dname", "CN=probe", "-ext", "SAN=" + san, "-validity", "1", "-storetype", "PKCS12",
                "-keystore", store.toString(), "-storepass:file", password.toString());
        run(root, keytool, "-exportcert", "-alias", "probe", "-keystore", store.toString(),
                "-storepass:file", password.toString(), "-file", certificate.toString());
        Path auth = root.resolve("identity.json");
        String hash = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(token.getBytes(StandardCharsets.US_ASCII)));
        Files.writeString(auth, "{\"subject\":\"probe-test\",\"tokenSha256\":\"" + hash
                + "\",\"expiresAt\":\"" + Instant.now().plusSeconds(600) + "\"}");
        Path tokenFile = root.resolve("token"); Files.writeString(tokenFile, token);
        server = KcpProbeSettings.server(store, password, auth);
        client = KcpProbeSettings.client(certificate, tokenFile);
    }
    private static void run(final Path root, final String... command) throws Exception {
        var process = new ProcessBuilder(command).redirectErrorStream(true).redirectOutput(root.resolve("keytool.log").toFile()).start();
        if (!process.waitFor(15, TimeUnit.SECONDS)) { process.destroyForcibly(); throw new AssertionError("keytool timeout"); }
        if (process.exitValue() != 0) { throw new AssertionError("keytool failed"); }
    }
}
