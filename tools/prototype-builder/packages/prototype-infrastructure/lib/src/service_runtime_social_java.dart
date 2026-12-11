/// 频道与好友的协议适配贡献；共享组合根负责资源、可信身份和网络订阅。
const serviceChatOperationsJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.social.SocialError;
import group.zn.zero.social.chat.ChatChannelService;
import group.zn.zero.social.chat.ChatHistory;
import group.zn.zero.social.chat.ChatMessage;
import group.zn.zero.statesync.BoundedTopicSnapshots;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/** 频道协议与水位通知；通知后分页读取chatHistory，不宣称推送完整消息或可靠事件日志。 @author zn */
public final class ChatOperations {
    private final ChatChannelService chat;
    private final BoundedTopicSnapshots topics;
    private final int maxQueryMessages;

    /** 借用组件，不取得关闭责任；maxQueryMessages须来自聊天同一有效配置。 */
    public ChatOperations(final ChatChannelService chat, final BoundedTopicSnapshots topics, final int maxQueryMessages) {
        if (maxQueryMessages < 1 || maxQueryMessages > 1_000_000) throw new IllegalArgumentException("INVALID_CHAT_LIMIT");
        this.chat = Objects.requireNonNull(chat, "chat");
        this.topics = Objects.requireNonNull(topics, "topics");
        this.maxQueryMessages = maxQueryMessages;
    }

    /** 只接受固定协议字段；subject由已认证入口提供，不能从request覆盖。 */
    public JsonObject execute(final String subject, final JsonObject request) {
        try {
            return switch (ServiceJson.string(request, "operation")) {
                case "chatSend" -> send(subject, request);
                case "chatHistory" -> history(subject, request);
                case "chatReceipt" -> receipt(subject, request);
                default -> ServiceJson.error("OPERATION_NOT_SELECTED");
            };
        } catch (ZeroException failure) {
            return ServiceJson.error(failure.errorCode() instanceof SocialError ? failure.code() : "CHAT_OPERATION_FAILED");
        } catch (IllegalArgumentException | NullPointerException failure) {
            return ServiceJson.error("INVALID_REQUEST");
        } catch (RuntimeException failure) {
            return ServiceJson.error("CHAT_OPERATION_FAILED");
        }
    }

    private JsonObject send(final String subject, final JsonObject request) {
        ServiceJson.keys(request, Set.of("operation", "channel", "operationId", "text"));
        String channel = ServiceJson.string(request, "channel");
        String operationId = ServiceJson.string(request, "operationId");
        String text = ServiceJson.string(request, "text");
        try { identifier(subject); identifier(channel); identifier(operationId); }
        catch (IllegalArgumentException failure) { throw SocialError.SOCIAL_INVALID_INPUT.failure(); }
        if (text.length() > ServiceJson.TEXT_BYTES || !messageResponsesFit(subject, operationId, text)) {
            return ServiceJson.error("MESSAGE_RESPONSE_TOO_LARGE");
        }
        ChatMessage message = chat.send(subject, channel, operationId, text);
        var result = new JsonObject(); result.addProperty("epoch", chat.epoch()); result.add("message", message(message));
        try {
            result.add("notification", publishWatermark(chat.history(subject, channel, 0, 1)));
            return ServiceJson.success(result);
        } catch (RuntimeException failure) {
            var out = ServiceJson.error("CHAT_COMMITTED_NOTIFICATION_FAILED");
            out.addProperty("committed", true); out.add("result", result); return out;
        }
    }

    private JsonObject history(final String subject, final JsonObject request) {
        ServiceJson.keys(request, Set.of("operation", "channel", "afterSequence", "limit"));
        int limit = (int) ServiceJson.longValue(request, "limit", 1, maxQueryMessages);
        long after = ServiceJson.longValue(request, "afterSequence", 0, Long.MAX_VALUE);
        ChatHistory history = chat.history(subject, ServiceJson.string(request, "channel"),
                after, limit);
        var result = watermark(history.epoch(), history.channel(), history.firstSequence(), history.lastSequence());
        result.addProperty("historyGap", history.historyGap());
        // 单次固定信封预算：游标取最宽long；false比true多一个字节，最终替换不会扩大。
        result.addProperty("nextAfterSequence", Long.toString(Long.MAX_VALUE)); result.addProperty("hasMore", false);
        var messages = new JsonArray(); result.add("messages", messages);
        int bytes = ServiceJson.encodedBytes(ServiceJson.success(result));
        long next = after;
        for (var value : history.messages()) {
            var item = message(value);
            int additional = ServiceJson.encodedBytes(item) + (messages.isEmpty() ? 0 : 1);
            if (additional > ServiceJson.TEXT_BYTES - bytes) {
                if (messages.isEmpty()) return ServiceJson.error("READ_RESPONSE_ENTRY_TOO_LARGE");
                break;
            }
            bytes += additional; messages.add(item); next = value.sequence();
        }
        result.addProperty("nextAfterSequence", Long.toString(next));
        result.addProperty("hasMore", next < history.lastSequence());
        return ServiceJson.success(result);
    }

