package group.zn.zero.runtime.mongo;

import group.zn.zero.runtime.production.ProductionModule;
import group.zn.zero.runtime.production.ProductionModuleFactory;
import java.util.List;

/**
 * Independently installable mongo integration; the existing enabled selector remains explicit.
 *
 * <p>将 MongoRuntime.module 安装到生产组合并显式启用 Mongo 选项。
 * 启动预算参与 provider 解析，按部署配置提前检查数据源是否启用。</p>
 */
public final class MongoRuntime {
    private MongoRuntime() {
    }

    public static ProductionModuleFactory module() {
        return context -> {
            ProductionMongoDataProvider.Resolution resolved = ProductionMongoDataProvider.resolve(
                    context.resolver(), context.startupBudget());
            return ProductionModule.single(resolved.provider(),
                    resolved.enabled() ? resolved.provider().configSources() : List.of(), resolved.diagnostic());
        };
    }
}
