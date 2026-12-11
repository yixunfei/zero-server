package group.zn.zero.rpc.kafka;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.security.RpcRequestAssertion;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** 真实文件/证书/HMAC预检，不取得Kafka资源；外部provider通信另行验收。 */
class KafkaRpcDeploymentTest {
    @TempDir Path directory;

    private Path valid() throws Exception {
        Path certificate = directory.resolve("ca.pem");
        try (var input = getClass().getResourceAsStream("/deployment-test-ca.pem")) {
            Files.copy(input, certificate, java.nio.file.StandardCopyOption.REPLACE_EXISTING);
        }
        Path key = directory.resolve("hmac.key");
        byte[] bytes = new byte[32]; new java.security.SecureRandom().nextBytes(bytes); Files.write(key, bytes);
        Path configuration = directory.resolve("deployment.properties");
        Files.writeString(configuration, "bootstrap=server.example.test:9093,127.0.0.1:39095\nusername=service_a\npassword="
                + "a".repeat(48) + "\ntrustCertificate=" + certificate.toString().replace('\\', '/')
                + "\nhmacKeyFile=" + key.toString().replace('\\', '/') + "\nexpiresAt=" + Instant.now().plusSeconds(3600) + "\n");
        return configuration;
    }
    private RpcRequest request() {
        return new RpcRequest("correlation", "project.reply." + "a".repeat(32), "inventory", "lookup", "trace",
                Instant.now().plusSeconds(10).truncatedTo(java.time.temporal.ChronoUnit.MILLIS),
                RpcMode.REQUEST_RESPONSE, "project.inventory", "project.inventory.group", "", null, new byte[]{1, 2});
    }

    @Test void sharedConnectionBudgetsReachActualClientPropertiesAndSigningBindsRequest() throws Exception {
        var deployment = KafkaRpcDeployment.load(valid());
        var options = new KafkaRpcConnectionOptions(321, 456, 2345, 678, 1234, 32768, 45, 7);
        var settings = deployment.settings("custom-project", UUID.randomUUID().toString().replace("-", ""), options, 2, 77, 16384);
        assertEquals(321, settings.producerProperties().get("socket.connection.setup.timeout.ms"));
        assertEquals(456, settings.consumerProperties().get("request.timeout.ms"));
        assertEquals(2345, deployment.clientProperties(options).get("default.api.timeout.ms"));
        assertEquals(678, settings.producerProperties().get("max.block.ms"));
        assertEquals(1234, settings.producerProperties().get("delivery.timeout.ms"));
        assertEquals(32768, settings.producerProperties().get("buffer.memory"));
        assertEquals(7, settings.consumerProperties().get("max.poll.records"));
        assertEquals(java.time.Duration.ofMillis(45), settings.pollTimeout());
        assertEquals(java.time.Duration.ofMillis(77), settings.closeTimeout());
        assertEquals(2, settings.pendingCapacity());
        assertEquals("SASL_SSL", settings.producerProperties().get("security.protocol"));
        assertEquals("https", settings.producerProperties().get("ssl.endpoint.identification.algorithm"));
        assertFalse(deployment.toString().contains("server.example.test"));
        Files.writeString(directory.resolve("ca.pem"), "changed after preflight");
        assertFalse(settings.producerProperties().containsKey("ssl.truststore.location"));
        assertEquals(settings.producerProperties().get("ssl.truststore.certificates"), deployment.clientProperties(options).get("ssl.truststore.certificates"));
        var signed = deployment.sign(request().withTraceParent("00-" + "1".repeat(32) + "-" + "2".repeat(16) + "-01"), "alice", "inventory#lookup");
        var codec = new KafkaRpcEnvelopeCodec();
        signed = codec.decode(codec.encodeRequest(signed)).request();
        var verified = RpcRequestAssertion.verify(signed, deployment.verifier()).toCompletableFuture().join();
        assertEquals("alice", verified.subject());
        assertEquals(java.util.Set.of("inventory#lookup"), verified.permissions());
        assertNull(deployment.verifier().verify(signed.securityMetadata(), Instant.now().plusSeconds(4000)).toCompletableFuture().join());
    }

    @Test void ambiguousExpiredUnsafeAndOversizedMaterialsFailBeforeResources() throws Exception {
        Path file = valid(); String original = Files.readString(file);
        for (String change : java.util.List.of(original + "username=duplicate\n", original + "security.protocol=PLAINTEXT\n",
                original.replace("a".repeat(48), "\" injection"), original.replace("9093", "99999"),
                original.replace("server.example.test:9093,127.0.0.1:39095", "http://server:9093"),
                original.replaceAll("expiresAt=[^\n]+", "expiresAt=2000-01-01T00:00:00Z"),
                original.replaceAll("expiresAt=[^\n]+", "expiresAt=" + Instant.now().plusSeconds(100000)),
                original.repeat(100))) {
            Files.writeString(file, change);
            var failure = assertThrows(IllegalArgumentException.class, () -> KafkaRpcDeployment.load(file));
            assertEquals("invalid or expired external Kafka deployment", failure.getMessage());
            assertNull(failure.getCause());
        }
        Files.writeString(file, original); Files.write(directory.resolve("hmac.key"), new byte[31]);
        assertThrows(IllegalArgumentException.class, () -> KafkaRpcDeployment.load(file));
        Files.write(directory.resolve("hmac.key"), new byte[32]); Files.writeString(directory.resolve("ca.pem"), "invalid certificate");
        assertThrows(IllegalArgumentException.class, () -> KafkaRpcDeployment.load(file));
        assertThrows(IllegalArgumentException.class, () -> KafkaRpcDeployment.load(Path.of("relative.properties")));
    }

    @Test void runtimeBudgetConflictsAndExpiredRequestsAreNotSilentlyClamped() throws Exception {
        var deployment = KafkaRpcDeployment.load(valid());
        assertThrows(IllegalArgumentException.class, () -> new KafkaRpcConnectionOptions(0, 100, 100, 100, 100, 16384, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> new KafkaRpcConnectionOptions(1, 100, 99, 100, 100, 16384, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> new KafkaRpcConnectionOptions(1, 100, 100, 100, 99, 16384, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> deployment.settings("project", "invalid", KafkaRpcConnectionOptions.defaults(), 1, 1, 16384));
        assertThrows(IllegalArgumentException.class, () -> deployment.settings("project", "a".repeat(32), KafkaRpcConnectionOptions.defaults(), 0, 1, 16384));
        var expired = new RpcRequest("correlation", "reply", "inventory", "lookup", "trace", Instant.EPOCH, RpcMode.REQUEST_RESPONSE, new byte[0]);
        assertThrows(IllegalArgumentException.class, () -> deployment.sign(expired, "alice", "inventory#lookup"));
        var tooLong = new RpcRequest("correlation", "reply", "inventory", "lookup", "trace", Instant.now().plusSeconds(301), RpcMode.REQUEST_RESPONSE, new byte[0]);
        assertThrows(IllegalArgumentException.class, () -> deployment.sign(tooLong, "alice", "inventory#lookup"));
    }
}
