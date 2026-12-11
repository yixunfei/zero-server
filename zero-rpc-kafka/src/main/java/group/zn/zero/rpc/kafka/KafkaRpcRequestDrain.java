package group.zn.zero.rpc.kafka;

import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/** Actual delivery lifecycle for a permanently retiring exclusive subscription. @author zn */
final class KafkaRpcRequestDrain {
    /** Delivery concurrency is bounded by the Kafka worker and its polling configuration. */
    private int active;
    private boolean sealed;
    private final CompletableFuture<Void> drained = new CompletableFuture<>();

    /** Short admission boundary. No IO or callbacks execute while holding the monitor. */
    synchronized boolean enter() {
        if (sealed) return false;
        active++;
        return true;
    }

    /** Release after the real response submission reaches a terminal state. */
    void release() {
        boolean done;
        synchronized (this) { active--; done = sealed && active == 0; }
        if (done) drained.complete(null);
    }

    /** Seal admission and return an independent observation of already admitted work. */
    CompletionStage<Void> seal() {
        boolean done;
        synchronized (this) { sealed = true; done = active == 0; }
        if (done) drained.complete(null);
        return drained.minimalCompletionStage();
    }
}
