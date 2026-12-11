import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'local_cache_batch_dialog.dart';
import 'service_csv_schema_dialog.dart';
import 'service_module_move_dialog.dart';

/// 服务属性栏的模块编辑。每次应用交给蓝图和画布现有的历史记录。
class ServiceModuleEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final String serviceId;
  final String? focusedModuleId;
  final ValueChanged<BlueprintDocument> onChanged;

  const ServiceModuleEditor({
    super.key,
    required this.blueprint,
    required this.serviceId,
    this.focusedModuleId,
    required this.onChanged,
  });

  @override
  State<ServiceModuleEditor> createState() => _ServiceModuleEditorState();
}

class _ServiceModuleEditorState extends State<ServiceModuleEditor> {
  static const _editing = ModuleEditing();

  Future<void> _editCsvSchema() async {
    final base = widget.blueprint;
    try {
      final objects = base.architecture.configSets;
      final current = objects.isEmpty ? null : ConfigCsvSchema.fromObjects(objects);
      final canClear = !base.architecture.moduleInstances.any(_isCsvConfig);
      final updated = await showServiceCsvSchemaDialog(context, current, canClear: canClear);
      if (!mounted || updated == null) return;
      widget.onChanged(const ServiceCsvSchemaEditing().apply(widget.blueprint, updated.schema, base: base));
    } on FormatException catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failure.message)));
    } on ProjectGenerationException catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _upgrade() async {
    final base = widget.blueprint;
    var preview = _editing.previewMigration(base);
    final candidate = await showDialog<BlueprintDocument>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('预览蓝图升级至 2.0.0'),
          content: SingleChildScrollView(
            child: Text(
              [
                if (preview.upgraded != null)
                  '保留服务、进程与配置。接受后更新当前编辑副本，请将新版导出到新文件。',
                if (preview.addedKafkaNode case final node?)
                  '为原有 Kafka 调用添加外部节点 $node。连接地址继续由各职责的部署材料提供。',
                for (final entry in preview.cacheIds.entries)
                  '${entry.key} → ${entry.value}',
                for (final diagnostic in preview.diagnostics)
                  diagnostic.explanation,
              ].join('\n'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
            if (preview.needsKafkaNode)
              FilledButton(
                key: const ValueKey('cache-module-preview-kafka-upgrade'),
                onPressed: () => refresh(() {
                  preview = _editing.previewMigration(base, addKafkaNode: true);
                }),
                child: const Text('预览添加 Kafka 节点'),
              ),
            if (preview.upgraded case final upgraded?)
              FilledButton(
                key: const ValueKey('cache-module-accept-upgrade'),
                onPressed: () => Navigator.pop(context, upgraded),
                child: const Text('接受升级'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || candidate == null) return;
    if (identical(base, widget.blueprint)) widget.onChanged(candidate);
  }

  void _apply(BlueprintDocument base, ModuleEdit command) {
    if (!mounted) throw const FormatException('模块属性已关闭。');
    widget.onChanged(_editing.apply(widget.blueprint, command, base: base));
  }

  Future<void> _move(ModuleInstanceSpec module) async {
    final preview =
        await showServiceModuleMoveDialog(context, widget.blueprint, module);
    if (!mounted || preview == null) return;
    try {
      widget.onChanged(preview.accept(widget.blueprint));
    } on FormatException catch (failure) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _configureCacheBatch(
    List<ModuleInstanceSpec> modules,
    String? initialId,
  ) async {
    final preview = await showLocalCacheBatchDialog(
      context,
      widget.blueprint,
      modules,
      initialId: initialId,
    );
    if (!mounted || preview == null) return;
    try {
      widget.onChanged(preview.accept(widget.blueprint));
    } on FormatException catch (failure) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  bool _isCache(ModuleInstanceSpec module) =>
      module.definitionRef == LocalCacheModule.definitionRef &&
      module.providerRef == LocalCacheModule.providerRef;

  bool _canEdit(ModuleInstanceSpec module) =>
      module.isPlanningOnly || module.isPortModule || module.isClickHouseView ||
      _isCache(module) || _isRedisCache(module) ||
      _isPostgresqlRepository(module) || _isMongoRepository(module) || _isLocalActor(module) ||
      _isLocalPeriodicTask(module) || _isQuartzTask(module) ||
      _isStartupConfig(module) || _isLocalMetrics(module) || _isLocalLog(module) || _isCsvConfig(module);

  bool _isRedisCache(ModuleInstanceSpec module) =>
      RedisCacheModule.matches(module.definitionRef, module.providerRef);

  bool _isPostgresqlRepository(ModuleInstanceSpec module) =>
      PostgresqlRepositoryModule.matches(module.definitionRef, module.providerRef);

  bool _isMongoRepository(ModuleInstanceSpec module) =>
      MongoRepositoryModule.matches(module.definitionRef, module.providerRef);

  bool _isLocalActor(ModuleInstanceSpec module) =>
      LocalActorModule.matches(module.definitionRef, module.providerRef);

  bool _isLocalPeriodicTask(ModuleInstanceSpec module) =>
      LocalPeriodicTaskModule.matches(module.definitionRef, module.providerRef);

  bool _isQuartzTask(ModuleInstanceSpec module) =>
      LocalPeriodicTaskModule.matchesQuartz(module.definitionRef, module.providerRef);

  bool _isStartupConfig(ModuleInstanceSpec module) =>
      StartupConfigModule.matches(module.definitionRef, module.providerRef);
  bool _isCsvConfig(ModuleInstanceSpec module) =>
      CsvConfigModule.matches(module.definitionRef, module.providerRef);
  bool _isLocalLog(ModuleInstanceSpec module) =>
      LocalLogModule.matches(module.definitionRef, module.providerRef);
  bool _isLocalMetrics(ModuleInstanceSpec module) =>
      LocalMetricsModule.matches(module.definitionRef, module.providerRef);

  Future<void> _edit({ModuleInstanceSpec? module, _ModuleKind addKind = _ModuleKind.localCache}) {
    final kind = switch (module) {
      null => addKind,
      final module when module.isPlanningOnly || module.isMessagePortModule => _ModuleKind.planning,
      final module when module.isRequestPortModule => _ModuleKind.requestPort,
      final module when module.isLogCollector => _ModuleKind.logCollector,
      final module when module.isClickHouseView => _ModuleKind.clickHouseView,
      final module when _isRedisCache(module) => _ModuleKind.redisCache,
      final module when _isPostgresqlRepository(module) => _ModuleKind.postgresqlRepository,
      final module when _isMongoRepository(module) => _ModuleKind.mongoRepository,
      final module when _isLocalActor(module) => _ModuleKind.localActor,
      final module when _isLocalPeriodicTask(module) => _ModuleKind.localPeriodicTask,
      final module when _isQuartzTask(module) => _ModuleKind.quartzTask,
      final module when _isStartupConfig(module) => _ModuleKind.startupConfig,
      final module when _isCsvConfig(module) =>
        module.providerRef == CsvConfigModule.reloadProviderRef ? _ModuleKind.csvReload : _ModuleKind.csvConfig,
      final module when _isLocalLog(module) => _ModuleKind.localLog,
      final module when _isLocalMetrics(module) => _ModuleKind.localMetrics,
      _ => _ModuleKind.localCache,
    };
    final submit = _submitter(
      widget.blueprint,
      widget.serviceId,
      module,
      kind,
    );
    return showDialog<void>(
      context: context,
      builder: (context) => _ModuleDialog(
        module: module,
        kind: kind,
        onApply: submit,
      ),
    );
  }

  ValueChanged<Map<String, String>> _submitter(
    BlueprintDocument base,
    String owner,
    ModuleInstanceSpec? module,
    _ModuleKind kind,
  ) => (fields) {
    if (module == null) {
      final id = fields['id']!;
      final name = fields['name']!;
      _apply(
        base,
        switch (kind) {
          _ModuleKind.planning => AddPlanningModule(id, ownerRef: owner, name: name),
          _ModuleKind.requestPort => AddRequestPortModule(id, ownerRef: owner, name: name),
          _ModuleKind.localCache => AddCacheModule(id, ownerRef: owner, name: name),
          _ModuleKind.redisCache => AddRedisCacheModule(id, ownerRef: owner, name: name),
          _ModuleKind.postgresqlRepository => AddPostgresqlRepositoryModule(id, ownerRef: owner, name: name),
          _ModuleKind.clickHouseView => AddClickHouseViewModule(id, ownerRef: owner, name: name),
          _ModuleKind.mongoRepository => AddMongoRepositoryModule(id, ownerRef: owner, name: name),
          _ModuleKind.nacosDiscovery => AddNacosDiscoveryModule(id, ownerRef: owner, name: name),
          _ModuleKind.localActor => AddLocalActorModule(id, ownerRef: owner, name: name),
          _ModuleKind.localPeriodicTask => AddLocalPeriodicTaskModule(id, ownerRef: owner, name: name),
          _ModuleKind.quartzTask => AddLocalPeriodicTaskModule(id, ownerRef: owner, name: name, quartz: true),
          _ModuleKind.startupConfig => AddStartupConfigModule(id, ownerRef: owner, name: name),
          _ModuleKind.csvConfig => AddCsvConfigModule(id, ownerRef: owner, name: name),
          _ModuleKind.csvReload => AddCsvConfigModule(id, ownerRef: owner, name: name, reload: true),
          _ModuleKind.localLog => AddLocalLogModule(id, ownerRef: owner, name: name),
          _ModuleKind.logCollector => AddLogCollectorModule(id, ownerRef: owner, name: name),
          _ModuleKind.localMetrics => AddLocalMetricsModule(id, ownerRef: owner, name: name),
        },
      );
      return;
    }
    if (kind.nameOnly) {
      _apply(base, RenamePlanningModule(module.id, name: fields['name']!));
      return;
    }
    final metadata = kind.fields;
    final values = <String, int>{};
    for (final entry in fields.entries) {
      if (entry.value.isEmpty) continue;
      final number = int.tryParse(entry.value);
      if (number == null) {
        throw FormatException(
          '${metadata[entry.key]!.label}需要整数。',
        );
      }
      values[entry.key] = number;
    }
    _apply(base, ConfigureModule(module.id, values));
  };

  @override
  Widget build(BuildContext context) {
    if (widget.blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      return TextButton(
        key: const ValueKey('cache-module-preview-upgrade'),
        onPressed: _upgrade,
        child: const Text('启用模块实例…'),
      );
    }
    final base = widget.blueprint;
    final modules = base.architecture.moduleInstances
        .where(
          (module) =>
              module.ownerRef == widget.serviceId &&
              (widget.focusedModuleId == null ||
                  module.id == widget.focusedModuleId),
        )
        .toList();
    final localCaches = modules.where(_isCache);
    final canAddDiscovery = base.architecture.roles.any((role) =>
        role.id == widget.serviceId &&
        role.attributes['runtimeLocation'] == ServiceRuntimeLocation.server.name &&
        !role.attributes.containsKey(ServiceDesign.discoveryAttribute)) &&
        !modules.any((module) => module.isNacosDiscovery);
    final batchCandidates = localCaches.isEmpty
        ? const <ModuleInstanceSpec>[]
        : base.architecture.moduleInstances.where(_isCache).toList();
    final assembly = modules.any((module) =>
        (_canEdit(module) && !module.isPlanningOnly) || module.isNacosDiscovery)
        ? ServiceAssemblyPlan.resolve(base)
        : null;
    final cachePlans = assembly?.localCacheModules ?? const <LocalCacheModulePlan>[];
    final redisPlans = {
      for (final cache in assembly?.redisCacheModules ?? const <RedisCacheModulePlan>[])
        cache.spec.id: cache,
    };
    final postgresqlPlans = {
      for (final repository in assembly?.postgresqlRepositoryModules ?? const <PostgresqlRepositoryModulePlan>[])
        repository.spec.id: repository,
    };
    final mongoPlans = {
      for (final repository in assembly?.mongoRepositoryModules ?? const <MongoRepositoryModulePlan>[])
        repository.spec.id: repository,
    };
    final clickHouseViews = {
      for (final view in assembly?.clickHouseViews ?? const <ClickHouseViewModulePlan>[])
        view.spec.id: '${view.view.database}.${view.view.name}',
    };
    final actorPlans = {
      for (final actor in assembly?.localActorModules ?? const <LocalActorModulePlan>[])
        actor.spec.id: actor,
    };
    final periodicPlans = {
      for (final task in assembly?.localPeriodicTaskModules ?? const <LocalPeriodicTaskModulePlan>[])
        task.spec.id: task,
    };
    final startupConfigs = {
      for (final config in assembly?.startupConfigModules ?? const <StartupConfigModulePlan>[])
        config.spec.id: config,
    };
    final csvConfig = {
      for (final config in assembly?.csvConfigModules ?? const <CsvConfigModulePlan>[])
        config.spec.id: config,
    };
    final localLog = {
      for (final config in assembly?.localLogModules ?? const <LocalLogModulePlan>[])
        config.spec.id: config,
    };
    final localMetrics = {
      for (final config in assembly?.localMetricsModules ?? const <LocalMetricsModulePlan>[])
        config.spec.id: config,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final module in modules)
          ListTile(
            key: ValueKey('module:${module.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(module.name),
            subtitle: Text(
              [
                module.id,
                if (module.isPlanningOnly)
                  '规划模块 · 待绑定运行实现'
                else if (module.isRequestPortModule)
                  '请求端口模块 · ${module.portRefs.length} 个端口'
                else if (module.isMessagePortModule)
                  '消息端口模块 · ${module.portRefs.length} 个端口'
                else if (_isRedisCache(module))
                  'Redis 缓存 · ${redisPlans[module.id]?.endpoint ?? '待绑定后端'}'
                else if (_isPostgresqlRepository(module))
                  'PostgreSQL Repository · ${postgresqlPlans[module.id]?.target.database ?? '待绑定后端'}'
                else if (_isMongoRepository(module))
                  'MongoDB Repository · ${mongoPlans[module.id]?.target.database ?? '待绑定后端'}'
                else if (module.isClickHouseView)
                  'ClickHouse 只读视图 · ${clickHouseViews[module.id] ?? '待绑定视图'}'
                else if (_isLocalActor(module))
                  '本地 Actor · 同一 Lane 串行'
                else if (_isLocalPeriodicTask(module))
                  '周期维护任务 · 业务工厂绑定动作'
                else if (_isQuartzTask(module))
                  'Quartz 调度 · UTC · 业务工厂绑定动作'
                else if (_isStartupConfig(module))
                  '启动配置 · 工程外 properties 文件'
                else if (_isCsvConfig(module))
                  switch (csvConfig[module.id]?.nacosSource) {
                    final source? => 'CSV 热重载 · Nacos ${source.selection.groupName}/${source.selection.dataId}',
                    null => module.providerRef == CsvConfigModule.reloadProviderRef
                        ? 'CSV 热重载 · 整包版本'
                        : 'CSV 启动表 · 强类型 CSV 目录',
                  }
                else if (_isLocalLog(module))
                  '本地日志 · 有界记录历史'
                else if (_isLocalMetrics(module))
                  '本地指标 · 有界样本历史'
                else if (module.isOtlpTrace)
                  '本机 OTLP 出口 · 使用所属职责的调用链参数'
                else if (module.isNacosDiscovery)
                  'Nacos 发现 · ${assembly?.nacosPublications[module.ownerRef]?.nodeRef ?? '目标来自部署材料'}'
                else if (!_isCache(module))
                  '模块类型或实现待核对',
                for (final cache in cachePlans.where(
                  (item) => item.spec.id == module.id,
                ))
                  for (final value in cache.configuration.values)
                    '${value.parameter.label} ${value.value}${value.parameter.unit ?? ''} · '
                        '${value.sourceChain.join(' → ')}',
                if (redisPlans[module.id] case final cache?)
                  for (final value in cache.configuration.values)
                    '${value.parameter.label} ${value.value}${value.parameter.unit ?? ''} · '
                        '${value.sourceChain.join(' → ')}',
                if (postgresqlPlans[module.id] case final repository?)
                  for (final value in repository.configuration.values)
                    '${value.parameter.label} ${value.value}${value.parameter.unit ?? ''} · '
                        '${value.sourceChain.join(' → ')}',
                if (mongoPlans[module.id] case final repository?)
                  for (final value in repository.configuration.values)
                    '${value.parameter.label} ${value.value}${value.parameter.unit ?? ''} · '
                        '${value.sourceChain.join(' → ')}',
                if (actorPlans[module.id] case final actor?)
                  for (final value in actor.configuration.values)
                    '${value.parameter.label} ${value.value}${value.parameter.unit ?? ''} · '
                        '${value.sourceChain.join(' → ')}',
                if (periodicPlans[module.id] case final task?)
                  for (final value in task.configuration.values)
                    '${value.parameter.label} ${value.value}${value.parameter.unit ?? ''} · '
                        '${value.sourceChain.join(' → ')}',
                if (startupConfigs[module.id] case final config?)
                  for (final value in config.configuration.values)
                    '${value.parameter.label} ${value.value}${value.parameter.unit ?? ''} · '
                        '${value.sourceChain.join(' → ')}',
                if (csvConfig[module.id] case final config?)
                  for (final value in config.configuration.values)
                    '${value.parameter.label} ${value.value}${value.parameter.unit ?? ''} · '
                        '${value.sourceChain.join(' → ')}',
                if (localLog[module.id] case final config?)
                  for (final value in config.configuration.values)
                    '${value.parameter.label} ${value.value}${value.parameter.unit ?? ''} · '
                        '${value.sourceChain.join(' → ')}',
                if (localMetrics[module.id] case final config?)
                  for (final value in config.configuration.values)
                    '${value.parameter.label} ${value.value}${value.parameter.unit ?? ''} · '
                        '${value.sourceChain.join(' → ')}',
              ].join('\n'),
            ),
            onTap: _canEdit(module) ? () => _edit(module: module) : null,
            trailing: IconButton(
              key: ValueKey('remove-module:${module.id}'),
              tooltip: '移除 ${module.name}',
              icon: const Icon(Icons.delete_outline),
              onPressed: () {
                try {
                  _apply(base, RemoveModule(module.id));
                } on FormatException catch (failure) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(failure.message)));
                }
              },
            ),
          ),
        if (widget.focusedModuleId != null &&
            modules.length == 1 &&
            _canEdit(modules.single))
          OutlinedButton.icon(
            key: ValueKey('configure-module:${modules.single.id}'),
            onPressed: () => _edit(module: modules.single),
            icon: const Icon(Icons.tune),
            label: Text(modules.single.isPlanningOnly ||
                    modules.single.isPortModule ||
                    modules.single.isClickHouseView ? '改名' : '配置模块'),
          ),
        if (widget.focusedModuleId != null &&
            modules.length == 1 &&
            ModuleOwnerMove.supports(modules.single) &&
            base.architecture.roles.any((role) =>
                role.id != widget.serviceId &&
                role.attributes.containsKey('runtimeLocation')))
          OutlinedButton.icon(
            key: ValueKey('move-module:${modules.single.id}'),
            onPressed: () => _move(modules.single),
            icon: const Icon(Icons.drive_file_move_outlined),
            label: const Text('移动到其他职责'),
          ),
        if (batchCandidates.length > 1)
          OutlinedButton.icon(
            key: ValueKey(
              'configure-cache-batch:${widget.focusedModuleId ?? widget.serviceId}',
            ),
            onPressed: () => _configureCacheBatch(
              batchCandidates,
              localCaches.length == 1 ? localCaches.single.id : null,
            ),
            icon: const Icon(Icons.tune),
            label: const Text('批量配置本地缓存'),
          ),
        if (widget.focusedModuleId != null &&
            modules.length == 1 &&
            modules.single.isPlanningOnly)
          for (final (key, label, command) in [
            ('request', '绑定为请求端口模块', BindRequestPortModule(modules.single.id)),
            ('message', '绑定为消息端口模块', BindMessagePortModule(modules.single.id)),
          ])
            OutlinedButton.icon(
              key: ValueKey('bind-$key-port-module:${modules.single.id}'),
              onPressed: () {
                try {
                  _apply(base, command);
                } on FormatException catch (failure) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(failure.message)));
                }
              },
              icon: const Icon(Icons.link),
              label: Text(label),
            ),
        if (widget.focusedModuleId == null && canAddDiscovery)
          OutlinedButton.icon(
            key: ValueKey('add-nacos-discovery-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.nacosDiscovery),
            icon: const Icon(Icons.add),
            label: const Text('添加 Nacos 发现'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-local-metrics-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.localMetrics),
            icon: const Icon(Icons.add),
            label: const Text('添加本地指标'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-local-log-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.localLog),
            icon: const Icon(Icons.add),
            label: const Text('添加本地日志'),
          ),
        if (widget.focusedModuleId == null && assembly?.services.any((service) =>
            service.id == widget.serviceId && service.remote) == true)
          OutlinedButton.icon(
            key: ValueKey('add-log-collector-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.logCollector),
            icon: const Icon(Icons.add),
            label: const Text('添加日志采集'),
          ),
        if (widget.focusedModuleId == null ||
            modules.length == 1 && _isCsvConfig(modules.single))
          OutlinedButton.icon(
            key: ValueKey('edit-service-csv-schema:${widget.serviceId}'),
            onPressed: _editCsvSchema,
            icon: const Icon(Icons.table_view),
            label: const Text('编辑 CSV 表结构'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-csv-reload-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.csvReload),
            icon: const Icon(Icons.refresh),
            label: const Text('添加 CSV 热重载'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-csv-config-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.csvConfig),
            icon: const Icon(Icons.add),
            label: const Text('添加CSV 启动表'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-startup-config-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.startupConfig),
            icon: const Icon(Icons.add),
            label: const Text('添加启动配置'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-quartz-task-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.quartzTask),
            icon: const Icon(Icons.schedule),
            label: const Text('添加 Quartz 调度'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-local-periodic-task-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.localPeriodicTask),
            icon: const Icon(Icons.add),
            label: const Text('添加周期维护任务'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-local-actor-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.localActor),
            icon: const Icon(Icons.add),
            label: const Text('添加本地 Actor'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-mongo-repository-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.mongoRepository),
            icon: const Icon(Icons.add),
            label: const Text('添加 MongoDB Repository'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-clickhouse-view-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.clickHouseView),
            icon: const Icon(Icons.add),
            label: const Text('添加 ClickHouse 只读视图'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-postgresql-repository-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.postgresqlRepository),
            icon: const Icon(Icons.add),
            label: const Text('添加 PostgreSQL Repository'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-redis-cache-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.redisCache),
            icon: const Icon(Icons.add),
            label: const Text('添加 Redis 缓存'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-cache-module:${widget.serviceId}'),
            onPressed: () => _edit(),
            icon: const Icon(Icons.add),
            label: const Text('添加本地缓存'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-request-port-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.requestPort),
            icon: const Icon(Icons.add),
            label: const Text('添加请求端口模块'),
          ),
        if (widget.focusedModuleId == null)
          OutlinedButton.icon(
            key: ValueKey('add-planning-module:${widget.serviceId}'),
            onPressed: () => _edit(addKind: _ModuleKind.planning),
            icon: const Icon(Icons.add),
            label: const Text('添加规划模块'),
          ),
      ],
    );
  }
}

enum _ModuleKind {
  localCache('本地缓存'),
  redisCache('Redis 缓存'),
  postgresqlRepository('PostgreSQL Repository'),
  clickHouseView('ClickHouse 只读视图'),
  mongoRepository('MongoDB Repository'),
  nacosDiscovery('Nacos 发现'),
  localActor('本地 Actor'),
  localPeriodicTask('周期维护任务'),
  quartzTask('Quartz 调度'),
  startupConfig('启动配置'),
  csvConfig('CSV 启动表'),
  csvReload('CSV 热重载'),
  localLog('本地日志'),
  logCollector('日志采集'),
  localMetrics('本地指标'),
  planning('规划模块'),
  requestPort('请求端口模块');

  const _ModuleKind(this.label);
  final String label;
  bool get nameOnly => this == planning || this == requestPort ||
      this == logCollector || this == nacosDiscovery || this == clickHouseView;

  Map<String, ServiceRuntimeParameter> get fields => switch (this) {
    localCache => LocalCacheModule.fields,
    redisCache => RedisCacheModule.fields,
    postgresqlRepository => PostgresqlRepositoryModule.fields,
    mongoRepository => MongoRepositoryModule.fields,
    localActor => LocalActorModule.fields,
    localPeriodicTask => LocalPeriodicTaskModule.fields,
    quartzTask => LocalPeriodicTaskModule.quartzFields,
    startupConfig => StartupConfigModule.fields,
    csvConfig => CsvConfigModule.fields,
    csvReload => CsvConfigModule.reloadFields,
    localLog => LocalLogModule.fields,
    localMetrics => LocalMetricsModule.fields,
    planning || requestPort || logCollector || nacosDiscovery || clickHouseView => const {},
  };
}

class _ModuleDialog extends StatefulWidget {
  final ModuleInstanceSpec? module;
  final _ModuleKind kind;
  final ValueChanged<Map<String, String>> onApply;

  const _ModuleDialog({
    required this.module,
    required this.kind,
    required this.onApply,
  });

  @override
  State<_ModuleDialog> createState() => _ModuleDialogState();
}

class _ModuleDialogState extends State<_ModuleDialog> {
  final _form = GlobalKey<FormState>();
  final _values = <String, String>{};
  String _query = '';
  String? _error;

  void _save() {
    _form.currentState!.save();
    try {
      widget.onApply(_values);
      Navigator.pop(context);
    } on FormatException catch (failure) {
      setState(() => _error = failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final module = widget.module;
    final nameOnly = widget.kind.nameOnly;
    final title = switch ((module, nameOnly)) {
      (null, _) => '添加${switch (widget.kind) {
        _ModuleKind.localCache || _ModuleKind.localActor || _ModuleKind.localPeriodicTask || _ModuleKind.startupConfig || _ModuleKind.localMetrics || _ModuleKind.localLog || _ModuleKind.csvConfig || _ModuleKind.planning || _ModuleKind.requestPort => '',
        _ => ' ',
      }}${widget.kind.label}',
      (final module?, true) => '改名 ${module.name}',
      (final module?, false) => '配置 ${module.name}',
    };
    return AlertDialog(
      title: Text(title),
      content: Form(
        key: _form,
        child: SingleChildScrollView(
          child: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (module == null)
                  _field(
                    'id',
                    '稳定 ID',
                    '',
                    helper: nameOnly
                        ? '例如 web-gateway'
                        : '例如 cache-fast',
                  ),
                if (module == null || nameOnly)
                  _field('name', '显示名称', module?.name ?? '')
                else ...[
                  if (widget.kind.fields.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TextField(
                        key: ValueKey('module-field-search:${module.id}'),
                        decoration: const InputDecoration(
                          labelText: '按名称或路径搜索',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onChanged: (text) => setState(
                          () => _query = text.trim().toLowerCase(),
                        ),
                      ),
                    ),
                  for (final field in widget.kind.fields.values)
                    Visibility(
                      maintainState: true,
                      visible: field.label.toLowerCase().contains(_query) ||
                          field.path.toLowerCase().contains(_query),
                      child: _field(
                        field.path,
                        field.label,
                        module.configuration[field.path]?.toString() ?? '',
                        helper: widget.kind == _ModuleKind.quartzTask
                            ? '${field.valueDescription}，留空继承。 ${field.description}'
                            : '${field.valueDescription}，留空继承。',
                        integer: true,
                      ),
                    ),
                ],
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: ValueKey(switch (widget.kind) {
            _ModuleKind.planning => 'planning-module-save',
            _ModuleKind.requestPort => 'request-port-module-save',
            _ModuleKind.logCollector => 'log-collector-module-save',
            _ModuleKind.nacosDiscovery => 'nacos-discovery-module-save',
            _ => 'cache-module-save',
          }),
          onPressed: _save,
          child: const Text('应用'),
        ),
      ],
    );
  }

  Widget _field(
    String id,
    String label,
    String initial, {
    String? helper,
    bool integer = false,
  }) => TextFormField(
    key: ValueKey('field:${widget.module?.id ?? 'new'}:$id'),
    initialValue: initial,
    keyboardType: integer ? TextInputType.number : TextInputType.text,
    decoration: InputDecoration(labelText: label, helperText: helper),
    onSaved: (value) => _values[id] = value?.trim() ?? '',
  );
}
