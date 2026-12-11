import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

import 'service_runtime_remote_java.dart' show serviceRemoteNamespace;
import 'service_container_addresses.dart';

String serviceRedisNamespace(String projectId) => '${serviceRemoteNamespace(projectId)}.cache';

String serviceRedisCacheRuntimeJava(List<RedisCacheModulePlan> caches, String projectId,
    {ServiceContainerSettings? containers}) {
  final localClusters = caches
      .where((cache) => containers?.resources[cache.backend.id]?.redisCluster == true)
      .map((cache) => jsonEncode(cache.spec.id))
      .join(', ');
  return _runtime.replaceFirst('@NETWORK_CHECK@', localClusters.isEmpty ? '' : '''
            if (Set.of($localClusters).contains(spec.id()) &&
                    !Boolean.getBoolean("zero.service.containerNetwork")) {
                throw new IllegalStateException("REDIS_COMPOSE_NETWORK_REQUIRED for " + spec.id());
            }
''').replaceFirst('@SPECS@', caches.map((cache) {
      final local = containers?.resources[cache.backend.id];
      final address = containerAddressExpression(cache.target.seeds.join(','), local?.containerAddress(cache.backend.id));
      final cluster = local?.redisCluster == true && !cache.target.cluster
          ? 'Boolean.getBoolean("zero.service.containerNetwork")' : cache.target.cluster.toString();
      return 'new Spec(${jsonEncode(cache.spec.id)}, ${jsonEncode(cache.spec.ownerRef)}, $address, '
          '${jsonEncode(serviceRedisNamespace(projectId))}, $cluster, ${cache.target.tls}, ${cache.target.readReplicas})';
    }).join(',\n        '));
}

const _runtime = r'''package group.zn.zero.prototype;

import group.zn.zero.data.redis.RedisDriverSettings;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import java.net.URI;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import redis.clients.jedis.HostAndPort;

/** 按实际进程取得显式选定的 Redis 缓存，组合根持有关闭责任。 @author zn */
final class ServiceRedisCacheRuntime implements AutoCloseable {
    private static final List<Spec> SPECS = List.of(
        @SPECS@);
    private record Spec(String id, String owner, String endpoints, String namespace,
            boolean cluster, boolean tls, boolean readReplicas) { }
    record Prepared(String id, String owner, String namespace, RedisDriverSettings driver,
            int ttlMillis, int timeoutMillis, int maxConnections, int drainMillis,
            Set<HostAndPort> clusterSeeds, boolean readReplicas) { }
    private final Map<String, Map<String, ServiceRedisCache>> byOwner = new LinkedHashMap<>();
    private final CloseSequence closing;

    static List<Prepared> prepare(final List<ServiceSpec> selected, final ServiceSettings settings) {
        var ids = selected.stream().map(ServiceSpec::id).collect(java.util.stream.Collectors.toUnmodifiableSet());
        var result = new ArrayList<Prepared>();
        for (var spec : SPECS) {
            if (!ids.contains(spec.owner())) continue;
@NETWORK_CHECK@            String prefix = spec.id() + ".runtime.cache.redis.";
            var material = settings.text(spec.id() + ".redis.credentialsFile");
            result.add(new Prepared(spec.id(), spec.owner(), spec.namespace(), driver(material, spec),
                    settings.number(prefix + "ttlMillis"), settings.number(prefix + "operationTimeoutMillis"),
                    settings.number(prefix + "maxConnections"), settings.number(prefix + "drainMillis"),
                    seeds(spec), spec.readReplicas()));
        }
        return List.copyOf(result);
    }

    ServiceRedisCacheRuntime(final List<Prepared> prepared) {
        var owned = new ArrayList<ServiceRedisCache>();
        try {
            for (var config : prepared) {
                var cache = new ServiceRedisCache(config);
                owned.add(cache);
                byOwner.computeIfAbsent(config.owner(), ignored -> new LinkedHashMap<>()).put(config.id(), cache);
            }
        } catch (RuntimeException | Error failure) {
            try { closeAll(owned).close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
        closing = closeAll(owned);
    }

    Map<String, ServiceRedisCache> forService(final String id) {
        return Map.copyOf(byOwner.getOrDefault(id, Map.of()));
    }

    private static CloseSequence closeAll(final List<ServiceRedisCache> caches) {
        return new CloseSequence(caches.reversed().stream().map(cache -> CloseSequence.once(cache::close))
                .toArray(CloseSequence.Action[]::new));
    }

    private static Set<HostAndPort> seeds(final Spec spec) {
        if (!spec.cluster()) return Set.of();
        var seeds = new LinkedHashSet<HostAndPort>();
        for (var seed : spec.endpoints().split(",")) {
            int separator = seed.lastIndexOf(':');
            seeds.add(new HostAndPort(seed.substring(0, separator), Integer.parseInt(seed.substring(separator + 1))));
        }
        return java.util.Collections.unmodifiableSet(seeds);
    }

    private static RedisDriverSettings driver(final String material, final Spec spec) {
        try {
            var path = Path.of(material);
            if (!path.isAbsolute() || !Files.isRegularFile(path)) throw new IllegalArgumentException();
            String value;
            try (var input = Files.newInputStream(path)) {
                byte[] bytes = input.readNBytes(4097);
                if (bytes.length > 4096) throw new IllegalArgumentException();
                value = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString().strip();
            }
            if (!value.startsWith("uri=") || value.contains("\n") || value.contains("\r")) throw new IllegalArgumentException();
            String text = value.substring(4);
            var uri = URI.create(text);
            String user = uri.getRawUserInfo();
            int delimiter = user == null ? -1 : user.indexOf(':');
            String scheme = spec.tls() ? "rediss" : "redis";
            if (!scheme.equals(uri.getScheme()) || !List.of(spec.endpoints().split(",")).contains(uri.getHost() + ":" + uri.getPort())
                    || delimiter < 1 || delimiter == user.length() - 1 || uri.getRawQuery() != null
                    || uri.getRawFragment() != null || !List.of("", "/0").contains(uri.getRawPath())) {
                throw new IllegalArgumentException();
            }
            return new RedisDriverSettings(text);
        } catch (java.io.IOException | IllegalArgumentException failure) {
            throw new IllegalArgumentException("invalid Redis cache deployment material or selected endpoint");
        }
    }

    @Override public void close() { closing.close(); }
}
''';

