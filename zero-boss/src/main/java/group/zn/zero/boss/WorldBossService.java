package group.zn.zero.boss;

import group.zn.zero.core.error.ZeroException;
import java.security.SecureRandom;
import java.time.Clock;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/**
 * 单owner、进程期的世界Boss参考服务；无线程、无房间、无隐式重试或外部存储回退。
 * 授权/验证锁外执行，但先登记有界在途；HP/版本/许可消费/收据在同一锁内提交。
 * 入口负责认证可信subject；权限和属性只取服务端policy。规则不证明客户端真实游玩。
 * @author zn
 */
public final class WorldBossService implements AutoCloseable {
    private final Object lock = new Object();
    private final BossLimits limits;
    private final BossAccessPolicy access;
    private final BossResultValidator validator;
    private final Clock clock;
    private final SecureRandom random;
    private final String epoch;
    private final Map<String, BossState> bosses = new LinkedHashMap<>();
    private final Map<String, SubjectState> subjects = new LinkedHashMap<>();
    private final Map<String, Attempt> attempts = new LinkedHashMap<>();
    private final Map<Key, Entry> submissions = new LinkedHashMap<>();
    private final Map<String, Entry> consumed = new LinkedHashMap<>();
    private final CompletableFuture<Void> drained = new CompletableFuture<>();
    private int inflight;
    private int issuing;
    private long lastTime = -1;
    private boolean closed;

    /**
     * 构造完整预声明状态；先校验数量/重复ID，借用线程安全policy/validator和快速非阻塞Clock。
     * 不关闭借用对象，不创建监听、执行器或定时器。内存owner重启生成新epoch，旧收据查询UNKNOWN。
     */
    public WorldBossService(final BossLimits limits, final List<BossDefinition> definitions,
            final BossAccessPolicy access, final BossResultValidator validator, final Clock clock) {
        this.limits = Objects.requireNonNull(limits); this.access = Objects.requireNonNull(access);
        this.validator = Objects.requireNonNull(validator); this.clock = Objects.requireNonNull(clock);
        int definitionCount = definitions == null ? 0 : definitions.size();
        if (definitionCount < 1 || definitionCount > limits.maxBosses()) {
            throw new IllegalArgumentException("invalid Boss definitions budget");
        }
        for (int i = 0; i < definitionCount; i++) {
            BossDefinition definition = definitions.get(i);
            Objects.requireNonNull(definition);
            if (bosses.putIfAbsent(definition.bossId(), new BossState(definition)) != null) {
                throw new IllegalArgumentException("duplicate Boss definition");
            }
        }
        if (definitions.size() != definitionCount) throw new IllegalArgumentException("Boss definitions changed during construction");
        random = new SecureRandom(); epoch = nonce();
    }

    /** 当前进程epoch，无持久恢复含义；调用方保存它用于未知结果查询。 */
    public String epoch() { return epoch; }

    /** 签发256bit随机许可；授权期间占在途/主体槽，过期许可按调用惰性回收。 */
    public BossPermit issue(final String trustedSubject, final String bossId) {
        String subject = BossInputs.id(trustedSubject); BossInputs.id(bossId);
        SubjectState owner;
        synchronized (lock) {
            admit(); BossState boss = boss(bossId); long now = time(); expire(now);
            if (boss.hp == 0) throw error(BossErrorCode.BOSS_DEFEATED);
            owner = subject(subject);
            if (owner.issuing) throw error(BossErrorCode.IN_PROGRESS);
            if (owner.hasIssued && now - owner.lastIssue < limits.minIssueIntervalMillis()) throw error(BossErrorCode.RATE_LIMITED);
            if (attempts.size() + issuing >= limits.maxOpenAttempts()
                    || owner.open >= limits.maxOpenAttemptsPerSubject()) {
                removeUnused(subject, owner); throw error(BossErrorCode.CAPACITY);
            }
            owner.issuing = true; issuing++; inflight++;
        }
        try {
            BossGrant grant = grant(subject, bossId);
            synchronized (lock) {
                long now = time(); expire(now); BossState boss = boss(bossId);
                if (boss.hp == 0) throw error(BossErrorCode.BOSS_DEFEATED);
                long expires;
                try { expires = Math.addExact(now, limits.attemptTtlMillis()); }
                catch (ArithmeticException failure) { throw error(BossErrorCode.CLOCK_UNSAFE); }
                String id = uniqueAttempt();
                var permit = new BossPermit(id, epoch, subject, bossId, boss.definition.ruleVersion(),
                        boss.version, now, expires, limits.maxEvidenceActions(), grant);
                attempts.put(id, new Attempt(permit)); owner.open++; owner.lastIssue = now; owner.hasIssued = true;
                return permit;
            }
        } finally {
            synchronized (lock) { owner.issuing = false; issuing--; inflight--; removeUnused(subject, owner); }
            signalDrained();
        }
    }

