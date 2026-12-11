package group.zn.zero.auth;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.error.DataErrorCode;
import group.zn.zero.data.repository.Repository;
import java.util.Locale;
import java.util.Objects;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.RejectedExecutionException;
import java.util.function.Supplier;

/** 账号业务只依赖 Repository 和 token 口；密码与 token IO 在外部有界执行域运行。 @author zn */
public final class AccountService {
    /** 账号仓库；实现负责原子 CAS。 */
    private final Repository<String, Account> accounts;
    /** 登录侧 token 适配。 */
    private final TokenStore tokens;
    /** 外部受管执行器，不能与 Repository IO 共用阻塞等待。 */
    private final Executor executor;
    /** 无状态密码服务。 */
    private final PasswordHasher passwords = new PasswordHasher();
    /** 不存在账号时的等成本密码验证；构造期间生成。 */
    private final String dummyHash = passwords.hash(UUID.randomUUID().toString());

    /** 创建服务；组合根初始化，构造包含一次密码哈希。 @param accounts 账号仓库。
     * @param tokens token 写口。 @param executor 外部有界认证执行器。 */
    public AccountService(final Repository<String, Account> accounts, final TokenStore tokens, final Executor executor) {
        this.accounts = Objects.requireNonNull(accounts, "accounts");
        this.tokens = Objects.requireNonNull(tokens, "tokens");
        this.executor = Objects.requireNonNull(executor, "executor");
    }

    /** 创建账号，不自动登录；线程安全。 @param username 账号名。 @param password 密码。
     * @param address 可信连接地址。 @return 新玩家 ID。
     * @throws ZeroException 输入非法；异步错误包含唯一性冲突或依赖故障，提交未知不得自动重试。 */
    public CompletionStage<String> register(final String username, final String password, final String address) {
        String name = normalize(username);
        return submit(() -> {
            limit(name, address);
            return new Account(name, 0, UUID.randomUUID().toString(), passwords.hash(password));
        }).thenCompose(account -> accounts.save(account).thenApply(ignored -> account.playerId()))
                .exceptionally(error -> { throw translate(error); });
    }

    /** 认证成功后才写 token；线程安全，不缓存密码。 @param username 账号。 @param password 密码。
     * @param address 可信连接地址。 @return token；未知响应允许重新登录取得独立 token。
     * @throws ZeroException 输入非法；异步错误拒绝登录且不返回 token。 */
    public CompletionStage<TokenGrant> login(final String username, final String password, final String address) {
        String name = normalize(username);
        return submit(() -> {
            limit(name, address);
            return accounts.findById(name);
        }).thenCompose(stage -> stage)
                .thenApplyAsync(found -> {
                    boolean matches = passwords.matches(password, found.map(Account::passwordHash).orElse(dummyHash));
                    if (!matches || found.isEmpty()) throw AuthErrorCode.AUTH_FAILED.failure();
                    return tokens.issue(found.orElseThrow().playerId());
                }, executor).exceptionally(error -> { throw translate(error); });
    }

    private <T> CompletionStage<T> submit(final Supplier<T> work) {
        try { return CompletableFuture.supplyAsync(work, executor); }
        catch (RejectedExecutionException full) {
            return CompletableFuture.failedFuture(AuthErrorCode.AUTH_BACKEND_UNAVAILABLE.failure());
        }
    }

    private void limit(final String name, final String address) {
        tokens.limit("ip:" + address, 60, 60000);
        tokens.limit("account:" + name, 10, 60000);
    }

    /** 账号名规范化；线程安全无状态。 @param username 输入。 @return 小写 ASCII 账号名。
     * @throws ZeroException 输入非法。 */
    public static String normalize(final String username) {
        if (username == null || !username.matches("[A-Za-z0-9_]{3,64}")) {
            throw AuthErrorCode.INVALID_CREDENTIAL.failure();
        }
        return username.toLowerCase(Locale.ROOT);
    }

    private ZeroException translate(final Throwable error) {
        Throwable cause = error;
        while (cause instanceof CompletionException && cause.getCause() != null) cause = cause.getCause();
        if (cause instanceof ZeroException failure) {
            if (failure.errorCode() == DataErrorCode.VERSION_CONFLICT) return AuthErrorCode.ACCOUNT_EXISTS.failure();
            if (failure.errorCode() instanceof AuthErrorCode) return failure;
        }
        return AuthErrorCode.AUTH_BACKEND_UNAVAILABLE.failure();
    }
}

