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
