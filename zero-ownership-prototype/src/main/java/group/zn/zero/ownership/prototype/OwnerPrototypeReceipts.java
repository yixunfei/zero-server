package group.zn.zero.ownership.prototype;

import group.zn.zero.ownership.StateCommitKey;
import group.zn.zero.ownership.StateCommitReceipt;
import java.time.Instant;
import java.util.Objects;
import java.util.Optional;

/** 独立只读结果核对入口；不依赖活owner、Kafka、发现或运行中的业务进程。 @author zn */
public final class OwnerPrototypeReceipts {
    private OwnerPrototypeReceipts() { }

    /**
     * 使用明确数据库材料查询配置中唯一资源代际的历史收据，不建表/提交/申请租约。
     * @param settings 已校验caller部署材料；数据库权限仍为实际授权边界，不代表玩家权限。
     * @param requestId 原提交ID，1..512字符，不可空白。
     * @return 已提交收据或未观察到；空不能证明未执行，不得自动重发。
     * 同步阻塞IO，连接/读/语句预算由既有数据库provider限制，不应在事件循环调用。
     * @throws RuntimeException 材料/权限/数据库故障；不转换为未观察到。
     */
    public static Optional<StateCommitReceipt<String>> lookup(final OwnerPrototypeSettings settings, final String requestId) {
        Objects.requireNonNull(settings, "settings");
        var key = new StateCommitKey(settings.resource(), requestId);
        if (!settings.role().equals("caller") || !settings.expiresAt().isAfter(Instant.now())
                || !settings.value("subject").equals(settings.value("allowedSubject"))) throw OwnerPrototypeSettings.invalid();
        return OwnerPrototypeDatabase.forReceiptLookup(settings).states.findReceipt(key);
    }
}
