package group.zn.zero.boss;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;

/** 保留有界输入摘要，不把完整动作历史永久放进每份收据。 @author zn */
final class BossFingerprint {
    private BossFingerprint() { }
    static String of(final BossSubmission submission) {
        try {
            var hash = MessageDigest.getInstance("SHA-256");
            text(hash, submission.epoch()); text(hash, submission.attemptId()); text(hash, submission.operationId());
            hash.update(ByteBuffer.allocate(8).putLong(submission.expectedVersion()).array());
            for (BossAction action : submission.evidence().actions()) {
                text(hash, action.actionId());
                hash.update(ByteBuffer.allocate(12).putInt(action.sequence()).putLong(action.elapsedMillis()).array());
            }
            return HexFormat.of().formatHex(hash.digest());
        } catch (NoSuchAlgorithmException failure) { throw new IllegalStateException("SHA-256 unavailable", failure); }
    }
    private static void text(final MessageDigest hash, final String value) {
        byte[] bytes = value.getBytes(StandardCharsets.US_ASCII);
        hash.update(ByteBuffer.allocate(4).putInt(bytes.length).array()); hash.update(bytes);
    }
}