const serviceRedisCacheJava = r'''package group.zn.zero.prototype;

import group.zn.zero.cache.CacheStoreEntry;
import group.zn.zero.cache.CacheValueCodec;
import group.zn.zero.data.redis.DefaultRedisCacheKeyStrategy;
import group.zn.zero.data.redis.RedisCacheEnvelopeCodec;
import group.zn.zero.data.redis.RedisCacheHealthCheck;
import group.zn.zero.data.redis.RedisCacheStore;
import group.zn.zero.data.redis.RedisDriverClientFactory;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.nio.ByteBuffer;
import java.nio.CharBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import java.util.function.Supplier;
import redis.clients.jedis.UnifiedJedis;

/** 业务借用的独立 Redis 缓存实例，生命周期由生成组合根持有。 @author zn */
public final class ServiceRedisCache {
    private static final int KEY_BYTES = 4096;
    private static final int VALUE_BYTES = 131072;
    private final RedisCacheStore<String, String> store;
    private final CloseSequence closing;
    private final int ttlMillis;
    private final int capacity;
    private final int drainMillis;
    private final Object lock = new Object();
    private final CompletableFuture<Void> drained = new CompletableFuture<>();
    private boolean stopped;
    private int active;

    ServiceRedisCache(final ServiceRedisCacheRuntime.Prepared config) {
        ttlMillis = config.ttlMillis(); capacity = config.maxConnections(); drainMillis = config.drainMillis();
        var execution = ZeroRuntimeExecutors.remoteIo("redis-cache-" + config.id(), Duration.ofMillis(drainMillis));
        UnifiedJedis client = null;
        try {
            var timeout = Duration.ofMillis(config.timeoutMillis());
            client = config.clusterSeeds().isEmpty()
                    ? RedisDriverClientFactory.createBounded(config.driver(), timeout, capacity)
                    : RedisDriverClientFactory.createBoundedCluster(config.driver(), config.clusterSeeds(),
                            timeout, capacity, config.readReplicas());
            new RedisCacheHealthCheck(client).checkOrThrow();
            store = new RedisCacheStore<>(client, config.namespace(), config.id(), 1, new DefaultRedisCacheKeyStrategy(),
                    java.util.function.Function.identity(),
                    new TextCodec(), new RedisCacheEnvelopeCodec(), execution.remoteIoExecutor(), config.readReplicas());
        } catch (RuntimeException | Error failure) {
            var safe = new IllegalStateException("Redis cache client startup failed for " + config.id());
            var resources = client == null ? new CloseSequence(CloseSequence.once(execution))
                    : new CloseSequence(CloseSequence.once(client), CloseSequence.once(execution));
            try { resources.close(); } catch (RuntimeException | Error cleanup) { safe.addSuppressed(cleanup); }
            throw safe;
        }
        closing = new CloseSequence(CloseSequence.once(this::stopAndAwait), CloseSequence.once(client), CloseSequence.once(execution));
    }

    /** 从本实例命名空间读取，过期或无条目时返回空。 */
    public CompletionStage<Optional<String>> get(final String key) {
        String encoded = encodeKey(key);
        return operate(() -> store.get(encoded).thenApply(entry -> entry.filter(value -> !value.expired(Instant.now()))
                .flatMap(CacheStoreEntry::optionalValue)));
    }

    /** 写入本实例的 TTL。发送失败时后端结果可能未知。 */
    public CompletionStage<Void> put(final String key, final String value) {
        String encoded = encodeKey(key);
        if (value == null || value.length() > VALUE_BYTES) throw new IllegalArgumentException("Redis cache text out of bounds");
        return operate(() -> store.put(encoded, new CacheStoreEntry<>(value, 0, 0,
                Instant.now().plusMillis(ttlMillis), false)));
    }

    /** 移除该实例命名空间内的单个键。 */
    public CompletionStage<Void> invalidate(final String key) {
        String encoded = encodeKey(key);
        return operate(() -> store.invalidate(encoded));
    }

    private <T> CompletionStage<T> operate(final Supplier<CompletionStage<T>> action) {
        synchronized (lock) {
            if (stopped) return CompletableFuture.failedStage(new IllegalStateException("Redis cache is closed"));
            if (active >= capacity) return CompletableFuture.failedStage(new IllegalStateException("Redis cache capacity unavailable"));
            active++;
        }
        var observed = new CompletableFuture<T>();
        try {
            action.get().whenComplete((value, failure) -> {
                release();
                if (failure == null) observed.complete(value);
                else observed.completeExceptionally(new IllegalStateException("Redis cache operation failed; result unknown"));
            });
        } catch (RuntimeException | Error failure) {
            release();
            observed.completeExceptionally(new IllegalStateException("Redis cache operation could not start"));
        }
        return observed.minimalCompletionStage();
    }

    private void release() {
        synchronized (lock) {
            if (--active == 0 && stopped) drained.complete(null);
        }
    }

    private void stopAndAwait() {
        synchronized (lock) {
            stopped = true;
            if (active == 0) drained.complete(null);
        }
        try { drained.get(drainMillis, TimeUnit.MILLISECONDS); }
        catch (InterruptedException failure) {
            Thread.currentThread().interrupt(); throw new IllegalStateException("Redis cache drain interrupted; result unknown");
        } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException failure) {
            throw new IllegalStateException("Redis cache drain incomplete; result unknown");
        }
    }

    void close() { closing.close(); }

    private static String encodeKey(final String key) {
        if (key == null || key.isEmpty()) throw new IllegalArgumentException("Redis cache key required");
        return Base64.getUrlEncoder().withoutPadding().encodeToString(encode(key, KEY_BYTES));
    }

    private static byte[] encode(final String value, final int maximum) {
        if (value == null || value.length() > maximum) throw new IllegalArgumentException("Redis cache text out of bounds");
        try {
            var bytes = StandardCharsets.UTF_8.newEncoder().encode(CharBuffer.wrap(value));
            if (bytes.remaining() > maximum) throw new IllegalArgumentException("Redis cache text out of bounds");
            byte[] result = new byte[bytes.remaining()]; bytes.get(result); return result;
        } catch (CharacterCodingException failure) { throw new IllegalArgumentException("Redis cache requires valid Unicode text"); }
    }

    private static final class TextCodec implements CacheValueCodec<String> {
        @Override public String name() { return "service-utf8-v1"; }
        @Override public byte[] encode(final String value) { return ServiceRedisCache.encode(value, VALUE_BYTES); }
        @Override public String decode(final byte[] bytes) {
            if (bytes.length > VALUE_BYTES) throw new IllegalArgumentException("Redis cache text out of bounds");
            try { return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString(); }
            catch (CharacterCodingException failure) { throw new IllegalArgumentException("Redis cache requires valid UTF-8"); }
        }
    }
}
''';
