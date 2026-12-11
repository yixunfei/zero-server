package acceptance;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import group.zn.zero.rpc.kafka.KafkaRpcConnectionOptions;
import group.zn.zero.rpc.kafka.KafkaRpcDeployment;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.TimeUnit;
import java.util.stream.Collectors;
import org.apache.kafka.clients.admin.Admin;
import org.apache.kafka.clients.admin.NewTopic;
import org.apache.kafka.clients.admin.OffsetSpec;
import org.apache.kafka.common.TopicPartition;
import org.apache.kafka.common.acl.AccessControlEntry;
import org.apache.kafka.common.acl.AclBinding;
import org.apache.kafka.common.acl.AclOperation;
import org.apache.kafka.common.acl.AclPermissionType;
import org.apache.kafka.common.resource.PatternType;
import org.apache.kafka.common.resource.ResourcePattern;
import org.apache.kafka.common.resource.ResourceType;

/** 根据装配报告为专用验收 Broker 准备所选主题和最小范围的 ACL。 */
public final class GenerationQualityKafka {
    private static final ResourceType TOPIC = ResourceType.TOPIC;
    private static final ResourceType GROUP = ResourceType.GROUP;
    private static final AclOperation[] OWN_TOPIC = {AclOperation.CREATE, AclOperation.DELETE,
            AclOperation.READ, AclOperation.DESCRIBE, AclOperation.DESCRIBE_CONFIGS};
    private static final AclOperation[] SEND = {AclOperation.DESCRIBE, AclOperation.WRITE};
    private static final AclOperation[] RECEIVE = {AclOperation.READ, AclOperation.DESCRIBE};
    private static final KafkaRpcConnectionOptions OPTIONS =
            new KafkaRpcConnectionOptions(1000, 1000, 15000, 500, 2000, 1048576, 100, 16);

    private final Set<String> topics = new LinkedHashSet<>();
    private final Set<AclBinding> acls = new LinkedHashSet<>();
    private final Map<String, String> users = Map.of("role.ingress", "quality_ingress",
            "role.scheduler", "quality_scheduler", "role.query", "quality_query", "role.observer", "quality_observer");

    private GenerationQualityKafka() { }

    public static void main(final String[] args) throws Exception {
        var report = JsonParser.parseString(Files.readString(Path.of(args[1]))).getAsJsonObject();
        var setup = new GenerationQualityKafka();
        var deployment = KafkaRpcDeployment.load(Path.of(args[0]));
        var client = deployment.clientProperties(OPTIONS);
        String bootstrap = client.get("bootstrap.servers").toString();
        int port = args.length >= 4 ? Integer.parseInt(args[3]) : 29492;
        int count = args.length >= 5 ? Integer.parseInt(args[4]) : 1;
        if (!Set.of(29492, 29592).contains(port) || count < 1 || count > 3
                || !bootstrap.equals("127.0.0.1:" + port)) throw new IllegalArgumentException("expected isolated benchmark broker");
        try (var admin = Admin.create(client)) {
            var nodes = admin.describeCluster().nodes().get(15, TimeUnit.SECONDS);
            if (nodes.size() != count || nodes.stream().anyMatch(node -> !"127.0.0.1".equals(node.host())
                    || node.port() < port || node.port() >= port + (port == 29592 ? 3 : 1))) {
                throw new IllegalStateException("unexpected Broker");
            }
            switch (args[2]) {
                case "prepare" -> setup.prepare(report, admin);
                case "offsets" -> offsets(report, admin);
                case "topics" -> System.out.println(admin.listTopics().names().get(10, TimeUnit.SECONDS).stream().sorted().toList());
                case "describe" -> {
                    System.out.println("cluster=" + admin.describeCluster().clusterId().get(10, TimeUnit.SECONDS));
                    var topics = report.getAsJsonArray("publications").asList().stream()
                            .map(item -> field(item.getAsJsonObject(), "topic")).toList();
                    var found = admin.describeTopics(topics).allTopicNames().get(10, TimeUnit.SECONDS);
                    for (var topic : topics) {
                        var parts = found.get(topic).partitions();
                        System.out.println("topic-partitions=" + parts.size());
                        for (var part : parts) {
                            System.out.println("replicas=" + part.replicas().size() + ";isr=" + part.isr().size());
                        }
                    }
                }
                default -> throw new IllegalArgumentException("unknown action");
            }
        }
    }

