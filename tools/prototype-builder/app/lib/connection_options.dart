import 'preset_input.dart';

/// 候选仅写入文本，不检测端口占用或发起连接。默认列出回环地址。
const listenAddresses = <InputOption>[
  (label: '本机 IPv4', value: '127.0.0.1'),
  (label: '本机 IPv6', value: '::1'),
  (label: '本机主机名', value: 'localhost'),
];

const fixedPorts = <InputOption>[
  (label: 'HTTP 示例', value: '8080'),
  (label: 'WebSocket 示例', value: '8081'),
  (label: 'TCP 示例', value: '9000'),
  (label: '备用端口', value: '9090'),
];

const listenerPorts = <InputOption>[
  (label: '由系统分配', value: '0'),
  ...fixedPorts,
];

const deadlineOptions = <InputOption>[
  (label: '250 毫秒', value: '250'),
  (label: '半秒', value: '500'),
  (label: '1 秒', value: '1000'),
  (label: '1.5 秒', value: '1500'),
  (label: '2 秒', value: '2000'),
  (label: '3 秒', value: '3000'),
  (label: '5 秒', value: '5000'),
  (label: '10 秒', value: '10000'),
];

/// 与各组件原地址格式保持一致。端口为本机示例，切换时不改传输或凭据。
List<InputOption> localEndpoints(int port) => [
  (label: '本机地址', value: '127.0.0.1:$port'),
  (label: '本机备用端口', value: '127.0.0.1:${port + 1}'),
];
