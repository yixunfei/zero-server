import 'dart:convert';

/// Redis 可重复验收入口；运行时只从环境读取 URI，数据使用唯一 ID 隔离。
String redisVerificationSource(String domain) =>
    _source.replaceAll('DOMAIN_LITERAL', jsonEncode(domain));

const _source = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import group.zn.zero.data.redis.DefaultRedisDataKeyStrategy;
import group.zn.zero.data.redis.RedisDriverClientFactory;
import group.zn.zero.data.redis.RedisDriverSettings;
import java.time.Duration;
import java.util.UUID;

/** 独立 JVM Redis CRUD 验收；仅写入唯一测试 ID，保留数据供重启检查。 @author zn */
public final class RedisJsonDocumentExample {
    /** 当前验收数据域。 */
    private static final String DOMAIN = DOMAIN_LITERAL;

    /**
     * 顺序运行 CRUD 或重启验收；同步 IO 仅在 CLI 主线程执行。
     * @param args 空参数创建唯一数据；verify suffix 复验；unavailable 验证读取失败
     * @throws IllegalStateException 任一验收断言不成立
     */
    public static void main(final String[] args) {
        boolean unavailable = args.length == 1 && "unavailable".equals(args[0]);
        boolean verification = args.length == 2 && "verify".equals(args[0]) && args[1].matches("[a-f0-9]{32}");
        if (args.length != 0 && !unavailable && !verification) {
            throw new IllegalArgumentException("no arguments, unavailable or verify printed-suffix");
        }
        try (var service = new RedisJsonDocumentService()) {
            if (unavailable) {
                error(service.execute(request("read", "unavailable", null, null, null)), "READ-FAILED");
                System.out.println("UNAVAILABLE_PASSED");
                return;
            }
            if (verification) {
                verify(service, args[1]);
                System.out.println("RESTART_PERSISTENCE_PASSED");
                return;
            }
            String suffix = UUID.randomUUID().toString().replace("-", "");
            String id = "lifecycle-" + suffix;
            String create = request("create", id, "0", "create-" + suffix, "{\"score\":1}");
            success(service.execute(create), "1", false);
            success(service.execute(create), "1", false);
            error(service.execute(request("create", id, "0", "create-" + suffix, "{\"score\":99}")), "IDEMPOTENCY-CONFLICT");
            success(service.execute(request("update", id, "1", "update-" + suffix, "{\"score\":2}")), "2", false);
            error(service.execute(request("update", id, "1", "stale-" + suffix, "{\"score\":3}")), "VERSION-CONFLICT");
            success(service.execute(request("delete", id, "2", "delete-" + suffix, null)), "3", true);
            success(service.execute(request("create", "restart-" + suffix, "0", "restart-" + suffix,
                    "{\"persistent\":true}")), "1", false);
            verify(service, suffix);
            System.out.println("CRUD_CAS_IDEMPOTENCY_TOMBSTONE_NO_TTL_PASSED");
            System.out.println("RESTART_SUFFIX=" + suffix);
        }
    }

    private static void verify(final RedisJsonDocumentService service, final String suffix) {
        String id = "lifecycle-" + suffix;
        success(service.execute(request("read", id, null, null, null)), "3", true);
        success(service.execute(request("delete", id, "2", "delete-" + suffix, null)), "3", true);
        error(service.execute(request("create", id, "0", "recreate-" + suffix, "{}")), "VERSION-CONFLICT");
        String persistent = "restart-" + suffix;
        JsonObject result = success(service.execute(request("read", persistent, null, null, null)), "1", false);
        if (!result.getAsJsonObject("document").get("persistent").getAsBoolean()) {
            throw new IllegalStateException("persistent document changed");
        }
        success(service.execute(request("create", persistent, "0", persistent, "{\"persistent\":true}")), "1", false);
        var settings = new RedisDriverSettings(System.getenv("ZERO_REDIS_URI"));
        try (var client = RedisDriverClientFactory.createBounded(settings, Duration.ofSeconds(3), 8)) {
            var keys = new DefaultRedisDataKeyStrategy();
            for (String keyId : new String[] {id, persistent}) {
                if (client.ttl(keys.dataKey("redis-v1", DOMAIN, keyId)) != -1L) {
                    throw new IllegalStateException("document or tombstone TTL must be absent");
                }
            }
        }
    }

    private static String request(final String operation, final String id, final String version,
                                  final String operationId, final String document) {
        var json = new JsonObject();
        json.addProperty("operation", operation);
        json.addProperty("domain", DOMAIN);
        json.addProperty("id", id);
        if (version != null) json.addProperty("expectedVersion", version);
        if (operationId != null) json.addProperty("operationId", operationId);
        if (document != null) json.add("document", JsonParser.parseString(document));
        return json.toString();
    }

    private static JsonObject success(final String response, final String version, final boolean deleted) {
        JsonObject json = JsonParser.parseString(response).getAsJsonObject();
        if (!json.get("ok").getAsBoolean()) throw new IllegalStateException("expected successful response");
        JsonObject result = json.getAsJsonObject("result");
        if (!version.equals(result.get("version").getAsString()) || result.get("deleted").getAsBoolean() != deleted) {
            throw new IllegalStateException("unexpected version or tombstone state");
        }
        return result;
    }

    private static void error(final String response, final String expected) {
        JsonObject json = JsonParser.parseString(response).getAsJsonObject();
        if (json.get("ok").getAsBoolean()
                || !("ZERO-DOCUMENT-" + expected).equals(json.get("errorCode").getAsString())) {
            throw new IllegalStateException("expected " + expected);
        }
    }
}
''';
