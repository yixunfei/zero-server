package group.zn.zero.hotupdate.config;

import java.util.Objects;

/**
 * 远程配置的逻辑地址。
 *
 * @author zn
 */
public record RemoteConfigKey(String namespace, String group, String dataId) {

    /**
     * 校验配置地址。
     *
     * @throws IllegalArgumentException 地址为空或过长时抛出。
     * @throws NullPointerException 字段为空时抛出。
     */
    public RemoteConfigKey {
        require(namespace, "namespace", 256);
        require(group, "group", 256);
        require(dataId, "dataId", 512);
    }

    private static void require(final String value, final String name, final int max) {
        Objects.requireNonNull(value, name);
        if (value.isBlank() || value.length() > max || value.chars().anyMatch(Character::isISOControl)) {
            throw new IllegalArgumentException(name + " is invalid");
        }
    }
}
