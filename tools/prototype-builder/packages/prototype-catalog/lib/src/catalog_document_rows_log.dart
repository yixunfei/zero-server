import 'catalog_document_row.dart';

const documentedCatalogRowsLog = <String, CatalogDocRow>{
  "LOG.FACADE": CatalogDocRow(
      relation: "`M/P`",
      candidates: "SLF4J、领域日志门面、结构化事件 API",
      scenarios: "项目选一种主要日志门面；系统日志与业务事件是否双入口由日志事件和出口配置决定",
      configPaths: [
        "logging.systemBackend",
        "logging.levels",
        "events.schemas[]",
        "logging.contextFields[]",
        "logging.sinks[]",
        "logging.queueBudget",
        "logging.rotation",
        "logging.redaction",
        "audit.commitPolicyRef"
      ],
      policyIds: const []),
  "LOG.BACKEND": CatalogDocRow(
      relation: "`S/DU`",
      candidates: "Logback、Log4j2、JUL",
      scenarios: "每个部署单元选一种日志后端；stdout、文件和异步队列属于后端配置与日志出口，不在后端选择里重复",
      configPaths: [
        "logging.systemBackend",
        "logging.levels",
        "events.schemas[]",
        "logging.contextFields[]",
        "logging.sinks[]",
        "logging.queueBudget",
        "logging.rotation",
        "logging.redaction",
        "audit.commitPolicyRef"
      ],
      policyIds: const []),
  "LOG.EVENT": CatalogDocRow(
      relation: "`M/P`",
      candidates: "业务事件、玩家行为、经济、战斗、性能、错误、安全、审计、变更",
      scenarios: "事件类别可以同时启用；每类需要定义 schema、保留和出口",
      configPaths: [
        "logging.systemBackend",
        "logging.levels",
        "events.schemas[]",
        "logging.contextFields[]",
        "logging.sinks[]",
        "logging.queueBudget",
        "logging.rotation",
        "logging.redaction",
        "audit.commitPolicyRef"
      ],
      policyIds: const []),
  "LOG.SINK": CatalogDocRow(
      relation: "`M/ENV`",
      candidates:
          "本地文件、stdout collector、OTel、Fluent Bit/Vector、Kafka、对象存储、分析仓库",
      scenarios: "可以同时配置多个日志出口；每个出口定义自己的可靠性、保留和脱敏策略",
      configPaths: [
        "logging.systemBackend",
        "logging.levels",
        "events.schemas[]",
        "logging.contextFields[]",
        "logging.sinks[]",
        "logging.queueBudget",
        "logging.rotation",
        "logging.redaction",
        "audit.commitPolicyRef"
      ],
      policyIds: const []),
  "LOG.DURABILITY": CatalogDocRow(
      relation: "`G/DA`",
      candidates: "可丢调试、有限采样、可靠队列、耐久审计后执行、磁盘缓冲、阻塞拒绝",
      scenarios: "",
      configPaths: [
        "logging.systemBackend",
        "logging.levels",
        "events.schemas[]",
        "logging.contextFields[]",
        "logging.sinks[]",
        "logging.queueBudget",
        "logging.rotation",
        "logging.redaction",
        "audit.commitPolicyRef"
      ],
      policyIds: const []),
  "LOG.CONTEXT": CatalogDocRow(
      relation: "`M/P`",
      candidates:
          "service/instance/region/realm、trace、request、player/account（脱敏）、任务/协议",
      scenarios: "",
      configPaths: [
        "logging.systemBackend",
        "logging.levels",
        "events.schemas[]",
        "logging.contextFields[]",
        "logging.sinks[]",
        "logging.queueBudget",
        "logging.rotation",
        "logging.redaction",
        "audit.commitPolicyRef"
      ],
      policyIds: const []),
  "LOG.RETENTION": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "按时间、按大小、按事件",
      scenarios: "这些是保留触发条件；冷热分层、删除、合规保留和访问审计在“日志到期处理”中多选。删除和合规保留冲突时需要明确优先级",
      configPaths: [
        "logging.systemBackend",
        "logging.levels",
        "events.schemas[]",
        "logging.contextFields[]",
        "logging.sinks[]",
        "logging.queueBudget",
        "logging.rotation",
        "logging.redaction",
        "audit.commitPolicyRef"
      ],
      policyIds: const []),
  "LOG.RETENTION.ACTION": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "冷热分层、删除、合规保留、访问审计",
      scenarios: "到期动作可以组合；合规保留优先于普通删除，访问审计需要记录查询者和用途",
      configPaths: [
        "logging.systemBackend",
        "logging.levels",
        "events.schemas[]",
        "logging.contextFields[]",
        "logging.sinks[]",
        "logging.queueBudget",
        "logging.rotation",
        "logging.redaction",
        "audit.commitPolicyRef"
      ],
      policyIds: const []),
};