    /** 查询当前权威状态；授权锁外且有界，close后新状态读取拒绝，原键收据仍可查。 */
    public BossSnapshot snapshot(final String trustedSubject, final String bossId) {
        String subject = BossInputs.id(trustedSubject); BossInputs.id(bossId);
        synchronized (lock) { admit(); boss(bossId); inflight++; }
        try {
            grant(subject, bossId);
            synchronized (lock) { return snapshot(boss(bossId)); }
        } finally {
            synchronized (lock) { inflight--; }
            signalDrained();
        }
    }

    /**
     * 同步提交，调用方可放在自己的受管执行域。取消等待不取消实际验证/提交，也不释放在途许可。
     * 原键同输入先回放历史收据，再检查当前状态；原键在途抛IN_PROGRESS，可查询，绝不重复验证。
     * 已登记操作无论close并发与否继续形成确认终态；业务必须保存原epoch/key并查询未知网络结果。
     * 本次授权取锁外policy的服务端快照；其版本/属性须匹配许可，不声称与外部授权源撤销原子提交。
     */
    public BossReceipt submit(final String trustedSubject, final BossSubmission submission) {
        String subject = BossInputs.id(trustedSubject); Objects.requireNonNull(submission);
        if (submission.evidence().actions().size() > limits.maxEvidenceActions()) throw error(BossErrorCode.INVALID_EVIDENCE);
        String fingerprint = BossFingerprint.of(submission);
        Entry entry;
        synchronized (lock) {
            if (!epoch.equals(submission.epoch())) throw error(BossErrorCode.UNKNOWN_EPOCH);
            Key key = new Key(subject, submission.operationId());
            Entry previous = submissions.get(key);
            if (previous != null) {
                if (!previous.fingerprint.equals(fingerprint)) throw error(BossErrorCode.IDEMPOTENCY_CONFLICT);
                if (previous.receipt == null) throw error(BossErrorCode.IN_PROGRESS);
                return previous.receipt;
            }
            admit();
            Attempt attempt = attempts.get(submission.attemptId());
            if (attempt == null) {
                Entry spent = consumed.get(submission.attemptId());
                if (spent != null && spent.key.subject.equals(subject)) throw error(BossErrorCode.ATTEMPT_CONSUMED);
                throw error(BossErrorCode.ATTEMPT_NOT_FOUND);
            }
            if (!attempt.permit.subject().equals(subject)) throw error(BossErrorCode.FORBIDDEN);
            if (attempt.pending != null) throw error(BossErrorCode.ATTEMPT_IN_PROGRESS);
            SubjectState owner = subjects.get(subject);
            if (submissions.size() >= limits.maxReceipts() || owner.receipts >= limits.maxReceiptsPerSubject()) {
                throw error(BossErrorCode.CAPACITY);
            }
            entry = new Entry(key, fingerprint, attempt, nonce(), submission.expectedVersion());
            submissions.put(key, entry); owner.receipts++; attempt.pending = key; inflight++;
            // 从这一刻起查询必须是IN_PROGRESS；Clock/policy/validator失败也会留下终态。
        }
        try { return validateAndCommit(entry, submission.evidence()); }
        finally { signalDrained(); }
    }

