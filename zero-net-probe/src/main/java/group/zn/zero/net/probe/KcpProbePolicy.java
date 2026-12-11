package group.zn.zero.net.probe;

import group.zn.zero.net.kcp.KcpOptions;
import group.zn.zero.net.kcp.KcpLimits;
import group.zn.zero.net.kcp.KcpTimeouts;
import group.zn.zero.net.kcp.KcpTransportOptions;
import group.zn.zero.net.kcp.KcpFecOptions;
import group.zn.zero.net.kcp.KcpPathOptions;
import java.time.Duration;

/** 诊断固定契约，客户端也须核对权威配置；不可变、线程安全。 @author zn */
public final class KcpProbePolicy {
    /** 认证首帧和后续空载荷申请命令。 */
    public static final int ACQUIRE = 900010;
    /** 撤销命令，载荷为大端 conv，响应为空。 */
    public static final int REVOKE = 900011;
    /** 控制帧体预算，包含 ZKCI 描述。 */
    public static final int CONTROL_BODY = 4096;
    /** 权威参数；KCP 数据面加密，禁止明文降级。 */
    public static final KcpOptions OPTIONS = KcpOptions.builder()
            .limits(new KcpLimits(64, 16, 512, 32768, 4L * 1024 * 1024))
            .timeouts(new KcpTimeouts(Duration.ofSeconds(3), Duration.ofSeconds(10),
                    Duration.ofSeconds(30), Duration.ofSeconds(30), Duration.ofSeconds(60)))
            .transport(KcpTransportOptions.of(2, KcpFecOptions.none(), KcpPathOptions.fixed())).build();
    private KcpProbePolicy() { }
}
