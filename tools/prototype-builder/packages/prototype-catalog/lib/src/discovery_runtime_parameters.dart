import 'runtime_parameter_definition.dart';

/// 实际Nacos组合根消费的非秘密预算；显示名称与稳定路径分离。
const discoveryRuntimeParameters = <RuntimeParameterDefinition<Object>>[
  RuntimeParameterDefinition<int>(
      path: 'runtime.discovery.requestTimeoutMillis',
      label: '发现请求与状态等待',
      description:
          'Naming gRPC单次请求及适配器就绪、停止观察预算。请求不自动重发；不限制SDK初始化、内部重连、同步清理和旧HTTP路径的总耗时。',
      type: 'int',
      unit: '毫秒',
      defaultValue: 3000,
      minimum: 1,
      maximum: 300000),
  RuntimeParameterDefinition<int>(
      path: 'runtime.discovery.notificationCapacity',
      label: '发现订阅与通知容量',
      description: '订阅与本地通知共用名额，满额在访问SDK前拒绝；每个订阅只保留最新待处理快照。正在执行的回调结束后才释放名额。',
      type: 'int',
      unit: '个',
      defaultValue: 1024,
      minimum: 1,
      maximum: 65536),
];
