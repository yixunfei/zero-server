package example.acceptance;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.game.persistence.PersistentWallet;
import group.zn.zero.game.persistence.WalletBalance;
import group.zn.zero.game.persistence.WalletCommand;
import group.zn.zero.game.persistence.WalletDirection;
import group.zn.zero.game.persistence.WalletResult;
import group.zn.zero.game.persistence.WalletStatus;
import group.zn.zero.game.persistence.WalletTransactionPort;
import java.util.Optional;
import java.util.concurrent.CompletionException;
import org.junit.jupiter.api.Test;

/** 用户规则及借用边界的独立JUnit；provider事实另由正式运行入口验证。 @author zn */
final class WalletRewardServiceTest {
    @Test void servicePreservesServerIdentityAndOriginalBusinessKey() {
        var port = new RecordingPort();
        var service = new WalletRewardService(new PersistentWallet(port, Runnable::run));
        var result = service.reward("trusted-realm", 17, "original-business-key").toCompletableFuture().join();
        assertSame(port.result, result);
        assertEquals(new WalletCommand("trusted-realm", 17, "gold", "original-business-key",
                WalletDirection.CREDIT, 77, "acceptance", "server-user-service"), port.command);
    }
    @Test void unknownWriteIsNotRetriedOrReplacedByAnotherBusinessKey() {
        var port = new RecordingPort(); port.fail = true;
        var service = new WalletRewardService(new PersistentWallet(port, Runnable::run));
        var error = assertThrows(CompletionException.class,
                () -> service.reward("trusted-realm", 17, "original-business-key").toCompletableFuture().join());
        assertEquals("WALLET_WRITE_UNKNOWN", ((ZeroException) error.getCause()).code());
        assertEquals(1, port.calls);
        assertEquals("original-business-key", port.command.transactionId());
    }
    private static final class RecordingPort implements WalletTransactionPort {
        private int calls;
        private boolean fail;
        private WalletCommand command;
        private final WalletResult result = new WalletResult("receipt-key", WalletStatus.APPLIED, 77, 1, "ok");
        @Override public WalletResult apply(WalletCommand value) {
            calls++; command = value;
            if (fail) throw new IllegalStateException("injected unconfirmed write");
            return result;
        }
        @Override public Optional<WalletResult> find(WalletCommand value) { throw new UnsupportedOperationException(); }
        @Override public Optional<WalletResult> find(String realm, long uid, String currency, String transaction) {
            throw new UnsupportedOperationException();
        }
        @Override public WalletBalance balance(String realm, long uid, String currency) { throw new UnsupportedOperationException(); }
    }
}
