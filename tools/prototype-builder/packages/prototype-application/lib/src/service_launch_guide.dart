import 'service_assembly_plan.dart';
import 'service_material_reference.dart';
import 'nacos_direct_directory_plan.dart';

/// 从实际消费配置的装配对象派生首轮验证与启动步骤，不读取任何材料。
class ServiceLaunchGuide {
  final ServiceAssemblyPlan plan;
  ServiceLaunchGuide(this.plan);

  static const classpath =
      'java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.';
  static const main = '${classpath}ServiceApplication';

  /// 只对同一纯本地职责中的两份缓存执行独立探针，避免隐式启动外部依赖。
  bool get cacheProbe =>
      !plan.network &&
      plan.services.length == 1 &&
      plan.localCacheModules.length == 2 &&
      materials.isEmpty;

  late final Map<String, String> materials = Map.unmodifiable({
    for (final ref in plan.materialReferences.values)
      ref.externalKey:
          '${plan.processFor(ref.roleId) ?? ref.roleName} · ${ref.label}',
    for (final cache in plan.redisCacheModules)
      cache.materialKey:
          '${plan.processFor(cache.spec.ownerRef) ?? cache.spec.ownerRef} · Redis',
    for (final role in plan.nacosDirectDirectories.keys)
      NacosDirectDirectoryPlan.materialKey(role): '$role · Nacos',
    for (final directory in plan.leaseDirectories)
      for (final role in [directory.call.source, directory.call.target]) ...{
        directory.clientKey(role): '$role · 租约客户端',
        directory.serverKey(role): '$role · 租约目录',
      },
    for (final db in plan.postgresqlRepositoryModules)
      db.materialKey: 'PostgreSQL',
    for (final db in plan.mongoRepositoryModules) db.materialKey: 'MongoDB',
    for (final config in plan.startupConfigModules) config.materialKey: '启动配置',
    for (final config in plan.csvConfigModules) config.materialKey: 'CSV 配置',
    for (final route in plan.logExports) route.materialKey: '日志出口',
    for (final collector in plan.logCollectors) ...{
      collector.kafkaMaterialKey: 'Kafka 日志采集',
      if (collector.storage != null)
        collector.clickhouseMaterialKey: 'ClickHouse 存储',
      if (collector.archive != null) collector.hadoopMaterialKey: 'HDFS 归档',
    },
    for (final query in plan.logQueries) query.materialKey: '日志查询',
    for (final view in plan.clickHouseViews) view.materialKey: 'ClickHouse',
    for (final route in plan.metricObservations) route.tokenFileKey: '指标访问',
  });

  /// 测试使用独立身份和临时证书。真实外部服务仍须由调用方准备。
  late final Set<String> testKeys = Set.unmodifiable({
    for (final ref in plan.materialReferences.values)
      if (ref.field == ServiceMaterialReference.stateField ||
          ref.field == ServiceMaterialReference.discoveryField ||
          ref.field == ServiceMaterialReference.rpcField ||
          ref.field.startsWith('stateQuery.'))
        ref.externalKey,
    for (final cache in plan.redisCacheModules) cache.materialKey,
    for (final role in plan.nacosDirectDirectories.keys)
      NacosDirectDirectoryPlan.materialKey(role),
    for (final d in plan.leaseDirectories)
      for (final role in [d.call.source, d.call.target]) d.clientKey(role),
    for (final db in plan.postgresqlRepositoryModules) db.materialKey,
    for (final db in plan.mongoRepositoryModules) db.materialKey,
    for (final route in plan.logExports) route.materialKey,
    for (final collector in plan.logCollectors) ...[
      collector.kafkaMaterialKey,
      if (collector.storage != null) collector.clickhouseMaterialKey,
      if (collector.archive != null) collector.hadoopMaterialKey,
    ],
    for (final query in plan.logQueries) query.materialKey,
    for (final view in plan.clickHouseViews) view.materialKey,
  });

  String get build =>
      'mvn -B -Pquality clean verify dependency:copy-dependencies'
      '${testKeys.isEmpty ? '' : ' "-Dservice.test.settingsFile=<测试覆盖文件绝对路径>"'}';