    private void prepare(final JsonObject report, final Admin admin) throws Exception {
        report.getAsJsonArray("serviceCalls").forEach(value -> call(value.getAsJsonObject()));
        if (report.has("oneWayMessages")) report.getAsJsonArray("oneWayMessages").forEach(value -> message(value.getAsJsonObject()));
        if (report.has("publications")) report.getAsJsonArray("publications").forEach(value -> value.getAsJsonObject()
                .getAsJsonArray("subscriptions").forEach(entry -> message(entry.getAsJsonObject())));
        var present = admin.listTopics().names().get(10, TimeUnit.SECONDS);
        var create = topics.stream().filter(name -> !present.contains(name)).map(name ->
                new NewTopic(name, 1, (short) 1).configs(Map.of("max.message.bytes", "262144", "retention.ms", "600000"))).toList();
        if (!create.isEmpty()) admin.createTopics(create).all().get(10, TimeUnit.SECONDS);
        admin.createAcls(acls).all().get(10, TimeUnit.SECONDS);
        System.out.println("TOPICS=" + topics.size() + " ACLS=" + acls.size());
    }

    private void call(final JsonObject call) {
        if (!field(call, "transport").equals("kafka")) return;
        String from = field(call, "source"), to = field(call, "target");
        String reply = field(call, "replyPrefix");
        String namespace = reply.substring(0, reply.length() - ".reply.".length() - from.length());
        ownedReply(namespace, from);
        ownedReply(namespace, to);
        grant(to, TOPIC, reply, true, SEND);
        if (call.has("requestTopicPrefix")) {
            String target = field(call, "requestTopicPrefix");
            grant(from, TOPIC, target, true, SEND);
            grant(to, TOPIC, target, true, OWN_TOPIC);
            grant(to, GROUP, field(call, "targetGroupPrefix"), true, RECEIVE);
        } else {
            String target = namespace + to + ".request";
            topics.add(target);
            grant(from, TOPIC, target, false, SEND);
            grant(to, TOPIC, target, false, RECEIVE);
            grant(to, GROUP, namespace + to + ".group.business", false, RECEIVE);
        }
    }

    private void ownedReply(final String namespace, final String role) {
        grant(role, TOPIC, namespace + role + ".reply.", true, OWN_TOPIC);
        grant(role, GROUP, namespace + role + ".group.", true, RECEIVE);
    }

    private void message(final JsonObject route) {
        if (!field(route, "transport").equals("kafka")) return;
        var topic = field(route, "topic");
        topics.add(topic);
        grant(field(route, "sourceService"), TOPIC, topic, false, SEND);
        grant(field(route, "targetService"), TOPIC, topic, false, RECEIVE);
        grant(field(route, "targetService"), GROUP, field(route, "group"), false, RECEIVE);
    }

    private void grant(final String role, final ResourceType type, final String name,
                       final boolean prefix, final AclOperation... operations) {
        if (!name.startsWith("zero.service.4721b79110c2937c.")) throw new IllegalArgumentException("unexpected resource scope");
        var account = users.get(role);
        if (account == null) throw new IllegalArgumentException("unexpected probe role");
        var resource = new ResourcePattern(type, name, prefix ? PatternType.PREFIXED : PatternType.LITERAL);
        for (var operation : operations) {
            acls.add(new AclBinding(resource, new AccessControlEntry("User:" + account, "*", operation, AclPermissionType.ALLOW)));
        }
    }

    private static void offsets(final JsonObject report, final Admin admin) throws Exception {
        for (var entry : report.getAsJsonArray("publications")) {
            var publish = entry.getAsJsonObject();
            String topic = field(publish, "topic");
            var partitions = admin.describeTopics(List.of(topic)).allTopicNames().get(10, TimeUnit.SECONDS).get(topic)
                    .partitions().stream().map(part -> new TopicPartition(topic, part.partition()))
                    .collect(Collectors.toMap(partition -> partition, ignored -> OffsetSpec.latest()));
            long end = admin.listOffsets(partitions).all().get(10, TimeUnit.SECONDS).values().stream()
                    .mapToLong(value -> value.offset()).sum();
            System.out.println("publication-end=" + end);
            for (var sub : publish.getAsJsonArray("subscriptions")) {
                var route = sub.getAsJsonObject();
                var offsets = admin.listConsumerGroupOffsets(field(route, "group")).partitionsToOffsetAndMetadata().get(10, TimeUnit.SECONDS);
                long progress = offsets.entrySet().stream().filter(offset -> partitions.containsKey(offset.getKey()))
                        .mapToLong(offset -> offset.getValue().offset()).sum();
                System.out.println(field(route, "targetService") + "=" + progress);
            }
        }
    }

    private static String field(final JsonObject object, final String key) {
        return object.get(key).getAsString();
    }
}
