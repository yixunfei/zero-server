package group.zn.zero.game.persistence;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.envelope.EnvelopeRepositoryFactory;
import group.zn.zero.data.model.PageRequest;
import group.zn.zero.data.model.PageResult;
import group.zn.zero.data.repository.CrudRepository;
import group.zn.zero.protocol.buffer.ZeroReader;
import group.zn.zero.protocol.buffer.ZeroWriter;
import group.zn.zero.room.LocalRoomService;
import group.zn.zero.room.RoomId;
import group.zn.zero.room.RoomSnapshot;
import group.zn.zero.room.RoomState;
import group.zn.zero.room.RoomStats;
import java.lang.reflect.Proxy;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.Function;
import org.junit.jupiter.api.Test;

/** 检查点实际 codec、CAS、有界分页和失败边界；不替代真实 Mongo 验收。 @author zn */
class PersistentRoomsTest {
    /** 真实信封 codec 往返、CAS 冲突以及新服务实例加载。 */
    @Test void checkpointsRoundTripAndRestoreAfterServiceRestart() {
        try (var factory = EnvelopeRepositoryFactory.inMemory(Runnable::run)) {
            var repository = factory.create(GameRepositories.ROOMS);
            var service = new PersistentRooms(repository);
            assertEquals(checkpoint("b", 1), service.save(checkpoint("b", 0)).toCompletableFuture().join());
            service.save(checkpoint("a", 0)).toCompletableFuture().join();
            assertUnavailable(() -> service.save(checkpoint("a", 0)).toCompletableFuture().join());
            var loaded = new PersistentRooms(repository).loadAll(1, 2).toCompletableFuture().join();
            assertEquals(List.of(checkpoint("a", 1), checkpoint("b", 1)), loaded);
            assertThrows(UnsupportedOperationException.class, () -> loaded.clear());
            var rooms = new LocalRoomService();
            for (RoomCheckpoint record : loaded) {
                rooms.restore(record.snapshot(), record.stats(), record.reconnectWindowMillis());
            }
            assertEquals(checkpoint("a", 1).snapshot(), rooms.snapshot(new RoomId("a")));
        }
    }

    /** 有界分页拒绝空进展、错误总数/游标、重复记录、未持久版本以及第二页读取失败。 */
    @Test void rejectsIncompleteAndInconsistentPages() {
        List<PageResult<RoomCheckpoint>> invalid = List.of(
                new PageResult<>(List.of(), "0", 1),
                new PageResult<>(List.of(checkpoint("a", 1)), null, 2),
                new PageResult<>(List.of(checkpoint("a", 1)), "wrong", 2),
                new PageResult<>(List.of(checkpoint("a", 1)), "1", 1),
                new PageResult<>(List.of(checkpoint("a", 0)), null, 1),
                new PageResult<>(List.of(), null, -1));
        for (var page : invalid) {
            var service = new PersistentRooms(pages(request -> CompletableFuture.completedFuture(page)));
            assertUnavailable(() -> service.loadAll(1, 2).toCompletableFuture().join());
        }
        var repeated = new PersistentRooms(pages(request -> CompletableFuture.completedFuture(
                new PageResult<>(List.of(checkpoint("a", 1)), request.offset() == 0 ? "1" : null, 2))));
        assertUnavailable(() -> repeated.loadAll(1, 2).toCompletableFuture().join());
        var failed = new PersistentRooms(pages(request -> request.offset() == 0
                ? CompletableFuture.completedFuture(new PageResult<>(List.of(checkpoint("a", 1)), "1", 2))
                : CompletableFuture.failedFuture(new IllegalStateException("read failed"))));
        assertUnavailable(() -> failed.loadAll(1, 2).toCompletableFuture().join());
    }

