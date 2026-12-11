package group.zn.zero.room;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.actor.scheduler.LocalActorScheduler;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletionException;
import org.junit.jupiter.api.Test;

/** 持久检查点恢复边界；不恢复连接或内存事件历史。@author zn */
class RoomRestoreBoundaryTest {
    /** 恢复保留断线时间、序号和统计，重启耗时不重置重连窗口。 */
    @Test void restoresRunningRoomAndOriginalDisconnectWindow() {
        var original = runningRoom();
        var id = new RoomId("restore");
        original.disconnect(id, "two", 1000).toCompletableFuture().join();
        List<RoomEvent> delivered = new ArrayList<>();
        var restored = new LocalRoomService(new LocalActorScheduler(), delivered::add);
        restored.restore(original.snapshot(id), original.stats(id), 100);
        assertEquals(original.snapshot(id), restored.snapshot(id));
        assertEquals(original.stats(id), restored.stats(id));
        assertTrue(restored.events(id).isEmpty());
        assertTrue(delivered.isEmpty());
        assertTrue(restored.eventHistory(id, -1).gap());
        assertEquals(original.snapshot(id).sequence(), restored.eventHistory(id, -1).latestSequence());
        assertFalse(restored.eventHistory(id, original.snapshot(id).sequence()).gap());
        assertThrows(CompletionException.class, () -> restored.reconnect(id, "two", 1101).toCompletableFuture().join());
        assertThrows(CompletionException.class, () -> restored.reconnect(id, "two", 999).toCompletableFuture().join());
        restored.reconnect(id, "two", 1100).toCompletableFuture().join();
        assertEquals(1, restored.stats(id).reconnects());
        assertEquals(original.snapshot(id).sequence() + 1, delivered.getFirst().sequence());
        assertTrue(restored.eventHistory(id, -1).gap());
        assertFalse(restored.eventHistory(id, original.snapshot(id).sequence()).gap());
        var before = restored.snapshot(id);
        assertThrows(IllegalStateException.class, () -> restored.restore(original.snapshot(id), original.stats(id), 100));
        assertEquals(before, restored.snapshot(id));
    }

    /** 同一成员可以多次重连并重新准备，累计次数允许超过加入次数。 */
    @Test void preservesRepeatedReconnectsAndEpochZeroDisconnect() {
        var original = new LocalRoomService(new LocalActorScheduler());
        var id = new RoomId("waiting");
        original.create(id, 1, 100);
        original.join(id, "one").toCompletableFuture().join();
        for (int index = 0; index < 3; index++) {
            original.ready(id, "one").toCompletableFuture().join();
            original.disconnect(id, "one", 0).toCompletableFuture().join();
            var restored = new LocalRoomService(new LocalActorScheduler());
            restored.restore(original.snapshot(id), original.stats(id), 100);
            restored.reconnect(id, "one", 50).toCompletableFuture().join();
            original = restored;
        }
        assertEquals(3, original.stats(id).reconnects());
        assertEquals(3, original.stats(id).readyChanges());
    }

    /** 已结算结果及统计保持，恢复不会再次发出结算通知。 */
    @Test void restoresSettledAndEmptyWaitingStates() {
        var original = runningRoom();
        var id = new RoomId("restore");
        original.settle(id, "match", "finished").toCompletableFuture().join();
        var restored = new LocalRoomService(new LocalActorScheduler());
        restored.restore(original.snapshot(id), original.stats(id), 100);
        assertEquals(new Settlement("match", "finished"), restored.settle(id, "match", "finished").toCompletableFuture().join());
        assertTrue(restored.events(id).isEmpty());
        var empty = new RoomSnapshot(new RoomId("empty"), RoomState.WAITING, 1, List.of(), 0, null, null);
        restored.restore(empty, new RoomStats(0, 0, 0, 0, 0, 0), 0);
        assertEquals(empty, restored.snapshot(empty.roomId()));
    }

    /** 非法状态、统计、重复成员和容量不留下可读取的半恢复房间。 */
    @Test void rejectsInvalidCheckpointWithoutPartialState() {
        var service = new LocalRoomService(new LocalActorScheduler());
        var id = new RoomId("invalid");
        var zero = new RoomStats(0, 0, 0, 0, 0, 0);
        var invalids = List.of(
                new RoomSnapshot(id, RoomState.WAITING, 1, List.of(new RoomMember("p", PlayerSlot.PLAYING, 0)), 1, null, null),
                new RoomSnapshot(id, RoomState.WAITING, 2, List.of(new RoomMember("p", PlayerSlot.JOINED, 0),
                        new RoomMember("p", PlayerSlot.JOINED, 0)), 2, null, null),
                new RoomSnapshot(id, RoomState.WAITING, 1, List.of(), 0, "match", "finished"),
                new RoomSnapshot(id, RoomState.CLOSED, 1, List.of(), 0, null, null),
                new RoomSnapshot(id, RoomState.WAITING, 1, List.of(), Long.MAX_VALUE, null, null));
        for (RoomSnapshot snapshot : invalids) {
            assertThrows(IllegalArgumentException.class, () -> service.restore(snapshot, zero, 0));
            assertThrows(IllegalStateException.class, () -> service.snapshot(id));
        }
        var valid = new RoomSnapshot(id, RoomState.WAITING, 1, List.of(), 0, null, null);
        assertThrows(IllegalArgumentException.class, () -> service.restore(valid, zero, -1));
        assertThrows(IllegalArgumentException.class, () -> service.restore(valid, new RoomStats(0, 0, 0, 0, -1, 0), 0));
        assertThrows(IllegalStateException.class, () -> service.snapshot(id));
    }

    private static LocalRoomService runningRoom() {
        var service = new LocalRoomService(new LocalActorScheduler());
        var id = new RoomId("restore");
        service.create(id, 2, 100);
        for (String player : List.of("one", "two")) {
            service.join(id, player).toCompletableFuture().join();
            service.ready(id, player).toCompletableFuture().join();
        }
        service.start(id).toCompletableFuture().join();
        return service;
    }
}
