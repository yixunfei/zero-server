package group.zn.zero.hotupdate.cluster;

import group.zn.zero.hotupdate.config.RemoteConfigKey;
import group.zn.zero.hotupdate.config.RemoteConfigSnapshot;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 最后一个节点确认时也必须遵守整个发布的累计期限。 */
class ClusterDeadlineTest {
    @Test
    void lateLastAcknowledgementIsCompensated() {
        var ticker = new AtomicLong();
        var rolledBack = new AtomicBoolean();
        var node = new ClusterConfigNode() {
            @Override public String nodeId() { return "last"; }
            @Override public boolean prepare(String id, RemoteConfigSnapshot snapshot) { return true; }
            @Override public boolean apply(String id) { ticker.set(10); return true; }
            @Override public void rollback(String id) { rolledBack.set(true); }
        };
        var snapshot = new RemoteConfigSnapshot(new RemoteConfigKey("default", "game", "config"),
                "v1", "sha", Map.of(), Instant.EPOCH);
        var publication = new ClusterConfigPublication("operation", snapshot, "admin", Duration.ofNanos(10),
                Instant.EPOCH);
        var result = new DefaultClusterConfigCoordinator(List.of(node), ticker::get).publish(publication);
        assertEquals(ClusterConfigStatus.TIMED_OUT, result.status());
        assertTrue(rolledBack.get());
    }
}
