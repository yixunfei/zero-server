package group.zn.zero.runtime.spi;

import java.time.Duration;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;

/** 阶段在开始刻度与后续刻度上使用相同的纳秒饱和规则。 */
class RuntimeDeadlineTest {
    @Test
    void remainingAlwaysFitsTheLifecycleNanosecondWait() {
        var ticker = new AtomicLong();
        var deadline = RuntimeDeadline.using(Duration.ofSeconds(Long.MAX_VALUE), ticker::get);
        assertEquals(Long.MAX_VALUE, deadline.remaining().toNanos());
        ticker.incrementAndGet();
        assertEquals(Long.MAX_VALUE - 1, deadline.remaining().toNanos());
    }
}
