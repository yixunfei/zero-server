import 'service_runtime_parameters.dart';

/// 每个 MongoDB Repository 客户端的操作和连接预算。
class MongoRepositoryModule {
  static const definitionRef = 'repository.mongo';
  static const providerRef = 'zero-data-mongo.repository';
  static const moduleId = 'zero-data-mongo';
  static const prefix = 'runtime.repository.mongo.';

  static const fields = <String, ServiceRuntimeParameter>{
    '${prefix}operationTimeoutMillis': ServiceRuntimeParameter(
        '${prefix}operationTimeoutMillis',
        '数据库操作期限',
        '限制单次 MongoDB 操作的选择、借用连接及网络读写。',
        '毫秒',
        3000,
        1,
        300000,
        'mongoRepository'),
    '${prefix}maxConnections': ServiceRuntimeParameter(
        '${prefix}maxConnections',
        '连接上限',
        '单节点业务连接池及并发任务上限，驱动监控连接另计。',
        '条',
        4,
        1,
        1024,
        'mongoRepository'),
  };

  static bool matches(String definition, String provider) =>
      definition == definitionRef && provider == providerRef;
}