    /** 提交前证明最坏序号的成功/原收据/通知失败响应可表示；不调用ACL、预留收据或重试写入。 */
    private boolean messageResponsesFit(final String subject, final String operationId, final String text) {
        var original = message(new ChatMessage(Long.MAX_VALUE, subject, text));
        var result = new JsonObject(); result.addProperty("epoch", chat.epoch()); result.add("message", original);
        var notification = new JsonObject(); notification.addProperty("status", "CURRENT_OR_NEWER");
        notification.addProperty("version", Long.toString(Long.MAX_VALUE));
        notification.addProperty("acceptedSubscribers", Integer.toString(Integer.MAX_VALUE));
        notification.addProperty("disconnectedSubscribers", Integer.toString(Integer.MAX_VALUE));
        result.add("notification", notification);
        if (ServiceJson.encodedBytes(ServiceJson.success(result)) > ServiceJson.TEXT_BYTES) return false;
        result.remove("notification");
        var partial = ServiceJson.error("CHAT_COMMITTED_NOTIFICATION_FAILED");
        partial.addProperty("committed", true); partial.add("result", result);
        if (ServiceJson.encodedBytes(partial) > ServiceJson.TEXT_BYTES) return false;
        var receipt = new JsonObject(); receipt.addProperty("epoch", chat.epoch());
        receipt.addProperty("operationId", operationId); receipt.addProperty("status", "COMMITTED");
        receipt.add("message", original);
        return ServiceJson.encodedBytes(ServiceJson.success(receipt)) <= ServiceJson.TEXT_BYTES;
    }

    private JsonObject receipt(final String subject, final JsonObject request) {
        ServiceJson.keys(request, Set.of("operation", "channel", "epoch", "operationId"));
        String operationId = ServiceJson.string(request, "operationId");
        var receipt = chat.receipt(subject, ServiceJson.string(request, "channel"), ServiceJson.string(request, "epoch"), operationId);
        var result = new JsonObject(); result.addProperty("epoch", receipt.epoch());
        result.addProperty("operationId", operationId); result.addProperty("status", receipt.status().name());
        receipt.message().ifPresent(value -> result.add("message", message(value)));
        return ServiceJson.success(result);
    }

    /** 先验证读取权限并补当前水位，再由网络入口向hub原子订阅；返回主题不等于订阅已建立。 */
    public String subscriptionTopic(final String subject, final String channel) {
        publishWatermark(chat.history(subject, channel, 0, 1));
        return topic(channel);
    }

    /** 只发布四字段水位；结果仅表示此次准入/主动慢端断开，不表示远端收到。 */
    private JsonObject publishWatermark(final ChatHistory history) {
        var published = topics.publishAtVersion(topic(history.channel()), history.lastSequence(),
                watermark(history.epoch(), history.channel(), history.firstSequence(), history.lastSequence())
                        .toString().getBytes(StandardCharsets.UTF_8));
        var result = new JsonObject(); result.addProperty("status", published.applied() ? "PUBLISHED" : "CURRENT_OR_NEWER");
        result.addProperty("version", Long.toString(published.version()));
        result.addProperty("acceptedSubscribers", Integer.toString(published.acceptedSubscribers()));
        result.addProperty("disconnectedSubscribers", Integer.toString(published.disconnectedSubscribers())); return result;
    }

    /** 构造空聊天owner的真实版本0；调用方先校验频道/资源预算，不能用于已有消息的owner。 */
    public static Map<String, byte[]> initialSnapshots(final String epoch, final Set<String> channels) {
        identifier(epoch);
        Objects.requireNonNull(channels, "channels");
        if (channels.size() > 1_000_000) throw new IllegalArgumentException("INVALID_CHAT_LIMIT");
        channels.forEach(ChatOperations::identifier);
        var result = new LinkedHashMap<String, byte[]>();
        for (String channel : channels) {
            result.put(topic(channel), watermark(epoch, channel, 0, 0).toString().getBytes(StandardCharsets.UTF_8));
        }
        return Map.copyOf(result);
    }

