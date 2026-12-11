package group.zn.zero.net;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.error.NetErrorCode;
import java.time.Duration;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 单调期限、回绕及输入边界；确定性时钟不以sleep掩盖边界。 @author zn */
class RequestDeadlineTest {
    @Test void deadlineIsNotRenewedAndExpiresAtExactBoundary() {
        var clock = new AtomicLong(100);
        var deadline = new RequestDeadline(Duration.ofMillis(2), clock::get);
        assertEquals(2000000, deadline.remainingNanos());
        deadline.requireRemaining();
        clock.addAndGet(1999999);
        assertEquals(1, deadline.remainingNanos());
        assertFalse(deadline.expired());
        clock.incrementAndGet();
        assertTrue(deadline.expired());
        assertEquals(NetErrorCode.REQUEST_TIMEOUT,
                assertThrows(ZeroException.class, deadline::requireRemaining).errorCode());
        clock.incrementAndGet();
        assertEquals(0, deadline.remainingNanos());
    }

    @Test void nanoTimeSignAndWrapDoNotCreateAnExtraDeadline() {
        var clock = new AtomicLong(Long.MAX_VALUE - 100);
        var deadline = new RequestDeadline(Duration.ofMillis(1), clock::get);
        clock.addAndGet(999999);
        assertEquals(1, deadline.remainingNanos());
        clock.incrementAndGet();
        assertTrue(deadline.expired());
        var negative = new RequestDeadline(Duration.ofMillis(1), clock::get);
        assertEquals(1000000, negative.remainingNanos());
    }

    @Test void invalidOrAmbiguousTimeoutsAreRejectedWithoutResources() {
        for (Duration invalid : new Duration[] {Duration.ZERO, Duration.ofMillis(-1),
                Duration.ofNanos(999999), Duration.ofNanos(1000001), Duration.ofMillis(300001),
                Duration.ofSeconds(Long.MAX_VALUE)}) {
            assertThrows(IllegalArgumentException.class, () -> RequestDeadline.after(invalid));
        }
        assertThrows(NullPointerException.class, () -> RequestDeadline.after(null));
        assertThrows(NullPointerException.class, () -> new RequestDeadline(Duration.ofMillis(1), null));
        var clock = new AtomicLong();
        assertEquals(300000000000L,
                new RequestDeadline(Duration.ofMillis(300000), clock::get).remainingNanos());
        assertTrue(RequestDeadline.after(Duration.ofSeconds(30)).remainingNanos() <= 30000000000L);
    }
}
