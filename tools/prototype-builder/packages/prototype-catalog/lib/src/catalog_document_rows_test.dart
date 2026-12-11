import 'catalog_document_row.dart';

const documentedCatalogRowsTest = <String, CatalogDocRow>{
  "TEST.LEVEL": CatalogDocRow(
      relation: "`M/P`",
      candidates: "单元、组件、协议契约、集成、端到端、场景、回归、性能、长稳、恢复",
      scenarios: "",
      configPaths: [
        "verification.scenarios[]",
        "verification.environmentRef",
        "verification.clockAndSeed",
        "verification.clients[]",
        "verification.faults[]",
        "verification.load",
        "verification.oracles[]",
        "verification.artifacts",
        "debugConsole",
        "verification.cleanup"
      ],
      policyIds: const []),
  "TEST.CONTRACT": CatalogDocRow(
      relation: "`M/P`",
      candidates: "无契约测试、消费者驱动、提供方验证、schema 兼容、消息回放",
      scenarios: "跨服务/消息契约的测试策略；需要定义版本、样本、兼容窗口和失败门禁",
      configPaths: [
        "tests.contract.strategy",
        "tests.contract.providers[]",
        "tests.contract.consumers[]",
        "tests.contract.samples",
        "tests.contract.compatibilityWindow"
      ],
      policyIds: const []),
  "TEST.CLIENT": CatalogDocRow(
      relation: "`M/P`",
      candidates: "CLI、脚本、机器人、浏览器、移动/主机替身、协议回放",
      scenarios: "",
      configPaths: [
        "verification.scenarios[]",
        "verification.environmentRef",
        "verification.clockAndSeed",
        "verification.clients[]",
        "verification.faults[]",
        "verification.load",
        "verification.oracles[]",
        "verification.artifacts",
        "debugConsole",
        "verification.cleanup"
      ],
      policyIds: const []),
  "TEST.DETERMINISM": CatalogDocRow(
      relation: "`M/P`",
      candidates: "假时钟、固定随机、单步 Tick、事件记录/回放、快照比较",
      scenarios: "",
      configPaths: [
        "verification.scenarios[]",
        "verification.environmentRef",
        "verification.clockAndSeed",
        "verification.clients[]",
        "verification.faults[]",
        "verification.load",
        "verification.oracles[]",
        "verification.artifacts",
        "debugConsole",
        "verification.cleanup"
      ],
      policyIds: const []),
  "TEST.DEPENDENCY": CatalogDocRow(
      relation: "`M/P`",
      candidates: "fake、mock、stub、Testcontainers、Docker、本地受控服务、共享测试环境",
      scenarios: "",
      configPaths: [
        "verification.scenarios[]",
        "verification.environmentRef",
        "verification.clockAndSeed",
        "verification.clients[]",
        "verification.faults[]",
        "verification.load",
        "verification.oracles[]",
        "verification.artifacts",
        "debugConsole",
        "verification.cleanup"
      ],
      policyIds: const []),
  "TEST.FAULT": CatalogDocRow(
      relation: "`M/P`",
      candidates: "延迟、断连、超时、重复、乱序、丢包、数据库故障、进程退出、磁盘满",
      scenarios: "",
      configPaths: [
        "verification.scenarios[]",
        "verification.environmentRef",
        "verification.clockAndSeed",
        "verification.clients[]",
        "verification.faults[]",
        "verification.load",
        "verification.oracles[]",
        "verification.artifacts",
        "debugConsole",
        "verification.cleanup"
      ],
      policyIds: const []),
  "TEST.PERF": CatalogDocRow(
      relation: "`M/P`",
      candidates: "微基准、协议吞吐、并发机器人、长稳",
      scenarios: "这些是性能测试类型；p95/p99、内存、队列和 GC 等指标在“性能指标”中多选",
      configPaths: [
        "verification.scenarios[]",
        "verification.environmentRef",
        "verification.clockAndSeed",
        "verification.clients[]",
        "verification.faults[]",
        "verification.load",
        "verification.oracles[]",
        "verification.artifacts",
        "debugConsole",
        "verification.cleanup"
      ],
      policyIds: const []),
  "TEST.PERF.METRIC": CatalogDocRow(
      relation: "`M/P`",
      candidates: "p95/p99、内存、队列、GC",
      scenarios: "性能指标可以组合；结果必须记录环境、预热、负载和错误率",
      configPaths: [
        "verification.scenarios[]",
        "verification.environmentRef",
        "verification.clockAndSeed",
        "verification.clients[]",
        "verification.faults[]",
        "verification.load",
        "verification.oracles[]",
        "verification.artifacts",
        "debugConsole",
        "verification.cleanup"
      ],
      policyIds: const []),
  "TEST.CONSOLE": CatalogDocRow(
      relation: "`R(S)/EP`",
      candidates: "stdin、CLI、独立调试服务、管理端点、受控命令 DSL",
      scenarios: "每个调试入口选一种主要通道；补全、权限和审计在入口配置中定义",
      configPaths: [
        "verification.scenarios[]",
        "verification.environmentRef",
        "verification.clockAndSeed",
        "verification.clients[]",
        "verification.faults[]",
        "verification.load",
        "verification.oracles[]",
        "verification.artifacts",
        "debugConsole",
        "verification.cleanup"
      ],
      policyIds: const []),
  "TEST.DELIVERY": CatalogDocRow(
      relation: "`M/P`",
      candidates: "smoke、自检、失败复现包、启动指南、命令退出码、未执行清单",
      scenarios: "",
      configPaths: [
        "verification.scenarios[]",
        "verification.environmentRef",
        "verification.clockAndSeed",
        "verification.clients[]",
        "verification.faults[]",
        "verification.load",
        "verification.oracles[]",
        "verification.artifacts",
        "debugConsole",
        "verification.cleanup"
      ],
      policyIds: const []),
};
