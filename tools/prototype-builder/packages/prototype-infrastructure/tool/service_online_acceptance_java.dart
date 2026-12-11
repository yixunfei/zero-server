/// 真实用户扩展与独立 TCP 验收程序；不复制组合根或认证/存储生命周期胶水。
const serviceOnlineUserFiles = <String, String>{
  'src/main/java/game/town/TownBusiness.java': _business,
  'src/main/java/game/town/TownApplication.java': _application,
  'src/main/java/game/town/TownAcceptanceClient.java': _client,
};

const _business = r'''package game.town;

import com.google.gson.JsonObject;
import group.zn.zero.prototype.ServiceBusiness;
import group.zn.zero.prototype.ServiceJson;
import group.zn.zero.prototype.ServiceResources;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.Set;
import java.util.regex.Pattern;

/** 小镇显示名规则；借用组合根资源，无自建store、认证、线程或监听。 @author zn */
public final class TownBusiness implements ServiceBusiness {
    private static final Pattern NAME = Pattern.compile("[A-Za-z][A-Za-z0-9 _-]{2,23}");
    private final ServiceResources resources;
    /** 框架拥有资源；业务只借用，进程内同步防止通知版本倒退。 */
    public TownBusiness(final ServiceResources resources) { this.resources = java.util.Objects.requireNonNull(resources); }
    /** 写与推送不是事务；通知失败后查询资料/快照，修复条件后仅重新发布通知。 */
    @Override public synchronized JsonObject execute(final String subject, final JsonObject request) {
        String operation = ServiceJson.string(request, "operation");
        if ("snapshot".equals(operation) && request.keySet().equals(Set.of("operation"))) {
            var current = resources.topics().snapshot(ServiceResources.topic(subject));
            var result = new JsonObject(); result.addProperty("version", Long.toString(current.version()));
            result.addProperty("payloadBase64", java.util.Base64.getEncoder().encodeToString(current.payload()));
            return ServiceJson.success(result);
        }
        if ("profile".equals(operation) && request.keySet().equals(Set.of("operation"))) {
            return ServiceJson.success(read(subject));
        }
        if ("refreshNotification".equals(operation) && request.keySet().equals(Set.of("operation"))) {
            return notifyCommitted(subject, read(subject));
        }
        if (!"setDisplayName".equals(operation) ||
                !request.keySet().equals(Set.of("operation", "displayName", "expectedVersion", "operationId"))) {
            throw new IllegalArgumentException("INVALID_PROFILE_REQUEST");
        }
        String name = ServiceJson.string(request, "displayName");
        if (!NAME.matcher(name).matches() || !name.equals(name.strip())) throw new IllegalArgumentException("INVALID_DISPLAY_NAME");
        String version = ServiceJson.string(request, "expectedVersion");
        var command = new JsonObject(); command.addProperty("key", "profile");
        command.addProperty("operation", "0".equals(version) ? "create" : "update");
        command.addProperty("expectedVersion", version);
        command.addProperty("operationId", ServiceJson.string(request, "operationId"));
        var document = new JsonObject(); document.addProperty("displayName", name); command.add("document", document);
        return notifyCommitted(subject, resources.documents().execute(subject, command.toString()));
    }
    private JsonObject read(final String subject) {
        return resources.documents().execute(subject, "{\"operation\":\"read\",\"key\":\"profile\"}");
    }
    private JsonObject notifyCommitted(final String subject, final JsonObject committed) {
        String topic = ServiceResources.topic(subject);
        var notification = new JsonObject(); notification.addProperty("event", "profileChanged");
        notification.addProperty("documentVersion", committed.get("version").getAsString());
        notification.add("profile", committed.getAsJsonObject("document").deepCopy());
        byte[] bytes = notification.toString().getBytes(StandardCharsets.UTF_8);
        try {
            var current = resources.topics().snapshot(topic);
            if (!Arrays.equals(current.payload(), bytes) && !resources.topics().publish(topic, current.version(), bytes).applied()) {
                throw new IllegalStateException("notification CAS conflict");
            }
            var result = ServiceJson.success(committed); result.addProperty("notificationState", "accepted");
            return result;
        } catch (RuntimeException failure) {
            var result = ServiceJson.error("DOCUMENT_COMMITTED_NOTIFICATION_FAILED");
            result.addProperty("documentCommitted", true);
            result.addProperty("documentVersion", committed.get("version").getAsString());
            result.addProperty("recovery", "query profile and snapshot; refreshNotification after correcting notification failure");
            return result;
        }
    }
}
''';

