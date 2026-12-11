import 'runtime_parameter_definition.dart';

/// 单一文档HTTP入口的项目级预算；协议与认证边界不作为可调选项。
const documentHttpRuntimeParameters = <RuntimeParameterDefinition<Object>>[
  RuntimeParameterDefinition<int>(
      path: 'runtime.documentHttp.maxInflight',
      label: '文档执行在途上限',
      description: '限制已准入的实际操作；响应超时后仍执行的操作继续占用名额。',
      type: 'int',
      unit: '个',
      defaultValue: 64,
      minimum: 1,
      maximum: 65536),
  RuntimeParameterDefinition<int>(
      path: 'runtime.documentHttp.maxConnections',
      label: 'HTTP连接上限',
      description: '整个HTTP入口共享的准入连接预算，实际关闭后归还；监听器另有一个接入或拒绝临时槽，系统监听队列另计。超出时拒绝新连接。',
      type: 'int',
      unit: '条',
      defaultValue: 256,
      minimum: 1,
      maximum: 65536),
  RuntimeParameterDefinition<int>(
      path: 'runtime.documentHttp.executionTimeoutMillis',
      label: '文档执行响应期限',
      description: '从执行准入起计算。已开始的写入超时后结果可能未知，不自动重试或回退。',
      type: 'int',
      unit: '毫秒',
      defaultValue: 3000,
      minimum: 1,
      maximum: 300000),
  RuntimeParameterDefinition<int>(
      path: 'runtime.documentHttp.transportTimeoutMillis',
      label: 'HTTP输入与响应阶段期限',
      description: '等候完整请求和派发后等候响应分别计时，任一到期关闭连接。接收完整请求会重置输入计时；不是全程共用的总期限。不能小于执行响应期限。',
      type: 'int',
      unit: '毫秒',
      defaultValue: 10000,
      minimum: 1,
      maximum: 300000),
  RuntimeParameterDefinition<int>(
      path: 'runtime.documentHttp.drainMillis',
      label: '文档服务排空等待',
      description: '停止新操作后等待实际工作结束；超时保留数据资源的关闭责任，不宣称操作回滚。',
      type: 'int',
      unit: '毫秒',
      defaultValue: 5000,
      minimum: 1,
      maximum: 300000),
  RuntimeParameterDefinition<int>(
      path: 'runtime.documentHttp.closeMillis',
      label: 'HTTP资源关闭等待',
      description: '网络和执行域分别使用该预算；不是整个进程的硬退出期限。未结束的操作仍需显式完成晚清理。',
      type: 'int',
      unit: '毫秒',
      defaultValue: 5000,
      minimum: 1,
      maximum: 300000),
];
