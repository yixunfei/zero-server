package group.zn.zero.protocol.buffer;

import com.sun.jna.Memory;
import com.sun.jna.Native;
import java.nio.ByteBuffer;

/**
 * 调用方独占的原生内存。扩容与关闭会立即释放旧分配，导出的只读副本独立于其生命周期。
 * @author zn
 */
public final class NativeMemoryZeroBuffer extends AbstractZeroBuffer {
    private Storage storage;

    /** 创建原生缓冲区。调用方须提供 JNA，并使用 try-with-resources 或显式关闭。 */
    public NativeMemoryZeroBuffer(final int initialCapacity) {
        if (initialCapacity < 0) {
            throw new IllegalArgumentException("initialCapacity must not be negative");
        }
        if (!available()) {
            throw new UnsupportedOperationException("native memory requires JNA and its native library");
        }
        storage = new Storage(Math.max(1, initialCapacity));
    }

    static boolean available() {
        try {
            return Native.POINTER_SIZE > 0;
        } catch (LinkageError | SecurityException unavailable) {
            return false;
        }
    }

    private ByteBuffer bytes() {
        if (storage == null) {
            throw new IllegalStateException("native memory buffer is closed");
        }
        return storage.bytes;
    }

    @Override
    public int capacity() {
        return bytes().capacity();
    }

    @Override
    public void ensureCapacity(final int requiredCapacity) {
        ByteBuffer previous = bytes();
        if (requiredCapacity < 0) {
            throw new IllegalArgumentException("requiredCapacity must not be negative");
        }
        if (requiredCapacity <= previous.capacity()) {
            return;
        }
        Storage replacement = new Storage(expandedCapacity(previous.capacity(), requiredCapacity));
        try {
            replacement.bytes.put(0, previous, 0, previous.capacity());
        } catch (RuntimeException | Error failure) {
            replacement.memory.close();
            throw failure;
        }
        Storage old = storage;
        storage = replacement;
        old.memory.close();
    }

    @Override
    public byte getByte(final int index) {
        return bytes().get(index);
    }

    @Override
    public void putByte(final int index, final byte value) {
        bytes().put(index, value);
    }

    @Override
    public void getBytes(final int index, final byte[] target, final int targetOffset, final int length) {
        bytes().get(index, target, targetOffset, length);
    }

    @Override
    public void putBytes(final int index, final byte[] source, final int sourceOffset, final int length) {
        bytes().put(index, source, sourceOffset, length);
    }

    @Override
    public void copy(final int sourceIndex, final int targetIndex, final int length) {
        ByteBuffer buffer = bytes();
        buffer.put(targetIndex, buffer, sourceIndex, length);
    }

    @Override
    public ByteBuffer toByteBuffer(final int index, final int length) {
        checkRange(index, length);
        ByteBuffer copy = ByteBuffer.allocateDirect(length);
        copy.put(0, bytes(), index, length);
        return copy.asReadOnlyBuffer();
    }

    @Override
    public boolean isNativeMemory() {
        return true;
    }

    @Override
    public void close() {
        if (storage != null) {
            storage.memory.close();
            storage = null;
        }
    }

    /** JNA 保持 Memory 存活直至其 ByteBuffer 视图回收。此视图仅在内部使用。 */
    private static final class Storage {
        private final Memory memory;
        private final ByteBuffer bytes;

        private Storage(final int capacity) {
            memory = new Memory(capacity);
            try {
                bytes = memory.getByteBuffer(0, capacity);
            } catch (RuntimeException | Error failure) {
                memory.close();
                throw failure;
            }
        }
    }
}
