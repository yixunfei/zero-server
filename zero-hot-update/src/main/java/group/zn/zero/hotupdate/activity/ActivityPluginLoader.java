package group.zn.zero.hotupdate.activity;

import java.nio.file.Path;
import java.util.List;

/**
 * 活动插件加载与替换 SPI。
 *
 * @author zn
 */
public interface ActivityPluginLoader extends AutoCloseable {

    /**
     * 加载并启动一个插件。
     *
     * @param manifest 清单；不可为空。
     * @param artifacts 插件 jar；不可为空。
     * @return 已启动的受管句柄；不可为空。
     */
    ActivityPluginHandle load(ActivityPluginManifest manifest, List<Path> artifacts);

    /**
     * 原子替换插件：新版本启动成功后才关闭旧版本。
     *
     * @param current 当前版本，可为空。
     * @param manifest 新清单；不可为空。
     * @param artifacts 新 jar；不可为空。
     * @return 新版本句柄；不可为空。
     */
    ActivityPluginHandle replace(ActivityPluginHandle current, ActivityPluginManifest manifest, List<Path> artifacts);

    /** @throws Exception 关闭全部插件资源失败时抛出。 */
    @Override
    void close() throws Exception;
}