  String get overrideArgument => materials.isEmpty ? '' : ' "<运行覆盖文件绝对路径>"';
  List<String> get commands => [
        if (!plan.network)
          '$main --local$overrideArgument'
        else if (plan.processes.isEmpty)
          '$main$overrideArgument'
        else
          for (final process in plan.processes.keys)
            '$main --process $process$overrideArgument',
        if (cacheProbe) '${classpath}LocalCacheProbe',
      ];

  String get summary => [
        if (materials.isNotEmpty) ...[
          '请在工程外准备 UTF-8 properties 文件。下列键只填写受保护文件的路径，测试与运行材料分开保管。',
          for (final entry in materials.entries)
            '- ${entry.key}  ·  ${entry.value}  ·  ${testKeys.contains(entry.key) ? "验证及运行" : "运行"}',
        ],
        if (plan.materialReferences.values
            .any((ref) => ref.field == ServiceMaterialReference.rpcField))
          'Kafka 验证前先按 reports/service-assembly.json 准备主题和各服务的读写权限，核对证书有效期和部署材料到期时间。',
        if (testKeys.isNotEmpty) '完整验证需要可连接的隔离服务。先填齐测试覆盖文件，再替换命令中的路径。',
        if (testKeys.isNotEmpty)
          '先执行 `java tools/CheckTestSettings.java "<测试覆盖文件绝对路径>"`，集中检查缺失的配置键。检查通过后仍需运行真实服务测试。',
        '构建及验证：`$build`。',
        if (cacheProbe)
          '双缓存自检：`${commands.last}`。应分别输出容量、保留条数和 CACHE_ISOLATION_OK。失败请检查容量、过期时间和实例绑定。LOCAL_COMPLETE 仅表示本地执行已完成。',
        '业务入口：在自己的包中实现 ServiceBusiness，通过 ServiceApplication.${plan.network ? "forProcess" : "forLocal"} 注入。受管文件有冲突时，先备份并迁出自定义改动，再恢复受管版本后生成。',
      ].join('\n\n');
}

/// 按装配后的真实消费点列出外部客户端，只展示材料引用键。
extension ServiceExternalClients on ServiceAssemblyPlan {
  List<String> externalClients(String id) {
    String client(String role, String key) =>
        '${processFor(role) ?? "本地进程"} · $role · $key';
    return [
      for (final e in kafkaBrokers.entries)
        if (e.value.id == id)
          client(e.key, materialKey('${e.key}.rpc.credentialsFile')),
      for (final domain in stateDomains)
        if (domain.component == id)
          client(domain.owner,
              materialKey('${domain.owner}.state.credentialsFile')),
      for (final e in nacosDirectDirectories.entries)
        if (e.value.id == id)
          client(e.key, NacosDirectDirectoryPlan.materialKey(e.key)),
      for (final directory in leaseDirectories)
        if (directory.id == id)
          for (final role in [directory.call.source, directory.call.target])
            client(role, directory.clientKey(role)),
      for (final config in csvConfigModules)
        if (config.nacosSource?.backend.id == id)
          client(config.spec.ownerRef, config.materialKey),
      for (final route in logExports)
        if (route.broker.id == id)
          client(route.module.ownerRef, route.materialKey),
      for (final route in logCollectors) ...[
        if (route.broker.id == id)
          client(route.module.ownerRef, route.kafkaMaterialKey),
        if (route.clickhouse?.id == id)
          client(route.module.ownerRef, route.clickhouseMaterialKey),
        if (route.hadoop?.id == id)
          client(route.module.ownerRef, route.hadoopMaterialKey),
      ],
      for (final e in nacosPublications.entries)
        if (e.value.nodeRef == id)
          client(e.key, materialKey('${e.key}.discovery.credentialsFile')),
      for (final c in redisCacheModules)
        if (c.backend.id == id) client(c.spec.ownerRef, c.materialKey),
      for (final c in postgresqlRepositoryModules)
        if (c.backend.id == id) client(c.spec.ownerRef, c.materialKey),
      for (final c in mongoRepositoryModules)
        if (c.backend.id == id) client(c.spec.ownerRef, c.materialKey),
      for (final c in clickHouseViews)
        if (c.backend.id == id) client(c.spec.ownerRef, c.materialKey),
    ];
  }
}
