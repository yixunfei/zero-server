package group.zn.zero.rpc.query;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.nio.ByteBuffer;
import java.nio.CharBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;

/** 文本预算与严格 Unicode 边界；无共享可变状态。 @author zn */
public final class QueryText {
    /** 业务文本上限，不包括 RPC envelope 开销。 */
    public static final int MAX_BYTES = 4096;
    private QueryText() { }

    /**
     * 严格编码；无外部变更，线程安全。
     * @param text 不可为空，不允许孤立代理项。
     * @return 新的可变有序字节副本，允许空，调用者独占。
     * @throws ZeroException 输入非法或超限。
     */
    public static byte[] encode(final String text) {
        if (text == null || text.length() > MAX_BYTES) throw invalid();
        try {
            ByteBuffer encoded = StandardCharsets.UTF_8.newEncoder().encode(CharBuffer.wrap(text));
            if (encoded.remaining() > MAX_BYTES) throw invalid();
            byte[] bytes = new byte[encoded.remaining()];
            encoded.get(bytes);
            return bytes;
        } catch (CharacterCodingException failure) {
            throw invalid();
        }
    }

    /**
     * 严格解码；无外部变更，线程安全，调用者不得并发修改 bytes。
     * @param bytes 受限 UTF-8 字节，不可为空。
     * @return 不可变文本，可能为空。
     * @throws ZeroException 输入非法或超限。
     */
    public static String decode(final byte[] bytes) {
        if (bytes == null || bytes.length > MAX_BYTES) throw invalid();
        try {
            return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
        } catch (CharacterCodingException failure) {
            throw invalid();
        }
    }

    /** 安全错误不包含原输入或原异常。 */
    static ZeroException invalid() {
        return ZeroException.of(RpcErrorCode.INVALID_REQUEST, "invalid query text or payload", null);
    }
}
