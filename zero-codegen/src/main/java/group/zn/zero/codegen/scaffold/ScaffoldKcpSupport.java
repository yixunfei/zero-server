package group.zn.zero.codegen.scaffold;

import java.util.Map;

/** KCP 生成绑定；票据认证由现有 KcpServer 校验，生成器不合成身份。 @author zn */
final class ScaffoldKcpSupport {
    private ScaffoldKcpSupport() { }

    /** 填入可选监听器及可信控制面入口；仅修改传入的渲染字典。 */
    static void placeholders(final Map<String, String> values, final ScaffoldSelections selections) {
        boolean enabled = selections.transport() == ScaffoldSelections.Transport.KCP;
        values.put("__KCP_LISTENER__", enabled ? """
                    if ("kcp".equals("__WIZARD_TRANSPORT__")) {
                        return new group.zn.zero.net.kcp.KcpServer(
                                ServerOptions.kcp(host, port).withIoThreads(1, 1).withMaxFrameLength(maxFrameLength),
                                group.zn.zero.net.kcp.KcpOptions.defaults(), new ZeroBinaryFrameCodec(),
                                frameHandler(generated), listener, executor, null);
                    }
                """.replace("__WIZARD_TRANSPORT__", selections.transport().id()) : "");
        values.put("__KCP_CONTROL__", enabled ? """
                /**
                 * 绑定应用认证后的 TCP/TLS 连接；不打开控制监听器，不替调用方认证。
                 * @param control 受信连接，KcpServer 检查身份、有效期、TLS 和状态。
                 * @return 可并发使用的控制面；票据只可经原受信连接下发。
                 */
                public group.zn.zero.net.kcp.KcpControlPlane controlPlane(final IConnection control) {
                    Objects.requireNonNull(control, "control");
                    var kcp = (group.zn.zero.net.kcp.KcpServer) listener;
                    return new group.zn.zero.net.kcp.KcpControlPlane() {
                        @Override public java.util.concurrent.CompletionStage<group.zn.zero.net.kcp.KcpConnectInfo> acquire() {
                            return kcp.issueConnectInfo(control, bindHost, kcp.boundPort());
                        }
                        @Override public java.util.concurrent.CompletionStage<Void> revoke(final int conv) {
                            return kcp.fallbackToTcp(control, conv);
                        }
                    };
                }
                """ : "");
    }
}