    /** 数量预算及空仓库准确处理，同步分页不会递归耗尽栈。 */
    @Test void enforcesBudgetAndHandlesManySynchronousPages() {
        var reads = new AtomicInteger();
        var service = new PersistentRooms(pages(request -> {
            reads.incrementAndGet();
            int next = request.offset() + 1;
            return CompletableFuture.completedFuture(new PageResult<>(List.of(checkpoint("r" + next, 1)),
                    next == 10000 ? null : Integer.toString(next), 10000));
        }));
        assertUnavailable(() -> service.loadAll(0, 1).toCompletableFuture().join());
        assertEquals(0, reads.get());
        assertUnavailable(() -> service.loadAll(1, 1).toCompletableFuture().join());
        assertEquals(10000, service.loadAll(1, 10000).toCompletableFuture().join().size());
        var empty = new PersistentRooms(pages(request -> CompletableFuture.completedFuture(new PageResult<>(List.of(), null, 0))));
        assertTrue(empty.loadAll(1, 1).toCompletableFuture().join().isEmpty());
    }

    /** 实际信封仓库提交后丢失回执，可显式读取确认版本，期间没有自动第二次保存。 */
    @Test void acknowledgedLossCanBeReconciledByExplicitRead() {
        try (var factory = EnvelopeRepositoryFactory.inMemory(Runnable::run)) {
            var delegate = factory.create(GameRepositories.ROOMS);
            var writes = new AtomicInteger();
            @SuppressWarnings("unchecked")
            var repository = (CrudRepository<String, RoomCheckpoint>) Proxy.newProxyInstance(
                    CrudRepository.class.getClassLoader(), new Class<?>[] {CrudRepository.class}, (proxy, method, args) -> {
                        if ("save".equals(method.getName())) {
                            writes.incrementAndGet();
                            return delegate.save((RoomCheckpoint) args[0]).thenCompose(ignored ->
                                    CompletableFuture.failedFuture(new IllegalStateException("ack lost")));
                        }
                        if ("findById".equals(method.getName())) return delegate.findById((String) args[0]);
                        throw new UnsupportedOperationException(method.getName());
                    });
            var service = new PersistentRooms(repository);
            assertUnavailable(() -> service.save(checkpoint("room", 0)).toCompletableFuture().join());
            assertEquals(checkpoint("room", 1), service.find("room").toCompletableFuture().join().orElseThrow());
            assertTrue(service.find("missing").toCompletableFuture().join().isEmpty());
            assertUnavailable(() -> service.find(" ").toCompletableFuture().join());
            assertEquals(1, writes.get());
        }
    }

    /** 权威读取仍校验实体归属和已持久版本，避免错误 Repository 结果污染 owner。 */
    @Test void rejectsInvalidSingleRoomReads() {
        for (var invalid : List.of(checkpoint("other", 1), checkpoint("room", 0))) {
            @SuppressWarnings("unchecked")
            var repository = (CrudRepository<String, RoomCheckpoint>) Proxy.newProxyInstance(
                    CrudRepository.class.getClassLoader(), new Class<?>[] {CrudRepository.class}, (proxy, method, args) -> {
                        if ("findById".equals(method.getName())) {
                            return CompletableFuture.completedFuture(java.util.Optional.of(invalid));
                        }
                        throw new UnsupportedOperationException(method.getName());
                    });
            var service = new PersistentRooms(repository);
            assertUnavailable(() -> service.find("room").toCompletableFuture().join());
        }
    }

    /** 写入回执失败保留原因，服务既不自动重试也不声称数据库回滚。 */
    @Test void writeFailuresRemainObservableAndNeverRetry() {
        var writes = new AtomicInteger();
        var cause = new IllegalStateException("commit acknowledgement lost");
        @SuppressWarnings("unchecked")
        var repository = (CrudRepository<String, RoomCheckpoint>) Proxy.newProxyInstance(
                CrudRepository.class.getClassLoader(), new Class<?>[] {CrudRepository.class}, (proxy, method, args) -> {
                    if ("save".equals(method.getName())) {
                        writes.incrementAndGet();
                        return CompletableFuture.failedFuture(cause);
                    }
                    throw new UnsupportedOperationException(method.getName());
                });
        var service = new PersistentRooms(repository);
        var error = assertThrows(CompletionException.class,
                () -> service.save(checkpoint("room", 0)).toCompletableFuture().join());
        assertEquals(cause, error.getCause().getCause());
        assertEquals(1, writes.get());
        assertUnavailable(() -> service.save(checkpoint("room", Long.MAX_VALUE)).toCompletableFuture().join());
        assertEquals(1, writes.get());
    }

