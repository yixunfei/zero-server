import group.zn.zero.prototype.MongoGamePersistence;
import group.zn.zero.game.persistence.WalletCommand;
import group.zn.zero.game.persistence.WalletDirection;
import group.zn.zero.game.persistence.WalletStatus;
import group.zn.zero.core.error.ZeroException;

/** 仓库外验收夹具；仅接受服务端本地操作者指定的玩家。 @author zn */
public class WalletAcceptanceFixture {
  /** 对同一业务键重复执行，不修改原意图；只使用游戏应用凭据。 */
  public static void main(String[] args) {
    long uid = Long.parseLong(args[0]);
    String prefix = args[1];
    try (var persistence = MongoGamePersistence.open(Runnable::run)) {
      var wallet = persistence.wallet();
      var credit = new WalletCommand("realm.primary", uid, "gold", prefix + "-credit",
          WalletDirection.CREDIT, 100, "acceptance", prefix);
      var result = wallet.apply(credit).toCompletableFuture().join();
      if (!result.equals(wallet.apply(credit).toCompletableFuture().join()))
        throw new IllegalStateException("replay changed receipt");
      try {
        wallet.apply(new WalletCommand("realm.primary", uid, "gold", prefix + "-credit",
            WalletDirection.CREDIT, 101, "acceptance", prefix)).toCompletableFuture().join();
        throw new IllegalStateException("conflict accepted");
      } catch (java.util.concurrent.CompletionException expected) {
        if (!(expected.getCause() instanceof ZeroException error)
            || !error.code().equals("WALLET_IDEMPOTENCY_CONFLICT")) throw expected;
      }
      wallet.apply(new WalletCommand("realm.primary", uid, "gold", prefix + "-debit",
          WalletDirection.DEBIT, 30, "acceptance", prefix)).toCompletableFuture().join();
      var rejected = wallet.apply(new WalletCommand("realm.primary", uid, "gold", prefix + "-rejected",
          WalletDirection.DEBIT, 1000, "acceptance", prefix)).toCompletableFuture().join();
      if (rejected.status() != WalletStatus.REJECTED) throw new IllegalStateException("overspend accepted");
      if (wallet.balance("realm.primary", uid, "gold").toCompletableFuture().join().balanceMinor() != 70)
        throw new IllegalStateException("unexpected final balance");
      System.out.println("TRUSTED_WALLET_OK");
    }
  }
}
