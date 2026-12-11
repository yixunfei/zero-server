package group.zn.zero.hotupdate.config;

import java.time.Instant;
import java.util.Map;
import java.util.Objects;

/**
 * 带版本与校验和的远程配置快照。
 *
 * @author zn
 */
public record RemoteConfigSnapshot(
        RemoteConfigKey key,
        String version,
        String checksum,
        Map<String, String> values,
        Instant fetchedAt) {

    /**
     * 冻结快照内容并校验版本字段。
     *
     * @throws IllegalArgumentException 版本或校验和非法时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public RemoteConfigSnapshot {
        Objects.requireNonNull(key, "key");
        require(version, "version", 256);
        require(checksum, "checksum", 256);
        values = Map.copyOf(Objects.requireNonNull(values, "values"));
        values.forEach((name, value) -> {
            require(name, "value name", 256);
            require(value, "value", 16384);
        });
        Objects.requireNonNull(fetchedAt, "fetchedAt");
    }

    private static void require(final String value, final String name, final int max) {
        Objects.requireNonNull(value, name);
        if (value.isBlank() || value.length() > max || value.chars().anyMatch(Character::isISOControl)) {
            throw new IllegalArgumentException(name + " is invalid");
        }
    }
}
