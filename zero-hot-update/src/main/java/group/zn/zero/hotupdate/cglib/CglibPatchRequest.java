package group.zn.zero.hotupdate.cglib;

import group.zn.zero.hotupdate.HotUpdateRequest;
import java.util.Arrays;
import java.util.Objects;

/**
 * 受管 CGLIB 代理修复请求。
 *
 * <p>原始 class 字节码仅用于备份和恢复；字段结构变更由请求显式标记并被执行器拒绝。
 *
 * @author zn
 */
public record CglibPatchRequest(
        HotUpdateRequest hotUpdateRequest,
        String targetClass,
        String methodName,
        byte[] originalClass,
        byte[] patchedClass,
        boolean structuralChange) {

    /**
     * 校验并复制 class 字节码。
     *
     * @throws IllegalArgumentException 类名/方法名为空或字节码为空时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public CglibPatchRequest {
        Objects.requireNonNull(hotUpdateRequest, "hotUpdateRequest");
        require(targetClass, "targetClass", 512);
        require(methodName, "methodName", 256);
        originalClass = copyBytes(originalClass, "originalClass");
        patchedClass = copyBytes(patchedClass, "patchedClass");
    }

    /** @return 原始 class 字节码副本；调用方不可变更内部备份。 */
    @Override
    public byte[] originalClass() {
        return Arrays.copyOf(originalClass, originalClass.length);
    }

    /** @return 修复 class 字节码副本；调用方不可变更内部请求。 */
    @Override
    public byte[] patchedClass() {
        return Arrays.copyOf(patchedClass, patchedClass.length);
    }

    private static byte[] copyBytes(final byte[] bytes, final String name) {
        Objects.requireNonNull(bytes, name);
        if (bytes.length == 0) {
            throw new IllegalArgumentException(name + " must not be empty");
        }
        return Arrays.copyOf(bytes, bytes.length);
    }

    private static void require(final String value, final String name, final int max) {
        Objects.requireNonNull(value, name);
        if (value.isBlank() || value.length() > max || value.chars().anyMatch(Character::isISOControl)) {
            throw new IllegalArgumentException(name + " is invalid");
        }
    }
}
