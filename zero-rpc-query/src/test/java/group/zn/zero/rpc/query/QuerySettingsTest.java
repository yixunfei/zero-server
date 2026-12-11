package group.zn.zero.rpc.query;

import group.zn.zero.rpc.kafka.KafkaRpcConnectionOptions;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.security.SecurityMetadataAssertion;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** 外部材料拒绝和固定 TLS/预算测试，不连接 broker。 @author zn */
class QuerySettingsTest {
    /** 独占测试目录，JUnit 回收。 */
    @TempDir Path directory;

    /** 验证固定安全属性和诊断不包含凭据。 */
    @Test void secureSettingsAndExpiredVerifier() throws Exception {
        Path file = valid();
        QuerySettings settings = QuerySettings.load(file, "caller");
        var kafka = settings.kafka("abc");
        assertEquals(64, kafka.pendingCapacity());
        assertEquals("SASL_SSL", kafka.producerProperties().get("security.protocol"));
        assertEquals("https", kafka.consumerProperties().get("ssl.endpoint.identification.algorithm"));
        assertEquals("500", kafka.producerProperties().get("max.block.ms"));
        assertFalse(settings.toString().contains("random-password"));
        var metadata = SecurityMetadataAssertion.signed(settings.context("trace"), "test", settings.assertion());
        assertEquals("caller", settings.verifier().verify(metadata, Instant.now()).toCompletableFuture().join().subject());
        assertNull(settings.verifier().verify(metadata, Instant.now().plusSeconds(120)).toCompletableFuture().join());
    }

    /** 显式运行预算传入实际Kafka设置，原TLS/身份不变量不因覆盖改变。 */
    @Test void runtimeOptionsReachKafkaWithoutWeakeningSecurity() throws Exception {
        var connection = new KafkaRpcConnectionOptions(321, 456, 2345, 678, 1234, 32768, 45, 7);
        var options = new QueryRuntimeOptions(123, 2, 50, 77, true, 500, 3, 4, null, connection);
        var config = QuerySettings.load(valid(), "caller", options);
        assertEquals(options, config.options());
        var kafka = config.kafka("custom");
        assertEquals(2, kafka.pendingCapacity());
        assertEquals(java.time.Duration.ofMillis(77), kafka.closeTimeout());
        assertEquals("SASL_SSL", kafka.producerProperties().get("security.protocol"));
        assertEquals("https", kafka.consumerProperties().get("ssl.endpoint.identification.algorithm"));
        assertEquals("321", kafka.producerProperties().get("socket.connection.setup.timeout.ms"));
        assertEquals("321", kafka.consumerProperties().get("socket.connection.setup.timeout.max.ms"));
        assertEquals("456", kafka.producerProperties().get("request.timeout.ms"));
        assertEquals("2345", config.clientProperties().get("default.api.timeout.ms"));
        assertEquals("678", kafka.producerProperties().get("max.block.ms"));
        assertEquals("1234", kafka.producerProperties().get("delivery.timeout.ms"));
        assertEquals("32768", kafka.producerProperties().get("buffer.memory"));
        assertEquals("7", kafka.consumerProperties().get("max.poll.records"));
        assertEquals(java.time.Duration.ofMillis(45), kafka.pollTimeout());
        assertEquals("true", kafka.producerProperties().get("enable.idempotence"));
        assertEquals("all", kafka.producerProperties().get("acks"));
        assertEquals("5", kafka.producerProperties().get("max.in.flight.requests.per.connection"));
    }

    /** 拒绝重复/未知键、过期、非回环地址、角色混用与 JAAS 注入。 */
    @Test void rejectsWeakOrAmbiguousConfiguration() throws Exception {
        Path file = valid();
        String original = Files.readString(file);
        String[][] changes = {
                {"role=caller", "role=provider"}, {"127.0.0.1:39093", "example.org:39093"},
                {"permission=prototype.query#1", "permission=*"},
                {"password=" + "a".repeat(48), "password=\" injected"}
        };
        for (String[] change : changes) {
            Files.writeString(file, original.replace(change[0], change[1]));
            assertThrows(ZeroException.class, () -> QuerySettings.load(file, "caller"));
        }
        for (String addition : new String[]{"\nrole=caller\n", "\nsecurity.protocol=PLAINTEXT\n"}) {
            Files.writeString(file, original + addition);
            assertThrows(ZeroException.class, () -> QuerySettings.load(file, "caller"));
        }
        Files.writeString(file, original.replaceAll("expiresAt=[^\\r\\n]+", "expiresAt=2000-01-01T00:00:00Z"));
        assertThrows(ZeroException.class, () -> QuerySettings.load(file, "caller"));
        Files.writeString(file, original);
        Files.write(directory.resolve("hmac.key"), new byte[31]);
        assertThrows(ZeroException.class, () -> QuerySettings.load(file, "caller"));
    }

    private String expiry() { return Instant.now().plusSeconds(3600).truncatedTo(java.time.temporal.ChronoUnit.MINUTES).toString(); }

    private Path valid() throws Exception {
        Path certificate = directory.resolve("ca.pem");
        Path key = directory.resolve("hmac.key");
        Files.writeString(certificate, "test-fixture-only");
        byte[] material = new byte[32];
        new java.security.SecureRandom().nextBytes(material);
        Files.write(key, material);
        Path file = directory.resolve("caller.properties");
        Files.writeString(file, "bootstrap=127.0.0.1:39093\nnamespace=zero.rpc.query.test\nrole=caller\nusername=caller\n"
                + "password=" + "a".repeat(48) + "\ntrustCertificate=" + certificate.toString().replace('\\', '/')
                + "\nhmacKeyFile=" + key.toString().replace('\\', '/') + "\nexpiresAt=" + expiry()
                + "\nsubject=caller\nallowedSubject=caller\npermission=prototype.query#1\n");
        return file;
    }
}
