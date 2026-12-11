import 'catalog_document_row.dart';

const documentedCatalogRowsSched = <String, CatalogDocRow>{
  "SCHED.CLOCK": CatalogDocRow(
      relation: "`R(S)/ENV`",
      candidates: "wall clock、monotonic、业务日历、UTC、区域时区、可控假时钟",
      scenarios: "",
      configPaths: [
        "tasks[].trigger",
        "tasks[].clockRef",
        "tasks[].calendar",
        "tasks[].targetRef",
        "tasks[].overlapPolicyRef",
        "tasks[].misfirePolicyRef",
        "tasks[].lease",
        "tasks[].executionBudget",
        "tasks[].deduplication",
        "tasks[].persistenceRef"
      ],
      policyIds: const []),
  "SCHED.LOCAL": CatalogDocRow(
      relation: "`R(S)/TK`",
      candidates: "fixed-rate、fixed-delay、一次性、延迟队列、时间轮、cron、业务 Tick",
      scenarios: "",
      configPaths: [
        "tasks[].trigger",
        "tasks[].clockRef",
        "tasks[].calendar",
        "tasks[].targetRef",
        "tasks[].overlapPolicyRef",
        "tasks[].misfirePolicyRef",
        "tasks[].lease",
        "tasks[].executionBudget",
        "tasks[].deduplication",
        "tasks[].persistenceRef"
      ],
      policyIds: const []),
  "SCHED.PERSIST": CatalogDocRow(
      relation: "`S/TK`",
      candidates: "内存、数据库、事件日志",
      scenarios: "这些是任务状态存储；Quartz、XXL-JOB 等调度器实现在“调度器实现”中选择",
      configPaths: [
        "tasks[].trigger",
        "tasks[].clockRef",
        "tasks[].calendar",
        "tasks[].targetRef",
        "tasks[].overlapPolicyRef",
        "tasks[].misfirePolicyRef",
        "tasks[].lease",
        "tasks[].executionBudget",
        "tasks[].deduplication",
        "tasks[].persistenceRef"
      ],
      policyIds: const []),
  "SCHED.DISTRIBUTED": CatalogDocRow(
      relation: "`S/TK`",
      candidates: "leader、租约抢占、分片、队列 worker",
      scenarios: "这些是分布式协调方式；具体调度器产品在“调度器实现”中选择",
      configPaths: [
        "tasks[].trigger",
        "tasks[].clockRef",
        "tasks[].calendar",
        "tasks[].targetRef",
        "tasks[].overlapPolicyRef",
        "tasks[].misfirePolicyRef",
        "tasks[].lease",
        "tasks[].executionBudget",
        "tasks[].deduplication",
        "tasks[].persistenceRef"
      ],
      policyIds: const []),
  "SCHED.PRODUCT": CatalogDocRow(
      relation: "`S/TK`",
      candidates: "Quartz、XXL-JOB、ElasticJob、Kubernetes CronJob、外部调度器",
      scenarios: "每个任务选一种调度器实现；协调方式、持久化和重试策略分别定义",
      configPaths: [
        "tasks[].trigger",
        "tasks[].clockRef",
        "tasks[].calendar",
        "tasks[].targetRef",
        "tasks[].overlapPolicyRef",
        "tasks[].misfirePolicyRef",
        "tasks[].lease",
        "tasks[].executionBudget",
        "tasks[].deduplication",
        "tasks[].persistenceRef"
      ],
      policyIds: const []),
  "SCHED.OVERLAP": CatalogDocRow(
      relation: "`S/TK`",
      candidates: "禁止重叠、合并、跳过、排队、并行、按 key 串行",
      scenarios: "",
      configPaths: [
        "tasks[].trigger",
        "tasks[].clockRef",
        "tasks[].calendar",
        "tasks[].targetRef",
        "tasks[].overlapPolicyRef",
        "tasks[].misfirePolicyRef",
        "tasks[].lease",
        "tasks[].executionBudget",
        "tasks[].deduplication",
        "tasks[].persistenceRef"
      ],
      policyIds: const []),
  "SCHED.RETRY": CatalogDocRow(
      relation: "`G/TK`",
      candidates: "不重试、有限退避、死信、人工重跑、补偿任务、结果对账",
      scenarios: "",
      configPaths: [
        "tasks[].trigger",
        "tasks[].clockRef",
        "tasks[].calendar",
        "tasks[].targetRef",
        "tasks[].overlapPolicyRef",
        "tasks[].misfirePolicyRef",
        "tasks[].lease",
        "tasks[].executionBudget",
        "tasks[].deduplication",
        "tasks[].persistenceRef"
      ],
      policyIds: const []),
};
