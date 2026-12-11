package example.acceptance;

import group.zn.zero.game.persistence.PersistentWallet;
import group.zn.zero.game.persistence.WalletCommand;
import group.zn.zero.game.persistence.WalletDirection;
import group.zn.zero.game.persistence.WalletResult;
import java.util.Objects;
import java.util.concurrent.CompletionStage;

/** 用户业务扩展：只借用受管钱包门面，不创建线程池或数据库客户端。 @author zn */
public final class WalletRewardService {
    private final PersistentWallet wallet;
    public WalletRewardService(PersistentWallet wallet) { this.wallet = Objects.requireNonNull(wallet); }
    /** 固定规则用于证明真实用户替换；只有可信服务端调用此方法。 */
    public static long rewardMinor() { return 77; }
    public CompletionStage<WalletResult> reward(String realm, long playerUid, String transactionId) {
        return wallet.apply(new WalletCommand(realm, playerUid, "gold", transactionId, WalletDirection.CREDIT,
                rewardMinor(), "acceptance", "server-user-service"));
    }
}
