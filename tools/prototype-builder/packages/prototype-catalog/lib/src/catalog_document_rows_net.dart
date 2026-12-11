import 'catalog_document_row.dart';

const documentedCatalogRowsNet = <String, CatalogDocRow>{
  "NET.TRANSPORT": CatalogDocRow(
      relation: "`R(S)/EP`",
      candidates:
          "TCP、UDP、KCP、WebSocket、HTTP/1.1、HTTP/2、QUIC/HTTP3、Unix domain、命名管道、loopback",
      scenarios: "传输与协议编码分开；浏览器不能直连原生 TCP/KCP",
      configPaths: [
        "endpoints[].transport",
        "endpoints[].framework",
        "endpoints[].ioBackend",
        "endpoints[].bind",
        "endpoints[].socketOptions",
        "endpoints[].frame",
        "endpoints[].websocket",
        "endpoints[].udp",
        "endpoints[].kcp",
        "endpoints[].tls",
        "endpoints[].proxyTrust",
        "endpoints[].peerTraversal"
      ],
      policyIds: const []),
  "NET.FRAMEWORK": CatalogDocRow(
      relation: "`S/EP`",
      candidates:
          "Netty、JDK Channel/Selector、Vert.x、Spring MVC、Spring WebFlux、Jetty、Undertow、原生阻塞、虚拟线程",
      scenarios: "框架不等于 IO 后端；监听所有权唯一",
      configPaths: [
        "endpoints[].transport",
        "endpoints[].framework",
        "endpoints[].ioBackend",
        "endpoints[].bind",
        "endpoints[].socketOptions",
        "endpoints[].frame",
        "endpoints[].websocket",
        "endpoints[].udp",
        "endpoints[].kcp",
        "endpoints[].tls",
        "endpoints[].proxyTrust",
        "endpoints[].peerTraversal"
      ],
      policyIds: const []),
  "NET.IO": CatalogDocRow(
      relation: "`S/EP`",
      candidates: "NIO Selector、AIO、epoll、kqueue、io_uring（研究）、阻塞线程、虚拟线程",
      scenarios: "平台功能、关闭和调度需验证",
      configPaths: [
        "endpoints[].transport",
        "endpoints[].framework",
        "endpoints[].ioBackend",
        "endpoints[].bind",
        "endpoints[].socketOptions",
        "endpoints[].frame",
        "endpoints[].websocket",
        "endpoints[].udp",
        "endpoints[].kcp",
        "endpoints[].tls",
        "endpoints[].proxyTrust",
        "endpoints[].peerTraversal"
      ],
      policyIds: const []),
  "NET.ROLE": CatalogDocRow(
      relation: "`M/EP`",
      candidates: "控制面、游戏数据面、管理面、指标面、内部面、边缘面",
      scenarios: "TLS、认证、限流和暴露范围分别配置",
      configPaths: [
        "endpoints[].transport",
        "endpoints[].framework",
        "endpoints[].ioBackend",
        "endpoints[].bind",
        "endpoints[].socketOptions",
        "endpoints[].frame",
        "endpoints[].websocket",
        "endpoints[].udp",
        "endpoints[].kcp",
        "endpoints[].tls",
        "endpoints[].proxyTrust",
        "endpoints[].peerTraversal"
      ],
      policyIds: const []),
  "NET.SECURITY": CatalogDocRow(
      relation: "`M/EP`",
      candidates: "TLS/WSS、mTLS、UDP 握手票据、消息 MAC、代理信任、Origin/Host 校验",
      scenarios: "控制面加密不代表 UDP 数据面安全",
      configPaths: [
        "endpoints[].transport",
        "endpoints[].framework",
        "endpoints[].ioBackend",
        "endpoints[].bind",
        "endpoints[].socketOptions",
        "endpoints[].frame",
        "endpoints[].websocket",
        "endpoints[].udp",
        "endpoints[].kcp",
        "endpoints[].tls",
        "endpoints[].proxyTrust",
        "endpoints[].peerTraversal"
      ],
      policyIds: const []),
  "NET.CODEC": CatalogDocRow(
      relation: "`G/EP`",
      candidates: "长度帧、分隔符、固定头、压缩、分片、批量",
      scenarios: "这些是帧与编解码功能；流控在“连接流量限制”和“队列超限处理”中定义。最大帧、半包/粘包和异常关闭仍需确认",
      configPaths: [
        "endpoints[].transport",
        "endpoints[].framework",
        "endpoints[].ioBackend",
        "endpoints[].bind",
        "endpoints[].socketOptions",
        "endpoints[].frame",
        "endpoints[].websocket",
        "endpoints[].udp",
        "endpoints[].kcp",
        "endpoints[].tls",
        "endpoints[].proxyTrust",
        "endpoints[].peerTraversal"
      ],
      policyIds: const []),
};
