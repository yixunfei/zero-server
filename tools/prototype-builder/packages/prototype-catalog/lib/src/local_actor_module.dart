import 'service_runtime_parameters.dart';

/// 一个本地 Actor 执行域的线程、邮箱及观察预算。
class LocalActorModule {
  static const definitionRef = 'execution.actor';
  static const providerRef = 'zero-actor.local';
  static const moduleId = 'zero-actor';
  static const prefix = 'runtime.execution.actor.';

  static const fields = <String, ServiceRuntimeParameter>{
    '${prefix}threads': ServiceRuntimeParameter('${prefix}threads', '工作线程',
        '本实例允许并行推进不同 Lane 的工作线程。', '条', 2, 1, 32, 'localActor'),
    '${prefix}maxPendingPerLane': ServiceRuntimeParameter(
        '${prefix}maxPendingPerLane',
        '单 Lane 未完成上限',
        '包含排队、执行中和异步挂起。',
        '条',
        64,
        1,
        4096,
        'localActor'),
    '${prefix}maxPendingTotal': ServiceRuntimeParameter(
        '${prefix}maxPendingTotal',
        '执行域未完成上限',
        '包含该执行域中所有 Lane 的实际待完成消息。',
        '条',
        1024,
        1,
        65536,
        'localActor'),
    '${prefix}maxMessagesPerDrain': ServiceRuntimeParameter(
        '${prefix}maxMessagesPerDrain',
        '单批处理上限',
        '同一 Lane 处理至上限后将执行机会归还给工作线程。',
        '条',
        16,
        1,
        1024,
        'localActor'),
    '${prefix}executionTimeoutMillis': ServiceRuntimeParameter(
        '${prefix}executionTimeoutMillis',
        '执行观察期限',
        '处理超时将隔离该 Lane，实际阶段仍占用名额直至结束。',
        '毫秒',
        3000,
        1,
        300000,
        'localActor'),
    '${prefix}drainMillis': ServiceRuntimeParameter('${prefix}drainMillis',
        '关闭排空期限', '停止受理后等待已开始的处理阶段结束。', '毫秒', 5000, 1, 300000, 'localActor'),
  };

  static bool matches(String definition, String provider) =>
      definition == definitionRef && provider == providerRef;
}
