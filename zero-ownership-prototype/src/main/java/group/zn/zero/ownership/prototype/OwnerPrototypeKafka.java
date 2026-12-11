package group.zn.zero.ownership.prototype;

import group.zn.zero.rpc.kafka.KafkaRpcSettings;
import java.io.IOException;
import java.nio.file.Path;
import java.time.Duration;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import org.apache.kafka.clients.admin.Admin;
import org.apache.kafka.clients.admin.NewTopic;

/** 受控 Kafka 属性和显式 topic 准备；无全局客户端，秘密仅在本进程保留。 @author zn */
final class OwnerPrototypeKafka {
    private OwnerPrototypeKafka() { }

    static KafkaRpcSettings settings(final OwnerPrototypeSettings config, final String boot) {
        Map<String, Object> producer = properties(config);
        producer.put("max.block.ms", "2000"); producer.put("delivery.timeout.ms", "5000");
        producer.put("linger.ms", "0"); producer.put("buffer.memory", "1048576"); producer.put("max.request.size", "32768");
        Map<String, Object> consumer = properties(config);
        consumer.put("auto.offset.reset", "earliest"); consumer.put("allow.auto.create.topics", "false");
        consumer.put("max.poll.records", "16"); consumer.put("fetch.max.bytes", "262144");
        consumer.put("max.partition.fetch.bytes", "32768");
        String namespace = config.value("namespace");
        String group = namespace + ".group." + config.value("processId") + "." + boot;
        return new KafkaRpcSettings(config.value("bootstrap"), "owner-" + config.role() + "-" + boot, group,
                namespace, namespace + ".reply." + config.role() + "." + boot, 64,
                Duration.ofMillis(100), Duration.ofSeconds(5), producer, consumer);
    }

    private static Map<String, Object> properties(final OwnerPrototypeSettings config) {
        try {
            var source = OwnerPrototypeSettings.readProperties(Path.of(config.value("kafkaPropertiesFile")));
            if (!"SASL_SSL".equals(source.get("security.protocol")) || !"PLAIN".equals(source.get("sasl.mechanism"))
                    || !"https".equals(source.get("ssl.endpoint.identification.algorithm"))
                    || !"PEM".equals(source.get("ssl.truststore.type"))
                    || !Path.of(source.getOrDefault("ssl.truststore.location", "")).isAbsolute()
                    || !source.containsKey("sasl.jaas.config")) throw OwnerPrototypeSettings.invalid();
            var result = new HashMap<String, Object>();
            for (String key : List.of("security.protocol", "sasl.mechanism", "sasl.jaas.config",
                    "ssl.endpoint.identification.algorithm", "ssl.truststore.type", "ssl.truststore.location")) {
                result.put(key, source.get(key));
            }
            // 所有预算由本 profile 固定；不能通过外部 Kafka 属性偷偷弱化。
            if (source.keySet().stream().anyMatch(key -> !result.containsKey(key)
                    && !List.of("request.timeout.ms", "default.api.timeout.ms").contains(key))) {
                throw OwnerPrototypeSettings.invalid();
            }
            result.put("bootstrap.servers", config.value("bootstrap"));
            result.put("request.timeout.ms", "3000"); result.put("default.api.timeout.ms", "10000");
            result.put("socket.connection.setup.timeout.ms", "2000");
            result.put("socket.connection.setup.timeout.max.ms", "2000");
            return result;
        } catch (IOException failure) { throw OwnerPrototypeSettings.invalid(); }
    }

    static void prepare(final OwnerPrototypeSettings config, final List<String> topics) {
        var admin = Admin.create(properties(config));
        try {
            admin.createTopics(topics.stream().map(topic -> new NewTopic(topic, 1, (short) 1)).toList())
                    .all().get(15, TimeUnit.SECONDS);
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt(); throw unavailable(failure);
        } catch (ExecutionException | TimeoutException failure) { throw unavailable(failure); }
        finally { admin.close(Duration.ofSeconds(1)); }
    }

    private static RuntimeException unavailable(final Exception failure) {
        return group.zn.zero.core.error.ZeroException.of(group.zn.zero.rpc.error.RpcErrorCode.TRANSPORT_UNAVAILABLE,
                "owner topics could not be prepared", failure);
    }
}
