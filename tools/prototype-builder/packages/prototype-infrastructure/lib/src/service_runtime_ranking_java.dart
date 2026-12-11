/// 排行协议只贡献已授权读取；评分、赛季转换和归档由可信业务入口承担。
const serviceRankingOperationsJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonArray;
import com.google.gson.JsonNull;
import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ranking.PlayerRank;
import group.zn.zero.ranking.RankingEntry;
import group.zn.zero.ranking.RankingErrorCode;
import group.zn.zero.ranking.RankingService;
import group.zn.zero.ranking.RankingSubmissionQuery;
import java.util.Objects;
import java.util.Set;

/**
 * 普通玩家的只读排行协议；可信主体由已认证入口提供，JSON不能提供评分或代替其他玩家查询收据。
 * 本对象不可变、线程安全，借用线程安全的RankingService和授权端口，不转移关闭责任，不创建线程。
 * @author zn
 */
public final class RankingOperations {
    private final RankingService ranking;
    private final int maxQueryEntries;
    private final RankingReadAccess access;

    /**
     * 每次查询前的读取授权；实现须线程安全，回调在任何排行服务调用之前、没有适配器锁时执行。
     * false明确拒绝；运行时异常返回AUTHORIZATION_FAILED，不回显身份、异常消息或业务载荷。
     */
    @FunctionalInterface
    public interface RankingReadAccess {
        /** @return 主体能否读取指定榜单赛季，包括自己的排名与原次评分收据。 */
        boolean allowed(String trustedSubject, String rankingId, String seasonId);
    }

    /**
     * 借用组件；maxQueryEntries应来自同一RankingLimits有效配置，协议硬上限为1000。
     * 组件更低的实际预算仍由组件拒绝，不回退、不提升预算、不隐式重试。
     */
    public RankingOperations(final RankingService ranking, final int maxQueryEntries, final RankingReadAccess access) {
        if (maxQueryEntries < 1 || maxQueryEntries > 1000) throw new IllegalArgumentException("INVALID_RANKING_LIMIT");
        this.ranking = Objects.requireNonNull(ranking, "ranking");
        this.maxQueryEntries = maxQueryEntries;
        this.access = Objects.requireNonNull(access, "access");
    }

    /** 严格字段和无符号十进制字符串输入；所有long结果用字符串，包含负分数与超出JS精确整数范围的值。 */
    public JsonObject execute(final String trustedSubject, final JsonObject request) {
        try {
            if (trustedSubject == null || trustedSubject.isBlank()) return ServiceJson.error("INVALID_REQUEST");
            return switch (ServiceJson.string(request, "operation")) {
                case "rankingTop" -> top(trustedSubject, request);
                case "rankingSelf" -> self(trustedSubject, request);
                case "rankingReceipt" -> receipt(trustedSubject, request);
                default -> ServiceJson.error("OPERATION_NOT_SELECTED");
            };
        } catch (ZeroException failure) {
            return ServiceJson.error(failure.errorCode() instanceof RankingErrorCode ? failure.code() : "RANKING_OPERATION_FAILED");
        } catch (IllegalArgumentException | NullPointerException failure) {
            return ServiceJson.error("INVALID_REQUEST");
        } catch (RuntimeException failure) {
            return ServiceJson.error("RANKING_OPERATION_FAILED");
        }
    }

    private JsonObject top(final String subject, final JsonObject request) {
        ServiceJson.keys(request, Set.of("operation", "rankingId", "seasonId", "limit"));
        String rankingId = ServiceJson.string(request, "rankingId");
        String seasonId = ServiceJson.string(request, "seasonId");
        int limit = (int) ServiceJson.longValue(request, "limit", 1, maxQueryEntries);
        JsonObject denied = authorize(subject, rankingId, seasonId);
        if (denied != null) return denied;
        var entries = new JsonArray();
        var result = current(rankingId, seasonId); result.add("entries", entries);
        int bytes = ServiceJson.encodedBytes(ServiceJson.success(result));
        for (var value : ranking.queryTop(rankingId, seasonId, limit)) {
            var item = entry(value);
            int additional = ServiceJson.encodedBytes(item) + (entries.isEmpty() ? 0 : 1);
            if (additional > ServiceJson.TEXT_BYTES - bytes) {
                if (entries.isEmpty()) return ServiceJson.error("READ_RESPONSE_ENTRY_TOO_LARGE");
                var error = ServiceJson.error("READ_RESPONSE_TOO_LARGE_REDUCE_LIMIT");
                error.addProperty("maximumFittingLimit", Integer.toString(entries.size())); return error;
            }
            bytes += additional; entries.add(item);
        }
        return ServiceJson.success(result);
    }

