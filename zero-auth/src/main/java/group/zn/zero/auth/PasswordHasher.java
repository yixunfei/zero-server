package group.zn.zero.auth;

import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Arrays;
import java.util.Base64;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

/** PBKDF2-HMAC-SHA256 密码哈希；同步高成本运算，必须由有界认证执行域调用。 @author zn */
public final class PasswordHasher {
    /** 固定迭代次数，拒绝数据库指定任意成本。 */
    private static final int ITERATIONS = 600000;
    /** 并发安全随机源。 */
    private final SecureRandom random = new SecureRandom();

    /** 生成带随机盐的版本化哈希；线程安全。 @param password 12–128 字符密码。
     * @return 哈希文本。 @throws group.zn.zero.core.error.ZeroException 输入或加密失败。 */
    public String hash(final String password) {
        validate(password);
        byte[] salt = new byte[16];
        random.nextBytes(salt);
        return "pbkdf2-sha256$600000$" + encode(salt) + "$" + encode(derive(password, salt));
    }

    /** 常量时间比较哈希；线程安全、不改状态。 @param password 待验密码。 @param stored 存储哈希。
     * @return 是否匹配；非法格式返回 false。 */
    public boolean matches(final String password, final String stored) {
        validate(password);
        // 前缀及带填充的盐、摘要合计也不超过 90 个字符。
        if (stored == null || stored.length() > 90) return false;
        String[] parts = stored.split("\\$", -1);
        if (parts.length != 4 || !"pbkdf2-sha256".equals(parts[0]) || !"600000".equals(parts[1])) return false;
        try {
            byte[] salt = Base64.getUrlDecoder().decode(parts[2]);
            byte[] expected = Base64.getUrlDecoder().decode(parts[3]);
            if (salt.length != 16 || expected.length != 32) return false;
            byte[] actual = derive(password, salt);
            try { return MessageDigest.isEqual(expected, actual); }
            finally { Arrays.fill(actual, (byte) 0); }
        } catch (IllegalArgumentException invalidHash) {
            return false;
        }
    }

    private void validate(final String password) {
        if (password == null || password.length() < 12 || password.length() > 128) {
            throw AuthErrorCode.INVALID_CREDENTIAL.failure();
        }
    }

    private byte[] derive(final String password, final byte[] salt) {
        char[] chars = password.toCharArray();
        PBEKeySpec spec = new PBEKeySpec(chars, salt, ITERATIONS, 256);
        Arrays.fill(chars, '\0');
        try { return SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).getEncoded(); }
        catch (GeneralSecurityException error) { throw AuthErrorCode.AUTH_BACKEND_UNAVAILABLE.failure(); }
        finally { spec.clearPassword(); }
    }

    private String encode(final byte[] bytes) { return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes); }
}

