package group.zn.zero.hotupdate.cluster;

import group.zn.zero.hotupdate.config.RemoteConfigSnapshot;
import java.time.Duration;
import java.time.Instant;
import java.util.Objects;

/**
 * 一次集群配置发布请求。
 *
 * @author zn
 */
public record ClusterConfigPublication(
        String operationId,
        RemoteConfigSnapshot snapshot,
        String operator,
        Duration timeout,
        Instant requestedAt) {

    /**
     * 校验幂等号、超时与操作者。
     *
     * @throws IllegalArgumentException 字段为空或超时非法时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public ClusterConfigPublication {
        require(operationId, "operationId", 256);
        Objects.requireNonNull(snapshot, "snapshot");
        require(operator, "operator", 256);
        Objects.requireNonNull(timeout, "timeout");
        if (timeout.isZero() || timeout.isNegative()) {
            throw new IllegalArgumentException("timeout must be positive");
        }
        Objects.requireNonNull(requestedAt, "requestedAt");
    }

    private static void require(final String value, final String name, final int max) {
        Objects.requireNonNull(value, name);
        if (value.isBlank() || value.length() > max || value.chars().anyMatch(Character::isISOControl)) {
            throw new IllegalArgumentException(name + " is invalid");
        }
    }
}
