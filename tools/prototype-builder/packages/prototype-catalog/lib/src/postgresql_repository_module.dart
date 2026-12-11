import 'service_runtime_parameters.dart';

/// 每个 PostgreSQL Repository 客户端的连接预算和关闭参数。
class PostgresqlRepositoryModule {
  static const definitionRef = 'repository.postgresql';
  static const providerRef = 'zero-data-postgresql.repository';
  static const moduleId = 'zero-data-postgresql';
  static const prefix = 'runtime.repository.postgresql.';

  static const fields = <String, ServiceRuntimeParameter>{
    '${prefix}operationTimeoutMillis': ServiceRuntimeParameter(
        '${prefix}operationTimeoutMillis',
        '数据库操作阶段期限',
        '借用、连接、查询和套接字使用各自的上限。JDBC 秒级期限向下取整。',
        '毫秒',
        3000,
        1000,
        300000,
        'postgresqlRepository'),
    '${prefix}maxConnections': ServiceRuntimeParameter(
        '${prefix}maxConnections',
        '连接上限',
        '此模块的物理连接和并发执行任务的共同上限。',
        '条',
        4,
        1,
        1024,
        'postgresqlRepository'),
  };

  static bool matches(String definition, String provider) =>
      definition == definitionRef && provider == providerRef;
}
