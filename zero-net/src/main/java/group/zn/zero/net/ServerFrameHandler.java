package group.zn.zero.net;

import group.zn.zero.protocol.ProtocolFrame;
import java.util.List;
import java.util.concurrent.CompletionStage;

/**
 * 网络协议帧处理器。
 *
 * <p>实现应避免执行不可控阻塞 IO。Netty 实现会把调用切换到业务执行器，
 * 以避免在 IO 线程中执行阻塞逻辑。
 *
 * @author zn
 */
@FunctionalInterface
public interface ServerFrameHandler {

    /**
     * 处理协议帧。
     *
     * @param connection 连接；不可为空。
     * @param frame 协议帧；不可为空。
     * @return 待发送响应帧列表；不可为空；列表有序、可能为空；线程安全性由实现声明。
     * @throws group.zn.zero.core.error.ZeroException 处理失败时抛出，必须绑定 ErrorCode。
     */
    CompletionStage<List<ProtocolFrame>> handle(IConnection connection, ProtocolFrame frame);

    /**
     * 处理携带原始准入期限的帧；默认在调用两参委托前检查，异步实现须继续传递期限。
     * 默认不增加定时器或取消业务，不宣称旧两参调用或全部传输已经实施总期限。
     * @param connection 连接，不可为空。
     * @param frame 协议帧，不可为空。
     * @param deadline 在完整帧准入时固定的期限，不可为空，不得重新起算。
     * @return 实际处理完成信号；不因观察超时提前释放业务资源。
     * @throws group.zn.zero.core.error.ZeroException 期限已耗尽或处理失败。
     */
    default CompletionStage<List<ProtocolFrame>> handle(
            final IConnection connection, final ProtocolFrame frame, final RequestDeadline deadline) {
        java.util.Objects.requireNonNull(deadline, "deadline").requireRemaining();
        return handle(connection, frame);
    }
}
