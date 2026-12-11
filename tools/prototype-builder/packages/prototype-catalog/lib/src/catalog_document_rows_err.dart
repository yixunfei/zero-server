import 'catalog_document_row.dart';

const documentedCatalogRowsErr = <String, CatalogDocRow>{
  "ERR.REPRESENTATION": CatalogDocRow(
      relation: "`M/P`",
      candidates: "typed Result、业务异常、系统异常、统一 envelope、批量 partial result",
      scenarios: "",
      configPaths: [
        "errors.codes[]",
        "errors.boundaries[]",
        "errors.publicDetails",
        "errors.retryOwnership",
        "errors.cancellation",
        "errors.partialResult",
        "errors.supervisionPolicyRef",
        "errors.reporting"
      ],
      policyIds: const []),
  "ERR.CLASS": CatalogDocRow(
      relation: "`M/P`",
      candidates: "输入、业务拒绝、认证失败、权限拒绝、协议、资源耗尽、依赖不可用、超时、取消、冲突、未知提交、内部故障、数据损坏",
      scenarios: "错误类别可以同时存在；认证失败和权限拒绝分别处理",
      configPaths: [
        "errors.codes[]",
        "errors.boundaries[]",
        "errors.publicDetails",
        "errors.retryOwnership",
        "errors.cancellation",
        "errors.partialResult",
        "errors.supervisionPolicyRef",
        "errors.reporting"
      ],
      policyIds: const []),
  "ERR.BOUNDARY": CatalogDocRow(
      relation: "`R(S)/P`",
      candidates: "客户端、RPC、任务、持久化、插件、启动、关闭、管理、外部回调",
      scenarios: "",
      configPaths: [
        "errors.codes[]",
        "errors.boundaries[]",
        "errors.publicDetails",
        "errors.retryOwnership",
        "errors.cancellation",
        "errors.partialResult",
        "errors.supervisionPolicyRef",
        "errors.reporting"
      ],
      policyIds: const []),
  "ERR.ACTION": CatalogDocRow(
      relation: "`G/P`",
      candidates: "返回、重试、断路、降级、排队、拒绝、断连、隔离、停止节点、人工对账",
      scenarios: "",
      configPaths: [
        "errors.codes[]",
        "errors.boundaries[]",
        "errors.publicDetails",
        "errors.retryOwnership",
        "errors.cancellation",
        "errors.partialResult",
        "errors.supervisionPolicyRef",
        "errors.reporting"
      ],
      policyIds: const []),
  "ERR.EXPOSURE": CatalogDocRow(
      relation: "`M/P`",
      candidates: "公开消息、脱敏诊断、内部栈、trace 关联、错误帮助链接",
      scenarios: "可同时定义多个暴露层级；公开信息与内部诊断分离",
      configPaths: [
        "errors.codes[]",
        "errors.boundaries[]",
        "errors.publicDetails",
        "errors.retryOwnership",
        "errors.cancellation",
        "errors.partialResult",
        "errors.supervisionPolicyRef",
        "errors.reporting"
      ],
      policyIds: const []),
  "ERR.CODE": CatalogDocRow(
      relation: "`M/P`",
      candidates: "领域段、稳定 code、用户文案键、可重试标志、未知结果标志、版本",
      scenarios: "错误码组成部分可以同时启用；版本变化需要保持旧码可解释",
      configPaths: [
        "errors.codes[]",
        "errors.boundaries[]",
        "errors.publicDetails",
        "errors.retryOwnership",
        "errors.cancellation",
        "errors.partialResult",
        "errors.supervisionPolicyRef",
        "errors.reporting"
      ],
      policyIds: const []),
};
