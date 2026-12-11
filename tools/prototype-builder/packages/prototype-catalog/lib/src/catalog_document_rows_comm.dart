import 'catalog_document_row.dart';

const documentedCatalogRowsComm = <String, CatalogDocRow>{
  "COMM.CALL": CatalogDocRow(
      relation: "`R(S)/LK`",
      candidates:
          "同进程调用、同进程消息、HTTP/REST、gRPC、Dubbo、Thrift、GraphQL 内部接口、自定义 RPC、函数调用",
      scenarios: "unary/stream、同步/异步、鉴权、deadline、取消",
      configPaths: [
        "links[].sourceRef",
        "links[].targetRef",
        "links[].purpose",
        "links[].provider",
        "links[].discovery",
        "links[].loadPolicyRef",
        "links[].deadline",
        "links[].connectTimeout",
        "links[].retryPolicyRef",
        "links[].maxInflight",
        "links[].delivery",
        "links[].security"
      ],
      policyIds: const []),
  "COMM.SCHEMA": CatalogDocRow(
      relation: "`S/LK`",
      candidates:
          "无 schema 契约、JSON Schema、Protobuf descriptor、Avro schema registry、"
          "OpenAPI schema",
      scenarios: "schema 与传输协议分开；声明版本、兼容策略、注册/校验和回放边界",
      configPaths: [
        "links[].schemaRef",
        "links[].schemaVersion",
        "links[].compatibility",
        "links[].registryRef"
      ],
      policyIds: const []),
  "COMM.EVENT": CatalogDocRow(
      relation: "`R(S)/LK`",
      candidates:
          "Kafka、RabbitMQ、NATS/JetStream、Redis Streams、数据库 outbox、内存总线、文件消息、批消息",
      scenarios: "topic/queue、分区、顺序、确认、重投、死信",
      configPaths: [
        "links[].sourceRef",
        "links[].targetRef",
        "links[].purpose",
        "links[].provider",
        "links[].discovery",
        "links[].loadPolicyRef",
        "links[].deadline",
        "links[].connectTimeout",
        "links[].retryPolicyRef",
        "links[].maxInflight",
        "links[].delivery",
        "links[].security"
      ],
      policyIds: const []),
  "COMM.SEMANTIC": CatalogDocRow(
      relation: "`S/LK`",
      candidates: "request-response、oneway、通知、广播、发布订阅、流、批量、工作队列、补偿查询",
      scenarios: "correlation、reply、幂等、未知结果",
      configPaths: [
        "links[].sourceRef",
        "links[].targetRef",
        "links[].purpose",
        "links[].provider",
        "links[].discovery",
        "links[].loadPolicyRef",
        "links[].deadline",
        "links[].connectTimeout",
        "links[].retryPolicyRef",
        "links[].maxInflight",
        "links[].delivery",
        "links[].security"
      ],
      policyIds: const []),
  "COMM.DISCOVERY": CatalogDocRow(
      relation: "`G/LK`",
      candidates: "静态、DNS、注册中心、配置中心、编排 API、目录服务",
      scenarios: "注册、健康、权重、租约、版本",
      configPaths: [
        "links[].sourceRef",
        "links[].targetRef",
        "links[].purpose",
        "links[].provider",
        "links[].discovery",
        "links[].loadPolicyRef",
        "links[].deadline",
        "links[].connectTimeout",
        "links[].retryPolicyRef",
        "links[].maxInflight",
        "links[].delivery",
        "links[].security"
      ],
      policyIds: const []),
  "COMM.GOVERNANCE": CatalogDocRow(
      relation: "`M/LK`",
      candidates: "超时、重试、断路、舱壁、限流、优先级、背压、灰度",
      scenarios: "可同时启用多项治理；每项需定义作用链路、预算和失败动作",
      configPaths: [
        "links[].sourceRef",
        "links[].targetRef",
        "links[].purpose",
        "links[].provider",
        "links[].discovery",
        "links[].loadPolicyRef",
        "links[].deadline",
        "links[].connectTimeout",
        "links[].retryPolicyRef",
        "links[].maxInflight",
        "links[].delivery",
        "links[].security"
      ],
      policyIds: const []),
  "COMM.SECURITY": CatalogDocRow(
      relation: "`M/LK`",
      candidates: "mTLS、服务 Token、签名消息、网络隔离、ACL、租户身份",
      scenarios: "密钥引用、轮换、审计、重放",
      configPaths: [
        "links[].sourceRef",
        "links[].targetRef",
        "links[].purpose",
        "links[].provider",
        "links[].discovery",
        "links[].loadPolicyRef",
        "links[].deadline",
        "links[].connectTimeout",
        "links[].retryPolicyRef",
        "links[].maxInflight",
        "links[].delivery",
        "links[].security"
      ],
      policyIds: const []),
  "COMM.MESSAGE.SEMANTIC": CatalogDocRow(
      relation: "`S/MSG`",
      candidates: "command、event、query、broadcast、snapshot、stream",
      scenarios: "消息族拥有业务语义；命令超时进入未知结果，事件至少一次，"
          "广播报告部分成功，快照声明恢复边界",
      configPaths: [
        "messageContracts[].ownerRef",
        "messageContracts[].semantic",
        "messageContracts[].producers[]",
        "messageContracts[].consumers[]",
        "messageContracts[].linkRefs[]"
      ],
      policyIds: const []),
  "COMM.MESSAGE.DELIVERY": CatalogDocRow(
      relation: "`S/MSG`",
      candidates: "at-least-once、at-most-once、exactly-once、best-effort",
      scenarios: "每个消息族只声明一种交付保证；exactly-once 只在明确边界内成立，"
          "事件至少一次需要消费端去重和死信",
      configPaths: [
        "messageContracts[].delivery",
        "messageContracts[].orderingKey",
        "messageContracts[].idempotencyKey",
        "messageContracts[].deadlineMs",
        "messageContracts[].retryOwner",
        "messageContracts[].dlq"
      ],
      policyIds: const []),
  "COMM.MESSAGE.GOVERNANCE": CatalogDocRow(
      relation: "`M/MSG`",
      candidates: "超时、重试、死信、去重、背压、部分成功",
      scenarios: "治理挂在消息族上，执行时绑定链路；重试 owner 唯一，"
          "超时进入未知结果而不是自动重复非幂等命令",
      configPaths: [
        "messageContracts[].retryOwner",
        "messageContracts[].deadlineMs",
        "messageContracts[].dlq",
        "messageContracts[].schemaRef",
        "messageContracts[].linkRefs[]"
      ],
      policyIds: const []),
};
