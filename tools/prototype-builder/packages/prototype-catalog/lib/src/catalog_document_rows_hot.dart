import 'catalog_document_row.dart';

const documentedCatalogRowsHot = <String, CatalogDocRow>{
  "HOT.SCOPE": CatalogDocRow(
      relation: "`R(M)/ENV`",
      candidates: "数值配置、运行参数、活动、脚本、插件、服务 handler、代理方法、协议、数据 schema、资源",
      scenarios: "协议/字段结构通常需要重启或迁移；可同时选择多个热更范围，但每个范围需要独立生效与回滚策略",
      configPaths: [
        "updates[].targetRefs[]",
        "updates[].mechanism",
        "updates[].artifact",
        "updates[].activation",
        "updates[].rollout",
        "updates[].timeout",
        "updates[].rollback",
        "updates[].sandbox",
        "updates[].auditPolicyRef"
      ],
      policyIds: const []),
  "HOT.METHOD": CatalogDocRow(
      relation: "`S/TK`",
      candidates: "快照切换、ClassLoader 插件、脚本引擎、Instrumentation/代理替换",
      scenarios:
          "每个变更对象只选一种热更机制；滚动/重启是热更失败或结构变更时的退路，不列在热更机制中。核心代码和状态结构需要限制；配置中心、管理 API 和制品仓库属于发布分发渠道",
      configPaths: [
        "updates[].targetRefs[]",
        "updates[].mechanism",
        "updates[].artifact",
        "updates[].activation",
        "updates[].rollout",
        "updates[].timeout",
        "updates[].rollback",
        "updates[].sandbox",
        "updates[].auditPolicyRef"
      ],
      policyIds: const []),
  "HOT.APPLY": CatalogDocRow(
      relation: "`G/TK`",
      candidates: "立即、Tick、安全点、下一局、逐服灰度、滚动、维护窗口、对局固定版本、对局动态版本",
      scenarios: "生效时机需要说明对在线对局的影响；固定版本与动态版本分别定义",
      configPaths: [
        "updates[].targetRefs[]",
        "updates[].mechanism",
        "updates[].artifact",
        "updates[].activation",
        "updates[].rollout",
        "updates[].timeout",
        "updates[].rollback",
        "updates[].sandbox",
        "updates[].auditPolicyRef"
      ],
      policyIds: const []),
  "HOT.DISTRIBUTE": CatalogDocRow(
      relation: "`G/TK`",
      candidates: "本地 watch、通知拉取、轮询、中心发布、节点确认、制品分发",
      scenarios: "通知可能丢失，需要补偿；节点确认和制品分发需要幂等",
      configPaths: [
        "updates[].targetRefs[]",
        "updates[].mechanism",
        "updates[].artifact",
        "updates[].activation",
        "updates[].rollout",
        "updates[].timeout",
        "updates[].rollback",
        "updates[].sandbox",
        "updates[].auditPolicyRef"
      ],
      policyIds: const []),
  "HOT.FAIL": CatalogDocRow(
      relation: "`G/TK`",
      candidates: "保旧、回滚、停止推进、隔离节点、暂停进入、人工修复、重启",
      scenarios: "不可逆数据变更不能假设自动回滚；失败动作需要与数据变更类型匹配",
      configPaths: [
        "updates[].targetRefs[]",
        "updates[].mechanism",
        "updates[].artifact",
        "updates[].activation",
        "updates[].rollout",
        "updates[].timeout",
        "updates[].rollback",
        "updates[].sandbox",
        "updates[].auditPolicyRef"
      ],
      policyIds: const []),
  "HOT.AUDIT": CatalogDocRow(
      relation: "`M/TK`",
      candidates: "权限、审批、dry-run、摘要、签名、操作者/IP、前后版本、影响范围",
      scenarios: "关键变更需要耐久审计；审计记录不可与发布制品分离",
      configPaths: [
        "updates[].targetRefs[]",
        "updates[].mechanism",
        "updates[].artifact",
        "updates[].activation",
        "updates[].rollout",
        "updates[].timeout",
        "updates[].rollback",
        "updates[].sandbox",
        "updates[].auditPolicyRef"
      ],
      policyIds: const []),
};
