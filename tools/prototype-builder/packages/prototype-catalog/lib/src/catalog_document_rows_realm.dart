import 'catalog_document_row.dart';

const documentedCatalogRowsRealm = <String, CatalogDocRow>{
  "REALM.MODEL": CatalogDocRow(
      relation: "`R(S)/RL`",
      candidates: "单逻辑世界、大区+独立逻辑服、大区大服+频道、区域接入+全球账号、按局分配、副本、混合常驻+副本、租户/社区独立世界",
      scenarios: "所有；`mmo/slg` 常驻，`realtime/room` 按局，`global` 区域接入",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.REGION": CatalogDocRow(
      relation: "`R(S)/RL`",
      candidates: "单区域、主写+只读区域、按地理区域",
      scenarios:
          "`global/mobile/console`；每个区服选一种区域拓扑，延迟、合规和租户隔离要求在“区域隔离要求”中多选。复制延迟和主写归属必须显式",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.REGION.ISOLATION": CatalogDocRow(
      relation: "`R(M)/RL`",
      candidates: "按延迟、合规隔离、租户隔离",
      scenarios: "这些是区域选择约束，可以和区域拓扑同时存在；合规隔离需要明确数据驻留和跨境限制",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.CHANNEL": CatalogDocRow(
      relation: "`R(S)/RL`",
      candidates: "无频道、固定频道、动态频道",
      scenarios:
          "`mmo/realtime/slg`；每个区服选一种分线模式，地图/场景分片和实例池在“分片方式”中多选。分线不等于逻辑服",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.CHANNEL.PARTITION": CatalogDocRow(
      relation: "`R(M)/RL`",
      candidates: "地图分片、场景分片、兴趣区域、实例池",
      scenarios: "分片方式可以组合；需要定义边界、跨分片可见性和迁移时的状态交接",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.MATCH": CatalogDocRow(
      relation: "`R(S)/RO`",
      candidates: "无匹配、队列匹配、房间匹配",
      scenarios: "`room/realtime/frame`；每个区服选一种匹配模式，专用实例、临时副本和赛事实例在“对局实例分配”中多选",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.MATCH.INSTANCE": CatalogDocRow(
      relation: "`R(M)/RO`",
      candidates: "专用对局实例、临时副本、赛事实例",
      scenarios: "实例类型可以组合；需要定义容量上限、回收、观战和结果保存边界",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.CATALOG": CatalogDocRow(
      relation: "`R(S)/RO`",
      candidates: "本地清单、数据库、注册中心、编排服务、配置中心、边缘缓存",
      scenarios: "目录可见性与实例健康分离",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.STATE": CatalogDocRow(
      relation: "`S/DA`",
      candidates: "字段租户、schema、独立库、分库分表",
      scenarios:
          "`recovery/global/slg`；每个数据域选一种隔离边界，世界分片、复制和快照在“区服数据复制”中多选。合服不能只改路由",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.STATE.REPLICATION": CatalogDocRow(
      relation: "`R(M)/DA`",
      candidates: "世界分片、复制、快照",
      scenarios: "复制和快照可以组合；需要定义主写区域、复制延迟、快照版本和恢复顺序",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.ROUTE": CatalogDocRow(
      relation: "`G/LK`",
      candidates: "静态、目录查询、按区域、最低延迟、队伍亲和、owner、容量、哈希、活动规则",
      scenarios: "选服、组队和重连可用不同规则",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.LIFECYCLE": CatalogDocRow(
      relation: "`G/RL`",
      candidates: "准备、开放、满载排队、维护、排空、关闭、迁移中、只读",
      scenarios: "所有；状态转移需审计和通知",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.MERGE": CatalogDocRow(
      relation: "`M/RL`",
      candidates: "不合服、映射合服、数据合并、角色迁移",
      scenarios: "`mmo/slg/social`；合服和角色迁移需要 ID/排行/社交/交易冲突计划。跨服活动在“跨服活动”中单独选择",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
  "REALM.CROSS": CatalogDocRow(
      relation: "`M/RL`",
      candidates: "跨服活动、临时跨服",
      scenarios: "跨服活动需要定义目标区服、角色数据复制范围、结算归属和失败回滚；临时跨服不改变角色永久归属",
      configPaths: [
        "realms[].model",
        "realms[].regionRef",
        "realms[].logicalId",
        "realms[].catalogRef",
        "realms[].capacity",
        "realms[].selectionPolicyRef",
        "realms[].isolation",
        "realms[].calendarZone",
        "realms[].partition",
        "realms[].mergePlanRef"
      ],
      policyIds: const []),
};
