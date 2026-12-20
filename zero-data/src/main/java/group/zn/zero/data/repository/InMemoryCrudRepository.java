package group.zn.zero.data.repository;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.error.DataErrorCode;
import group.zn.zero.data.model.PageRequest;
import group.zn.zero.data.model.PageResult;
import group.zn.zero.data.model.VersionedEntity;
import java.util.ArrayList;
import java.util.Collection;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/**
 * 本地内存仓库实现。
 *
 * <p>适合单进程原型和测试。仓库同步保护索引，但不深拷贝实体。请使用不可变实体，
 * 并让 {@code withVersion} 保留原主键和业务字段。例如更新记录时，先读取当前版本，
 * 将它原样传给 {@code save}，由仓库递增版本。遇到版本冲突时，重读后按业务规则合并。
 *
 * @param <ID> 主键类型。
 * @param <T> 实体类型。
 * @author zn
 */
public final class InMemoryCrudRepository<ID, T extends VersionedEntity<ID>> implements CrudRepository<ID, T> {

    /**
     * 数据存储。
     */
    private final Map<ID, T> storage = new LinkedHashMap<>();

    /**
     * 根据 ID 查询对象。
     *
     * @param id 对象 ID；不可为空。
     * @return 查询结果；为空表示不存在；线程安全。
     */
    @Override
    public synchronized CompletionStage<Optional<T>> findById(final ID id) {
        Objects.requireNonNull(id, "id");
        return CompletableFuture.completedFuture(Optional.ofNullable(storage.get(id)));
    }

    /**
     * 保存对象。
     *
     * @param entity 对象；不可为空。
     * @return 保存完成信号；不可为空；线程安全。
     */
    @Override
    public synchronized CompletionStage<Void> save(final T entity) {
        try {
            saveChecked(entity);
            return CompletableFuture.completedFuture(null);
        } catch (RuntimeException failure) {
            return writeFailure(failure);
        }
    }

    private void saveChecked(final T entity) {
        T current = checkedEntity(entity);
        ID id = current.id();
        T previous = storage.get(id);
        long expected = previous == null ? 0 : previous.version();
        if (expected != current.version()) {
            throw ZeroException.of(DataErrorCode.VERSION_CONFLICT,
                    "version conflict for id=" + id + ", expected=" + expected + ", actual=" + current.version(), null);
        }
        long nextVersion = expected + 1;
        T copy = castEntity(current.withVersion(nextVersion));
        if (copy == null || copy.version() != nextVersion || !id.equals(copy.id())) {
            throw ZeroException.of(DataErrorCode.INVALID_ENTITY,
                    "withVersion must preserve id and set the requested version", null);
        }
        storage.put(id, copy);
    }

    /**
     * 查询所有对象。
     *
     * @return 按插入顺序返回不可变列表，可能没有条目，元素与仓库共享。
     */
    @Override
    public synchronized CompletionStage<List<T>> findAll() {
        return CompletableFuture.completedFuture(List.copyOf(storage.values()));
    }

    /**
     * 根据 ID 列表批量查询。
     *
     * @param ids 对象 ID 列表；不可为空。
     * @return 按输入顺序返回不可变列表，保留重复项、跳过缺失项，元素与仓库共享。
     */
    @Override
    public synchronized CompletionStage<List<T>> findByIds(final Collection<ID> ids) {
        Objects.requireNonNull(ids, "ids");
        List<T> results = new ArrayList<>(ids.size());
        for (ID id : ids) {
            T value = storage.get(Objects.requireNonNull(id, "id"));
            if (value != null) {
                results.add(value);
            }
        }
        return CompletableFuture.completedFuture(List.copyOf(results));
    }

    /**
     * 批量保存对象。
     *
     * @param entities 对象集合；不可为空。
     * @return 保存完成信号；不可为空；线程安全；失败可能已有部分提交，需重新读取后重试。
     */
    @Override
    public synchronized CompletionStage<Void> saveAll(final Collection<T> entities) {
        Objects.requireNonNull(entities, "entities");
        try {
            for (T entity : entities) {
                saveChecked(entity);
            }
            return CompletableFuture.completedFuture(null);
        } catch (RuntimeException failure) {
            return writeFailure(failure);
        }
    }

