import com.sun.management.ThreadMXBean;
import group.zn.zero.rpc.discovery.RoundRobinRpcServiceResolver;
import group.zn.zero.rpc.discovery.RpcServiceInstance;
import group.zn.zero.rpc.discovery.RpcServiceQuery;
import java.lang.management.ManagementFactory;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.CyclicBarrier;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

/** Finite allocation/latency probe, not a capacity or production SLO benchmark. @author zn */
public final class RpcRoutingSnapshotBenchmark {
    private static final int WARMUP = 50_000;
    private static final int OPERATIONS = 100_000;
    private static final int SAMPLE_EVERY = 16;
    private static volatile long consumed;

    private RpcRoutingSnapshotBenchmark() { }

    public static void main(String[] args) throws Exception {
        int scopes = Integer.parseInt(args[0]);
        int threads = Integer.parseInt(args[1]);
        if ((scopes != 1 && scopes != 8) || (threads != 1 && threads != 4)) {
            throw new IllegalArgumentException("scopes 1|8, threads 1|4 required");
        }
        var instances = new ArrayList<RpcServiceInstance>();
        var queries = new RpcServiceQuery[scopes];
        for (int scope = 0; scope < scopes; scope++) {
            queries[scope] = RpcServiceQuery.of("service-" + scope, 1).withTransport("kafka");
            for (int id = 0; id < 8; id++) {
                instances.add(new RpcServiceInstance("service-" + scope, 1, "p" + id, "kafka", "request." + id,
                        "consumer." + id, "127.0.0.1", 1, "DEFAULT_GROUP", "DEFAULT", "local", true, true, 1, Map.of()));
            }
        }
        var resolver = new RoundRobinRpcServiceResolver(instances);
        var bean = (ThreadMXBean) ManagementFactory.getThreadMXBean();
        bean.setThreadAllocatedMemoryEnabled(true);
        bean.setThreadCpuTimeEnabled(true);
        var barrier = new CyclicBarrier(threads);
        List<Result> results = new ArrayList<>();
        long gcCount = gcCount();
        long gcTime = gcTime();
        long processCpu = ((com.sun.management.OperatingSystemMXBean) ManagementFactory.getOperatingSystemMXBean()).getProcessCpuTime();
        long start = System.nanoTime();
        try (var executor = Executors.newFixedThreadPool(threads)) {
            var work = new ArrayList<Callable<Result>>();
            for (int thread = 0; thread < threads; thread++) work.add(() -> run(resolver, queries, bean, barrier));
            for (var future : executor.invokeAll(work, 30, TimeUnit.SECONDS)) results.add(future.get());
        }
        long elapsed = System.nanoTime() - start;
        long[] samples = results.stream().flatMapToLong(r -> Arrays.stream(r.samples())).sorted().toArray();
        long allocated = results.stream().mapToLong(Result::allocated).sum();
        long cpu = results.stream().mapToLong(Result::cpu).sum();
        long measured = results.stream().mapToLong(Result::elapsed).max().orElseThrow();
        long operations = (long) threads * OPERATIONS;
        long used = Runtime.getRuntime().totalMemory() - Runtime.getRuntime().freeMemory();
        System.out.printf(Locale.ROOT,
                "{\"scopes\":%d,\"instances\":%d,\"threads\":%d,\"warmupPerThread\":%d,\"operations\":%d,\"sampleEvery\":%d,"
                + "\"throughputOpsSec\":%.3f,\"p50Nanos\":%d,\"p95Nanos\":%d,\"p99Nanos\":%d,\"bytesPerOperation\":%.3f,"
                + "\"workerCpuNanosPerOperation\":%.3f,\"gcCountIncludingWarmup\":%d,\"gcMillisIncludingWarmup\":%d,"
                + "\"processCpuNanosIncludingWarmup\":%d,\"wallNanosIncludingWarmup\":%d,\"heapUsedAfterBytes\":%d,"
                + "\"liveThreadsAfter\":%d,\"peakThreads\":%d,\"queues\":0,\"maxConcurrentCalls\":%d,\"checksum\":%d}%n",
                scopes, instances.size(), threads, WARMUP, operations, SAMPLE_EVERY, operations * 1e9 / measured,
                percentile(samples, 0.50), percentile(samples, 0.95), percentile(samples, 0.99), allocated / (double) operations,
                cpu / (double) operations, gcCount() - gcCount, gcTime() - gcTime,
                ((com.sun.management.OperatingSystemMXBean) ManagementFactory.getOperatingSystemMXBean()).getProcessCpuTime() - processCpu,
                elapsed, used, bean.getThreadCount(), bean.getPeakThreadCount(), threads, consumed);
    }

    private static Result run(RoundRobinRpcServiceResolver resolver, RpcServiceQuery[] queries,
            ThreadMXBean bean, CyclicBarrier barrier) throws Exception {
        long checksum = 0;
        for (int i = 0; i < WARMUP; i++) checksum += resolver.resolve(queries[i % queries.length]).instance().port();
        long[] samples = new long[OPERATIONS / SAMPLE_EVERY];
        barrier.await(10, TimeUnit.SECONDS);
        long id = Thread.currentThread().threadId();
        long allocated = bean.getThreadAllocatedBytes(id);
        long cpu = bean.getCurrentThreadCpuTime();
        long start = System.nanoTime();
        for (int i = 0; i < OPERATIONS; i++) {
            boolean sample = i % SAMPLE_EVERY == 0;
            long before = sample ? System.nanoTime() : 0;
            var result = resolver.resolve(queries[i % queries.length]);
            if (sample) samples[i / SAMPLE_EVERY] = System.nanoTime() - before;
            if (result.candidateCount() != 8) throw new AssertionError("candidate scope changed");
            checksum += result.instance().port();
        }
        long elapsed = System.nanoTime() - start;
        consumed = checksum;
        return new Result(samples, bean.getThreadAllocatedBytes(id) - allocated, bean.getCurrentThreadCpuTime() - cpu, elapsed);
    }

    private static long percentile(long[] values, double percentile) { return values[(int) (values.length * percentile) - 1]; }
    private static long gcCount() { return ManagementFactory.getGarbageCollectorMXBeans().stream().mapToLong(b -> Math.max(0, b.getCollectionCount())).sum(); }
    private static long gcTime() { return ManagementFactory.getGarbageCollectorMXBeans().stream().mapToLong(b -> Math.max(0, b.getCollectionTime())).sum(); }
    private record Result(long[] samples, long allocated, long cpu, long elapsed) { }
}
