import 'catalog_document_row.dart';

const documentedCatalogRowsExec = <String, CatalogDocRow>{
  "EXEC.MODEL": CatalogDocRow(
      relation: "`R(S)/RO`",
      candidates: "统一单线程、key/lane、Actor mailbox、共享并发、请求池、虚拟线程、事件循环、计算池、数据流",
      scenarios: "",
      configPaths: [
        "executionDomains[].model",
        "executionDomains[].bindingKey",
        "executionDomains[].poolRef",
        "pools[].kind",
        "pools[].workers",
        "pools[].queue",
        "pools[].concurrencyLimit",
        "executionDomains[].callbackTarget",
        "executionDomains[].taskBudget",
        "executionDomains[].contextPropagation"
      ],
      policyIds: const []),
  "EXEC.DOMAIN": CatalogDocRow(
      relation: "`R(S)/RO`",
      candidates: "Net IO、业务 owner、RPC 回调、阻塞 IO、数据库、计算、定时触发、日志/监控、管理",
      scenarios: "",
      configPaths: [
        "executionDomains[].model",
        "executionDomains[].bindingKey",
        "executionDomains[].poolRef",
        "pools[].kind",
        "pools[].workers",
        "pools[].queue",
        "pools[].concurrencyLimit",
        "executionDomains[].callbackTarget",
        "executionDomains[].taskBudget",
        "executionDomains[].contextPropagation"
      ],
      policyIds: const []),
  "EXEC.BOUND": CatalogDocRow(
      relation: "`S/RO`",
      candidates: "玩家、房间、场景、区服、服务、请求、分片、无状态",
      scenarios: "需要定义 key 到执行域的映射，以及迁移时的暂停、交接和失败回退",
      configPaths: [
        "executionDomains[].model",
        "executionDomains[].bindingKey",
        "executionDomains[].poolRef",
        "pools[].kind",
        "pools[].workers",
        "pools[].queue",
        "pools[].concurrencyLimit",
        "executionDomains[].callbackTarget",
        "executionDomains[].taskBudget",
        "executionDomains[].contextPropagation"
      ],
      policyIds: const []),
  "EXEC.POOL": CatalogDocRow(
      relation: "`R(S)/DU`",
      candidates: "固定大小池、弹性池、虚拟线程池",
      scenarios: "每个部署单元只选一种池机制；队列、优先级、拒绝、共享/隔离、命名、指标和关闭在配置页分别设置",
      configPaths: [
        "executionDomains[].model",
        "executionDomains[].bindingKey",
        "executionDomains[].poolRef",
        "pools[].kind",
        "pools[].workers",
        "pools[].queue",
        "pools[].concurrencyLimit",
        "executionDomains[].callbackTarget",
        "executionDomains[].taskBudget",
        "executionDomains[].contextPropagation"
      ],
      policyIds: const []),
  "EXEC.CALLBACK": CatalogDocRow(
      relation: "`S/LK`",
      candidates: "回原 owner、专用 callback、消息投递",
      scenarios: "每个执行域选一种回调目标；取消语义在“取消语义”中单独选择。Future 完成线程不能隐式修改状态",
      configPaths: [
        "executionDomains[].model",
        "executionDomains[].bindingKey",
        "executionDomains[].poolRef",
        "pools[].kind",
        "pools[].workers",
        "pools[].queue",
        "pools[].concurrencyLimit",
        "executionDomains[].callbackTarget",
        "executionDomains[].taskBudget",
        "executionDomains[].contextPropagation"
      ],
      policyIds: const []),
  "EXEC.CANCEL": CatalogDocRow(
      relation: "`S/LK`",
      candidates: "可中断取消、不可中断取消",
      scenarios: "选择异步任务被取消时的语义；不可中断取消仍需在安全点检查结果是否被接受",
      configPaths: [
        "executionDomains[].model",
        "executionDomains[].bindingKey",
        "executionDomains[].poolRef",
        "pools[].kind",
        "pools[].workers",
        "pools[].queue",
        "pools[].concurrencyLimit",
        "executionDomains[].callbackTarget",
        "executionDomains[].taskBudget",
        "executionDomains[].contextPropagation"
      ],
      policyIds: const []),
  "EXEC.BUDGET": CatalogDocRow(
      relation: "`M/RO`",
      candidates: "CPU、任务数、队列、内存、阻塞时长、最大在途、数据库连接",
      scenarios: "可同时选择多个预算维度；需要汇总并校验全进程和多实例总预算",
      configPaths: [
        "executionDomains[].model",
        "executionDomains[].bindingKey",
        "executionDomains[].poolRef",
        "pools[].kind",
        "pools[].workers",
        "pools[].queue",
        "pools[].concurrencyLimit",
        "executionDomains[].callbackTarget",
        "executionDomains[].taskBudget",
        "executionDomains[].contextPropagation"
      ],
      policyIds: const []),
};
