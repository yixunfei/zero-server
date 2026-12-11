package group.zn.zero.security;

import java.time.Instant;
import java.util.Set;

/**
 * JWKS 元数据快照。密钥材料由供应商适配器持有，避免在通用 API 中暴露秘密。
 *
 * @author zn
 */
public record OidcJwks(Set<String> keyIds, Instant fetchedAt) {

    /**
     * 创建不可变的密钥目录。
     *
     * @throws IllegalArgumentException keyIds 为空或包含非法值时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public OidcJwks {
        if (keyIds == null || keyIds.isEmpty()) {
            throw new IllegalArgumentException("keyIds must not be empty");
        }
        keyIds = Set.copyOf(keyIds);
        keyIds.forEach(keyId -> SecurityValues.require(keyId, "keyId", 256));
        java.util.Objects.requireNonNull(fetchedAt, "fetchedAt");
    }
}
