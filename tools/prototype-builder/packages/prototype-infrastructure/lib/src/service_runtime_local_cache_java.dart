const serviceLocalCacheJava = r'''package group.zn.zero.prototype;

import group.zn.zero.cache.CachePolicy;
import group.zn.zero.cache.CacheService;
import group.zn.zero.cache.InMemoryCacheService;
import java.nio.CharBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.Optional;
import java.util.concurrent.CompletionStage;

/** 只向业务暴露读写和失效，组合根管理本实例的生命周期。 */
final class ServiceLocalCache implements CacheService<String, String> {
    private static final int MAX_KEY_BYTES = 128;

    record Limits(int maxEntries, int ttlMillis, int maxValueBytes) { }

    private final int maxValueBytes;
    private volatile InMemoryCacheService<String, String> cache;

    ServiceLocalCache(final Limits limits) {
        maxValueBytes = limits.maxValueBytes();
        var ttl = Duration.ofMillis(limits.ttlMillis());
        cache = new InMemoryCacheService<>(new CachePolicy(ttl, ttl, Duration.ZERO, limits.maxEntries(), 1, false));
    }

    @Override public CompletionStage<Optional<String>> get(final String key) {
        return current().get(checked(key, MAX_KEY_BYTES));
    }

    @Override public CompletionStage<Void> put(final String key, final String value) {
        return current().put(checked(key, MAX_KEY_BYTES), checked(value, maxValueBytes));
    }

    @Override public CompletionStage<Void> invalidate(final String key) {
        return current().invalidate(checked(key, MAX_KEY_BYTES));
    }

    void close() { cache = null; }

    private InMemoryCacheService<String, String> current() {
        var selected = cache;
        if (selected == null) throw new IllegalStateException("local cache closed");
        return selected;
    }

    private static String checked(final String text, final int limit) {
        if (text == null || text.length() > limit) throw new IllegalArgumentException("local cache text out of range");
        try {
            if (StandardCharsets.UTF_8.newEncoder().encode(CharBuffer.wrap(text)).remaining() > limit) {
                throw new IllegalArgumentException("local cache text out of range");
            }
        } catch (CharacterCodingException failure) {
            throw new IllegalArgumentException("invalid local cache text", failure);
        }
        return text;
    }
}
''';

/// 独立进程验证实际借出的两个实例，正常启动不写入任何探针数据。
const localCacheProbeJava = r'''package group.zn.zero.prototype;

import group.zn.zero.cache.CacheService;
import java.util.LinkedHashMap;
import java.util.Map;

/** 对本地模块使用同名键和不同值。容量来自本次工程的有效配置。 */
public final class LocalCacheProbe {
    private LocalCacheProbe() { }

    public static void main(final String[] args) throws Exception {
        var settings = ServiceSettings.load(null);
        var caches = new LinkedHashMap<String, CacheService<String, String>>();
        try (var app = ServiceApplication.forLocal(settings, role -> resources -> {
            var spec = ServiceApplication.SERVICES.stream().filter(s -> s.id().equals(role)).findFirst().orElseThrow();
            for (var id : spec.cacheModuleIds().stream().sorted().toList()) caches.put(id, resources.localCache(id));
            return new DefaultServiceBusiness(resources);
        })) {
            if (app.activeServices().size() != 1 || caches.size() != 2) throw new IllegalStateException("expected two caches");
            verify(settings, caches);
        }
        for (var cache : caches.values()) {
            try {
                cache.get("0");
            } catch (IllegalStateException closed) {
                continue;
            }
            throw new IllegalStateException("cache still accessible after close");
        }
        System.out.println("CACHE_ISOLATION_OK");
    }

    private static void verify(final ServiceSettings settings, final Map<String, CacheService<String, String>> caches) {
        int count = caches.keySet().stream().mapToInt(id -> settings.number(id + ".runtime.cache.local.maxEntries"))
            .max().orElseThrow() + 1;
        int index = 0;
        for (var cache : caches.values()) {
            String value = Integer.toString(index++);
            for (int k = 0; k < count; k++) cache.put(Integer.toString(k), value).toCompletableFuture().join();
        }
        index = 0;
        for (var entry : caches.entrySet()) {
            int capacity = settings.number(entry.getKey() + ".runtime.cache.local.maxEntries");
            int retained = 0;
            String expected = Integer.toString(index++);
            for (int k = 0; k < count; k++) {
                var found = entry.getValue().get(Integer.toString(k)).toCompletableFuture().join();
                if (found.isEmpty()) continue;
                if (!expected.equals(found.get())) throw new IllegalStateException("cache isolation failed");
                retained++;
            }
            System.out.println(entry.getKey() + " capacity=" + capacity + " retained=" + retained);
            if (retained != capacity) throw new IllegalStateException("capacity mismatch or TTL elapsed");
        }
    }
}
''';
