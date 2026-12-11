/// 独立TCP客户端与有界帧读取；运行时不加载父checkout、不打印请求或秘密。
const serviceCapabilityClientFiles = <String, String>{
  'src/main/java/game/capabilities/CapabilityWire.java': _wire,
  'src/main/java/game/capabilities/CapabilityAcceptanceClient.java': _client,
};

const _wire = r'''package game.capabilities;

import com.google.gson.JsonObject;
import group.zn.zero.prototype.ServiceJson;
import group.zn.zero.prototype.ServiceProtocol;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.EOFException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.SocketException;
import java.nio.ByteBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import java.util.Objects;

/** 一连接一活动请求；ID=0异步通知最多保留16份，读/连接3秒，互通上限来自真实协议。 @author zn */
public final class CapabilityWire implements AutoCloseable {
    private final Socket socket;
    private final DataInputStream input;
    private final DataOutputStream output;
    private final ZeroBinaryFrameCodec codec = new ZeroBinaryFrameCodec(0, ServiceProtocol.TEXT_BYTES + 8);
    private final ArrayDeque<JsonObject> events = new ArrayDeque<>();
    private final String token;
    private long requestId;

    /** token只在客户端内存与认证帧存在，不输出；失败也释放精确自有socket。 */
    public CapabilityWire(final int port, final String token) throws Exception {
        this.token = Objects.requireNonNull(token); socket = new Socket();
        try {
            socket.connect(new InetSocketAddress("127.0.0.1", port), 3000); socket.setSoTimeout(3000);
            input = new DataInputStream(socket.getInputStream()); output = new DataOutputStream(socket.getOutputStream());
        } catch (Exception failure) {
            try { socket.close(); } catch (Exception cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }
    /** 严格按关联号读取响应，期间保留有界推送。 */
    public JsonObject call(final JsonObject request) throws Exception { return raw(request.toString(), token); }
    /** 负向协议/身份用例；调用方只传任务自有材料，不记录原文。 */
    public JsonObject raw(final String request, final String credential) throws Exception {
        var auth = new JsonObject(); auth.addProperty("token", credential);
        String prefix = auth.toString();
        String envelope = prefix.substring(0, prefix.length() - 1) + ",\"request\":" + request + "}";
        long id = ++requestId; byte[] bytes = codec.encode(ServiceProtocol.encode(id, envelope));
        output.writeInt(bytes.length); output.write(bytes); output.flush();
        for (int frames = 0; frames <= 16; frames++) {
            Received received = read();
            if (received.id() == id) return received.json();
            require(received.id() == 0 && events.size() < 16, "response-correlation-or-event-budget");
            events.addLast(received.json());
        }
        throw new IllegalStateException("response-starved-by-events");
    }
    /** 只读取推送；不把其他请求的响应误作快照。 */
    public JsonObject event() throws Exception {
        if (!events.isEmpty()) return events.removeFirst();
        Received received = read(); require(received.id() == 0, "expected-push-event"); return received.json();
    }
    /** 撤权后要求连接确实关闭；收到任意后续字节或仅超时均失败。 */
    public void closedWithoutPayload() throws Exception {
        require(events.isEmpty(), "queued-payload-after-revocation");
        try { require(input.read() == -1, "payload-after-revocation"); }
        catch (EOFException | SocketException closed) { return; }
    }
    private Received read() throws Exception {
        int length = input.readInt(); require(length > 8 && length <= ServiceProtocol.FRAME_BYTES - 4, "bounded-frame-length");
        byte[] bytes = input.readNBytes(length); require(bytes.length == length, "truncated-response");
        var frame = codec.decode(bytes);
        require(frame.protocolId() == 910001 && frame.protocolVersion() == 2 && frame.flags() == 0 && frame.extensionLength() == 0,
                "response-protocol");
        var buffer = ByteBuffer.wrap(frame.payload()); require(buffer.remaining() > 8, "response-payload-length");
        long id = buffer.getLong(); byte[] json = new byte[buffer.remaining()]; buffer.get(json);
        String decoded = StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(json)).toString();
        return new Received(id, ServiceJson.parse(decoded));
    }
    private static void require(final boolean condition, final String code) { if (!condition) throw new IllegalStateException(code); }
    /** 关闭客户端精确自有socket。 */
    @Override public void close() throws Exception { socket.close(); }
    /** 关联号与解析后的有界载荷；没有打印原帧的路径。 @author zn */
    private record Received(long id, JsonObject json) { }
}
''';

