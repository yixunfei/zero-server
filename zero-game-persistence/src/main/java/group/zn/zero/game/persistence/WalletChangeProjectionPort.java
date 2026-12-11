package group.zn.zero.game.persistence;

/**
 * 钱包变化观察投影端口；实现必须把 inbox 收据与投影更新放在同一原子边界。
 * @author zn
 */
public interface WalletChangeProjectionPort {
    /** 幂等应用一条事件，异内容复用同一键必须抛出完整性冲突。 */
    WalletProjectionResult apply(WalletChangedEvent event);
}
