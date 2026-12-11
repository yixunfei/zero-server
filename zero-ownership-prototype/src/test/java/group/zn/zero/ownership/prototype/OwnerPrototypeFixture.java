package group.zn.zero.ownership.prototype;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Properties;

/** 临时材料仅用于单元测试，不写入蓝图或生成产物。 @author zn */
final class OwnerPrototypeFixture {
    /** 本测试独占临时配置路径。 */
    final Path path;
    /** 可改写以验证拒绝边界的普通配置。 */
    final Map<String, String> values = new LinkedHashMap<>();

    OwnerPrototypeFixture(final Path directory) throws IOException {
        path = directory.resolve("owner.properties");
        Files.write(directory.resolve("key.bin"), new byte[32]);
        Files.writeString(directory.resolve("kafka.properties"), "security.protocol=SASL_SSL\n"
                + "sasl.mechanism=PLAIN\nsasl.jaas.config=test\nssl.endpoint.identification.algorithm=https\n"
                + "ssl.truststore.type=PEM\nssl.truststore.location=" + directory.resolve("ca.pem").toString().replace('\\', '/') + "\n");
        values.putAll(Map.of("bootstrap", "127.0.0.1:39094", "namespace", "zero.owner.unit", "role", "caller",
                "processId", "caller", "processes", "node-a,node-b", "databaseUrl", "jdbc:postgresql://127.0.0.1:5432/test",
                "databaseUser", "test", "tablePrefix", "owner_unit", "subject", "trusted", "allowedSubject", "trusted"));
        values.putAll(Map.of("databasePasswordFile", directory.resolve("password.txt").toString(),
                "kafkaPropertiesFile", directory.resolve("kafka.properties").toString(),
                "hmacKeyFile", directory.resolve("key.bin").toString(), "expiresAt", Instant.now().plusSeconds(120).toString(),
                "resourceType", "document", "resourceId", "one", "generation", "1", "leaseMillis", "6000",
                "requestMillis", "3000", "discovery", "static"));
        values.put("claim", "false");
    }

    OwnerPrototypeSettings load() throws IOException {
        var properties = new Properties(); properties.putAll(values);
        try (var writer = Files.newBufferedWriter(path)) { properties.store(writer, "unit test material"); }
        return OwnerPrototypeSettings.load(path, "static");
    }
}
