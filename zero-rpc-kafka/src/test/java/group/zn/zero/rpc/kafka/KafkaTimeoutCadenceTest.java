package group.zn.zero.rpc.kafka;

import java.time.Duration;
import java.time.Instant;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 计时器短暂延迟后仍按真实期限清理，不能将延迟累加到后续每个tick。 @author zn */
class KafkaTimeoutCadenceTest {
    @Test void schedulerStallDoesNotShiftTheRequestDeadline() throws Exception {
        var entered = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        var expired = new CountDownLatch(1);
        try (var timer = Executors.newSingleThreadScheduledExecutor()) {
            timer.execute(() -> {
                entered.countDown();
                try { release.await(); }
                catch (InterruptedException failure) { Thread.currentThread().interrupt(); }
            });
            assertTrue(entered.await(2, TimeUnit.SECONDS));
            try (var wheel = new KafkaRpcTimeoutWheel(Duration.ofMillis(20), 128,
                    (id, token) -> expired.countDown(), timer)) {
                wheel.schedule("cadence", Instant.now().plusMillis(700), 1);
                // 模拟GC/调度器停顿；释放后距离业务期限仍有约200ms。
                Thread.sleep(500);
                release.countDown();
                assertTrue(expired.await(450, TimeUnit.MILLISECONDS), "scheduler stall shifted the request deadline");
            } finally { release.countDown(); }
        }
    }
}
