package group.zn.zero.hotupdate.cglib;

import java.util.Arrays;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;

/**
 * 有界职责外的内存 class 备份实现，供原型和测试使用。
 *
 * @author zn
 */
public final class InMemoryCglibPatchBackupStore implements CglibPatchBackupStore {

    private final Map<String, byte[]> backups = new ConcurrentHashMap<>();

    /** @see CglibPatchBackupStore#save(String, String, byte[]) */
    @Override
    public void save(final String operationId, final String targetClass, final byte[] originalClass) {
        backups.put(key(operationId, targetClass), Arrays.copyOf(
                Objects.requireNonNull(originalClass, "originalClass"), originalClass.length));
    }

    /** @see CglibPatchBackupStore#find(String, String) */
    @Override
    public Optional<byte[]> find(final String operationId, final String targetClass) {
        byte[] original = backups.get(key(operationId, targetClass));
        return original == null ? Optional.empty() : Optional.of(Arrays.copyOf(original, original.length));
    }

    /** @see CglibPatchBackupStore#remove(String, String) */
    @Override
    public void remove(final String operationId, final String targetClass) {
        backups.remove(key(operationId, targetClass));
    }

    private static String key(final String operationId, final String targetClass) {
        return Objects.requireNonNull(operationId, "operationId") + "\u0000"
                + Objects.requireNonNull(targetClass, "targetClass");
    }
}