const _client = r'''package game.capabilities;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import group.zn.zero.prototype.ServiceJson;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;

/** 六能力真实独立TCP验收；只输出固定检查名，绝不输出token、摘要或原始请求。 @author zn */
public final class CapabilityAcceptanceClient {
    private CapabilityAcceptanceClient() { }
    /** 模式、端口、受保护材料路径；单次有限运行，无后台线程/自动重试。 */
    public static void main(final String[] args) throws Exception {
        require(args.length == 3 && Set.of("default", "custom", "reward-failure").contains(args[0]), "mode-port-material-required");
        int port = Integer.parseInt(args[1]); Map<String, String> tokens = tokens(Path.of(args[2]));
        boolean custom = "custom".equals(args[0]);
        try (var alice = new CapabilityWire(port, tokens.get("alice")); var bob = new CapabilityWire(port, tokens.get("bob"))) {
            if ("reward-failure".equals(args[0])) rewardFailure(alice, bob);
            else {
                protocol(port, tokens, alice);
                documents(alice, bob);
                chat(port, tokens, alice, bob);
                friends(alice, bob);
                rankings(alice);
                boss(port, tokens, alice, bob, custom);
                if (custom) revoke(port, tokens, alice, bob);
            }
        }
        System.out.println("CAPABILITY_ACCEPTANCE_OK " + args[0]);
    }
    private static Map<String, String> tokens(final Path path) throws Exception {
        byte[] bytes;
        try (var input = Files.newInputStream(path)) { bytes = input.readNBytes(4097); }
        require(bytes.length <= 4096, "client-material-budget");
        var result = new HashMap<String, String>();
        for (String line : new String(bytes, StandardCharsets.UTF_8).lines().toList()) {
            String[] fields = line.split("\t", -1);
            require(fields.length == 2 && fields[1].matches("[A-Za-z0-9_-]{43}")
                    && result.putIfAbsent(fields[0], fields[1]) == null, "invalid-client-material");
        }
        require(result.keySet().equals(Set.of("alice", "bob", "operator", "invalid")), "test-material-subjects");
        return Map.copyOf(result);
    }
    private static void protocol(final int port, final Map<String, String> tokens, final CapabilityWire alice) throws Exception {
        ok(alice.call(op("snapshot")));
        error(alice.raw("{\"operation\":\"snapshot\",\"operation\":\"snapshot\"}", tokens.get("alice")),
                "INVALID_OR_UNAUTHORIZED_REQUEST");
        error(alice.raw(op("snapshot").toString(), tokens.get("bob")), "INVALID_OR_UNAUTHORIZED_REQUEST");
        try (var invalid = new CapabilityWire(port, tokens.get("invalid"))) {
            error(invalid.call(op("snapshot")), "INVALID_OR_UNAUTHORIZED_REQUEST");
        }
        error(alice.call(op("snapshot", "owner", "bob")), "INVALID_OR_UNAUTHORIZED_REQUEST");
        error(alice.call(op("publish")), "OPERATION_NOT_SELECTED");
        var malformed = op("rankingTop", "rankingId", "r", "seasonId", "s"); malformed.addProperty("limit", 1);
        error(alice.call(malformed), "INVALID_REQUEST");
        error(alice.call(op("rankingTop", "rankingId", "r", "seasonId", "s", "limit", "01")), "INVALID_REQUEST");
        check("strict-json-authentication-connection-identity");
    }
    private static void documents(final CapabilityWire alice, final CapabilityWire bob) throws Exception {
        JsonObject create = document("create", "0", "doc-first", "Alice Town");
        JsonObject committed = ok(alice.call(create)); equal(committed, "version", "1");
        require(committed.equals(ok(alice.call(create))), "document-replay");
        error(alice.call(document("create", "0", "doc-first", "Changed")), "ZERO-DOCUMENT-IDEMPOTENCY-CONFLICT");
        error(alice.call(document("update", "2", "doc-stale", "Wrong")), "ZERO-DOCUMENT-VERSION-CONFLICT");
        error(bob.call(document("read", null, null, null)), "ZERO-DOCUMENT-NOT-FOUND");
        ok(bob.call(document("create", "0", "bob-doc", "Bob Town")));
        JsonObject injection = document("update", "1", "doc-owner", "Wrong");
        injection.getAsJsonObject("request").addProperty("owner", "bob");
        error(alice.call(injection), "ZERO-DOCUMENT-INVALID-REQUEST");
        JsonObject current = ok(alice.call(document("read", null, null, null)));
        equal(current, "version", "1"); equal(current.getAsJsonObject("document"), "name", "Alice Town");
        equal(ok(bob.call(document("read", null, null, null))).getAsJsonObject("document"), "name", "Bob Town");
        check("private-document-cas-replay-owner-rejection");
    }
    private static void chat(final int port, final Map<String, String> tokens,
            final CapabilityWire alice, final CapabilityWire bob) throws Exception {
        JsonObject subscribe = op("subscribe", "kind", "chat", "channel", "global");
        try (var listener = new CapabilityWire(port, tokens.get("alice"))) {
            ok(listener.call(subscribe)); watermark(listener.event(), "0");
            JsonObject send = op("chatSend", "channel", "global", "operationId", "chat-a", "text", "hello");
            JsonObject first = ok(alice.call(send)); equal(first.getAsJsonObject("message"), "sequence", "1");
            equal(first.getAsJsonObject("message"), "subject", "alice"); watermark(listener.event(), "1");
            require(first.get("message").equals(ok(alice.call(send)).get("message")), "chat-replay");
            error(alice.call(op("chatSend", "channel", "global", "operationId", "chat-a", "text", "different")),
                    "SOCIAL_IDEMPOTENCY_CONFLICT");
            JsonObject receipt = ok(alice.call(op("chatReceipt", "channel", "global", "epoch", text(first, "epoch"), "operationId", "chat-a")));
            equal(receipt, "status", "COMMITTED"); require(first.get("message").equals(receipt.get("message")), "chat-original-receipt");
            ok(bob.call(op("chatSend", "channel", "global", "operationId", "chat-b", "text", "reply")));
            watermark(listener.event(), "2");
        }
        try (var reconnect = new CapabilityWire(port, tokens.get("alice"))) {
            ok(reconnect.call(subscribe)); watermark(reconnect.event(), "2");
        }
        JsonObject history = ok(alice.call(op("chatHistory", "channel", "global", "afterSequence", "0", "limit", "10")));
        require(history.getAsJsonArray("messages").size() == 2 && !history.get("historyGap").getAsBoolean(), "chat-history-window");
        error(alice.call(op("chatSend", "channel", "global", "operationId", "chat-owner", "text", "x", "subject", "bob")), "INVALID_REQUEST");
        check("chat-send-history-original-receipt-watermark-reconnect");
    }
    private static void friends(final CapabilityWire alice, final CapabilityWire bob) throws Exception {
        JsonObject request = op("friendsRequest", "target", "bob", "expectedVersion", "0", "operationId", "friend-a");
        JsonObject first = ok(alice.call(request)); equal(first.getAsJsonObject("relationship"), "version", "1");
        require(first.equals(ok(alice.call(request))), "friend-request-replay");
        error(alice.call(op("friendsAccept", "target", "bob", "expectedVersion", "1", "operationId", "self-accept")), "SOCIAL_RELATION_STATE");
        JsonObject accept = op("friendsAccept", "target", "alice", "expectedVersion", "1", "operationId", "friend-b");
        JsonObject accepted = ok(bob.call(accept)); equal(accepted.getAsJsonObject("relationship"), "state", "ACCEPTED");
        equal(accepted.getAsJsonObject("relationship"), "version", "2"); require(accepted.equals(ok(bob.call(accept))), "friend-accept-replay");
        error(alice.call(op("friendsRemove", "target", "bob", "expectedVersion", "1", "operationId", "friend-stale")), "SOCIAL_VERSION_CONFLICT");
        JsonObject left = ok(alice.call(op("friendsList", "afterTarget", "", "limit", "10")));
        JsonObject right = ok(bob.call(op("friendsList", "afterTarget", "", "limit", "10")));
        require(left.get("relationships").equals(right.get("relationships")) && left.getAsJsonArray("relationships").size() == 1,
                "friend-two-sides-same-authoritative-record");
        JsonObject receipt = ok(alice.call(op("friendsReceipt", "epoch", text(first, "epoch"), "operationId", "friend-a")));
        equal(receipt, "status", "COMMITTED"); require(receipt.get("relationship").equals(first.get("relationship")), "friend-original-receipt");
        error(alice.call(op("friendsRequest", "target", "unknown", "expectedVersion", "0", "operationId", "friend-unknown")), "SOCIAL_FORBIDDEN");
        error(alice.call(op("friendsAccept", "target", "bob", "expectedVersion", "2", "operationId", "spoof", "subject", "bob")), "INVALID_REQUEST");
        check("friends-bilateral-cas-replay-authorization");
    }
    private static void rankings(final CapabilityWire alice) throws Exception {
        require(ok(alice.call(op("rankingTop", "rankingId", "r", "seasonId", "s", "limit", "10"))).getAsJsonArray("entries").isEmpty(), "initial-ranking-empty");
        require(ok(alice.call(op("rankingSelf", "rankingId", "r", "seasonId", "s"))).get("self").isJsonNull(), "initial-self-empty");
        error(alice.call(op("rankingSubmit", "rankingId", "r", "seasonId", "s", "score", "1000")), "OPERATION_NOT_SELECTED");
        error(alice.call(op("rankingSelf", "rankingId", "r", "seasonId", "s", "score", "1000")), "INVALID_REQUEST");
        check("ranking-readonly-no-client-score");
    }
    private static void boss(final int port, final Map<String, String> tokens, final CapabilityWire alice,
            final CapabilityWire bob, final boolean custom) throws Exception {
        try (var world = new CapabilityWire(port, tokens.get("alice")); var own = new CapabilityWire(port, tokens.get("alice"))) {
            ok(world.call(op("subscribe", "kind", "boss", "bossId", "world"))); bossEvent(world.event(), "0", "100000");
            ok(own.call(op("subscribe"))); equal(own.event(), "version", "0");
            JsonObject permit = ok(alice.call(op("bossIssue", "bossId", "world")));
            JsonObject other = ok(bob.call(op("bossIssue", "bossId", "world")));
            JsonObject submit = submission(permit, "boss-a");
            JsonObject damage = submit.deepCopy(); damage.addProperty("damage", "99999"); error(alice.call(damage), "INVALID_REQUEST");
            JsonObject malformed = submit.deepCopy(); malformed.getAsJsonArray("actions").get(0).getAsJsonObject().addProperty("sequence", "01");
            error(alice.call(malformed), "INVALID_REQUEST"); error(bob.call(submit), "ZERO-BOSS-FORBIDDEN");
            // 真实服务器经过时间；客户端elapsed只作为证据，不能替代服务器时钟。
            Thread.sleep(125);
            JsonObject first = ok(alice.call(submit)); JsonObject receipt = first.getAsJsonObject("receipt");
            String expectedDamage = custom ? "3" : "10"; String hp = custom ? "99997" : "99990";
            equal(receipt, "outcome", "COMMITTED"); equal(receipt, "damage", expectedDamage); equal(receipt, "version", "1");
            bossEvent(world.event(), "1", hp);
            JsonObject replay = ok(alice.call(submit)); require(receipt.equals(replay.get("receipt")), "boss-original-replay");
            equal(replay.getAsJsonObject("notification"), "status", "CURRENT_OR_NEWER");
            error(alice.call(submission(permit, "changed-key")), "ZERO-BOSS-ATTEMPT-CONSUMED");
            JsonObject stale = ok(bob.call(submission(other, "boss-stale"))).getAsJsonObject("receipt");
            equal(stale, "outcome", "REJECTED"); equal(stale, "rejection", "ZERO-BOSS-VERSION-CONFLICT");
            equal(ok(alice.call(op("bossSnapshot", "bossId", "world"))), "hp", hp);
            JsonObject queried = ok(alice.call(op("bossReceipt", "epoch", text(permit, "epoch"), "operationId", "boss-a")));
            equal(queried, "status", "COMMITTED"); require(receipt.equals(queried.get("receipt")), "boss-query-original");
            equal(ok(alice.call(op("bossReceipt", "epoch", "old-epoch", "operationId", "boss-a"))), "status", "UNKNOWN_EPOCH");
            if (custom) reward(alice, own, first, replay, receipt);
            else require(ok(alice.call(op("rankingSelf", "rankingId", "r", "seasonId", "s"))).get("self").isJsonNull(), "default-no-implicit-reward");
            JsonObject next = ok(bob.call(op("bossIssue", "bossId", "world"))); Thread.sleep(125);
            JsonObject nextResult = ok(bob.call(submission(next, "boss-b"))); equal(nextResult.getAsJsonObject("receipt"), "version", "2");
            bossEvent(world.event(), "2", custom ? "99994" : "99980");
            require(receipt.equals(ok(alice.call(op("bossReceipt", "epoch", text(permit, "epoch"), "operationId", "boss-a"))).get("receipt")),
                    "receipt-stays-original-after-newer-commit");
        }
        try (var reconnect = new CapabilityWire(port, tokens.get("alice"))) {
            ok(reconnect.call(op("subscribe", "kind", "boss", "bossId", "world")));
            bossEvent(reconnect.event(), "2", custom ? "99994" : "99980");
        }
        check("boss-authoritative-time-rules-cas-replay-receipt-epoch-reconnect");
    }
    private static void reward(final CapabilityWire alice, final CapabilityWire own, final JsonObject first,
            final JsonObject replay, final JsonObject receipt) throws Exception {
        JsonObject result = first.getAsJsonObject("reward"); equal(result, "rankingState", "COMMITTED"); equal(result, "score", "3");
        equal(replay.getAsJsonObject("reward"), "score", "3"); equal(replay.getAsJsonObject("reward"), "pushState", "CURRENT_OR_NEWER");
        JsonObject notification = payload(own.event()); equal(notification, "event", "worldReward"); equal(notification, "score", "3");
        equal(notification, "receiptId", text(receipt, "receiptId"));
        JsonObject self = ok(alice.call(op("rankingSelf", "rankingId", "r", "seasonId", "s"))).getAsJsonObject("self"); equal(self, "score", "3");
        JsonObject query = op("rankingReceipt", "epoch", text(result, "rankingEpoch"), "rankingId", "r", "seasonId", "s",
                "seasonSequence", "1", "sequence", text(result, "sequence"), "operationId", text(result, "operationId"));
        JsonObject recorded = ok(alice.call(query)); equal(recorded, "status", "COMMITTED"); equal(recorded.getAsJsonObject("entry"), "score", "3");
        JsonObject refreshed = ok(alice.call(op("refreshReward", "epoch", text(receipt, "epoch"), "operationId", text(receipt, "operationId"))));
        equal(refreshed.getAsJsonObject("reward"), "score", "3");
        equal(payload(ok(alice.call(op("snapshot")))), "score", "3");
        check("custom-validator-trusted-idempotent-ranking-own-notification");
    }
    private static void revoke(final int port, final Map<String, String> tokens,
            final CapabilityWire alice, final CapabilityWire bob) throws Exception {
        try (var chat = new CapabilityWire(port, tokens.get("alice")); var world = new CapabilityWire(port, tokens.get("alice"));
                var operator = new CapabilityWire(port, tokens.get("operator"))) {
            ok(chat.call(op("subscribe", "kind", "chat", "channel", "global"))); watermark(chat.event(), "2");
            ok(world.call(op("subscribe", "kind", "boss", "bossId", "world"))); bossEvent(world.event(), "2", "99994");
            error(alice.call(op("revokeChat")), "FORBIDDEN");
            error(alice.call(op("revokeBoss", "role", "operator")), "INVALID_OR_UNAUTHORIZED_REQUEST");
            ok(operator.call(op("revokeChat"))); ok(operator.call(op("revokeBoss")));
            error(alice.call(op("chatHistory", "channel", "global", "afterSequence", "0", "limit", "1")), "SOCIAL_FORBIDDEN");
            error(alice.call(op("bossSnapshot", "bossId", "world")), "ZERO-BOSS-FORBIDDEN");
            ok(bob.call(op("chatSend", "channel", "global", "operationId", "after-revoke", "text", "hidden")));
            JsonObject permit = ok(bob.call(op("bossIssue", "bossId", "world"))); Thread.sleep(125);
            equal(ok(bob.call(submission(permit, "after-revoke"))).getAsJsonObject("receipt"), "version", "3");
            chat.closedWithoutPayload(); world.closedWithoutPayload();
        }
        check("dynamic-chat-boss-revocation-closes-without-payload");
    }
    private static void rewardFailure(final CapabilityWire alice, final CapabilityWire bob) throws Exception {
        // 全榜收据预算1：第一个奖励占满；第二个Boss提交仍成功，排行明确拒绝且无私有推送。
        JsonObject a = ok(alice.call(op("bossIssue", "bossId", "world"))); Thread.sleep(125);
        equal(ok(alice.call(submission(a, "reward-one"))).getAsJsonObject("reward"), "rankingState", "COMMITTED");
        JsonObject b = ok(bob.call(op("bossIssue", "bossId", "world"))); Thread.sleep(125);
        JsonObject command = submission(b, "reward-two"); JsonObject failed = bob.call(command);
        error(failed, "BOSS_COMMITTED_REWARD_FAILED"); require(failed.get("committed").getAsBoolean(), "boss-commit-not-hidden-by-reward-failure");
        JsonObject result = failed.getAsJsonObject("result"); JsonObject receipt = result.getAsJsonObject("receipt");
        equal(receipt, "outcome", "COMMITTED"); equal(receipt, "version", "2"); equal(receipt, "hp", "99994");
        JsonObject reward = result.getAsJsonObject("reward"); equal(reward, "rankingState", "REJECTED_BEFORE_COMMIT");
        equal(reward, "rankingErrorCode", "RANKING_IDEMPOTENCY_CAPACITY_EXCEEDED");
        equal(reward, "pushState", "NOT_ATTEMPTED");
        JsonObject lookup = ok(bob.call(op("bossReceipt", "epoch", text(b, "epoch"), "operationId", "reward-two")));
        equal(lookup, "status", "COMMITTED"); require(receipt.equals(lookup.get("receipt")), "partial-original-boss-receipt");
        JsonObject ranking = ok(bob.call(op("rankingReceipt", "epoch", text(reward, "rankingEpoch"), "rankingId", "r", "seasonId", "s",
                "seasonSequence", "1", "sequence", "2", "operationId", text(reward, "operationId"))));
        equal(ranking, "status", "NOT_RECORDED"); equal(ok(bob.call(op("snapshot"))), "version", "0");
        JsonObject replay = bob.call(command); error(replay, "BOSS_COMMITTED_REWARD_FAILED");
        require(receipt.equals(replay.getAsJsonObject("result").get("receipt")), "partial-replay-does-not-rededuct");
        equal(replay.getAsJsonObject("result").getAsJsonObject("reward"), "rankingState", "REJECTED_BEFORE_COMMIT");
        equal(replay.getAsJsonObject("result").getAsJsonObject("reward"), "rankingErrorCode", "RANKING_IDEMPOTENCY_CAPACITY_EXCEEDED");
        equal(ok(bob.call(op("bossSnapshot", "bossId", "world"))), "hp", "99994");
        equal(ok(alice.call(op("rankingSelf", "rankingId", "r", "seasonId", "s"))).getAsJsonObject("self"), "score", "3");
        require(ok(bob.call(op("rankingSelf", "rankingId", "r", "seasonId", "s"))).get("self").isJsonNull(), "rejected-reward-no-score");
        check("committed-boss-reward-budget-failure-explicit-query-no-rededuct");
    }
    private static JsonObject submission(final JsonObject permit, final String id) {
        var request = op("bossSubmit", "epoch", text(permit, "epoch"), "attemptId", text(permit, "attemptId"),
                "operationId", id, "expectedVersion", text(permit, "bossVersion"));
        var action = new JsonObject(); action.addProperty("sequence", "1"); action.addProperty("actionId", "strike"); action.addProperty("elapsedMillis", "100");
        var actions = new JsonArray(); actions.add(action); request.add("actions", actions); return request;
    }
    private static JsonObject document(final String operation, final String version, final String id, final String name) {
        var body = op(operation, "key", "profile");
        if (version != null) { body.addProperty("expectedVersion", version); body.addProperty("operationId", id); }
        if (name != null) { var value = new JsonObject(); value.addProperty("name", name); body.add("document", value); }
        var wrapper = op("userData"); wrapper.add("request", body); return wrapper;
    }
    private static JsonObject op(final String name, final String... fields) {
        require(fields.length % 2 == 0, "test-fields"); var result = new JsonObject(); result.addProperty("operation", name);
        for (int i = 0; i < fields.length; i += 2) result.addProperty(fields[i], fields[i + 1]); return result;
    }
    private static JsonObject ok(final JsonObject response) {
        require(response.has("ok") && response.get("ok").getAsBoolean() && response.has("result") && response.get("result").isJsonObject(), "expected-success");
        return response.getAsJsonObject("result");
    }
    private static void error(final JsonObject response, final String code) {
        require(response.has("ok") && !response.get("ok").getAsBoolean() && response.has("errorCode") && code.equals(text(response, "errorCode")), "expected-" + code);
    }
    private static JsonObject payload(final JsonObject event) {
        return ServiceJson.parse(new String(Base64.getDecoder().decode(text(event, "payloadBase64")), StandardCharsets.UTF_8));
    }
    private static void watermark(final JsonObject event, final String version) {
        equal(event, "event", "snapshot"); equal(event, "version", version); equal(payload(event), "channel", "global"); equal(payload(event), "lastSequence", version);
    }
    private static void bossEvent(final JsonObject event, final String version, final String hp) {
        equal(event, "event", "snapshot"); equal(event, "version", version); JsonObject value = payload(event);
        equal(value, "bossId", "world"); equal(value, "version", version); equal(value, "hp", hp);
    }
    private static String text(final JsonObject object, final String key) { return ServiceJson.string(object, key); }
    private static void equal(final JsonObject object, final String key, final String expected) { require(expected.equals(text(object, key)), "field-" + key); }
    private static void require(final boolean condition, final String code) { if (!condition) throw new IllegalStateException(code); }
    private static void check(final String label) { System.out.println("CHECK_OK " + label); }
}
''';
