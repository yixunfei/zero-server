import 'catalog_document_row.dart';

const documentedCatalogRowsObs = <String, CatalogDocRow>{
  "OBS.METRIC": CatalogDocRow(
      relation: "`R(M)/DU`",
      candidates: "Prometheus/Micrometer、OTel metrics、JMX",
      scenarios: "每个部署单元选一种主要指标实现；运行时、业务和队列覆盖在“指标覆盖”中多选",
      configPaths: [
        "observability.metrics",
        "observability.labels",
        "observability.traces",
        "health.checks[]",
        "health.dependencyPolicy",
        "alerts.rules[]",
        "diagnostics.permissions",
        "serviceObjectives[]"
      ],
      policyIds: const []),
  "OBS.METRIC.SCOPE": CatalogDocRow(
      relation: "`R(M)/DU`",
      candidates: "运行时/JVM、业务/玩法、队列/池/数据",
      scenarios: "覆盖范围可以组合；标签必须保持低基数，玩家 ID 不作为常规指标标签",
      configPaths: [
        "observability.metrics",
        "observability.labels",
        "observability.traces",
        "health.checks[]",
        "health.dependencyPolicy",
        "alerts.rules[]",
        "diagnostics.permissions",
        "serviceObjectives[]"
      ],
      policyIds: const []),
  "OBS.TRACE": CatalogDocRow(
      relation: "`R(M)/DU`",
      candidates: "手动 span、库集成、agent",
      scenarios: "每个部署单元选一种主要埋点方式；导出、采样和跨组件关联在“追踪导出与采样”中多选",
      configPaths: [
        "observability.metrics",
        "observability.labels",
        "observability.traces",
        "health.checks[]",
        "health.dependencyPolicy",
        "alerts.rules[]",
        "diagnostics.permissions",
        "serviceObjectives[]"
      ],
      policyIds: const []),
  "OBS.TRACE.EXPORT": CatalogDocRow(
      relation: "`R(M)/DU`",
      candidates: "OTLP、头部采样、尾采样、跨 RPC/DB/MQ 关联",
      scenarios: "导出和采样可以组合；采样预算和跨组件关联需要和日志、指标使用同一 trace ID",
      configPaths: [
        "observability.metrics",
        "observability.labels",
        "observability.traces",
        "health.checks[]",
        "health.dependencyPolicy",
        "alerts.rules[]",
        "diagnostics.permissions",
        "serviceObjectives[]"
      ],
      policyIds: const []),
  "OBS.HEALTH": CatalogDocRow(
      relation: "`M/DU`",
      candidates: "liveness、readiness、startup",
      scenarios: "每个部署单元选择需要暴露的健康探针；依赖、排空、维护和容量检查在“运行状态检查”中多选",
      configPaths: [
        "observability.metrics",
        "observability.labels",
        "observability.traces",
        "health.checks[]",
        "health.dependencyPolicy",
        "alerts.rules[]",
        "diagnostics.permissions",
        "serviceObjectives[]"
      ],
      policyIds: const []),
  "OBS.HEALTH.OPERATIONAL": CatalogDocRow(
      relation: "`M/DU`",
      candidates: "依赖健康、排空、维护、容量、配置版本",
      scenarios: "这些检查可以组合；可恢复依赖失败不应自动反复杀进程",
      configPaths: [
        "observability.metrics",
        "observability.labels",
        "observability.traces",
        "health.checks[]",
        "health.dependencyPolicy",
        "alerts.rules[]",
        "diagnostics.permissions",
        "serviceObjectives[]"
      ],
      policyIds: const []),
  "OBS.ALERT": CatalogDocRow(
      relation: "`R(M)/ENV`",
      candidates: "阈值、错误率、延迟、积压、资源、业务异常",
      scenarios: "这些是告警信号；恢复通知、抑制和合并策略在“告警行为”中多选",
      configPaths: [
        "observability.metrics",
        "observability.labels",
        "observability.traces",
        "health.checks[]",
        "health.dependencyPolicy",
        "alerts.rules[]",
        "diagnostics.permissions",
        "serviceObjectives[]"
      ],
      policyIds: const []),
  "OBS.ALERT.BEHAVIOR": CatalogDocRow(
      relation: "`R(M)/ENV`",
      candidates: "恢复通知、抑制、合并",
      scenarios: "告警行为可以组合；恢复通知和抑制规则需要定义作用窗口和升级路径",
      configPaths: [
        "observability.metrics",
        "observability.labels",
        "observability.traces",
        "health.checks[]",
        "health.dependencyPolicy",
        "alerts.rules[]",
        "diagnostics.permissions",
        "serviceObjectives[]"
      ],
      policyIds: const []),
  "OBS.INCIDENT": CatalogDocRow(
      relation: "`M/P`",
      candidates: "值班轮换、状态页、事故时间线、升级策略、复盘行动项",
      scenarios: "告警之后的事故响应；需要定义值班、沟通、升级和复盘证据",
      configPaths: [
        "operations.incident.onCall",
        "operations.incident.escalation",
        "operations.incident.statusPage",
        "operations.incident.timeline",
        "operations.incident.postmortem"
      ],
      policyIds: const []),
  "OBS.DIAG": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "JFR、线程 dump、堆 dump、慢任务、火焰图、请求采样、运行画像",
      scenarios: "",
      configPaths: [
        "observability.metrics",
        "observability.labels",
        "observability.traces",
        "health.checks[]",
        "health.dependencyPolicy",
        "alerts.rules[]",
        "diagnostics.permissions",
        "serviceObjectives[]"
      ],
      policyIds: const []),
  "OBS.SLO": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "延迟、成功率、在线人数、结算时限、数据保存目标",
      scenarios: "可同时定义多个服务目标；仅在有负载证据后确认具体阈值",
      configPaths: [
        "observability.metrics",
        "observability.labels",
        "observability.traces",
        "health.checks[]",
        "health.dependencyPolicy",
        "alerts.rules[]",
        "diagnostics.permissions",
        "serviceObjectives[]"
      ],
      policyIds: const []),
};
