package group.zn.zero.monitor;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.lang.management.GarbageCollectorMXBean;
import java.lang.reflect.Proxy;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import org.junit.jupiter.api.Test;

/** 实际GC聚合算法的全集/负值/预算验证。 @author zn */
class JvmGcAggregationTest {
    @Test
    void wholeAggregateUnknownIsOmittedAndMillisecondsConverted() {
        List<MetricSample> values = new ArrayList<>();
        assertEquals(MonitorSnapshot.ProbeStatus.SUCCESS,
                JvmMetricSampler.gc(values, Instant.EPOCH, List.of(bean(3, 500), bean(7, 1500))));
        assertEquals(List.of(10.0, 2.0), values.stream().map(MetricSample::value).toList());
        values.clear();
        assertEquals(MonitorSnapshot.ProbeStatus.UNSUPPORTED,
                JvmMetricSampler.gc(values, Instant.EPOCH, List.of(bean(3, 500), bean(-1, 1500))));
        assertEquals(List.of("zero_jvm_gc_collection_seconds_total"), values.stream().map(MetricSample::name).toList());
        assertEquals(2.0, values.getFirst().value());
        values.clear();
        JvmMetricSampler.gc(values, Instant.EPOCH, List.of(bean(-1, -1)));
        assertTrue(values.isEmpty());
    }

    @Test
    void noBeansUnsupportedOverBudgetAndOverflowFail() {
        List<MetricSample> values = new ArrayList<>();
        assertEquals(MonitorSnapshot.ProbeStatus.UNSUPPORTED, JvmMetricSampler.gc(values, Instant.EPOCH, List.of()));
        assertThrows(IllegalStateException.class, () -> JvmMetricSampler.gc(values, Instant.EPOCH, Collections.nCopies(17, bean(1, 1))));
        assertThrows(ArithmeticException.class, () -> JvmMetricSampler.gc(values, Instant.EPOCH, List.of(bean(Long.MAX_VALUE, 1), bean(1, 1))));
    }

    private static GarbageCollectorMXBean bean(final long count, final long millis) {
        return (GarbageCollectorMXBean) Proxy.newProxyInstance(JvmGcAggregationTest.class.getClassLoader(),
                new Class<?>[]{GarbageCollectorMXBean.class}, (proxy, method, args) -> switch (method.getName()) {
                    case "getCollectionCount" -> count;
                    case "getCollectionTime" -> millis;
                    default -> throw new UnsupportedOperationException();
                });
    }
}
