package group.zn.zero.rpc.kafka;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.Map;
import java.util.Properties;
import java.util.List;
import java.util.concurrent.TimeUnit;
import org.apache.kafka.clients.admin.Admin;
import org.apache.kafka.clients.admin.NewTopic;

/** 外测专用安全 Kafka 属性文件，不把口令写入 JVM 参数或测试源码。 @author zn */
final class ActorExternalSettings {
    private ActorExternalSettings() { }

    /** 读取调用方或服务方的可选认证配置，消费端固定 earliest 以覆盖启动竞争。 */
    static Map<String, Object> kafka(final String clientId, final boolean consumer) {
        String role = clientId.startsWith("actor-provider-") ? "PROVIDER" : "CALLER";
        String location = System.getenv("ZERO_ACTOR_TEST_KAFKA_" + role + "_PROPERTIES");
        Map<String, Object> result = read(location);
        if (consumer) result.put("auto.offset.reset", "earliest");
        return Map.copyOf(result);
    }

    /** 可选管理员仅创建本次唯一 topic，不用于业务收发；支持禁用自动建 topic 的集群。 */
    static void prepareTopics(final String bootstrap, final List<String> topics) throws Exception {
        String location = System.getenv("ZERO_ACTOR_TEST_KAFKA_ADMIN_PROPERTIES");
        if (location == null || location.isBlank()) return;
        var properties = read(location);
        properties.put("bootstrap.servers", bootstrap);
        properties.put("default.api.timeout.ms", 10000);
        properties.put("request.timeout.ms", 5000);
        try (var admin = Admin.create(properties)) {
            admin.createTopics(topics.stream().map(topic -> new NewTopic(topic, 1, (short) 1)).toList())
                    .all().get(10, TimeUnit.SECONDS);
        }
    }

    private static Map<String, Object> read(final String location) {
        Map<String, Object> result = new HashMap<>();
        if (location != null && !location.isBlank()) {
            Properties properties = new Properties();
            try (var input = Files.newInputStream(Path.of(location))) { properties.load(input); }
            catch (IOException failure) { throw new IllegalStateException("actor test Kafka settings unavailable", failure); }
            for (String key : properties.stringPropertyNames()) result.put(key, properties.getProperty(key));
        }
        return result;
    }
}
