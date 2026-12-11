package group.zn.zero.ranking;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import group.zn.zero.core.error.ZeroException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;

/** 全局预算与未知结果的精确查询；保留原索引/通知/退役契约。 @author zn */
class RankingBudgetAndReceiptTest {
    private static RankingLimits limits(final int boards, final int perBoard, final int total,
            final int receiptsPerBoard, final int receiptsTotal) {
        return new RankingLimits(boards, perBoard, total, receiptsPerBoard, receiptsTotal, 1, 128);
    }

    private static void open(final LocalRankingService service, final String season, final long sequence) {
        service.transitionSeason("rank", season, SeasonState.OPEN, sequence, "open");
    }

    private static RankingEntry score(final LocalRankingService service, final String season,
            final String uid, final long sequence) {
        return service.submitScore("rank", season, uid, 1, 0, ScoreMergeMode.ADD, sequence, "op" + sequence);
    }

    private static RankingSubmissionQuery query(final LocalRankingService service, final String season,
            final long seasonSequence, final String uid, final long sequence) {
        return new RankingSubmissionQuery(service.epoch(), "rank", season, seasonSequence, uid, sequence, "op" + sequence);
    }

    /** 新榜/条目预算拒绝不改索引；已有条目在条目容量满时仍可更新。 */
    @Test void boardAndEntryBudgetsRejectBeforeMutationAndRetirementReleasesTotals() {
        var service = new LocalRankingService(limits(2, 2, 3, 10, 20));
        open(service, "a", 1);
        open(service, "b", 2);
        assertThrows(ZeroException.class, () -> open(service, "c", 3));
        score(service, "a", "one", 1);
        score(service, "a", "two", 2);
        assertThrows(ZeroException.class, () -> score(service, "a", "third", 3));
        score(service, "b", "three", 1);
        assertThrows(ZeroException.class, () -> score(service, "b", "four", 2));
        assertTrue(service.queryPlayerRank("rank", "a", "third").isEmpty());
        assertTrue(service.queryPlayerRank("rank", "b", "four").isEmpty());
        assertEquals(2, score(service, "a", "one", 4).score());
        assertEquals(RankingSubmissionStatus.State.NOT_RECORDED,
                service.querySubmission(query(service, "b", 2, "four", 2)).state());
        service.transitionSeason("rank", "a", SeasonState.CANCELLED, 1, "cancel");
        assertEquals(1, service.retireSeasonsThrough(1));
        open(service, "c", 3);
        score(service, "c", "new-one", 1);
        score(service, "c", "new-two", 2);
        assertThrows(ZeroException.class, () -> score(service, "b", "four", 2));
        assertEquals(SeasonState.CREATED, service.seasonState("rank", "uncreated", 4));
    }

    /** 单榜与总收据预算独立生效，确认释放总数；重复不会额外占位或再次ADD。 */
    @Test void receiptsAreBoundedAndOnlyExplicitAcknowledgementReleasesBudget() {
        var service = new LocalRankingService(limits(2, 2, 4, 2, 3));
        open(service, "a", 1);
        open(service, "b", 2);
        var first = score(service, "a", "u", 1);
        score(service, "a", "u", 2);
        assertThrows(ZeroException.class, () -> score(service, "a", "u", 3));
        score(service, "b", "u", 1);
        assertThrows(ZeroException.class, () -> score(service, "b", "u", 2));
        assertEquals(first, score(service, "a", "u", 1));
        assertEquals(first, service.querySubmission(query(service, "a", 1, "u", 1)).entry());
        assertEquals(1, service.acknowledgeRequestsThrough("rank", "a", 1));
        assertEquals(2, score(service, "b", "u", 2).score());
        assertEquals(RankingSubmissionStatus.State.RETIRED,
                service.querySubmission(query(service, "a", 1, "u", 1)).state());
        assertThrows(ZeroException.class, () -> score(service, "a", "u", 1));
        assertEquals(2, service.queryTop("rank", "a", 1).getFirst().score());
        service.transitionSeason("rank", "b", SeasonState.CANCELLED, 2, "cancel");
        // a still OPEN blocks retirement of both: no partial budget release.
        assertThrows(ZeroException.class, () -> service.retireSeasonsThrough(2));
        assertThrows(ZeroException.class, () -> score(service, "a", "u", 3));
        service.transitionSeason("rank", "a", SeasonState.CANCELLED, 1, "cancel");
        assertEquals(2, service.retireSeasonsThrough(2));
        open(service, "c", 3);
        score(service, "c", "u", 1);
        score(service, "c", "u", 2);
    }

