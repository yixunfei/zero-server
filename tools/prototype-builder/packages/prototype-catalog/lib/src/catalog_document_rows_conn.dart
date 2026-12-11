import 'catalog_document_row.dart';

const documentedCatalogRowsConn = <String, CatalogDocRow>{
  "CONN.SHAPE": CatalogDocRow(
      relation: "`S/EP`",
      candidates: "短连接、keepalive、玩家长连接、服务连接池、UDP 无连接+逻辑会话、流、批连接",
      scenarios: "",
      configPaths: [
        "connections[].endpointRef",
        "connections[].maxConnections",
        "connections[].handshakeTimeout",
        "connections[].authenticationTimeout",
        "connections[].heartbeat",
        "connections[].requestBudget",
        "connections[].outboundBudget",
        "connections[].overflowPolicyRef",
        "connections[].recovery",
        "connections[].drain"
      ],
      policyIds: const []),
  "CONN.LIFECYCLE": CatalogDocRow(
      relation: "`G/EP`",
      candidates:
          "new、handshake、authenticated、online、paused、draining、closed、quarantined",
      scenarios: "",
      configPaths: [
        "connections[].endpointRef",
        "connections[].maxConnections",
        "connections[].handshakeTimeout",
        "connections[].authenticationTimeout",
        "connections[].heartbeat",
        "connections[].requestBudget",
        "connections[].outboundBudget",
        "connections[].overflowPolicyRef",
        "connections[].recovery",
        "connections[].drain"
      ],
      policyIds: const []),
  "CONN.BINDING": CatalogDocRow(
      relation: "`S/EP`",
      candidates: "单端绑定、多端绑定、设备绑定",
      scenarios:
          "每个端点选一种绑定模式；绑定链为 connection→session→account→role→player。连接代际是必需机制，不是绑定模式；需要定义解绑、代际递增和旧连接回调保护",
      configPaths: [
        "connections[].endpointRef",
        "connections[].maxConnections",
        "connections[].handshakeTimeout",
        "connections[].authenticationTimeout",
        "connections[].heartbeat",
        "connections[].requestBudget",
        "connections[].outboundBudget",
        "connections[].overflowPolicyRef",
        "connections[].recovery",
        "connections[].drain"
      ],
      policyIds: const []),
  "CONN.HEARTBEAT": CatalogDocRow(
      relation: "`M/EP`",
      candidates: "应用 ping、传输 keepalive、空闲超时、读写超时、服务探针、无心跳协议",
      scenarios: "",
      configPaths: [
        "connections[].endpointRef",
        "connections[].maxConnections",
        "connections[].handshakeTimeout",
        "connections[].authenticationTimeout",
        "connections[].heartbeat",
        "connections[].requestBudget",
        "connections[].outboundBudget",
        "connections[].overflowPolicyRef",
        "connections[].recovery",
        "connections[].drain"
      ],
      policyIds: const []),
  "CONN.RECONNECT": CatalogDocRow(
      relation: "`G/EP`",
      candidates: "重新登录、恢复票据、快照、增量、重放、重建房间、连接迁移、重连重选、拒绝恢复",
      scenarios: "",
      configPaths: [
        "connections[].endpointRef",
        "connections[].maxConnections",
        "connections[].handshakeTimeout",
        "connections[].authenticationTimeout",
        "connections[].heartbeat",
        "connections[].requestBudget",
        "connections[].outboundBudget",
        "connections[].overflowPolicyRef",
        "connections[].recovery",
        "connections[].drain"
      ],
      policyIds: const []),
  "CONN.FLOW": CatalogDocRow(
      relation: "`M/EP`",
      candidates: "IP 限流、账号限流、会话限流、最大在途、出站队列",
      scenarios: "这些是流量上限；队列超限后丢弃、合并、断开或按优先级处理在“队列超限处理”中单独选择，并定义慢客户端隔离",
      configPaths: [
        "connections[].endpointRef",
        "connections[].maxConnections",
        "connections[].handshakeTimeout",
        "connections[].authenticationTimeout",
        "connections[].heartbeat",
        "connections[].requestBudget",
        "connections[].outboundBudget",
        "connections[].overflowPolicyRef",
        "connections[].recovery",
        "connections[].drain"
      ],
      policyIds: const []),
  "CONN.FLOW.OVERFLOW": CatalogDocRow(
      relation: "`M/EP`",
      candidates: "丢弃、合并、断开、优先级",
      scenarios: "每种超限动作需要定义适用消息类别、队列上限和可观察计数；丢弃关键消息前必须确认业务可接受",
      configPaths: [
        "connections[].endpointRef",
        "connections[].maxConnections",
        "connections[].handshakeTimeout",
        "connections[].authenticationTimeout",
        "connections[].heartbeat",
        "connections[].requestBudget",
        "connections[].outboundBudget",
        "connections[].overflowPolicyRef",
        "connections[].recovery",
        "connections[].drain"
      ],
      policyIds: const []),
  "CONN.STICKY": CatalogDocRow(
      relation: "`S/LK`",
      candidates: "网关粘性、owner 路由、无状态均衡",
      scenarios: "每个链路选一种粘性策略；连接迁移和重连重选属于断线恢复，在“断线重连”中多选",
      configPaths: [
        "connections[].endpointRef",
        "connections[].maxConnections",
        "connections[].handshakeTimeout",
        "connections[].authenticationTimeout",
        "connections[].heartbeat",
        "connections[].requestBudget",
        "connections[].outboundBudget",
        "connections[].overflowPolicyRef",
        "connections[].recovery",
        "connections[].drain"
      ],
      policyIds: const []),
  "CONN.ABNORMAL": CatalogDocRow(
      relation: "`M/EP`",
      candidates: "慢读、半开、畸形、重复、NAT 改变、重连风暴、代理断开",
      scenarios: "",
      configPaths: [
        "connections[].endpointRef",
        "connections[].maxConnections",
        "connections[].handshakeTimeout",
        "connections[].authenticationTimeout",
        "connections[].heartbeat",
        "connections[].requestBudget",
        "connections[].outboundBudget",
        "connections[].overflowPolicyRef",
        "connections[].recovery",
        "connections[].drain"
      ],
      policyIds: const []),
};
