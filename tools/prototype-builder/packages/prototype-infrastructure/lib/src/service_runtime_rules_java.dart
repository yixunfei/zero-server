import 'package:prototype_domain/prototype_domain.dart';

/// 只生成真实选中能力的规则入口；规则是借用纯配置/授权，不是第二个资源工厂。
String serviceRulesJava(Set<OnlineCapability> features) {
  final chat = features.contains(OnlineCapability.chat);
  final friends = features.contains(OnlineCapability.friends);
  final ranking = features.contains(OnlineCapability.ranking);
  final boss = features.contains(OnlineCapability.worldBoss);
  return '''package group.zn.zero.prototype;

${chat ? 'import group.zn.zero.social.chat.ChatAccess;\nimport java.util.Set;' : ''}
${friends ? 'import group.zn.zero.social.friends.FriendshipAccess;' : ''}
${boss ? '''import group.zn.zero.boss.BossAccessPolicy;
import group.zn.zero.boss.BossDefinition;
import group.zn.zero.boss.BossGrant;
import group.zn.zero.boss.BossResultValidator;
import group.zn.zero.boss.QuotaActionValidator;
import java.time.Clock;
import java.util.List;''' : ''}

/**
 * 业务规则扩展；所选getter只在prepare捕获一次，未选getter不调用。
 * 返回线程安全、有限、非阻塞配置/授权/规则，不在getter取得连接、线程或外部资源。
 * 所有返回对象均借用，由调用方在业务/网络排空及真实资源drained后自行释放。
 * 默认允许策略仍受Resources的已知身份集合保护；不是完整账号/社交/反作弊产品。
 * @author zn
 */
public interface ServiceRules {
    ${chat ? '''/** 预声明频道，不是房间；集合在prepare期间不得并发修改。 */
    default Set<String> chatChannels() { return Set.of("global"); }
    /** 已知主体的频道操作权限；Resources始终先检查身份存在性。 */
    default ChatAccess chatAccess() { return (subject, channel, action) -> true; }''' : ''}
    ${friends ? '''/** 双方身份存在性由Resources强制；READ/RECEIPT时target等于subject合法。 */
    default FriendshipAccess friendshipAccess() { return (subject, target, action) -> true; }''' : ''}
    ${ranking ? '''/** 仅开放已认证已知主体的读取；评分和换季由可信业务调用ranking()。 */
    default RankingOperations.RankingReadAccess rankingReadAccess() { return (subject, rankingId, seasonId) -> true; }''' : ''}
    ${boss ? '''/** 有限权威Boss定义；prepare复制并固定，不能把客户端HP/规则作为来源。 */
    default List<BossDefinition> bossDefinitions() { return List.of(new BossDefinition("world", QuotaActionValidator.RULE_VERSION, 100000)); }
    /** 服务端属性/权限参考快照，不得被请求覆盖；未知主体在外包策略中拒绝。 */
    default BossAccessPolicy bossAccess() { return (subject, bossId) -> new BossGrant("reference-v1", 1, 10, 100); }
    /** 最小有限动作参考，不证明客户端真实游玩，不是完整反作弊。 */
    default BossResultValidator bossValidator() { return QuotaActionValidator.defaults(); }
    /** 借用快速非阻塞服务器时钟；逆退/溢出由Boss契约保守拒绝。 */
    default Clock bossClock() { return Clock.systemUTC(); }''' : ''}
}
''';
}
