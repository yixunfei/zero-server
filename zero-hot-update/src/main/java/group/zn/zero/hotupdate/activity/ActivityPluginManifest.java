package group.zn.zero.hotupdate.activity;

import java.util.Map;
import java.util.Objects;

/**
 * 活动插件发布清单。
 *
 * @author zn
 */
public record ActivityPluginManifest(
        String pluginId,
        String version,
        String entryClass,
        String publisher,
        String contentSha256,
        Map<String, String> attributes) {

    /**
     * 校验清单并冻结扩展属性。
     *
     * @throws IllegalArgumentException 字段非法时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public ActivityPluginManifest {
        require(pluginId, "pluginId", 256);
        require(version, "version", 128);
        require(entryClass, "entryClass", 512);
        require(publisher, "publisher", 256);
        require(contentSha256, "contentSha256", 128);
        attributes = Map.copyOf(Objects.requireNonNull(attributes, "attributes"));
    }

    private static void require(final String value, final String name, final int max) {
        Objects.requireNonNull(value, name);
        if (value.isBlank() || value.length() > max || value.chars().anyMatch(Character::isISOControl)) {
            throw new IllegalArgumentException(name + " is invalid");
        }
    }
}
