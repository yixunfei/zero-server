import 'service_runtime_parameters.dart';

/// 已接线的本地字符串缓存；与旧服务级参数共享同一组类型和范围。
class LocalCacheModule {
  static const definitionRef = 'cache.local';
  static const providerRef = 'zero-cache.in-memory';
  static const moduleId = 'zero-cache';
  static const phase = 'startup';
  static const consumer = 'ServiceLocalCache.Limits';
  static final fields = Map<String, ServiceRuntimeParameter>.unmodifiable({
    for (final parameter in serviceRuntimeParameters)
      if (parameter.path.startsWith(serviceLocalCacheParameterPrefix))
        parameter.path: parameter,
  });
}