    /** 有界ASCII频道完整SHA-256映射，无截断；topic不是房间或连接会话。 */
    public static String topic(final String channel) {
        identifier(channel);
        try {
            return "chat." + HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(channel.getBytes(StandardCharsets.US_ASCII)));
        } catch (NoSuchAlgorithmException failure) { throw new IllegalStateException("SHA256_UNAVAILABLE", failure); }
    }

    private static void identifier(final String value) {
        if (value == null || value.length() > 128 || !value.matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}")) {
            throw new IllegalArgumentException("INVALID_REQUEST");
        }
    }
    private static JsonObject watermark(final String epoch, final String channel, final long first, final long last) {
        var value = new JsonObject(); value.addProperty("epoch", epoch); value.addProperty("channel", channel);
        value.addProperty("firstSequence", Long.toString(first)); value.addProperty("lastSequence", Long.toString(last)); return value;
    }
    private static JsonObject message(final ChatMessage message) {
        var value = new JsonObject(); value.addProperty("sequence", Long.toString(message.sequence()));
        value.addProperty("subject", message.subject()); value.addProperty("text", message.text()); return value;
    }
}
''';

/// 好友仅贡献关系命令/查询，不强制生成主题、房间或推送资源。
const serviceFriendshipOperationsJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.social.SocialError;
import group.zn.zero.social.friends.Friendship;
import group.zn.zero.social.friends.FriendshipService;
import java.util.Objects;
import java.util.Set;

/** 双边关系协议；可信subject来自入口，关系与收据的原子性由FriendshipService承担。 @author zn */
public final class FriendsOperations {
    private final FriendshipService friends;
    /** 借用关系owner，不转移资源关闭责任。 */
    public FriendsOperations(final FriendshipService friends) { this.friends = Objects.requireNonNull(friends, "friends"); }

    /** 严格字段、严格十进制字符串，不自动重试写入或伪造未知结果。 */
    public JsonObject execute(final String subject, final JsonObject request) {
        try {
            return switch (ServiceJson.string(request, "operation")) {
                case "friendsRequest", "friendsAccept", "friendsRemove" -> change(subject, request);
                case "friendsList" -> list(subject, request);
                case "friendsReceipt" -> receipt(subject, request);
                default -> ServiceJson.error("OPERATION_NOT_SELECTED");
            };
        } catch (ZeroException failure) {
            return ServiceJson.error(failure.errorCode() instanceof SocialError ? failure.code() : "FRIENDS_OPERATION_FAILED");
        } catch (IllegalArgumentException | NullPointerException failure) {
            return ServiceJson.error("INVALID_REQUEST");
        } catch (RuntimeException failure) {
            return ServiceJson.error("FRIENDS_OPERATION_FAILED");
        }
    }

    private JsonObject change(final String subject, final JsonObject request) {
        ServiceJson.keys(request, Set.of("operation", "target", "expectedVersion", "operationId"));
        String target = ServiceJson.string(request, "target");
        String operationId = ServiceJson.string(request, "operationId");
        long version = ServiceJson.longValue(request, "expectedVersion", 0, Long.MAX_VALUE - 1);
        Friendship relationship = switch (ServiceJson.string(request, "operation")) {
            case "friendsRequest" -> friends.request(subject, target, version, operationId);
            case "friendsAccept" -> friends.accept(subject, target, version, operationId);
            case "friendsRemove" -> friends.remove(subject, target, version, operationId);
            default -> throw new IllegalArgumentException("INVALID_REQUEST");
        };
        var result = new JsonObject(); result.addProperty("epoch", friends.epoch());
        result.add("relationship", relationship(relationship)); return ServiceJson.success(result);
    }

    private JsonObject list(final String subject, final JsonObject request) {
        ServiceJson.keys(request, Set.of("operation", "afterTarget", "limit"));
        int limit = (int) ServiceJson.longValue(request, "limit", 1, 1000);
        var page = friends.list(subject, ServiceJson.string(request, "afterTarget"), limit);
        var result = new JsonObject(); result.addProperty("epoch", page.epoch());
        // 主体ID为至多128个ASCII字符；只为固定信封预留一次最大游标，不反复序列化整页。
        result.addProperty("nextCursor", "x".repeat(128));
        var relationships = new JsonArray(); result.add("relationships", relationships);
        int bytes = ServiceJson.encodedBytes(ServiceJson.success(result));
        String lastTarget = "";
        String next = page.nextCursor();
        for (var value : page.relationships()) {
            var item = relationship(value);
            int additional = ServiceJson.encodedBytes(item) + (relationships.isEmpty() ? 0 : 1);
            if (additional > ServiceJson.TEXT_BYTES - bytes) {
                if (relationships.isEmpty()) return ServiceJson.error("READ_RESPONSE_ENTRY_TOO_LARGE");
                next = lastTarget; break;
            }
            bytes += additional; relationships.add(item);
            lastTarget = value.first().equals(subject) ? value.second() : value.first();
        }
        result.addProperty("nextCursor", next); return ServiceJson.success(result);
    }

    private JsonObject receipt(final String subject, final JsonObject request) {
        ServiceJson.keys(request, Set.of("operation", "epoch", "operationId"));
        String operationId = ServiceJson.string(request, "operationId");
        var receipt = friends.receipt(subject, ServiceJson.string(request, "epoch"), operationId);
        var result = new JsonObject(); result.addProperty("epoch", receipt.epoch()); result.addProperty("operationId", operationId);
        result.addProperty("status", receipt.status().name());
        receipt.relationship().ifPresent(value -> result.add("relationship", relationship(value)));
        return ServiceJson.success(result);
    }

    private static JsonObject relationship(final Friendship value) {
        var result = new JsonObject(); result.addProperty("first", value.first()); result.addProperty("second", value.second());
        result.addProperty("requester", value.requester()); result.addProperty("version", Long.toString(value.version()));
        result.addProperty("state", value.state().name()); return result;
    }
}
''';