    private BossReceipt validateAndCommit(final Entry entry, final BossEvidence evidence) {
        try {
            BossValidationContext context;
            synchronized (lock) {
                long now = time(); BossErrorCode refusal = currentRefusal(entry, now);
                if (refusal != null) return reject(entry, refusal);
                context = new BossValidationContext(entry.attempt.permit, snapshot(boss(entry.attempt.permit.bossId())), now);
            }
            BossGrant current = grant(entry.key.subject, entry.attempt.permit.bossId());
            if (!current.equals(entry.attempt.permit.grant())) return rejectLocked(entry, BossErrorCode.AUTHORIZATION_CHANGED);
            BossEffect effect;
            try { effect = validator.validate(context, evidence); }
            catch (ZeroException failure) {
                return rejectLocked(entry, failure.errorCode() == BossErrorCode.INVALID_EVIDENCE
                        ? BossErrorCode.INVALID_EVIDENCE : BossErrorCode.VALIDATOR_FAILED);
            } catch (RuntimeException failure) { return rejectLocked(entry, BossErrorCode.VALIDATOR_FAILED); }
            synchronized (lock) {
                long now = time(); BossErrorCode refusal = currentRefusal(entry, now);
                if (refusal != null) return reject(entry, refusal);
                BossState state = boss(entry.attempt.permit.bossId());
                if (effect == null || effect.damage() < 0 || effect.damage() > entry.attempt.permit.grant().maxDamage()
                        || effect.damage() > state.hp || state.version == Long.MAX_VALUE - 1) return reject(entry, BossErrorCode.INVALID_EFFECT);
                long hp = state.hp - effect.damage(), version = state.version + 1;
                var receipt = new BossReceipt(entry.receiptId, epoch, entry.key.operationId, entry.attempt.permit.attemptId(),
                        state.definition.bossId(), BossReceipt.Outcome.COMMITTED, effect.damage(), hp, version, null);
                // 原子边界内无用户回调：影响、版本、消费、收据全部提交后才对外可见。
                state.hp = hp; state.version = version; entry.receipt = receipt;
                attempts.remove(entry.attempt.permit.attemptId()); subjects.get(entry.key.subject).open--;
                consumed.put(entry.attempt.permit.attemptId(), entry); release(entry);
                return receipt;
            }
        } catch (ZeroException failure) {
            return rejectLocked(entry, failure.errorCode() instanceof BossErrorCode code ? code : BossErrorCode.VALIDATOR_FAILED);
        } catch (RuntimeException failure) { return rejectLocked(entry, BossErrorCode.VALIDATOR_FAILED); }
        catch (Error failure) { rejectLocked(entry, BossErrorCode.VALIDATOR_FAILED); throw failure; }
    }

    /** 本人收据恢复入口，close后仍可用；不重新授权已发生的历史提交，不泄露他人原键。 */
    public BossSubmissionStatus querySubmission(final String trustedSubject, final String expectedEpoch, final String operationId) {
        String subject = BossInputs.id(trustedSubject); BossInputs.id(expectedEpoch); BossInputs.id(operationId);
        synchronized (lock) {
            if (!epoch.equals(expectedEpoch)) return new BossSubmissionStatus(BossSubmissionStatus.Status.UNKNOWN_EPOCH, null);
            Entry entry = submissions.get(new Key(subject, operationId));
            if (entry == null) return new BossSubmissionStatus(BossSubmissionStatus.Status.NOT_RECORDED, null);
            if (entry.receipt == null) return new BossSubmissionStatus(BossSubmissionStatus.Status.IN_PROGRESS, null);
            return new BossSubmissionStatus(entry.receipt.outcome() == BossReceipt.Outcome.COMMITTED
                    ? BossSubmissionStatus.Status.COMMITTED : BossSubmissionStatus.Status.REJECTED, entry.receipt);
        }
    }

    /** 有界统计快照；不回显身份、动作或许可。 */
    public BossUsage usage() {
        synchronized (lock) { return new BossUsage(bosses.size(), subjects.size(), attempts.size(), submissions.size(), inflight, closed); }
    }
    /** 封新准入后实际在途归零的独立完成视图；取消副本不改变真实责任。 */
    public CompletionStage<Void> drained() { return drained.copy(); }
    /** 只封新issue/submit/snapshot；已准入继续执行，调用方须观察drained再释放借用规则资源。 */
    @Override public void close() { synchronized (lock) { closed = true; } signalDrained(); }

