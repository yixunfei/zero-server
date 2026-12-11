package group.zn.zero.runtime.bootstrap;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotSame;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/** 关闭失败不是成功；晚完成责任与单次资源释放分开验证。 @author zn */
class CloseSequenceTest {
    @Test void orderAndLateCompletionKeepOriginalFailure() {
        var calls = new ArrayList<String>();
        var attempts = new AtomicInteger();
        var first = new IOException("fixture pending");
        var sequence = new CloseSequence(
                CloseSequence.once(() -> calls.add("network")),
                CloseSequence.repeatable(() -> {
                    calls.add("rpc");
                    if (attempts.getAndIncrement() == 0) throw first;
                }), CloseSequence.once(() -> calls.add("monitor")));
        var initial = assertThrows(ZeroException.class, sequence::close);
        var repeated = assertThrows(ZeroException.class, sequence::close);
        assertNotSame(initial, repeated);
        assertSame(first, initial.getCause());
        assertSame(first, repeated.getCause());
        assertEquals("ZERO-RUNTIME-RESOURCE-CLOSE-FAILED", repeated.code());
        assertEquals(List.of("network", "rpc", "monitor", "rpc"), calls);
        assertEquals(0, repeated.getSuppressed().length);
    }

    @Test void boundedFailuresAndNoTryWithResourcesSelfSuppression() {
        var first = new IllegalStateException("fixture first");
        var other = new IOException("fixture other");
        var sequence = new CloseSequence(CloseSequence.repeatable(() -> { throw first; }),
                CloseSequence.once(() -> { throw other; }));
        for (int i = 0; i < 20; i++) {
            var failure = assertThrows(ZeroException.class, sequence::close);
            assertSame(first, failure.getCause());
            assertEquals(1, failure.getSuppressed().length);
            assertSame(other, failure.getSuppressed()[0]);
        }
        assertEquals(0, first.getSuppressed().length);
        var report = assertThrows(ZeroException.class, () -> {
            try (sequence) { sequence.close(); }
        });
        assertEquals(2, report.getSuppressed().length);
        assertTrue(report.getSuppressed()[1] instanceof ZeroException);
        assertSame(first, report.getSuppressed()[1].getCause());
    }

    @Test void duplicateFailureAndFatalEscalationRemainBounded() {
        var first = new IllegalArgumentException("fixture");
        var fatal = new AssertionError("fixture fatal");
        var calls = new AtomicInteger();
        var sequence = new CloseSequence(CloseSequence.repeatable(() -> {
            if (calls.getAndIncrement() == 0) throw first;
            throw fatal;
        }), CloseSequence.once(() -> { throw first; }));
        assertEquals(0, assertThrows(ZeroException.class, sequence::close).getSuppressed().length);
        for (int i = 0; i < 3; i++) {
            var report = assertThrows(Error.class, sequence::close);
            assertSame(first, report.getCause());
            assertEquals(1, report.getSuppressed().length);
            assertSame(fatal, report.getSuppressed()[0]);
        }
    }

    @Test void interruptionAndAllRemainingCleanupArePreserved() {
        var calls = new AtomicInteger();
        var sequence = new CloseSequence(CloseSequence.once(() -> { throw new InterruptedException("fixture"); }),
                CloseSequence.once(() -> {
                    assertTrue(Thread.interrupted());
                    calls.incrementAndGet();
                }));
        try {
            assertThrows(ZeroException.class, sequence::close);
            assertTrue(Thread.currentThread().isInterrupted());
            assertEquals(1, calls.get());
        } finally { Thread.interrupted(); }
        assertFalse(Thread.currentThread().isInterrupted());
        var clearing = new CloseSequence(CloseSequence.once(() -> Thread.interrupted()));
        Thread.currentThread().interrupt();
        try { clearing.close(); assertTrue(Thread.currentThread().isInterrupted()); }
        finally { Thread.interrupted(); }
    }

    @Test void declarationsAreCopiedAndDoNotAcquireResources() {
        assertThrows(NullPointerException.class, () -> CloseSequence.once(null));
        assertThrows(NullPointerException.class, () -> new CloseSequence((CloseSequence.Action) null));
        var calls = new AtomicInteger();
        var action = CloseSequence.once(() -> calls.incrementAndGet());
        var input = new CloseSequence.Action[]{action};
        var first = new CloseSequence(input);
        input[0] = null;
        assertEquals(0, calls.get());
        first.close(); first.close();
        new CloseSequence(action).close();
        new CloseSequence().close();
        assertEquals(2, calls.get());
    }
}
