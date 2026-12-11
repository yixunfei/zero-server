package group.zn.zero.ownership.nacos;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.discovery.ServiceInstance;
import group.zn.zero.discovery.nacos.NacosDiscoveryAdapter;
import group.zn.zero.discovery.nacos.NacosDiscoveryMaterial;
import group.zn.zero.discovery.nacos.NacosDiscoverySettings;
import group.zn.zero.discovery.nacos.NacosDiscoveryTuning;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.prototype.OwnerPrototypeDirectory;
import group.zn.zero.ownership.prototype.OwnerPrototypeSettings;
import group.zn.zero.ownership.rpc.OwnerRpcRouteResolver;
import group.zn.zero.rpc.discovery.NacosRpcMetadataMapper;
import group.zn.zero.rpc.discovery.RpcServiceInstance;
import group.zn.zero.rpc.discovery.RpcServiceResolver;
import group.zn.zero.rpc.discovery.ServiceDiscoveryRpcServiceResolver;
import java.nio.file.Path;

/**
 * 显式 Nacos 组合适配器；只公布端点，不授权资源 ownership。
 *
 * <p>使用 register 公布端点并保留返回的注销句柄，resolver 供 RPC 查询。
 * 所有权仍由有权判定租约的存储端验证，发现到实例本身不能授权写入。</p>
 *
 * @author zn
 */
public final class NacosOwnerPrototypeDirectory implements OwnerPrototypeDirectory {
    /** 本实例独占发现客户端。 */
    private final NacosDiscoveryAdapter discovery;

    /** 从外部材料启动；仅组合根线程调用，失败清理 SDK，静态组合不使用本类。 */
    public NacosOwnerPrototypeDirectory(final OwnerPrototypeSettings config) {
        this(config, NacosDiscoveryTuning.defaults());
    }

    /** 使用已校验的非秘密参数启动；秘密材料与运行预算独立，失败清理SDK。 */
    public NacosOwnerPrototypeDirectory(final OwnerPrototypeSettings config, final NacosDiscoveryTuning tuning) {
        var settings = settings(config, java.util.Objects.requireNonNull(tuning, "tuning"));
        discovery = new NacosDiscoveryAdapter(settings);
        try { discovery.start(); }
        catch (RuntimeException | Error failure) {
            try { discovery.stop(); } catch (RuntimeException | Error cleanup) { if (cleanup != failure) failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    private static NacosDiscoverySettings settings(final OwnerPrototypeSettings config, final NacosDiscoveryTuning tuning) {
        try {
            return NacosDiscoveryMaterial.load(Path.of(config.value("nacosPropertiesFile")),
                    config.value("namespace"), tuning, false);
        } catch (RuntimeException failure) { throw invalid(); }
    }

    /** @return 不拥有额外线程的发现快照桥接；线程安全，调用可能有 IO。 */
    @Override public RpcServiceResolver resolver() { return new ServiceDiscoveryRpcServiceResolver(discovery); }

    /**
     * 发布精确 incarnation 实例；cluster 使用代际隔离 Nacos 的 host/port 键。
     * @param instance 以 Kafka topic 为真实地址的实例，非 HTTP 监听端点。
     * @return 精确撤销句柄，只关闭此次启动的注册；线程安全。
     */
    @Override public AutoCloseable register(final RpcServiceInstance instance) {
        var base = NacosRpcMetadataMapper.toServiceInstance(instance);
        String boot = instance.attributes().get(OwnerRpcRouteResolver.INCARNATION);
        if (boot == null || !boot.matches("[a-f0-9]{32}")) throw invalid();
        String physicalId = instance.instanceId() + "-" + boot;
        var registration = new ServiceInstance(base.serviceName(), physicalId, "127.0.0.1", 6200,
                base.groupName(), boot, true, true, true, 1, 1, base.metadata());
        try { discovery.register(registration); }
        catch (RuntimeException failure) {
            try { discovery.unregister(base.serviceName(), base.groupName(), physicalId); }
            catch (RuntimeException cleanup) { if (cleanup != failure) failure.addSuppressed(cleanup); }
            throw failure;
        }
        return () -> discovery.unregister(base.serviceName(), base.groupName(), physicalId);
    }

    /** 同步关闭此 SDK 资源及残余注册；组合根调用，幂等，失败明确上抛。 */
    @Override public void close() { discovery.stop(); }

    private static ZeroException invalid() {
        return ZeroException.of(OwnershipErrorCode.INVALID_REQUEST, "invalid external Nacos owner configuration", null);
    }
}