const _application = r'''package game.town;

import group.zn.zero.prototype.ServiceApplication;
import group.zn.zero.prototype.ServiceSettings;
import group.zn.zero.net.ServerType;
import java.nio.file.Path;

/** 用户入口仅替换业务工厂；监听、身份、资源配置、回滚与关闭继续由生成组合根拥有。 @author zn */
public final class TownApplication {
    private TownApplication() { }
    /** 唯一参数为外部配置文件路径；stdin一行请求正常关闭，不输出凭据或业务载荷。 */
    public static void main(final String[] args) throws Exception {
        if (args.length != 1) throw new IllegalArgumentException("one configuration path required");
        try (var app = new ServiceApplication(ServiceSettings.load(Path.of(args[0])), ignored -> TownBusiness::new)) {
            var hook = new Thread(app::close, "town-shutdown"); Runtime.getRuntime().addShutdownHook(hook);
            try {
                for (var spec : ServiceApplication.SERVICES) {
                    System.out.println("SERVICE_READY " + spec.id() + " tcp=" + app.port(spec.id(), ServerType.TCP)
                            + " websocket=" + app.port(spec.id(), ServerType.WEBSOCKET));
                }
                System.out.flush(); System.in.read();
            } finally { Runtime.getRuntime().removeShutdownHook(hook); }
        }
        System.out.println("TOWN_CLOSED");
    }
}
''';

