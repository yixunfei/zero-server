package group.zn.zero.game.persistence;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.model.PageRequest;
import group.zn.zero.data.model.PageResult;
import group.zn.zero.data.repository.CrudRepository;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashSet;
import java.util.List;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/** 单进程房间检查点 CAS 与有界启动加载；不提供跨实例所有权或全局幂等。 @author zn */
public final class PersistentRooms {
    /** 统一房间存储；每次保存由 Repository CAS 检查版本。 */
    private final CrudRepository<String, RoomCheckpoint> repository;

    /** 创建线程安全服务；不创建线程。 @param repository 房间检查点仓库；不可为空。 */
    public PersistentRooms(final CrudRepository<String, RoomCheckpoint> repository) {
        this.repository = Objects.requireNonNull(repository, "repository");
    }

    /**
     * 保存房间 owner 的不可变状态；调用方串行化同一房间写入，IO 由 Repository 执行器承担。
     * @param checkpoint version 为当前持久版本的完整检查点。
     * @return 已确认 version+1 的检查点；失败结果可能未知，不自动重试或回滚数据库。
     */
    public CompletionStage<RoomCheckpoint> save(final RoomCheckpoint checkpoint) {
        try {
            Objects.requireNonNull(checkpoint, "checkpoint");
            RoomCheckpoint committed = checkpoint.withVersion(Math.incrementExact(checkpoint.version()));
            return repository.save(checkpoint).thenApply(ignored -> committed)
                    .exceptionally(error -> { throw unavailable(error); });
        } catch (RuntimeException failure) {
            return CompletableFuture.failedFuture(unavailable(failure));
        }
    }

    /**
     * 查询单房间权威检查点，用于显式核对结果未知的写入；不重试写入、不修改运行时状态。
     * @param roomId 精确房间 ID；不可为空或空白。
     * @return 不可变检查点或空 Optional；IO 由 Repository 执行器承担，线程安全。
     * 读取或数据校验失败时以 ROOM_PERSISTENCE_UNAVAILABLE 异步失败。
     */
    public CompletionStage<java.util.Optional<RoomCheckpoint>> find(final String roomId) {
        try {
            if (roomId == null || roomId.isBlank() || roomId.length() > 128) {
                throw new IllegalArgumentException("invalid room identity");
            }
            return repository.findById(roomId).thenApply(found -> {
                found.ifPresent(checkpoint -> {
                    if (checkpoint.version() < 1 || !roomId.equals(checkpoint.id())) {
                        throw new IllegalArgumentException("invalid stored room identity or version");
                    }
                });
                return found;
            }).exceptionally(error -> { throw unavailable(error); });
        } catch (RuntimeException failure) {
            return CompletableFuture.failedFuture(unavailable(failure));
        }
    }

    /**
     * 启动期间有界加载全部检查点；全部校验成功后才交付，失败不修改任何运行时房间。
     * <p>Repository 页须按稳定键排序；调用方保证加载期间只有单一游戏进程且没有写入。
     * 跨页检查总数、偏移游标与重复 ID，但这不替代数据库快照隔离或分布式租约。
     * @param pageSize 每页数量，1..100。
     * @param maximumRooms 最大恢复数量，1..10000。
     * @return 按 roomId 排序的不可变完整列表，可能为空；失败返回统一异常，不返回部分结果。
     */
    public CompletionStage<List<RoomCheckpoint>> loadAll(final int pageSize, final int maximumRooms) {
        if (pageSize < 1 || pageSize > 100 || maximumRooms < 1 || maximumRooms > 10000) {
            return CompletableFuture.failedFuture(unavailable(new IllegalArgumentException("invalid recovery budget")));
        }
        LoadState state = new LoadState();
        CompletionStage<LoadState> chain = CompletableFuture.completedFuture(state);
        // 迭代建链，避免同步完成的 Repository 每页递归直至栈溢出。
        int pages = (maximumRooms + pageSize - 1) / pageSize;
        for (int index = 0; index < pages; index++) {
            chain = chain.thenCompose(current -> current.complete
                    ? CompletableFuture.completedFuture(current) : readPage(current, pageSize, maximumRooms));
        }
        return chain.thenApply(current -> {
            if (!current.complete) throw unavailable(new IllegalStateException("recovery page budget exhausted"));
            return current.items.stream().sorted(Comparator.comparing(RoomCheckpoint::id)).toList();
        }).exceptionally(error -> { throw unavailable(error); });
    }

    private CompletionStage<LoadState> readPage(final LoadState state, final int pageSize, final int maximumRooms) {
        return repository.findPage(new PageRequest(state.items.size(), pageSize)).thenApply(page -> {
            validatePage(state, page, pageSize, maximumRooms);
            for (RoomCheckpoint checkpoint : page.items()) {
                if (checkpoint.version() < 1 || !state.identities.add(checkpoint.id())) {
                    throw new IllegalArgumentException("invalid stored room version or duplicate ID");
                }
                state.items.add(checkpoint);
            }
            state.total = page.total();
            state.complete = page.nextCursor() == null;
            return state;
        });
    }

    private static void validatePage(final LoadState state, final PageResult<RoomCheckpoint> page,
            final int pageSize, final int maximumRooms) {
        int next = state.items.size() + page.items().size();
        if (page.total() < 0 || page.total() > maximumRooms || next > page.total()
                || page.items().size() > pageSize || (state.total >= 0 && state.total != page.total())
                || (page.nextCursor() == null && next != page.total())
                || (page.nextCursor() != null && (page.items().isEmpty() || next >= page.total()
                        || !Integer.toString(next).equals(page.nextCursor())))) {
            throw new IllegalArgumentException("inconsistent room recovery page");
        }
    }

    private static ZeroException unavailable(final Throwable error) {
        return ZeroException.of(GameDataError.ROOM_PERSISTENCE_UNAVAILABLE,
                GameDataError.ROOM_PERSISTENCE_UNAVAILABLE.message(), RepositoryFailures.unwrap(error));
    }

    /** 每次加载独占的聚合状态，不对外发布；异步页顺序执行。 */
    private static final class LoadState {
        /** 已完整校验的页内容。 */
        private final List<RoomCheckpoint> items = new ArrayList<>();
        /** 跨页唯一身份集合。 */
        private final Set<String> identities = new HashSet<>();
        /** 首次读取前为 -1，此后用于检测总数漂移。 */
        private long total = -1;
        /** 末页已经校验。 */
        private boolean complete;
    }
}
