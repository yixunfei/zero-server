package group.zn.zero.data.mongo;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.mongodb.client.MongoClients;
import com.mongodb.client.model.Filters;
import com.mongodb.client.model.Updates;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.game.persistence.GameDataError;
import group.zn.zero.game.persistence.GameRepositories;
import group.zn.zero.game.persistence.PersistentRooms;
import group.zn.zero.game.persistence.RoomCheckpoint;
import group.zn.zero.room.LocalRoomService;
import group.zn.zero.room.RoomId;
import group.zn.zero.room.RoomSnapshot;
import group.zn.zero.room.RoomState;
import group.zn.zero.room.RoomStats;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.bson.Document;
import org.junit.jupiter.api.Test;

/** 真实 Mongo 检查点：独立随机数据库，数据保留，不清理其他任务资源。 @author zn */
class MongoRoomCheckpointExternalIT {
    /** 关闭所有连接后重开，完整恢复运行中断线成员、原时间窗及版本。 */
    @Test void reconnectsToPersistedRoomsAcrossClientRestart() throws Exception {
        String database = database();
        var settings = MongoDriverSettings.fromSystemProperties();
        var original = new LocalRoomService();
        var id = new RoomId("running");
        original.create(id, 2, 30000);
        for (String player : List.of("one", "two")) {
            original.join(id, player).toCompletableFuture().join();
            original.ready(id, player).toCompletableFuture().join();
        }
        original.start(id).toCompletableFuture().join();
        original.disconnect(id, "two", 1000).toCompletableFuture().join();
        var expected = new RoomCheckpoint(id.value(), 0, original.snapshot(id), original.stats(id), 30000, 2000);
        try (var io = Executors.newFixedThreadPool(2);
                var client = MongoClients.create(settings.connectionString());
                var factory = new MongoDataAdapter().repositoryFactory(client, database, io)) {
            var rooms = new PersistentRooms(factory.create(GameRepositories.ROOMS));
            assertEquals(expected.withVersion(1), rooms.save(expected).toCompletableFuture().get(10, TimeUnit.SECONDS));
        }
        try (var io = Executors.newFixedThreadPool(2);
                var client = MongoClients.create(settings.connectionString());
                var factory = new MongoDataAdapter().repositoryFactory(client, database, io)) {
            var rooms = new PersistentRooms(factory.create(GameRepositories.ROOMS));
            var loaded = rooms.loadAll(1, 10).toCompletableFuture().get(10, TimeUnit.SECONDS);
            assertEquals(List.of(expected.withVersion(1)), loaded);
            var restored = new LocalRoomService();
            var record = loaded.getFirst();
            var recovery = record.recoveryState();
            restored.restore(recovery.snapshot(), recovery.stats(), recovery.reconnectWindowMillis());
            assertThrows(CompletionException.class, () -> restored.reconnect(id, "one", 32001).toCompletableFuture().join());
            restored.reconnect(id, "one", 32000).toCompletableFuture().join();
            assertThrows(CompletionException.class, () -> restored.reconnect(id, "two", 31001).toCompletableFuture().join());
            restored.reconnect(id, "two", 31000).toCompletableFuture().join();
            var updated = new RoomCheckpoint(id.value(), record.version(), restored.snapshot(id), restored.stats(id), 30000, 2000);
            assertEquals(2, rooms.save(updated).toCompletableFuture().get(10, TimeUnit.SECONDS).version());
        }
    }

    /** 同一版本两个真实连接竞争只有一个成功，旧版本不会覆盖胜者。 */
    @Test void concurrentCasHasExactlyOneWinner() throws Exception {
        String database = database();
        var settings = MongoDriverSettings.fromSystemProperties();
        try (var io = Executors.newFixedThreadPool(4);
                var first = MongoClients.create(settings.connectionString());
                var second = MongoClients.create(settings.connectionString());
                var firstFactory = new MongoDataAdapter().repositoryFactory(first, database, io);
                var secondFactory = new MongoDataAdapter().repositoryFactory(second, database, io)) {
            var left = new PersistentRooms(firstFactory.create(GameRepositories.ROOMS));
            var right = new PersistentRooms(secondFactory.create(GameRepositories.ROOMS));
            var saved = left.save(empty("room", 0)).toCompletableFuture().get(10, TimeUnit.SECONDS);
            var a = left.save(saved).handle((value, error) -> result(error)).toCompletableFuture();
            var b = right.save(saved).handle((value, error) -> result(error)).toCompletableFuture();
            CompletableFuture.allOf(a, b).get(10, TimeUnit.SECONDS);
            assertEquals(1, a.join() + b.join());
            assertEquals(2, left.loadAll(1, 1).toCompletableFuture().get(10, TimeUnit.SECONDS).getFirst().version());
        }
    }

    /** 真实分页后页损坏时全量加载失败；修复测试污染后同一服务重新成功加载。 */
    @Test void damagedSecondPageNeverReturnsPartialRecovery() throws Exception {
        String database = database();
        var settings = MongoDriverSettings.fromSystemProperties();
        try (var io = Executors.newFixedThreadPool(2);
                var client = MongoClients.create(settings.connectionString());
                var factory = new MongoDataAdapter().repositoryFactory(client, database, io)) {
            var rooms = new PersistentRooms(factory.create(GameRepositories.ROOMS));
            for (String id : List.of("a", "b", "c")) {
                rooms.save(empty(id, 0)).toCompletableFuture().get(10, TimeUnit.SECONDS);
            }
            var db = client.getDatabase(database);
            var collection = db.getCollection(db.listCollectionNames().first());
            Document last = collection.find().sort(new Document("_id", -1)).first();
            var filter = Filters.eq("_id", last.getString("_id"));
            collection.updateOne(filter, Updates.set("codecVersion", 999));
            try {
                var error = assertThrows(CompletionException.class, () -> rooms.loadAll(1, 3).toCompletableFuture().join());
                assertEquals(GameDataError.ROOM_PERSISTENCE_UNAVAILABLE,
                        assertInstanceOf(ZeroException.class, error.getCause()).errorCode());
            } finally {
                collection.updateOne(filter, Updates.set("codecVersion", last.getInteger("codecVersion")));
            }
            assertEquals(3, rooms.loadAll(1, 3).toCompletableFuture().get(10, TimeUnit.SECONDS).size());
            assertThrows(CompletionException.class, () -> rooms.loadAll(1, 2).toCompletableFuture().join());
        }
    }

    private static int result(final Throwable error) {
        if (error == null) return 1;
        Throwable cause = error;
        while (cause instanceof CompletionException && cause.getCause() != null) cause = cause.getCause();
        assertEquals(GameDataError.ROOM_PERSISTENCE_UNAVAILABLE, assertInstanceOf(ZeroException.class, cause).errorCode());
        return 0;
    }

    private static RoomCheckpoint empty(final String id, final long version) {
        return new RoomCheckpoint(id, version, new RoomSnapshot(new RoomId(id), RoomState.WAITING,
                2, List.of(), 0, null, null), new RoomStats(0, 0, 0, 0, 0, 0), 30000, 2000);
    }

    private static String database() {
        String name = "room_recovery_" + UUID.randomUUID().toString().replace("-", "");
        assertTrue(name.startsWith("room_recovery_"));
        System.out.println("ROOM_RECOVERY_TEST_DATABASE=" + name);
        return name;
    }
}
