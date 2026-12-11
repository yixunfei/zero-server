package group.zn.zero.ranking;

/**
 * 精确评分查询；调用方保存原提交上下文，不能以当前分数推断某次ADD是否执行。
 * 标识由服务按配置限长验证。请求/赛季序号分别用于其各自退役水位。
 * @param epoch 提交时的服务实例epoch；重启后旧epoch只能返回未知。
 * @param rankingId 榜单标识。
 * @param seasonId 赛季标识。
 * @param seasonSequence 原赛季序号。
 * @param uid 原评分玩家。
 * @param sequence 原评分序号。
 * @param idempotencyKey 原评分幂等键。
 * @author zn
 */
public record RankingSubmissionQuery(String epoch, String rankingId, String seasonId,
        long seasonSequence, String uid, long sequence, String idempotencyKey) { }
