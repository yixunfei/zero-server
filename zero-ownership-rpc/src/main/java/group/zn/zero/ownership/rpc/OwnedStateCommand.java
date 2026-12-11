package group.zn.zero.ownership.rpc;

import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.StateVersion;
import java.nio.charset.StandardCharsets;
import java.nio.CharBuffer;
import java.nio.charset.CharacterCodingException;
import java.util.Objects;

/** 通用有主资源的完整替换命令；CAS 与 requestId 由调用方显式给定。 @author zn */
public record OwnedStateCommand(OwnershipResource resource, String requestId,
        StateVersion expectedVersion, String value) {
    /** 单条 UTF-8 状态预算。 */
    public static final int MAX_VALUE_BYTES = 4096;

    /** 校验不可变输入；无 IO，无状态变更；非法输入抛出 IllegalArgumentException。 */
    public OwnedStateCommand {
        Objects.requireNonNull(resource, "resource");
        Objects.requireNonNull(expectedVersion, "expectedVersion");
        text(resource.resourceType(), 128);
        text(resource.resourceId(), 512);
        text(requestId, 512);
        Objects.requireNonNull(value, "value");
        if (bytes(value) > MAX_VALUE_BYTES) {
            throw new IllegalArgumentException("state exceeds byte budget");
        }
    }

    static String text(final String value, final int maximum) {
        Objects.requireNonNull(value, "text");
        if (value.isBlank() || bytes(value) > maximum) {
            throw new IllegalArgumentException("invalid identity text");
        }
        return value;
    }

    static int bytes(final String value) {
        try { return StandardCharsets.UTF_8.newEncoder().encode(CharBuffer.wrap(value)).remaining(); }
        catch (CharacterCodingException failure) {
            throw new IllegalArgumentException("invalid Unicode text", failure);
        }
    }
}