    /** 回调迟到失败期间，查询可看见已提交事实；不为查收据阻塞业务锁。 */
    @Test void querySeesCommitWhileNotificationIsInProgressAndAfterItFails() throws Exception {
        var entered = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        var service = new LocalRankingService(limits(1, 2, 2, 2, 2), event -> {
            if (!event.type().equals("SCORE_SUBMITTED")) return;
            entered.countDown();
            try {
                if (!release.await(2, TimeUnit.SECONDS)) throw new IllegalStateException("test release timed out");
            } catch (InterruptedException failure) {
                Thread.currentThread().interrupt();
                throw new IllegalStateException(failure);
            }
            throw new IllegalStateException("notification unavailable");
        }, RankingMetrics.NOOP);
        open(service, "a", 1);
        try (var executor = Executors.newSingleThreadExecutor()) {
            var result = executor.submit(() -> score(service, "a", "u", 1));
            try {
                assertTrue(entered.await(2, TimeUnit.SECONDS));
                var found = service.querySubmission(query(service, "a", 1, "u", 1));
                assertEquals(RankingSubmissionStatus.State.COMMITTED, found.state());
                assertEquals(1, found.entry().score());
            } finally {
                release.countDown();
            }
            assertThrows(java.util.concurrent.ExecutionException.class, () -> result.get(2, TimeUnit.SECONDS));
        }
        assertEquals(1, service.querySubmission(query(service, "a", 1, "u", 1)).entry().score());
    }

    /** 旧owner绝不被当前空内存解释成未执行，退休和序号冲突分别表达。 */
    @Test void epochRetirementAndConflictingReferencesStayDistinct() {
        var service = new LocalRankingService();
        open(service, "a", 1);
        score(service, "a", "u", 1);
        var original = query(service, "a", 1, "u", 1);
        var restarted = new LocalRankingService();
        assertNotEquals(service.epoch(), restarted.epoch());
        var unknown = restarted.querySubmission(original);
        assertEquals(RankingSubmissionStatus.State.UNKNOWN_EPOCH, unknown.state());
        assertNull(unknown.entry());
        assertThrows(ZeroException.class, () -> service.querySubmission(query(service, "a", 2, "u", 1)));
        assertThrows(ZeroException.class, () -> service.querySubmission(new RankingSubmissionQuery(
                service.epoch(), "rank", "a", 1, "u", 2, "op1")));
        service.transitionSeason("rank", "a", SeasonState.CANCELLED, 1, "cancel");
        service.retireSeasonsThrough(1);
        assertEquals(RankingSubmissionStatus.State.RETIRED, service.querySubmission(original).state());
        assertEquals(RankingSubmissionStatus.State.NOT_RECORDED,
                service.querySubmission(query(service, "new", 2, "u", 1)).state());
    }

    /** 非法配置/键拒绝且不保留目录；Top预算变化实际生效。 */
    @Test void configurationAndIdentifierBoundsAreCheckedBeforeMutation() {
        assertThrows(IllegalArgumentException.class, () -> limits(0, 1, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> limits(1, 2, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> limits(1, 1, 1, 2, 1));
        assertThrows(IllegalArgumentException.class, () -> new RankingLimits(1, 1, 1, 1, 1, 2, 128));
        var service = new LocalRankingService(limits(1, 1, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> open(service, "s".repeat(129), 1));
        assertThrows(IllegalArgumentException.class, () -> open(service, " ", 1));
        open(service, "a", 1);
        assertThrows(IllegalArgumentException.class, () -> score(service, "a", "u".repeat(129), 1));
        score(service, "a", "u", 1);
        assertThrows(ZeroException.class, () -> service.queryTop("rank", "a", 2));
        assertEquals(1, service.queryTop("rank", "a", 1).size());
    }
}
