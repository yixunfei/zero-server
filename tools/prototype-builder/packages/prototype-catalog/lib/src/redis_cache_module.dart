import 'service_runtime_parameters.dart';

/// 外部 Redis 缓存客户端的实例参数，节点地址和部署材料单独声明。
class RedisCacheModule {
  static const definitionRef = 'cache.redis';
  static const providerRef = 'zero-data-redis.cache';
  static const moduleId = 'zero-data-redis';
  static const prefix = 'runtime.cache.redis.';

  static const fields = <String, ServiceRuntimeParameter>{
    '${prefix}ttlMillis': ServiceRuntimeParameter(
        '${prefix}ttlMillis', '条目有效期', '写入 Redis 时设置的条目生存期。',
        '毫秒', 60000, 1, 86400000, 'redisCache'),
    '${prefix}operationTimeoutMillis': ServiceRuntimeParameter(
        '${prefix}operationTimeoutMillis', '原生操作期限', '连接、连接池借用和原生读写分别使用该上限。',
        '毫秒', 1000, 1, 300000, 'redisCache'),
    '${prefix}maxConnections': ServiceRuntimeParameter(
        '${prefix}maxConnections', '连接上限', '模块物理连接和在途操作的共同上限。',
        '条', 4, 1, 1024, 'redisCache'),
    '${prefix}drainMillis': ServiceRuntimeParameter(
        '${prefix}drainMillis', '关闭排空期限', '停止受理后等待本实例的实际操作完成。',
        '毫秒', 5000, 1, 300000, 'redisCache'),
  };

  static bool matches(String definition, String provider) =>
      definition == definitionRef && provider == providerRef;
}