    private void signalDrained() {
        boolean done; synchronized (lock) { done = closed && inflight == 0; }
        if (done) drained.complete(null); // 外部续段在状态锁外触发。
    }
    private void admit() {
        if (closed) throw error(BossErrorCode.CLOSED);
        if (inflight >= limits.maxInflight()) throw error(BossErrorCode.CAPACITY);
    }
    private BossState boss(final String id) {
        BossState state = bosses.get(id); if (state == null) throw error(BossErrorCode.BOSS_NOT_FOUND); return state;
    }
    private SubjectState subject(final String subject) {
        SubjectState state = subjects.get(subject);
        if (state != null) return state;
        if (subjects.size() >= limits.maxSubjects()) throw error(BossErrorCode.CAPACITY);
        state = new SubjectState(); subjects.put(subject, state); return state;
    }
    private void removeUnused(final String subject, final SubjectState owner) {
        if (!owner.hasIssued && owner.open == 0 && owner.receipts == 0 && !owner.issuing) subjects.remove(subject);
    }
    private BossGrant grant(final String subject, final String bossId) {
        BossGrant grant;
        try { grant = access.grant(subject, bossId); }
        catch (RuntimeException failure) { throw error(BossErrorCode.AUTHORIZATION_FAILED); }
        if (grant == null) throw error(BossErrorCode.FORBIDDEN); return grant;
    }
    private long time() {
        long now;
        try { now = clock.millis(); } catch (RuntimeException failure) { throw error(BossErrorCode.CLOCK_UNSAFE); }
        if (now < 0 || now < lastTime) throw error(BossErrorCode.CLOCK_UNSAFE);
        lastTime = now; return now;
    }
    private BossErrorCode currentRefusal(final Entry entry, final long now) {
        BossPermit permit = entry.attempt.permit;
        if (now >= permit.expiresAtMillis()) return BossErrorCode.ATTEMPT_EXPIRED;
        if (now - permit.issuedAtMillis() < limits.minSubmitMillis()) return BossErrorCode.TOO_EARLY;
        if (entry.expectedVersion != permit.bossVersion() || boss(permit.bossId()).version != permit.bossVersion()) return BossErrorCode.VERSION_CONFLICT;
        return null;
    }
    private BossSnapshot snapshot(final BossState state) {
        return new BossSnapshot(epoch, state.definition.bossId(), state.definition.ruleVersion(), state.hp, state.definition.maximumHp(), state.version);
    }
    private BossReceipt rejectLocked(final Entry entry, final BossErrorCode code) { synchronized (lock) { return reject(entry, code); } }
    private BossReceipt reject(final Entry entry, final BossErrorCode code) {
        if (entry.receipt != null) return entry.receipt;
        BossState state = boss(entry.attempt.permit.bossId());
        entry.receipt = new BossReceipt(entry.receiptId, epoch, entry.key.operationId, entry.attempt.permit.attemptId(),
                state.definition.bossId(), BossReceipt.Outcome.REJECTED, 0, state.hp, state.version, code);
        release(entry); return entry.receipt;
    }
    private void release(final Entry entry) { entry.attempt.pending = null; inflight--; }
    private void expire(final long now) {
        var iterator = attempts.values().iterator();
        while (iterator.hasNext()) {
            Attempt attempt = iterator.next();
            if (attempt.permit.expiresAtMillis() > now) break;
            if (attempt.pending == null) { iterator.remove(); subjects.get(attempt.permit.subject()).open--; }
        }
    }
    private String uniqueAttempt() {
        for (int i = 0; i < 8; i++) { String id = nonce(); if (!attempts.containsKey(id) && !consumed.containsKey(id)) return id; }
        throw new IllegalStateException("random permit collision budget exceeded");
    }
    private String nonce() { byte[] bytes = new byte[32]; random.nextBytes(bytes); return HexFormat.of().formatHex(bytes); }
    private static ZeroException error(final BossErrorCode code) { return ZeroException.of(code); }

    /** 内部状态仅在lock内访问。 @author zn */
    private static final class BossState {
        private final BossDefinition definition; private long hp; private long version;
        private BossState(final BossDefinition definition) { this.definition = definition; hp = definition.maximumHp(); }
    }
    /** 主体数量含已发证主体，当前epoch内不静默驱逐速率/收据记录。 @author zn */
    private static final class SubjectState { private int open; private int receipts; private boolean issuing; private boolean hasIssued; private long lastIssue; }
    /** 许可从准入到实际完成保持唯一pending操作。 @author zn */
    private static final class Attempt { private final BossPermit permit; private Key pending; private Attempt(final BossPermit permit) { this.permit = permit; } }
    /** 主体与操作键共同隔离收据。 @author zn */
    private record Key(String subject, String operationId) { }
    /** 不保留完成后完整证据；摘要、不可变终态与许可引用均受收据预算限制。 @author zn */
    private static final class Entry {
        private final Key key; private final String fingerprint; private final Attempt attempt; private final String receiptId;
        private final long expectedVersion; private BossReceipt receipt;
        private Entry(final Key key, final String fingerprint, final Attempt attempt, final String receiptId, final long expectedVersion) {
            this.key = key; this.fingerprint = fingerprint; this.attempt = attempt; this.receiptId = receiptId; this.expectedVersion = expectedVersion;
        }
    }
}
