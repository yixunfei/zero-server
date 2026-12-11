import com.google.gson.Gson;
import com.google.gson.GsonBuilder;
import com.google.gson.JsonObject;
import com.mongodb.MongoClientSettings;
import com.mongodb.ConnectionString;
import com.mongodb.client.MongoClient;
import com.mongodb.client.internal.MongoClientImpl;
import group.zn.zero.data.json.JsonDocumentRepository;
import group.zn.zero.data.mongo.MongoDataAdapter;
import group.zn.zero.data.mongo.MongoDriverEnvelopeStore;
import group.zn.zero.data.mongo.MongoDriverSettings;
import java.lang.management.ManagementFactory;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.Arrays;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

/** 有限只读工厂比较夹具；资源仅属于本JVM，数据集只新建且保留，不是生产容量测试。 @author zn */
public final class NetworkMongoFactoryLoad {
    private static final int KEYS = 128;
    private static final String TEXT = "x".repeat(256);
    private static final String COLLECTION = "documents";
    private static final Duration OPERATION_TIMEOUT = Duration.ofSeconds(2);
    private static final Gson JSON = new GsonBuilder().serializeNulls().create();

    /**
     * @param args seed|legacy|bounded、任务namespace、并发、每JVM暖身操作数、测量操作数；无凭据参数
     */
    public static void main(final String[] args) {
        try {
            if (args.length != 5 || !List.of("seed", "legacy", "bounded").contains(args[0])
                    || !args[1].matches("acceptance_perf_[a-f0-9]{24}")) {
                throw new IllegalArgumentException("invalid bounded workload arguments");
            }
            int concurrency = number(args[2], 1, 64);
            int warmup = number(args[3], 256, 65536);
            int measured = number(args[4], 1024, 65536);
            String uri = System.getenv("ZERO_MONGO_URI");
            String database = System.getenv("ZERO_MONGO_DATABASE");
            if (uri == null || database == null || uri.isBlank() || database.isBlank()) {
                throw new IllegalArgumentException("explicit Mongo environment required");
            }
            var settings = new MongoDriverSettings(uri, database);
            var declared = MongoClientSettings.builder().applyConnectionString(new ConnectionString(uri)).build();
            if (declared.getConnectionPoolSettings().getMinSize() != 0
                    || declared.getConnectionPoolSettings().getMaxSize() > 1024
                    || declared.getConnectionPoolSettings().getMaxConnecting() > 64) {
                throw new IllegalArgumentException("legacy URI pool budget is outside the finite comparison");
            }
            var adapter = new MongoDataAdapter();
            long factoryStarted = System.nanoTime();
            try (MongoClient client = args[0].equals("legacy") ? adapter.createClient(settings)
                    : adapter.createBoundedClient(settings, OPERATION_TIMEOUT, 8)) {
                double creationMicros = (System.nanoTime() - factoryStarted) / 1000.0;
                var store = new MongoDriverEnvelopeStore(client.getDatabase(database), args[1], COLLECTION);
                var repository = new JsonDocumentRepository(args[1], COLLECTION, store);
                Map<String, Object> result = metadata(client, args[0], args[1]);
                result.put("clientCreationMicros", creationMicros);
                if (args[0].equals("seed")) {
                    // createCollection是原子的；同名即拒绝，绝不复用/覆盖此前的数据集。
                    client.getDatabase(database).createCollection(physicalCollection(args[1]));
                    for (int index = 0; index < KEYS; index++) {
                        repository.mutate("create", key(index), 0, "seed_" + index,
                                "{\"text\":\"" + TEXT + "\"}");
                    }
                    result.put("status", "seeded-new-dataset");
                } else {
                    long probeStarted = System.nanoTime();
                    long count = client.getDatabase(database).getCollection(physicalCollection(args[1])).countDocuments();
                    result.put("firstProviderProbeMicros", (System.nanoTime() - probeStarted) / 1000.0);
                    if (count != KEYS) {
                        throw new IllegalStateException("exact owned dataset required");
                    }
                    for (int index = 0; index < KEYS; index++) verify(repository.read(key(index)));
                    result.putAll(run(repository, concurrency, warmup, measured));
                    result.put("status", "passed");
                }
                System.out.println("MONGO_FACTORY_LOAD_RESULT " + JSON.toJson(result));
            }
        } catch (Exception failure) {
            // 不输出底层异常正文、URI或数据库值；精确失败另由受保护输入和固定诊断定位。
            System.err.println("MONGO_FACTORY_LOAD_FAILED " + failure.getClass().getSimpleName());
            System.exit(1);
        }
    }

