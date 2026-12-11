import 'service_runtime_parameters.dart';

/// 一个本地周期维护任务的触发间隔和实际排空期限。
class LocalPeriodicTaskModule {
  static const definitionRef = 'maintenance.periodic';
  static const providerRef = 'zero-runtime-bootstrap.periodic-async';
  static const quartzProviderRef = 'quartz.ram-cron';
  static const moduleId = 'zero-runtime-bootstrap';
  static const prefix = 'runtime.maintenance.periodic.';
  static const quartzPrefix = 'runtime.maintenance.quartz.';

  static const quartzFields = <String, ServiceRuntimeParameter>{
    '${quartzPrefix}hour': ServiceRuntimeParameter(
        '${quartzPrefix}hour', 'UTC 小时', '−1 匹配每小时。', '',
        -1, -1, 23, 'quartzTask'),
    '${quartzPrefix}minute': ServiceRuntimeParameter(
        '${quartzPrefix}minute', 'UTC 分钟', '−1 匹配每分钟。', '',
        -1, -1, 59, 'quartzTask'),
    '${quartzPrefix}second': ServiceRuntimeParameter(
        '${quartzPrefix}second', 'UTC 秒', '−1 匹配每秒。', '',
        -1, -1, 59, 'quartzTask'),
    '${quartzPrefix}drainMillis': ServiceRuntimeParameter(
        '${quartzPrefix}drainMillis', '关闭排空期限', '停止新触发后等待实际动作完成。',
        '毫秒', 5000, 1, 300000, 'quartzTask'),
  };

  static const fields = <String, ServiceRuntimeParameter>{
    '${prefix}intervalMillis': ServiceRuntimeParameter(
        '${prefix}intervalMillis',
        '触发间隔',
        '上一次动作仍在运行时跳过当前触发。',
        '毫秒',
        1000,
        10,
        86400000,
        'localPeriodicTask'),
    '${prefix}drainMillis': ServiceRuntimeParameter(
        '${prefix}drainMillis',
        '关闭排空期限',
        '停止新触发后等待实际动作完成。',
        '毫秒',
        5000,
        1,
        300000,
        'localPeriodicTask'),
  };

  static bool matches(String definition, String provider) =>
      definition == definitionRef && provider == providerRef;

  static bool matchesQuartz(String definition, String provider) =>
      definition == definitionRef && provider == quartzProviderRef;
}