    /**
     * 根据 ID 删除对象。
     *
     * @param id 对象 ID；不可为空。
     * @return 删除完成信号；不可为空；线程安全。
     */
    @Override
    public synchronized CompletionStage<Void> deleteById(final ID id) {
        Objects.requireNonNull(id, "id");
        storage.remove(id);
        return CompletableFuture.completedFuture(null);
    }

    /**
     * 批量删除对象。
     *
     * @param ids 对象 ID 列表；不可为空。
     * @return 删除完成信号；不可为空；线程安全。
     */
    @Override
    public synchronized CompletionStage<Void> deleteAll(final Collection<ID> ids) {
        Objects.requireNonNull(ids, "ids");
        for (ID id : ids) {
            storage.remove(Objects.requireNonNull(id, "id"));
        }
        return CompletableFuture.completedFuture(null);
    }

    /**
     * 判断对象是否存在。
     *
     * @param id 对象 ID；不可为空。
     * @return true 表示存在；线程安全。
     */
    @Override
    public synchronized CompletionStage<Boolean> existsById(final ID id) {
        Objects.requireNonNull(id, "id");
        return CompletableFuture.completedFuture(storage.containsKey(id));
    }

    /**
     * 统计对象数量。
     *
     * @return 对象数量；不可为空；线程安全。
     */
    @Override
    public synchronized CompletionStage<Long> count() {
        return CompletableFuture.completedFuture((long) storage.size());
    }

    /**
     * 按插入顺序读取一页。每次查询独立取快照，翻页期间删除记录会改变后续偏移量。
     *
     * @param request 分页请求；不可为空。
     * @return 页内列表不可变，元素与仓库共享。下一页游标为十进制偏移量，末页为 null。
     */
    @Override
    public synchronized CompletionStage<PageResult<T>> findPage(final PageRequest request) {
        PageRequest current = Objects.requireNonNull(request, "request");
        int total = storage.size();
        int offset = current.offset();
        if (offset >= total) {
            return CompletableFuture.completedFuture(new PageResult<>(List.of(), null, total));
        }
        // 先减再限幅，避免 offset + limit 溢出。只复制当前页，深分页仍需跳过前面的条目。
        int count = Math.min(current.limit(), total - offset);
        var values = storage.values().iterator();
        for (int index = 0; index < offset; index++) values.next();
        List<T> items = new ArrayList<>(count);
        for (int index = 0; index < count; index++) items.add(values.next());
        String nextCursor = values.hasNext() ? String.valueOf(offset + count) : null;
        return CompletableFuture.completedFuture(new PageResult<>(items, nextCursor, total));
    }

    /**
     * 返回当前快照。
     *
     * @return 不可变、有序、可能为空、线程安全的实体列表。
     */
    public synchronized List<T> snapshot() {
        return List.copyOf(storage.values());
    }

    private T checkedEntity(final T entity) {
        T current = Objects.requireNonNull(entity, "entity");
        if (current.id() == null) {
            throw ZeroException.of(DataErrorCode.INVALID_ENTITY, "entity id must not be null", null);
        }
        if (current.version() < 0 || current.version() == Long.MAX_VALUE) {
            throw ZeroException.of(DataErrorCode.INVALID_ENTITY, "entity version must be incrementable", null);
        }
        return current;
    }

    @SuppressWarnings("unchecked")
    private T castEntity(final VersionedEntity<ID> entity) {
        return (T) entity;
    }

    private CompletionStage<Void> writeFailure(final RuntimeException failure) {
        return CompletableFuture.failedFuture(failure instanceof ZeroException ? failure
                : ZeroException.of(DataErrorCode.WRITE_FAILED, "save data entity failed", failure));
    }
}