    private static Map<String, Object> metadata(final MongoClient client, final String mode,
            final String namespace) {
        if (!(client instanceof MongoClientImpl concrete)) {
            throw new IllegalStateException("locked driver settings inspection unavailable");
        }
        // 只读已锁定5.9.2 driver公开internal getter；不反射私有成员，不改变client配置。
        MongoClientSettings actual = concrete.getSettings();
        var pool = actual.getConnectionPoolSettings();
        var values = new LinkedHashMap<String, Object>();
        values.put("mode", mode);
        values.put("namespace", namespace);
        values.put("keyCount", KEYS);
        values.put("documentTextUtf8Bytes", TEXT.getBytes(StandardCharsets.UTF_8).length);
        values.put("driverVersion", MongoClient.class.getPackage().getImplementationVersion());
        values.put("configurationSource", "actual client; locked driver MongoClientImpl.getSettings");
        var config = new LinkedHashMap<String, Object>();
        config.put("retryReads", actual.getRetryReads());
        config.put("retryWrites", actual.getRetryWrites());
        config.put("operationTimeoutMillis", actual.getTimeout(TimeUnit.MILLISECONDS));
        config.put("serverSelectionTimeoutMillis", actual.getClusterSettings().getServerSelectionTimeout(TimeUnit.MILLISECONDS));
        config.put("socketConnectTimeoutMillis", actual.getSocketSettings().getConnectTimeout(TimeUnit.MILLISECONDS));
        config.put("socketReadTimeoutMillis", actual.getSocketSettings().getReadTimeout(TimeUnit.MILLISECONDS));
        config.put("poolMaxPerServer", pool.getMaxSize());
        config.put("poolMinPerServer", pool.getMinSize());
        config.put("poolMaxConnectingPerServer", pool.getMaxConnecting());
        config.put("poolMaxWaitMillis", pool.getMaxWaitTime(TimeUnit.MILLISECONDS));
        values.put("configuredDriver", config);
        values.put("driverMonitorConnections", "not-measured; separate from configured business pool");
        values.put("javaRuntime", System.getProperty("java.runtime.version"));
        values.put("javaVendor", System.getProperty("java.vendor"));
        values.put("vmName", System.getProperty("java.vm.name"));
        values.put("osName", System.getProperty("os.name"));
        values.put("osArch", System.getProperty("os.arch"));
        values.put("availableProcessors", Runtime.getRuntime().availableProcessors());
        values.put("maxHeapBytes", Runtime.getRuntime().maxMemory());
        values.put("gcNames", ManagementFactory.getGarbageCollectorMXBeans().stream().map(bean -> bean.getName()).toList());
        values.put("workload", "warm-cache JsonDocumentRepository.read; immutable 128-key owned dataset; no business network overhead");
        return values;
    }

