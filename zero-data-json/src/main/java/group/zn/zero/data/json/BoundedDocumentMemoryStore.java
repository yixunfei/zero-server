package group.zn.zero.data.json;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.envelope.InMemoryEnvelopeStore;
import group.zn.zero.data.envelope.ZeroDataEnvelope;
import group.zn.zero.data.envelope.ZeroDataEnvelopeStore;
import group.zn.zero.data.error.DataErrorCode;
import java.util.List;
import java.util.Optional;

/** 复用内存 CAS store，并限制含墓碑的总记录数及字节数；所有操作同步。@author zn */
public final class BoundedDocumentMemoryStore implements ZeroDataEnvelopeStore {
    /** 已有实现。 */
    private final InMemoryEnvelopeStore delegate = new InMemoryEnvelopeStore();
    /** 最大记录数，墓碑占用容量。 */
    private final int capacity;
    /** 单记录大小上限。 */
    private final int maxBytes;

    /** 固定有界预算，不修改外部状态；非法预算抛出 IllegalArgumentException。 */
    public BoundedDocumentMemoryStore(final int capacity, final int maxBytes) {
        if (capacity <= 0 || maxBytes <= 0) throw new IllegalArgumentException("positive budgets required");
        this.capacity = capacity;
        this.maxBytes = maxBytes;
    }

    /** 返回不可变信封；并发安全，不修改数据。 */
    @Override public synchronized Optional<ZeroDataEnvelope> findById(final String id) {
        return delegate.findById(id);
    }
    /** 返回不可变有序列表，可空；并发安全，不修改数据。 */
    @Override public synchronized List<ZeroDataEnvelope> findAll() { return delegate.findAll(); }
    /** 不允许绕过 CAS；不修改数据，总是抛出 ATOMIC_WRITE_UNSUPPORTED。 */
    @Override public void save(final ZeroDataEnvelope envelope) {
        throw ZeroException.of(DataErrorCode.ATOMIC_WRITE_UNSUPPORTED);
    }
    /** 原子有界 CAS；仅版本匹配时变更，容量不足抛出 WRITE_FAILED；并发安全。 */
    @Override public synchronized boolean saveIfVersion(final ZeroDataEnvelope envelope, final long expectedVersion) {
        Optional<ZeroDataEnvelope> old = delegate.findById(envelope.id());
        if (old.map(ZeroDataEnvelope::version).orElse(0L) != expectedVersion) return false;
        if (envelope.payload().length > maxBytes || (old.isEmpty() && delegate.count() >= capacity)) {
            throw ZeroException.of(DataErrorCode.WRITE_FAILED);
        }
        return delegate.saveIfVersion(envelope, expectedVersion);
    }
    /** 不提供物理删除以避免版本复用；不修改数据，总是抛出 DELETE_FAILED。 */
    @Override public void deleteById(final String id) { throw ZeroException.of(DataErrorCode.DELETE_FAILED); }
    /** 返回含墓碑的数量；并发安全，不修改数据。 */
    @Override public synchronized long count() { return delegate.count(); }
}

