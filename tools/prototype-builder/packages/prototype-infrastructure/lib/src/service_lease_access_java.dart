String serviceLeaseAccessJava({required bool replicated}) => _access
    .replaceAll('@SNAPSHOT@', replicated ? _replicaSnapshot
        : 'public record Snapshot(Status status, Cursor cursor, Endpoint endpoint) { }');

const _replicaSnapshot = r'''public record MemberEndpoint(String member, Endpoint endpoint) { }

    public record Snapshot(Status status, Cursor cursor, Endpoint endpoint, java.util.List<MemberEndpoint> members) {
        public Snapshot {
            members = java.util.List.copyOf(members);
        }

        public Snapshot(final Status status, final Cursor cursor, final Endpoint endpoint) {
            this(status, cursor, endpoint, java.util.List.of());
        }
    }''';

const _access = r'''package group.zn.zero.prototype;

import java.util.Objects;
import java.util.concurrent.CompletionStage;
import java.util.function.Supplier;

/** Process-owned operations explicitly selected on a leased directory node. @author zn */
public final class ServiceLeaseAccess {
    public enum Status { READY, ABSENT, UNCHANGED, BUSY, CLOSED }
    public enum Refresh { REFRESHED, THROTTLED, CLOSED }

    public record Cursor(String epoch, long version) {
        public Cursor {
            if (epoch == null || !epoch.matches("[0-9a-f]{32}") || version < 0) {
                throw new IllegalArgumentException("invalid directory cursor");
            }
        }
    }

    public record Endpoint(String incarnation, int port) { }
    @SNAPSHOT@

    public static final class Watch {
        private final CompletionStage<Snapshot> completion;
        private final Runnable cancel;

        Watch(final CompletionStage<Snapshot> completion, final Runnable cancel) {
            this.completion = completion;
            this.cancel = cancel;
        }

        /** Observation stage. Use cancel() to end the actual network wait. */
        public CompletionStage<Snapshot> completion() { return completion; }

        /** Aborts this handle's HTTP exchange. Concurrent completion can win. */
        public void cancel() { cancel.run(); }
    }

    @FunctionalInterface
    interface Watcher { Watch begin(Cursor since, int waitMillis); }

    private final Watcher watcher;
    private final Supplier<CompletionStage<Refresh>> refresher;

    ServiceLeaseAccess(final Watcher watcher, final Supplier<CompletionStage<Refresh>> refresher) {
        this.watcher = watcher;
        this.refresher = refresher;
    }

    /** Null cursor reads the initial snapshot. Positive waitMillis is bounded by the node's budget. */
    public Watch watch(final Cursor since, final int waitMillis) {
        if (watcher == null) throw new IllegalStateException("directory watch is not selected for this role");
        return watcher.begin(since, waitMillis);
    }

    /** Joins an ongoing heartbeat or starts a rate-bounded refresh under the publisher's lease. */
    public CompletionStage<Refresh> refresh() {
        if (refresher == null) throw new IllegalStateException("directory refresh is not selected for this role");
        return Objects.requireNonNull(refresher.get());
    }
}
''';