    private static Map<String, Object> run(final JsonDocumentRepository repository,
            final int concurrency, final int warmup, final int measured) throws Exception {
        var allocation = (com.sun.management.ThreadMXBean) ManagementFactory.getThreadMXBean();
        if (!allocation.isThreadAllocatedMemorySupported()) {
            throw new IllegalStateException("business thread allocation measurement required");
        }
        if (!allocation.isThreadAllocatedMemoryEnabled()) allocation.setThreadAllocatedMemoryEnabled(true);
        var threads = Executors.newFixedThreadPool(concurrency);
        var failure = new AtomicReference<Throwable>();
        var inFlight = new AtomicInteger();
        var maxInFlight = new AtomicInteger();
        var warmDone = new CountDownLatch(concurrency);
        var start = new CountDownLatch(1);
        var done = new CountDownLatch(concurrency);
        long[] latencies = new long[measured];
        long[] allocated = new long[concurrency];
        try {
            for (int worker = 0; worker < concurrency; worker++) {
                final int index = worker;
                threads.submit(() -> {
                    try {
                        for (int n = index; n < warmup; n += concurrency) verify(repository.read(key(n % KEYS)));
                    } catch (Throwable problem) {
                        failure.compareAndSet(null, problem);
                    } finally {
                        warmDone.countDown();
                    }
                    try {
                        start.await();
                        long before = allocation.getThreadAllocatedBytes(Thread.currentThread().threadId());
                        for (int n = index; n < measured && failure.get() == null; n += concurrency) {
                            long begun = System.nanoTime();
                            int current = inFlight.incrementAndGet();
                            maxInFlight.accumulateAndGet(current, Math::max);
                            try { verify(repository.read(key(n % KEYS))); }
                            finally { inFlight.decrementAndGet(); }
                            latencies[n] = System.nanoTime() - begun;
                        }
                        allocated[index] = allocation.getThreadAllocatedBytes(Thread.currentThread().threadId()) - before;
                    } catch (Throwable problem) {
                        failure.compareAndSet(null, problem);
                    } finally {
                        done.countDown();
                    }
                });
            }
            if (!warmDone.await(30, TimeUnit.SECONDS)) throw new IllegalStateException("warmup deadline exceeded");
            if (failure.get() != null) throw new IllegalStateException("warmup failed");
            long gcCount = gcCount(), gcTime = gcTime();
            long begun = System.nanoTime();
            start.countDown();
            if (!done.await(30, TimeUnit.SECONDS)) throw new IllegalStateException("measurement deadline exceeded");
            long elapsed = System.nanoTime() - begun;
            long measuredGcCount = gcCount() - gcCount, measuredGcTime = gcTime() - gcTime;
            if (failure.get() != null || Arrays.stream(latencies).anyMatch(value -> value <= 0)
                    || Arrays.stream(allocated).anyMatch(value -> value < 0)) {
                throw new IllegalStateException("measurement incomplete");
            }
            Arrays.sort(latencies);
            var result = new LinkedHashMap<String, Object>();
            result.put("concurrency", concurrency);
            result.put("warmupOperations", warmup);
            result.put("measuredOperations", measured);
            result.put("elapsedSeconds", elapsed / 1_000_000_000.0);
            result.put("throughputOperationsPerSecond", measured * 1_000_000_000.0 / elapsed);
            result.put("p50Micros", percentile(latencies, 0.50));
            result.put("p95Micros", percentile(latencies, 0.95));
            result.put("p99Micros", percentile(latencies, 0.99));
            result.put("businessThreadAllocatedBytes", Arrays.stream(allocated).sum());
            result.put("businessThreadAllocatedBytesPerOperation", Arrays.stream(allocated).sum() / (double) measured);
            result.put("allocationCoverage", "measurement business worker threads only; excludes driver monitors/JIT/other threads");
            result.put("gcCollectionsDuringMeasurement", measuredGcCount);
            result.put("gcCollectionMillisDuringMeasurement", measuredGcTime);
            result.put("observedMaxBusinessInFlight", maxInFlight.get());
            result.put("configuredBusinessInFlight", concurrency);
            result.put("latencyDefinition", "caller wall time including pool wait/read/decode/verification; nearest-rank percentiles");
            return result;
        } finally {
            start.countDown();
            threads.shutdownNow();
            if (!threads.awaitTermination(5, TimeUnit.SECONDS)) {
                throw new IllegalStateException("owned workload executor did not terminate");
            }
        }
    }

    private static double percentile(final long[] values, final double fraction) {
        return values[(int) Math.ceil(values.length * fraction) - 1] / 1000.0;
    }
    private static long gcCount() {
        return ManagementFactory.getGarbageCollectorMXBeans().stream()
                .mapToLong(bean -> Math.max(0, bean.getCollectionCount())).sum();
    }
    private static long gcTime() {
        return ManagementFactory.getGarbageCollectorMXBeans().stream()
                .mapToLong(bean -> Math.max(0, bean.getCollectionTime())).sum();
    }
    private static void verify(final JsonObject value) {
        if (!value.get("version").getAsString().equals("1") || value.get("deleted").getAsBoolean()
                || !value.getAsJsonObject("document").get("text").getAsString().equals(TEXT)) {
            throw new IllegalStateException("owned dataset content changed");
        }
    }
    private static String key(final int index) { return "load_" + index; }
    private static String physicalCollection(final String namespace) {
        return "z_" + HexFormat.of().formatHex(namespace.getBytes(StandardCharsets.UTF_8)) + "__"
                + HexFormat.of().formatHex(COLLECTION.getBytes(StandardCharsets.UTF_8));
    }
    private static int number(final String value, final int min, final int max) {
        int number = Integer.parseInt(value);
        if (number < min || number > max) throw new IllegalArgumentException("workload budget invalid");
        return number;
    }
}