    /** 非法检查点及成员计数在写入/分配大量内存前失败。 */
    @Test void rejectsInvalidRecordsAndMalformedCodec() {
        assertThrows(IllegalArgumentException.class, () -> checkpoint("room", -1));
        try (var writer = new ZeroWriter()) {
            writer.writeString("room"); writer.writeLong(1); writer.writeLong(100); writer.writeLong(2000);
            writer.writeString("WAITING"); writer.writeInt(2); writer.writeLong(0);
            writer.writeNullableString(null); writer.writeNullableString(null); writer.writeInt(Integer.MAX_VALUE);
            var reader = new ZeroReader(writer.toByteArray());
            assertThrows(IllegalArgumentException.class, () -> GameRepositories.ROOMS.codec().read(reader));
        }
    }

    /** 恢复转换保留原断线时间，只为在线成员使用检查点时间；重复恢复不延长窗口。 */
    @Test void recoveryUsesCheckpointTimeWithoutResettingExistingDisconnects() {
        var backend = new LocalRoomService();
        var id = new RoomId("timed");
        backend.create(id, 2, 100);
        backend.join(id, "online").toCompletableFuture().join();
        backend.join(id, "offline").toCompletableFuture().join();
        backend.disconnect(id, "offline", 10).toCompletableFuture().join();
        var record = new RoomCheckpoint(id.value(), 1, backend.snapshot(id), backend.stats(id), 100, 50);
        var recovery = record.recoveryState();
        assertEquals(record.stats(), recovery.stats());
        assertEquals(record.snapshot().sequence(), recovery.snapshot().sequence());
        for (var member : recovery.snapshot().members()) {
            assertEquals("online".equals(member.playerId()) ? 50 : 10, member.disconnectedAtMillis());
        }
        var restored = new LocalRoomService();
        restored.restore(recovery.snapshot(), recovery.stats(), recovery.reconnectWindowMillis());
        assertThrows(CompletionException.class, () -> restored.reconnect(id, "offline", 111).toCompletableFuture().join());
        assertThrows(CompletionException.class, () -> restored.reconnect(id, "online", 151).toCompletableFuture().join());
        restored.reconnect(id, "online", 150).toCompletableFuture().join();
        var repeated = new RoomCheckpoint(id.value(), 2, recovery.snapshot(), recovery.stats(), 100, 999);
        assertEquals(recovery, repeated.recoveryState());
        assertEquals(50, record.withVersion(2).checkpointAtMillis());
        assertThrows(IllegalArgumentException.class,
                () -> new RoomCheckpoint(id.value(), 1, backend.snapshot(id), backend.stats(id), 100, -1));
    }

    private static RoomCheckpoint checkpoint(final String id, final long version) {
        return new RoomCheckpoint(id, version, new RoomSnapshot(new RoomId(id), RoomState.WAITING,
                2, List.of(), 0, null, null), new RoomStats(0, 0, 0, 0, 0, 0), 30000, 2000);
    }

    private static void assertUnavailable(final Runnable operation) {
        var failure = assertThrows(CompletionException.class, operation::run);
        assertEquals(GameDataError.ROOM_PERSISTENCE_UNAVAILABLE,
                assertInstanceOf(ZeroException.class, failure.getCause()).errorCode());
    }

    /** 页故障替身只实现本测试实际使用的 findPage，其他调用立即暴露测试假设漂移。 */
    @SuppressWarnings("unchecked")
    private static CrudRepository<String, RoomCheckpoint> pages(
            final Function<PageRequest, CompletionStage<PageResult<RoomCheckpoint>>> read) {
        return (CrudRepository<String, RoomCheckpoint>) Proxy.newProxyInstance(
                CrudRepository.class.getClassLoader(), new Class<?>[] {CrudRepository.class}, (proxy, method, args) -> {
                    if ("findPage".equals(method.getName())) return read.apply((PageRequest) args[0]);
                    throw new UnsupportedOperationException(method.getName());
                });
    }
}
