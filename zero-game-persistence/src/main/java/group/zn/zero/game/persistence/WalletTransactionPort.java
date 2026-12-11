package group.zn.zero.game.persistence;

import java.util.Optional;

/** 钱包持久化端口；实现负责账户、账本、收据和 outbox 的原子边界。 @author zn */
public interface WalletTransactionPort {
    /**
     * 原子执行一笔货币变更；基础设施异常不得伪装成业务拒绝。
     * @param command 经过身份边界校验的变更意图。
     * @return 已提交或确定性拒绝结果。
     * @throws RuntimeException 后端不可用、提交结果未知或事务失败。
     */
    WalletResult apply(WalletCommand command);

    /**
     * 按复合幂等键读取既有结果，用于提交结果未知后的核验。
     * @param command 原始业务意图，取其复合键和请求摘要。
     * @return 已有结果；不可变、可为空。
     */
    Optional<WalletResult> find(WalletCommand command);

    /**
     * 按已认证玩家和原始交易键读取收据，不要求客户端重传可伪造的变更载荷。
     * @param realmId 区服标识。
     * @param playerUid 已认证稳定玩家 UID。
     * @param currencyId 货币标识。
     * @param transactionId 原始业务交易 ID。
     * @return 已有结果；不可变、可为空。
     */
    Optional<WalletResult> find(String realmId, long playerUid, String currencyId, String transactionId);

    /** 读取余额视图；扣减路径不得使用缓存结果作判断。 */
    WalletBalance balance(String realmId, long playerUid, String currencyId);
}
