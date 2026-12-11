package group.zn.zero.security;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;

/** 派生请求标识不能重置原认证的单调寿命。 @author zn */
class SecurityRequestIdentityTest {
    @Test void requestIdentifiersShareOriginalExpiryAcrossClockRollback() {
        Instant now = Instant.now();
        var tick = new AtomicLong();
        var original = new SecurityContext("subject", now, now.plusSeconds(1), "tcp", "peer", "peer",
                "entry", "entry", Set.of("write"), Map.of(), Clock.fixed(now, ZoneOffset.UTC), tick::get);
        tick.set(900_000_000);
        var derived = original.withRequestIdentifiers("child-trace", "child-request");
        assertEquals("entry", original.correlationId());
        assertEquals("child-request", derived.correlationId());
        assertEquals("child-trace", derived.traceId());
        assertEquals(original.permissions(), derived.permissions());
        assertFalse(derived.expired(now.minusSeconds(1)));
        tick.set(1_000_000_000);
        assertTrue(derived.expired(now.minusSeconds(1)));
        assertTrue(original.expired(now.minusSeconds(1)));
        assertTrue(derived.withRequestIdentifiers("later", "later").expired(now.minusSeconds(2)));
    }
}
