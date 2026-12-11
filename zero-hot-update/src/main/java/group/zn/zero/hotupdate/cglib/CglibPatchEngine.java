package group.zn.zero.hotupdate.cglib;

/**
 * 实际代理替换引擎 SPI。
 *
 * <p>zero-hot-update 不直接依赖 CGLIB。生产 starter 注入经过版本验证的 CGLIB adapter，
 * 默认实现明确失败关闭。
 *
 * @author zn
 */
public interface CglibPatchEngine {

    /**
     * 应用指定 service/handler 的代理方法修复。
     *
     * @param request 修复请求；不可为空。
     * @return 引擎结果；不可为空。
     */
    CglibPatchResult apply(CglibPatchRequest request);

    /**
     * 恢复指定操作的原始 class/代理。
     *
     * @param request 原修复请求；不可为空。
     */
    void restore(CglibPatchRequest request);

    /**
     * 返回默认失败关闭引擎。
     *
     * @return 不会修改类定义的安全默认实现。
     */
    static CglibPatchEngine unsupported() {
        return new CglibPatchEngine() {
            @Override
            public CglibPatchResult apply(final CglibPatchRequest request) {
                return new CglibPatchResult(CglibPatchResult.Status.FAILED,
                        request.targetClass(), "no CGLIB adapter is installed");
            }

            @Override
            public void restore(final CglibPatchRequest request) {
                // 没有安装引擎时不存在可恢复的代理状态。
            }
        };
    }
}
