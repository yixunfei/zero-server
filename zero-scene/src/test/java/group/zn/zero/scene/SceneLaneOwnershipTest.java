package group.zn.zero.scene;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import group.zn.zero.actor.ActorMessage;
import group.zn.zero.actor.handler.ActorHandler;
import group.zn.zero.actor.scheduler.ActorScheduler;
import group.zn.zero.actor.scheduler.ActorSubscription;
import group.zn.zero.actor.scheduler.ExecutorActorScheduler;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;

/** 多场景并发、同场景顺序、查询快照与空场景回收验证。 @author zn */
class SceneLaneOwnershipTest {
    /** 注册或注销阶段失败时，其他已取得的句柄也必须全部回收。 */
    @Test void registrationAndCloseFailuresDoNotLeaveHandlersBehind() {
        var failedRegister = new IllegalStateException("register");
        var failedClose = new IllegalStateException("close");
        var scheduler = new ActorScheduler() {
            private int registered;
            private boolean failRegistration = true;
            @Override public ActorSubscription register(final Class<?> type, final ActorHandler handler) {
                if (failRegistration && registered == 2) throw failedRegister;
                registered++;
                return () -> {
                    if (--registered == 1) throw failedClose;
                };
            }
            @Override public CompletableFuture<Void> dispatch(final ActorMessage message) {
                throw new AssertionError("unexpected dispatch");
            }
        };
        var failure = assertThrows(IllegalStateException.class, () -> new LocalSceneService(scheduler));
        assertSame(failedRegister, failure);
        assertEquals(0, scheduler.registered);
        assertEquals(List.of(failedClose), List.of(failure.getSuppressed()));
        scheduler.failRegistration = false;
        var scenes = new LocalSceneService(scheduler);
        assertSame(failedClose, assertThrows(IllegalStateException.class, scenes::close));
        assertEquals(0, scheduler.registered);
    }

    @Test void independentLanesPreservePrivateStateAndSnapshots() throws Exception {
        var workers = Executors.newFixedThreadPool(8);
        var scheduler = new ExecutorActorScheduler(workers);
        try (var scenes = new LocalSceneService(scheduler)) {
            List<CompletableFuture<?>> pending = new ArrayList<>();
            for (int scene = 0; scene < 32; scene++) {
                scenes.enterScene(new SceneEnterRequest(1, "s" + scene, "trace")).toCompletableFuture().join();
            }
            for (int step = 0; step < 100; step++) {
                for (int scene = 0; scene < 32; scene++) pending.add(scenes.moveWithResult(new SceneMoveRequest(
                        1, "s" + scene, new ScenePosition(step, scene), "trace")).toCompletableFuture());
            }
            CompletableFuture.allOf(pending.toArray(CompletableFuture[]::new)).get(10, TimeUnit.SECONDS);
            for (int scene = 0; scene < 32; scene++) {
                String id = "s" + scene;
                List<SceneEntityState> snapshot = scenes.listEntities(id, "trace").toCompletableFuture().join();
                assertEquals(new ScenePosition(99, scene), snapshot.getFirst().position());
                assertThrows(UnsupportedOperationException.class, snapshot::clear);
                scenes.leaveScene(new SceneLeaveRequest(1, id, "trace")).toCompletableFuture().join();
                assertEquals(List.of(), scenes.listEntities(id, "trace").toCompletableFuture().join());
                scenes.enterScene(new SceneEnterRequest(1, id, "trace")).toCompletableFuture().join();
                assertEquals(new ScenePosition(0, 0), scenes.listEntities(id, "trace").toCompletableFuture().join().getFirst().position());
            }
        } finally { scheduler.close(); workers.shutdownNow(); }
    }
}
