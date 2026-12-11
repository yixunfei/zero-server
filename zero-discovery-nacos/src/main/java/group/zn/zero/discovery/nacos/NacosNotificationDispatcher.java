package group.zn.zero.discovery.nacos;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.discovery.DiscoveryErrorCode;
import java.util.ArrayDeque;
import java.util.HashSet;
import java.util.Set;
import java.util.function.BooleanSupplier;

/** Bounded notification ownership; SDK snapshot slots retain only their latest pending value. @author zn */
final class NacosNotificationDispatcher {
    private final int capacity;
    private final Set<Slot> owned = new HashSet<>();
    private final ArrayDeque<Slot> ready = new ArrayDeque<>();
    private Thread drainingThread;
    private long coalesced;

    NacosNotificationDispatcher(final int capacity) { this.capacity = capacity; }

    synchronized Slot reserve(final boolean oneShot) {
        if (owned.size() >= capacity) throw overloaded();
        var slot = new Slot(oneShot);
        owned.add(slot);
        return slot;
    }

    synchronized int pending() { return ready.size() + (int) owned.stream().filter(slot -> slot.running && slot.pending != null).count(); }
    synchronized int reserved() { return owned.size(); }
    synchronized long coalesced() { return coalesced; }

    static ZeroException overloaded() {
        return ZeroException.of(DiscoveryErrorCode.DISCOVERY_OVERLOADED, "discovery notification capacity exhausted", null);
    }

    void drain(final BooleanSupplier available) {
        do {
            synchronized (this) {
                if (drainingThread != null || !available.getAsBoolean()) return;
                drainingThread = Thread.currentThread();
            }
            try {
                while (available.getAsBoolean()) {
                    Slot slot;
                    Runnable action;
                    synchronized (this) {
                        slot = ready.pollFirst();
                        if (slot == null) break;
                        action = slot.pending;
                        slot.pending = null;
                        slot.running = true;
                    }
                    try { action.run(); }
                    finally {
                        synchronized (this) {
                            slot.running = false;
                            if (slot.oneShot) slot.closed = true;
                            if (slot.closed) slot.release();
                            else if (slot.pending != null) ready.addLast(slot);
                        }
                    }
                }
            } finally {
                synchronized (this) {
                    drainingThread = null;
                    notifyAll();
                }
            }
        } while (available.getAsBoolean() && pending() != 0);
    }

    synchronized void awaitIdle(final long deadline) {
        if (drainingThread == Thread.currentThread()) {
            throw ZeroException.of(DiscoveryErrorCode.REGISTRY_UNAVAILABLE, "cannot stop discovery inside its listener", null);
        }
        boolean interrupted = false;
        try {
            while (drainingThread != null) {
                long remaining = deadline - System.nanoTime();
                if (remaining <= 0) throw ZeroException.of(DiscoveryErrorCode.REGISTRY_UNAVAILABLE,
                        "discovery listener did not finish before stop deadline", null);
                try { java.util.concurrent.TimeUnit.NANOSECONDS.timedWait(this, remaining); }
                catch (InterruptedException failure) { interrupted = true; }
            }
        } finally {
            if (interrupted) Thread.currentThread().interrupt();
        }
    }

    synchronized void clear() {
        for (var slot : Set.copyOf(owned)) slot.close();
    }

    /** A subscription owns its slot until cancellation and actual delivery completion. */
    final class Slot implements AutoCloseable {
        private final boolean oneShot;
        private Runnable pending;
        private boolean running;
        private boolean closed;
        private long latestSequence;

        private Slot(final boolean oneShot) { this.oneShot = oneShot; }

        void submit(final Runnable action) {
            synchronized (NacosNotificationDispatcher.this) {
                enqueue(action);
            }
        }

        void submitSnapshot(final long sequence, final Runnable action) {
            synchronized (NacosNotificationDispatcher.this) {
                if (Long.compareUnsigned(sequence, latestSequence) <= 0) { coalesced++; return; }
                latestSequence = sequence;
                enqueue(action);
            }
        }

        private void enqueue(final Runnable action) {
            if (closed) return;
            if (pending != null) coalesced++;
            else if (!running) ready.addLast(this);
            pending = java.util.Objects.requireNonNull(action);
        }

        @Override public void close() {
            synchronized (NacosNotificationDispatcher.this) {
                closed = true;
                if (!running) release();
                else pending = null;
            }
        }

        private void release() {
            ready.remove(this);
            pending = null;
            owned.remove(this);
        }
    }
}