const _client = r'''package game.town;

import com.google.gson.JsonObject;
import group.zn.zero.prototype.ServiceJson;
import group.zn.zero.prototype.ServiceProtocol;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayDeque;
import java.util.Base64;
import java.util.HashMap;
import java.util.Map;

/** 独立 JVM 的真实 TCP 客户端；关联号0为推送，响应按正关联号匹配，队列和等待有界。 @author zn */
public final class TownAcceptanceClient {
    private TownAcceptanceClient() { }
    /** 参数只含模式、端口和受保护身份文件路径，原始token/摘要不输出。 */
    public static void main(final String[] args) throws Exception {
        if (args.length != 3) throw new IllegalArgumentException("mode port protected-token-file required");
        int port = Integer.parseInt(args[1]); var tokens = new HashMap<String, String>();
        for (String line : Files.readAllLines(Path.of(args[2]), StandardCharsets.UTF_8)) {
            String[] fields = line.split("\t", -1);
            require(fields.length == 2 && tokens.putIfAbsent(fields[0], fields[1]) == null, "invalid-client-material");
        }
        require(tokens.size() == 2, "two-test-subjects-required");
        switch (args[0]) {
            case "default" -> defaults(port, tokens);
            case "capacity" -> capacity(port, tokens);
            case "custom" -> custom(port, tokens);
            case "notification-failure" -> notificationFailure(port, tokens);
            default -> throw new IllegalArgumentException("unknown scenario");
        }
        System.out.println("ONLINE_ACCEPTANCE_OK " + args[0]);
    }

    private static void defaults(final int port, final Map<String, String> tokens) throws Exception {
        try (var alice = new Wire(port, tokens.get("alice")); var bob = new Wire(port, tokens.get("bob"))) {
            var initial = data("create", "town", "0", "first", "Alice Town");
            assertVersion(ok(alice.call(initial)), "1");
            assertVersion(ok(alice.call(initial)), "1");
            error(alice.call(data("create", "town", "0", "first", "Changed Town")), "ZERO-DOCUMENT-IDEMPOTENCY-CONFLICT");
            error(alice.call(data("update", "town", "2", "stale", "Stale Town")), "ZERO-DOCUMENT-VERSION-CONFLICT");
            error(bob.call(data("read", "town", null, null, null)), "ZERO-DOCUMENT-NOT-FOUND");
            ok(bob.call(data("create", "town", "0", "bob-create", "Bob Town")));
            var injected = data("update", "town", "1", "injected", "Wrong Town");
            injected.getAsJsonObject("request").addProperty("owner", "bob");
            error(alice.call(injected), "ZERO-DOCUMENT-INVALID-REQUEST");
            assertName(ok(alice.call(data("read", "town", null, null, null))), "Alice Town", "1");
            assertName(ok(bob.call(data("read", "town", null, null, null))), "Bob Town", "1");
            ok(alice.call(operation("subscribe"))); require("0".equals(alice.event().get("version").getAsString()), "initial-push-version");
            error(alice.call(operation("publish")), "OPERATION_NOT_SELECTED");
            require("0".equals(ok(alice.call(operation("snapshot"))).get("version").getAsString()), "client-cannot-publish");
            error(alice.callWithToken(operation("snapshot"), tokens.get("bob")), "INVALID_OR_UNAUTHORIZED_REQUEST");
        }
        try (var invalid = new Wire(port, "x".repeat(43))) {
            error(invalid.call(operation("snapshot")), "INVALID_OR_UNAUTHORIZED_REQUEST");
        }
    }

    private static void capacity(final int port, final Map<String, String> tokens) throws Exception {
        try (var alice = new Wire(port, tokens.get("alice")); var bob = new Wire(port, tokens.get("bob"))) {
            for (int i = 0; i < 100; i++) {
                var owner = i % 2 == 0 ? alice : bob;
                assertVersion(ok(owner.call(data("create", "record." + i, "0", "create." + i, "Capacity Town"))), "1");
            }
            error(alice.call(data("create", "overflow", "0", "extra", "Extra Town")), "ZERO-DOCUMENT-WRITE-UNKNOWN");
            error(alice.call(data("read", "overflow", null, null, null)), "ZERO-DOCUMENT-NOT-FOUND");
            assertVersion(ok(alice.call(data("delete", "record.0", "1", "delete", null))), "2");
            error(alice.call(data("create", "afterTombstone", "0", "extra2", "Extra Town")), "ZERO-DOCUMENT-WRITE-UNKNOWN");
            error(alice.call(data("read", "afterTombstone", null, null, null)), "ZERO-DOCUMENT-NOT-FOUND");
            assertVersion(ok(bob.call(data("update", "record.1", "1", "update-full", "Changed Town"))), "2");
            assertName(ok(alice.call(data("read", "record.2", null, null, null))), "Capacity Town", "1");
        }
    }

    private static void custom(final int port, final Map<String, String> tokens) throws Exception {
        try (var alice = new Wire(port, tokens.get("alice")); var bob = new Wire(port, tokens.get("bob"))) {
            ok(alice.call(operation("subscribe"))); require("0".equals(alice.event().get("version").getAsString()), "fresh-subscription");
            var create = change("Alice Town", "0", "create-profile");
            assertVersion(ok(alice.call(create)), "1"); assertNotification(alice.event(), "Alice Town", "1");
            assertVersion(ok(alice.call(create)), "1");
            require("1".equals(ok(alice.call(operation("snapshot"))).get("version").getAsString()), "duplicate-does-not-republish");
            error(alice.call(change("Changed Town", "0", "create-profile")), "ZERO-DOCUMENT-IDEMPOTENCY-CONFLICT");
            error(alice.call(change("Stale Town", "2", "stale")), "ZERO-DOCUMENT-VERSION-CONFLICT");
            error(alice.call(change("<bad>", "1", "invalid")), "INVALID_OR_UNAUTHORIZED_REQUEST");
            var injected = change("Wrong Town", "1", "owner-injection"); injected.addProperty("owner", "bob");
            error(alice.call(injected), "INVALID_OR_UNAUTHORIZED_REQUEST");
            error(alice.call(operation("publish")), "INVALID_OR_UNAUTHORIZED_REQUEST");
            error(bob.call(operation("profile")), "ZERO-DOCUMENT-NOT-FOUND");
            assertName(ok(alice.call(operation("profile"))), "Alice Town", "1");
            assertVersion(ok(bob.call(change("Bob Town", "0", "bob-create"))), "1");
            assertName(ok(bob.call(operation("profile"))), "Bob Town", "1");
            assertVersion(ok(alice.call(change("Updated Town", "1", "update"))), "2");
            assertNotification(alice.event(), "Updated Town", "2");
            ok(alice.call(operation("refreshNotification")));
            require("2".equals(ok(alice.call(operation("snapshot"))).get("version").getAsString()), "refresh-only-no-write-or-republish");
        }
        try (var reconnect = new Wire(port, tokens.get("alice"))) {
            ok(reconnect.call(operation("subscribe"))); assertNotification(reconnect.event(), "Updated Town", "2");
            assertName(ok(reconnect.call(operation("profile"))), "Updated Town", "2");
        }
    }

    private static void notificationFailure(final int port, final Map<String, String> tokens) throws Exception {
        try (var alice = new Wire(port, tokens.get("alice"))) {
            var result = alice.call(change("Committed Town", "0", "committed"));
            error(result, "DOCUMENT_COMMITTED_NOTIFICATION_FAILED");
            require(result.get("documentCommitted").getAsBoolean(), "committed-result-explicit");
            assertName(ok(alice.call(operation("profile"))), "Committed Town", "1");
            require("0".equals(ok(alice.call(operation("snapshot"))).get("version").getAsString()), "failed-publish-keeps-prior-snapshot");
            error(alice.call(operation("refreshNotification")), "DOCUMENT_COMMITTED_NOTIFICATION_FAILED");
            assertName(ok(alice.call(operation("profile"))), "Committed Town", "1");
        }
    }

    private static JsonObject operation(final String operation) { var r = new JsonObject(); r.addProperty("operation", operation); return r; }
    private static JsonObject change(final String name, final String version, final String id) {
        var r = operation("setDisplayName"); r.addProperty("displayName", name);
        r.addProperty("expectedVersion", version); r.addProperty("operationId", id); return r;
    }
    private static JsonObject data(final String operation, final String key, final String version, final String id, final String name) {
        var body = operation(operation); body.addProperty("key", key);
        if (version != null) { body.addProperty("expectedVersion", version); body.addProperty("operationId", id); }
        if (name != null) { var document = new JsonObject(); document.addProperty("displayName", name); body.add("document", document); }
        var result = operation("userData"); result.add("request", body); return result;
    }
    private static JsonObject ok(final JsonObject result) {
        require(result.has("ok") && result.get("ok").getAsBoolean() && result.get("result").isJsonObject(), "expected-success");
        return result.getAsJsonObject("result");
    }
    private static void error(final JsonObject result, final String code) {
        require(result.has("ok") && !result.get("ok").getAsBoolean() && code.equals(result.get("errorCode").getAsString()), "expected-error-" + code);
    }
    private static void assertVersion(final JsonObject result, final String version) { require(version.equals(result.get("version").getAsString()), "document-version"); }
    private static void assertName(final JsonObject result, final String name, final String version) {
        assertVersion(result, version); require(name.equals(result.getAsJsonObject("document").get("displayName").getAsString()), "document-display-name");
        require(!result.has("id") && !result.has("owner"), "private-storage-key-hidden");
    }
    private static void assertNotification(final JsonObject event, final String name, final String documentVersion) {
        require("snapshot".equals(event.get("event").getAsString()), "snapshot-event-required");
        var payload = ServiceJson.parse(new String(Base64.getDecoder().decode(event.get("payloadBase64").getAsString()), StandardCharsets.UTF_8));
        require("profileChanged".equals(payload.get("event").getAsString()) && documentVersion.equals(payload.get("documentVersion").getAsString()) &&
                name.equals(payload.getAsJsonObject("profile").get("displayName").getAsString()), "authoritative-notification-content");
    }
    private static void require(final boolean condition, final String label) { if (!condition) throw new IllegalStateException(label); }

    /** 每次只有一个活动请求；推送可先于响应到达，最多保留16份事件。 @author zn */
    private static final class Wire implements AutoCloseable {
        private final Socket socket = new Socket();
        private final DataInputStream input;
        private final DataOutputStream output;
        private final ZeroBinaryFrameCodec codec = new ZeroBinaryFrameCodec(0, ServiceProtocol.TEXT_BYTES + 8);
        private final ArrayDeque<JsonObject> events = new ArrayDeque<>();
        private final String token;
        private long requestId;
        private Wire(final int port, final String token) throws Exception {
            this.token = java.util.Objects.requireNonNull(token);
            socket.connect(new InetSocketAddress("127.0.0.1", port), 3000); socket.setSoTimeout(3000);
            input = new DataInputStream(socket.getInputStream()); output = new DataOutputStream(socket.getOutputStream());
        }
        private JsonObject call(final JsonObject request) throws Exception { return callWithToken(request, token); }
        private JsonObject callWithToken(final JsonObject request, final String credential) throws Exception {
            var envelope = new JsonObject(); envelope.addProperty("token", credential); envelope.add("request", request);
            long id = ++requestId; byte[] bytes = codec.encode(ServiceProtocol.encode(id, envelope.toString()));
            output.writeInt(bytes.length); output.write(bytes); output.flush();
            for (int frames = 0; frames <= 16; frames++) {
                var received = read();
                if (received.id() == id) return received.json();
                require(received.id() == 0 && events.size() < 16, "unexpected-response-or-event-overflow");
                events.addLast(received.json());
            }
            throw new IllegalStateException("response-starved-by-events");
        }
        private JsonObject event() throws Exception {
            if (!events.isEmpty()) return events.removeFirst();
            var received = read(); require(received.id() == 0, "expected-push-event"); return received.json();
        }
        private Received read() throws Exception {
            int length = input.readInt(); require(length > 8 && length <= ServiceProtocol.FRAME_BYTES - 4, "bounded-frame-length");
            byte[] bytes = input.readNBytes(length); require(bytes.length == length, "truncated-response");
            var frame = codec.decode(bytes);
            require(frame.protocolId() == 910001 && frame.protocolVersion() == 2 && frame.flags() == 0 && frame.extensionLength() == 0, "response-protocol");
            var buffer = ByteBuffer.wrap(frame.payload()); require(buffer.remaining() > 8, "response-payload-length");
            long id = buffer.getLong(); byte[] json = new byte[buffer.remaining()]; buffer.get(json);
            return new Received(id, ServiceJson.parse(new String(json, StandardCharsets.UTF_8)));
        }
        @Override public void close() throws Exception { socket.close(); }
    }
    /** 消息关联与业务载荷，绝不打印原始帧。 @author zn */
    private record Received(long id, JsonObject json) { }
}
''';