    private JsonObject self(final String subject, final JsonObject request) {
        ServiceJson.keys(request, Set.of("operation", "rankingId", "seasonId"));
        String rankingId = ServiceJson.string(request, "rankingId");
        String seasonId = ServiceJson.string(request, "seasonId");
        JsonObject denied = authorize(subject, rankingId, seasonId);
        if (denied != null) return denied;
        var found = ranking.queryPlayerRank(rankingId, seasonId, subject);
        var result = current(rankingId, seasonId);
        result.add("self", found.isPresent() ? player(found.orElseThrow()) : JsonNull.INSTANCE);
        return ServiceJson.success(result);
    }

    private JsonObject receipt(final String subject, final JsonObject request) {
        ServiceJson.keys(request, Set.of("operation", "epoch", "rankingId", "seasonId", "seasonSequence", "sequence", "operationId"));
        var query = new RankingSubmissionQuery(ServiceJson.string(request, "epoch"),
                ServiceJson.string(request, "rankingId"), ServiceJson.string(request, "seasonId"),
                ServiceJson.longValue(request, "seasonSequence", 1, Long.MAX_VALUE), subject,
                ServiceJson.longValue(request, "sequence", 1, Long.MAX_VALUE), ServiceJson.string(request, "operationId"));
        JsonObject denied = authorize(subject, query.rankingId(), query.seasonId());
        if (denied != null) return denied;
        var status = ranking.querySubmission(query);
        var result = new JsonObject(); result.addProperty("epoch", query.epoch());
        result.addProperty("currentEpoch", ranking.epoch());
        result.addProperty("rankingId", query.rankingId()); result.addProperty("seasonId", query.seasonId());
        result.addProperty("seasonSequence", Long.toString(query.seasonSequence()));
        result.addProperty("sequence", Long.toString(query.sequence()));
        result.addProperty("operationId", query.idempotencyKey()); result.addProperty("status", status.state().name());
        result.add("entry", status.entry() == null ? JsonNull.INSTANCE : entry(status.entry()));
        return ServiceJson.success(result);
    }

    private JsonObject authorize(final String subject, final String rankingId, final String seasonId) {
        try { return access.allowed(subject, rankingId, seasonId) ? null : ServiceJson.error("FORBIDDEN"); }
        catch (RuntimeException failure) { return ServiceJson.error("AUTHORIZATION_FAILED"); }
    }

    private JsonObject current(final String rankingId, final String seasonId) {
        var result = new JsonObject(); result.addProperty("epoch", ranking.epoch());
        result.addProperty("rankingId", rankingId); result.addProperty("seasonId", seasonId); return result;
    }

    private static JsonObject entry(final RankingEntry value) {
        var result = new JsonObject(); result.addProperty("uid", value.uid());
        result.addProperty("score", Long.toString(value.score())); result.addProperty("tieBreakValue", Long.toString(value.tieBreakValue()));
        result.addProperty("updatedAt", Long.toString(value.updatedAt())); result.addProperty("version", Long.toString(value.version())); return result;
    }

    private static JsonObject player(final PlayerRank value) {
        var result = new JsonObject(); result.addProperty("uid", value.uid()); result.addProperty("rank", Long.toString(value.rank()));
        result.addProperty("score", Long.toString(value.score())); result.addProperty("tieBreakValue", Long.toString(value.tieBreakValue())); return result;
    }
}
''';
