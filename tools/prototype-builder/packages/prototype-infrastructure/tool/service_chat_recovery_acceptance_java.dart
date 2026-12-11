/// One finite independent TCP fixture. Server ownership/protocol are unchanged.
const serviceChatRecoveryClientJava = r'''package game.capabilities;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import group.zn.zero.prototype.ServiceJson;
import group.zn.zero.prototype.ServiceSettings;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;

/** Two authenticated subjects, a real offline gap, and a fresh subscription. */
public final class ChatHistoryRecoveryClient {
    private String stage = "configuration";
    private int connects;
    private int writes;
    private int histories;
    private int subscriptions;
    private ChatHistoryRecoveryClient() { }

    /** Numeric port and paths only. Never log request, token, or exception text. */
    public static void main(final String[] args) {
        var run = new ChatHistoryRecoveryClient();
        try {
            require(args.length == 4, "port-material-config-service-required");
            run.execute(Integer.parseInt(args[0]), Path.of(args[1]), Path.of(args[2]), args[3]);
        } catch (Throwable failure) {
            System.err.println("CHAT_RECOVERY_FAILED " + run.stage + " " + failure.getClass().getSimpleName());
            System.exit(2);
        }
    }

    private void execute(final int port, final Path material, final Path config, final String service) throws Exception {
        var settings = ServiceSettings.load(config);
        require(settings.number(service + ".runtime.chat.maxMessagesPerChannel") == 3, "window-three");
        require(settings.number(service + ".runtime.chat.maxQueryMessages") == 3, "query-three");
        require(settings.number(service + ".runtime.chat.maxMessagesTotal") == 1600, "total-budget");
        require(settings.number(service + ".runtime.chat.maxMessageBytes") == 1024, "message-budget");
        require(settings.number(service + ".runtime.chat.maxWindowBytesPerChannel") == 102400, "byte-window-budget");
        require(settings.number(service + ".runtime.chat.maxSendsPerWindow") == 20, "unchanged-rate-budget");
        require(settings.number(service + ".runtime.chat.rateWindowMillis") == 1000, "unchanged-rate-window");
        Map<String, String> tokens = tokens(material);
        check("effective-window-three-with-unchanged-rate-and-byte-budgets");
        stage = "two-subject-subscriptions";
        try (var bob = connect(port, tokens.get("bob"))) {
            String epoch;
            String saved;
            try (var alice = connect(port, tokens.get("alice"))) {
                epoch = subscribe(alice, null, "0", "0");
                subscribe(bob, epoch, "0", "0");
                check("both-authenticated-subjects-subscribed");
                stage = "record-watermark-one";
                send(bob, "seed", "seed", 1, epoch);
                watermark(bob.event(), epoch, "1", "1");
                JsonObject observed = watermark(alice.event(), epoch, "1", "1");
                saved = string(observed, "lastSequence");
                require("1".equals(saved), "recorded-watermark-one");
            }
            // No other alice connection exists. New writes happen after its socket close.
            stage = "offline-four-new-commits";
            for (int index = 1; index <= 4; index++) {
                int sequence = index + 1;
                send(bob, "offline-" + index, "offline-" + index, sequence, epoch);
                watermark(bob.event(), epoch, Integer.toString(Math.max(1, sequence - 2)), Integer.toString(sequence));
            }
            check("offline-period-committed-window-plus-one-without-retry");
            stage = "new-alice-connection-current-snapshot";
            try (var recovered = connect(port, tokens.get("alice"))) {
                subscribe(recovered, epoch, "3", "5");
                check("reconnected-subscription-current-epoch-first-three-last-five");
                stage = "old-watermark-gap";
                history(recovered, epoch, saved, true);
                check("old-watermark-one-gap-true-exact-retained-three-four-five");
                stage = "adjacent-boundary";
                history(recovered, epoch, "2", false);
                check("watermark-two-gap-false-same-retained-window");
            }
        }
        require(connects == 3 && writes == 5 && histories == 2 && subscriptions == 3, "finite-counts");
        System.out.println("CHAT_RECOVERY_OBSERVED saved=1 first=3 last=5 missing=2 gap=true historyComplete=false");
        System.out.println("CHAT_RECOVERY_COUNTS connects=3 subscriptions=3 writes=5 histories=2 maxClientConnections=2");
        check("all-owned-client-sockets-closed");
        System.out.println("CHAT_RECOVERY_OK requirement.1.acceptance.positive recovery");
    }

    private CapabilityWire connect(final int port, final String token) throws Exception {
        connects++; return new CapabilityWire(port, token);
    }

    private String subscribe(final CapabilityWire wire, final String epoch, final String first, final String last) throws Exception {
        JsonObject result = success(wire.call(request("subscribe", "kind", "chat", "channel", "global")));
        keys(result, "subscribed"); bool(result, "subscribed", true); subscriptions++;
        return string(watermark(wire.event(), epoch, first, last), "epoch");
    }

    private void send(final CapabilityWire wire, final String operationId, final String text,
            final int sequence, final String epoch) throws Exception {
        JsonObject result = success(wire.call(request("chatSend", "channel", "global", "operationId", operationId, "text", text)));
        keys(result, "epoch", "message", "notification"); equal(result, "epoch", epoch);
        message(result.getAsJsonObject("message"), sequence, text);
        var notification = result.getAsJsonObject("notification");
        keys(notification, "status", "version", "acceptedSubscribers", "disconnectedSubscribers");
        equal(notification, "status", "PUBLISHED"); equal(notification, "version", Integer.toString(sequence));
        decimal(notification, "acceptedSubscribers"); decimal(notification, "disconnectedSubscribers");
        writes++;
    }

    private void history(final CapabilityWire wire, final String epoch, final String after, final boolean gap) throws Exception {
        JsonObject result = success(wire.call(request("chatHistory", "channel", "global", "afterSequence", after, "limit", "3")));
        keys(result, "epoch", "channel", "firstSequence", "lastSequence", "historyGap", "messages", "nextAfterSequence", "hasMore");
        equal(result, "epoch", epoch); equal(result, "channel", "global");
        equal(result, "firstSequence", "3"); equal(result, "lastSequence", "5");
        equal(result, "nextAfterSequence", "5"); bool(result, "historyGap", gap); bool(result, "hasMore", false);
        require(result.get("messages").isJsonArray(), "messages-array");
        JsonArray messages = result.getAsJsonArray("messages"); require(messages.size() == 3, "exact-retained-window");
        for (int index = 0; index < 3; index++) {
            require(messages.get(index).isJsonObject(), "message-object");
            message(messages.get(index).getAsJsonObject(), index + 3, "offline-" + (index + 2));
        }
        histories++;
    }

    private static JsonObject watermark(final JsonObject event, final String epoch, final String first, final String last) throws Exception {
        keys(event, "event", "version", "payloadBase64"); equal(event, "event", "snapshot"); equal(event, "version", last);
        String encoded = string(event, "payloadBase64"); require(encoded.length() <= 4096, "watermark-budget");
        byte[] bytes = Base64.getDecoder().decode(encoded); require(bytes.length <= 3072, "watermark-byte-budget");
        require(Base64.getEncoder().encodeToString(bytes).equals(encoded), "canonical-base64");
        JsonObject value = ServiceJson.parse(StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString());
        keys(value, "epoch", "channel", "firstSequence", "lastSequence");
        String observed = string(value, "epoch");
        require(observed.matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}"), "epoch-shape");
        if (epoch != null) require(epoch.equals(observed), "owner-epoch-changed");
        equal(value, "channel", "global"); equal(value, "firstSequence", first); equal(value, "lastSequence", last);
        return value;
    }

    private static void message(final JsonObject value, final int sequence, final String text) {
        keys(value, "sequence", "subject", "text"); equal(value, "sequence", Integer.toString(sequence));
        equal(value, "subject", "bob"); equal(value, "text", text);
    }
    private static JsonObject success(final JsonObject value) {
        keys(value, "ok", "result"); bool(value, "ok", true);
        require(value.get("result").isJsonObject(), "result-object"); return value.getAsJsonObject("result");
    }
    private static void bool(final JsonObject value, final String key, final boolean expected) {
        require(value.has(key) && value.get(key).isJsonPrimitive() && value.getAsJsonPrimitive(key).isBoolean()
                && value.get(key).getAsBoolean() == expected, "boolean-field");
    }
    private static String string(final JsonObject value, final String key) { return ServiceJson.string(value, key); }
    private static void equal(final JsonObject value, final String key, final String expected) {
        require(expected.equals(string(value, key)), "string-field");
    }
    private static void decimal(final JsonObject value, final String key) { ServiceJson.longValue(value, key, 0, Integer.MAX_VALUE); }
    private static void keys(final JsonObject value, final String... expected) {
        require(value != null && value.keySet().equals(Set.of(expected)), "exact-fields");
    }
    private static JsonObject request(final String operation, final String... fields) {
        var value = new JsonObject(); value.addProperty("operation", operation);
        for (int index = 0; index < fields.length; index += 2) value.addProperty(fields[index], fields[index + 1]);
        return value;
    }
    private static Map<String, String> tokens(final Path file) throws Exception {
        byte[] bytes;
        try (var input = Files.newInputStream(file)) { bytes = input.readNBytes(4097); }
        require(bytes.length <= 4096, "material-budget");
        String text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
        var result = new HashMap<String, String>();
        for (String line : text.lines().toList()) {
            String[] fields = line.split("\t", -1);
            require(fields.length == 2 && fields[1].matches("[A-Za-z0-9_-]{43}")
                    && result.putIfAbsent(fields[0], fields[1]) == null, "material-shape");
        }
        require(result.keySet().equals(Set.of("alice", "bob", "operator", "invalid")), "material-subjects");
        return Map.copyOf(result);
    }
    private static void require(final boolean valid, final String code) { if (!valid) throw new IllegalStateException(code); }
    private static void check(final String label) { System.out.println("CHECK_OK " + label); }
}
''';
