package group.zn.zero.ownership.rpc;

import group.zn.zero.ownership.OwnershipLease;
import java.util.Objects;

/** 路由时冻结的 fencing 身份与命令；接收和提交均须重新向权威端验证。 @author zn */
public record OwnerRpcEnvelope(OwnershipLease lease, OwnedStateCommand command) {
    /** 校验资源一致性；无 IO；不声称该租约仍有效。 */
    public OwnerRpcEnvelope {
        Objects.requireNonNull(lease, "lease");
        Objects.requireNonNull(command, "command");
        if (!lease.resource().equals(command.resource())) throw new IllegalArgumentException("resource mismatch");
        OwnedStateCommand.text(lease.owner().processId(), 256);
        OwnedStateCommand.text(lease.owner().incarnationId(), 256);
    }
}
