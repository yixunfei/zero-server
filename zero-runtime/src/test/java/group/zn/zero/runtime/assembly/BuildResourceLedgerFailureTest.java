package group.zn.zero.runtime.assembly;

import group.zn.zero.runtime.api.ComponentId;
import group.zn.zero.runtime.diagnostics.RuntimeAssemblyException;
import group.zn.zero.runtime.diagnostics.RuntimeErrorCode;
import group.zn.zero.runtime.diagnostics.RuntimeFailurePhase;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 两个释放动作传播同一故障时，仍要清理更早取得的资源。 */
class BuildResourceLedgerFailureTest {
    @Test
    void sharedFailureDoesNotInterruptReleaseOrder() {
        var ledger = new BuildResourceLedger();
        var owner = ComponentId.of("owner");
        var registrar = ledger.registrar(owner);
        var failure = RuntimeAssemblyException.failure(RuntimeErrorCode.RUNTIME_RESOURCE_CLOSE_FAILED,
                RuntimeFailurePhase.CLOSE, owner, "component=owner");
        var released = new AtomicBoolean();
        registrar.register(() -> released.set(true));
        registrar.register(() -> { throw failure; });
        registrar.register(() -> { throw failure; });
        assertSame(failure, ledger.closeAll(null));
        assertTrue(released.get());
    }
}
