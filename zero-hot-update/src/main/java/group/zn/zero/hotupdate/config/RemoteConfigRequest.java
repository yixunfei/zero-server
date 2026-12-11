package group.zn.zero.hotupdate.config;

import java.time.Duration;
import java.util.Objects;

/**
 * 远程配置读取请求。
 *
 * @author zn
 */
public record RemoteConfigRequest(RemoteConfigKey key, Duration timeout, String credentialReference) {

    /**
     * 不带凭证引用的请求构造器，适用于本地或 mTLS provider。
     *
     * @param key 配置地址；不可为空。
     * @param timeout 请求超时；必须为正。
     */
    public RemoteConfigRequest(final RemoteConfigKey key, final Duration timeout) {
        this(key, timeout, null);
    }

    /**
     * 校验请求超时，避免 provider 永久阻塞生命周期线程。
     *
     * @throws IllegalArgumentException timeout 非正数时抛出。
     * @throws NullPointerException 字段为空时抛出。
     */
    public RemoteConfigRequest {
        Objects.requireNonNull(key, "key");
        Objects.requireNonNull(timeout, "timeout");
        if (timeout.isZero() || timeout.isNegative()) {
            throw new IllegalArgumentException("timeout must be positive");
        }
        if (credentialReference != null
                && (credentialReference.isBlank() || credentialReference.length() > 512
                || credentialReference.chars().anyMatch(Character::isISOControl))) {
            throw new IllegalArgumentException("credentialReference is invalid");
        }
    }
}
