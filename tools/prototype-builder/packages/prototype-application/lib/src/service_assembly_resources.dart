part of 'service_assembly_plan.dart';

/// 按已选服务收集模块、资源和来源，未消费的设计保留阻断诊断。
extension _AssemblyResources on _AssemblyResolver {
  void _blockUnboundDesign() {
    final architecture = blueprint.architecture;
    final declared = {for (final port in architecture.ports) port.id};
    final bound = [
      for (final call in calls)
        if (call.portLink case final link?) link,
      ...localCacheAccesses.map((access) => access.link),
      ...redisCacheModules.map((cache) => cache.link),
      ...postgresqlRepositoryModules.map((repository) => repository.link),
      ...mongoRepositoryModules.map((repository) => repository.link),
      ...nacosPublications.values.map((publication) => publication.link),
      ...ingress.map((route) => route.link),
      ...messages.map((route) => route.link),
      for (final module in localMetricsModules)
        if (module.observation case final observation?) observation.link,
      ...logExports.map((export) => export.link),
      ...logQueries.map((route) => route.link),
      ...clickHouseViews.map((view) => view.link),
      for (final module in csvConfigModules)
        if (module.nacosSource case final source?) source.link,
      for (final collector in logCollectors) ...[
        collector.collection,
        if (collector.storage case final link?) link,
        if (collector.archive case final link?) link,
      ],
    ];
    final boundLinks = {for (final link in bound) link.object.id};
    final boundPorts = {
      for (final link in bound) ...[link.sourcePortRef, link.targetPortRef],
    };
    final requestModulePorts = {
      for (final call in calls) ...[
        if (call.sourceModuleRef != null) call.portLink!.sourcePortRef,
        if (call.targetModuleRef != null) call.portLink!.targetPortRef,
      ],
      for (final route in ingress)
        if (route.targetModuleRef != null) route.link.targetPortRef,
    };
    final messageModulePorts = {
      for (final route in messages) ...[
        if (route.sourceModuleRef != null) route.link.sourcePortRef,
        if (route.targetModuleRef != null) route.link.targetPortRef,
      ],
    };
    for (final port
        in architecture.ports.where((port) => !boundPorts.contains(port.id))) {
      reject('architecture.ports.${port.id}', '该设计端口尚无运行绑定。',
          code: 'ARCH-PORT-UNBOUND', relatedIds: [port.id, port.ownerRef]);
    }
    for (final module in architecture.moduleInstances) {
      if (module.isPlanningOnly) {
        reject('architecture.moduleInstances.${module.id}.providerRef',
            '规划模块“${module.name}”尚未绑定运行实现。',
            code: ServiceAssemblyPlan.planningModuleDiagnosticCode,
            relatedIds: [module.id, module.ownerRef]);
        if (module.configuration.isNotEmpty) {
          reject('architecture.moduleInstances.${module.id}.configuration',
              '规划模块没有可生效的启动参数。',
              code: ServiceAssemblyPlan.planningModuleDiagnosticCode,
              relatedIds: [module.id, module.ownerRef]);
        }
      }
      if (module.isRequestPortModule &&
          (module.configuration.isNotEmpty ||
              module.portRefs.isEmpty ||
              !module.portRefs.every(requestModulePorts.contains))) {
        reject('architecture.moduleInstances.${module.id}.portRefs',
            '请求端口模块的每个端口都需要明确接通运行请求，配置由关系声明。',
            code: 'ARCH-PORT-UNBOUND',
            relatedIds: [module.id, ...module.portRefs]);
      }
      if (module.isMessagePortModule &&
          (module.configuration.isNotEmpty ||
              module.portRefs.isEmpty ||
              !module.portRefs.every(messageModulePorts.contains))) {
        reject('architecture.moduleInstances.${module.id}.portRefs',
            '消息端口模块的每个端口都需要明确接通单向消息或发布订阅，配置由关系声明。',
            code: 'ARCH-PORT-UNBOUND',
            relatedIds: [module.id, ...module.portRefs]);
      }
      if (module.portRefs.any((id) => !declared.contains(id))) {
        reject('architecture.moduleInstances.${module.id}.portRefs',
            '模块端口清单引用了缺失的设计端口。',
            code: 'ARCH-PORT-UNBOUND', relatedIds: [module.id]);
      }
    }
    for (final link in architecture.links
        .where(ArchitecturePortLink.isDeclared)
        .where((link) => !boundLinks.contains(link.id))) {
      reject('architecture.links.${link.id}', '该端口关系尚无协议和运行装配贡献。',
          code: 'ARCH-PORT-UNBOUND', relatedIds: [link.id, ...link.refs]);
    }
  }

  void _resolveResourceModules() {
    if (blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion) {
      for (final service in services.where((service) => service.role.attributes
          .containsKey(ServiceDesign.localCacheAttribute))) {
        reject('architecture.roles.${service.id}.localCache',
            'schema 2.0.0 使用模块实例，请通过迁移转换旧缓存开关。');
      }
      for (final value in blueprint.configuration.where((value) =>
          LocalCacheModule.fields.containsKey(value.path) || RedisCacheModule.fields.containsKey(value.path) ||
          PostgresqlRepositoryModule.fields.containsKey(value.path) || MongoRepositoryModule.fields.containsKey(value.path) ||
          LocalActorModule.fields.containsKey(value.path) || LocalPeriodicTaskModule.fields.containsKey(value.path) ||
          LocalPeriodicTaskModule.quartzFields.containsKey(value.path) ||
          StartupConfigModule.fields.containsKey(value.path) || LocalMetricsModule.fields.containsKey(value.path) ||
          LocalLogModule.fields.containsKey(value.path) ||
          CsvConfigModule.reloadFields.containsKey(value.path))) {
        final used = value.scope == ScopeKind.role
            ? configurations[value.scopeRef]?.values.containsKey(value.path) ==
                true
            : configurations.values
                .any((config) => config.values.containsKey(value.path));
        if (!used) {
          final label = PostgresqlRepositoryModule.fields.containsKey(value.path) ? 'PostgreSQL '
              : MongoRepositoryModule.fields.containsKey(value.path) ? 'MongoDB '
              : LocalActorModule.fields.containsKey(value.path) ? 'Actor '
              : LocalPeriodicTaskModule.fields.containsKey(value.path) ? '周期维护任务'
              : LocalPeriodicTaskModule.quartzFields.containsKey(value.path) ? 'Quartz 调度'
              : StartupConfigModule.fields.containsKey(value.path) ? '启动文件'
              : LocalMetricsModule.fields.containsKey(value.path) ? '本地指标'
              : LocalLogModule.fields.containsKey(value.path) ? '本地日志'
              : CsvConfigModule.reloadFields.containsKey(value.path) ? 'CSV 配置' : '缓存';
          reject('configuration.${value.path}', '${label}配置没有模块消费者，请检查其作用域。');
        }
      }
    }
    final observations = ServiceMetricObservationPlan.resolve(
      blueprint, {for (final service in services) if (service.remote) service.id}, diagnostics,
    );
    final logExports = ServiceLogExportPlan.resolve(
      blueprint, {for (final service in services) if (service.remote) service.id}, diagnostics,
    );
    logCollectors = ServiceLogCollectionPlan.resolve(
      blueprint, {for (final service in services) if (service.remote) service.id}, diagnostics,
    );
    logQueries = ServiceLogQueryPlan.resolve(blueprint, logCollectors, diagnostics);
    final specs = [...blueprint.architecture.moduleInstances]
      ..sort((left, right) => left.id.compareTo(right.id));
    final frameworkOwners = <(String, String)>{};
    for (final spec in specs) {
      if (spec.isPlanningOnly || spec.isPortModule || spec.isLogCollector) continue;
      if (spec.isClickHouseView) {
        final view = ClickHouseViewModulePlan.resolve(
            blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (view != null) clickHouseViews.add(view);
        continue;
      }
      if (spec.isOtlpTrace || spec.isNacosDiscovery) {
        _validateFrameworkModule(spec, frameworkOwners);
        continue;
      }
      if (RedisCacheModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = RedisCacheModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) redisCacheModules.add(plan);
        continue;
      }
      if (PostgresqlRepositoryModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = PostgresqlRepositoryModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) postgresqlRepositoryModules.add(plan);
        continue;
      }
      if (MongoRepositoryModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = MongoRepositoryModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) mongoRepositoryModules.add(plan);
        continue;
      }
      if (LocalActorModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = LocalActorModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) localActorModules.add(plan);
        continue;
      }
      if (LocalPeriodicTaskModule.matches(spec.definitionRef, spec.providerRef) ||
          LocalPeriodicTaskModule.matchesQuartz(spec.definitionRef, spec.providerRef)) {
        final plan = LocalPeriodicTaskModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) localPeriodicTaskModules.add(plan);
        continue;
      }
      if (StartupConfigModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = StartupConfigModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) startupConfigModules.add(plan);
        continue;
      }
      if (CsvConfigModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = CsvConfigModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) csvConfigModules.add(plan);
        continue;
      }
      if (LocalLogModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = LocalLogModulePlan.resolve(
          blueprint, spec, configurations[spec.ownerRef], diagnostics,
          logExport: logExports[spec.id],
        );
        if (plan != null) localLogModules.add(plan);
        continue;
      }
      if (LocalMetricsModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = LocalMetricsModulePlan.resolve(
          blueprint, spec, configurations[spec.ownerRef], diagnostics,
          observation: observations[spec.id],
        );
        if (plan != null) localMetricsModules.add(plan);
        continue;
      }
      final plan = LocalCacheModulePlan.resolve(
          blueprint, spec, configurations[spec.ownerRef], diagnostics);
      if (plan != null) localCacheModules.add(plan);
    }
    if (localCacheModules.isNotEmpty) modules.add(LocalCacheModule.moduleId);
    if (clickHouseViews.isNotEmpty) modules.add('zero-core');
    if (localActorModules.isNotEmpty) modules.addAll([LocalActorModule.moduleId, 'zero-runtime-bootstrap']);
    if (localPeriodicTaskModules.isNotEmpty) modules.add(LocalPeriodicTaskModule.moduleId);
    if (startupConfigModules.isNotEmpty) modules.add(StartupConfigModule.moduleId);
    if (csvConfigModules.isNotEmpty) {
      try {
        csvConfigSchema = ConfigCsvSchema.fromObjects(blueprint.architecture.configSets);
      } on ProjectGenerationException catch (failure) {
        reject('architecture.configSets', failure.message);
      }
      modules.addAll([CsvConfigModule.moduleId, 'zero-runtime-bootstrap']);
    }
    if (localLogModules.isNotEmpty) modules.add(LocalLogModule.moduleId);
    if (logExports.isNotEmpty || logCollectors.isNotEmpty) modules.add('zero-runtime-bootstrap');
    if (localMetricsModules.isNotEmpty) modules.add(LocalMetricsModule.moduleId);
    if (redisCacheModules.isNotEmpty) modules.addAll([RedisCacheModule.moduleId, 'zero-runtime-bootstrap']);
    if (postgresqlRepositoryModules.isNotEmpty) {
      modules.addAll([PostgresqlRepositoryModule.moduleId, 'zero-runtime-bootstrap']);
    }
    if (mongoRepositoryModules.isNotEmpty) {
      modules.addAll([MongoRepositoryModule.moduleId, 'zero-runtime-bootstrap']);
    }
    final repositoriesByTarget = <(String, String, String), String>{};
    for (final repository in postgresqlRepositoryModules) {
      final target = repository.target;
      final key = (target.endpoint, target.database, target.table);
      final previous = repositoriesByTarget[key];
      if (previous != null) {
        reject('architecture.moduleInstances.${repository.spec.id}.portRefs',
            '同一 PostgreSQL 表只允许一个 Repository 模块拥有。',
            code: PostgresqlRepositoryModulePlan.diagnosticCode,
            relatedIds: [previous, repository.spec.id, repository.backend.id]);
      } else {
        repositoriesByTarget[key] = repository.spec.id;
      }
    }
    final mongoOwners = <(String, String), String>{};
    for (final repository in mongoRepositoryModules) {
      final target = repository.target;
      final previous = mongoOwners.putIfAbsent((target.endpoint, target.database), () => repository.spec.id);
      if (previous != repository.spec.id) {
        reject('architecture.moduleInstances.${repository.spec.id}.portRefs',
            '同一 MongoDB 数据库只允许一个 Repository 模块拥有。',
            code: MongoRepositoryModulePlan.diagnosticCode,
            relatedIds: [previous, repository.spec.id, repository.backend.id]);
      }
    }
  }

  void _sources() {
    if (blueprint.bindings.isEmpty && blueprint.artifacts.isEmpty) return;
    final expected = snapshot().bindings;
    if (blueprint.bindings.length != expected.length ||
        expected.any((binding) =>
            blueprint.bindings
                .where((b) => configCsvSame(b.toJson(), binding.toJson()))
                .length !=
            1)) {
      reject('bindings', '职责已变化或实现绑定不匹配，请显式重新审查来源，不自动替换绑定。');
    }
    if (blueprint.artifacts.length != 1) {
      reject('artifacts', '职责装配需要唯一已审查的仓库源码来源。');
      return;
    }
    final a = blueprint.artifacts.single;
    if (a.id != 'repository.working-tree' ||
        a.kind != SourceKind.local ||
        a.relativeRoot != 'vendor' ||
        a.repositoryId != null ||
        a.url != null ||
        a.ref != null ||
        a.credentialRef != null ||
        a.license != 'MIT' ||
        a.version.isEmpty ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(a.digest) ||
        !configCsvSame(
            a.metadata, {'manifest': 'reports/repository-source.json'})) {
      reject('artifacts', '仓库来源字段无效；必须由实际快照装配，不接收隐式外部依赖。');
    }
  }

  void _validateFrameworkModule(
      ModuleInstanceSpec spec, Set<(String, String)> owners) {
    final role = services.where((service) => service.id == spec.ownerRef)
        .singleOrNull;
    final legacy = spec.isOtlpTrace
        ? ServiceDesign.otlpTraceAttribute
        : ServiceDesign.discoveryAttribute;
    final graph = blueprint.architecture;
    final occupied = [
      blueprint.project.id,
      ...graph.allObjects.map((item) => item.id),
      ...graph.ports.map((item) => item.id),
      ...graph.moduleInstances.map((item) => item.id),
      ...blueprint.requirements.nodes.map((item) => item.id),
      ...blueprint.requirements.acceptanceCases.map((item) => item.id),
    ];
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
        occupied.where((id) => id == spec.id).length != 1 ||
        occupied.where((id) => id == spec.ownerRef).length != 1 ||
        role == null ||
        role.role.attributes.containsKey(legacy) ||
        !owners.add((spec.ownerRef, spec.definitionRef)) ||
        (spec.isOtlpTrace && spec.portRefs.isNotEmpty) ||
        spec.configuration.isNotEmpty ||
        (spec.isOtlpTrace && graph.ports.any((port) => port.ownerRef == spec.id))) {
      final name = spec.isOtlpTrace ? '本机 OTLP 出口' : 'Nacos 发现';
      reject('architecture.moduleInstances.${spec.id}',
          '$name 需要唯一职责、单个实例和职责级参数。请先解决旧开关、重复实例或额外端口和参数。',
          relatedIds: [spec.id, spec.ownerRef]);
    }
  }

  void _service(ServiceDesign service, RuntimeBoundary boundary) {
    final path = 'architecture.roles.${service.id}';
    _fields(path, service.role.attributes, {
      'runtimeLocation',
      'serviceFeatures',
      'stateOwnerFor',
      ServiceDesign.localCacheAttribute,
      ServiceDesign.discoveryAttribute,
      ServiceDesign.otlpTraceAttribute,
      ServiceMaterialReference.attribute,
    });
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$').hasMatch(service.id)) {
      reject(path, '服务稳定标识需要1–96位ASCII字母、数字、点、横线或下划线，首位为字母或数字。');
    }
    // 服务本身提供真实业务扩展入口；附加样例能力不是创建服务器的先决条件。
    if (service.features.isEmpty) modules.add('zero-core');
    if (service.localCache) modules.add('zero-cache');
    if (service.nacosDiscovery) modules.add('zero-discovery-nacos');
    for (final feature in service.features) {
      final contribution = onlineCapabilityContribution(feature);
      modules.addAll(contribution.requiredModules);
      if (contribution.runtimeGap != null) {
        reject('$path.serviceFeatures',
            '${feature.label}属于本轮必做功能，${contribution.runtimeGap}不能生成未接通的入口。');
      }
    }
    if (service.remote &&
        (!boundary.networkRequired ||
            boundary.deployment == ServerDeployment.none)) {
      reject(path, '远端服务需要明确的联网和部署需求，不能从本地玩法自动推导。');
    }
    if (service.remote) {
      modules.addAll(['zero-net', 'zero-runtime-bootstrap']);
      final processes = blueprint.architecture.deployments
          .where(isSimpleServiceProcess)
          .where((d) => deploymentReferencesRole(d, service.id))
          .toList();
      if (processes.length != 1) reject(path, '请将“${service.name}”放入唯一服务进程。');
    }
    final selectedEndpoints = blueprint.architecture.endpoints
        .where((e) => e.attributes['ownerRef'] == service.id)
        .toList();
    endpoints[service.id] = List.unmodifiable(selectedEndpoints);
    if (service.nacosDiscovery) {
      final discoverable = selectedEndpoints.where((endpoint) =>
          const {'tcp', 'websocket'}.contains(endpoint.attributes['transport']));
      if (!service.remote || discoverable.isEmpty) {
        final module = _frameworkModules[
            (service.id, ModuleInstanceSpec.nacosDiscoveryDefinitionRef)];
        reject(module == null
                ? '$path.${ServiceDesign.discoveryAttribute}'
                : 'architecture.moduleInstances.${module.id}',
            'Nacos 发现需要服务器的真实 TCP 或 WebSocket 入口。',
            relatedIds: module == null ? [] : [module.id, service.id]);
      }
      for (final endpoint in discoverable) {
        final bind = endpoint.attributes['bind'];
        final address = bind is Map ? bind['address'] : null;
        if (address is String &&
            !ServiceEndpointSecurity.discoverableAddress(address)) {
          reject('architecture.endpoints.${endpoint.id}.bind.address',
              '发布到 Nacos 的入口需要具体 IP，不能使用通配地址或主机名。');
        }
      }
    }
    if (!service.remote && selectedEndpoints.isNotEmpty)
      reject(path, '本地模块不创建网络监听，请移除其入口或调整运行位置。');
    if (service.features.contains(OnlineCapability.userData)) {
      final owned = blueprint.architecture.dataDomains
          .where((d) =>
              d.attributes['ownerRef'] == service.id &&
              d.attributes['serviceFeature'] == 'userData')
          .toList();
      if (owned.isEmpty) {
        reject(path, '“${service.name}”已选择用户数据，请添加一个私有数据域。可以使用默认内存数据域。',
            code: ServiceAssemblyPlan.missingUserDataDomainDiagnosticCode,
            relatedIds: [service.id]);
      } else if (owned.length > 1) {
        reject('architecture.dataDomains',
            '“${service.name}”有多个私有用户数据域，请在数据域详情核对并保留唯一负责的数据域。',
            relatedIds: owned.map((domain) => domain.id).toList());
      } else {
        domains[service.id] = owned.single;
        final attrs = owned.single.attributes;
        _fields('architecture.dataDomains.${owned.single.id}', attrs, {
          'ownerRef',
          'regionScope',
          'serviceFeature',
          'store',
          'provider',
          'implementationRef',
          'generationMode',
          'componentRef'
        });
        if (attrs['implementationRef'] != 'zero-data-json' ||
            attrs['generationMode'] != 'runtime' ||
            attrs['provider'] != 'bounded-memory' ||
            attrs['regionScope'] != 'process') {
          reject('architecture.dataDomains.${owned.single.id}',
              '该职责的外部数据 provider 尚待接线；不会自动切换到内存。');
        }
        final stores = blueprint.architecture.components
            .where((c) => c.id == attrs['componentRef']);
        if (stores.length != 1 ||
            stores.single.attributes['runtime'] != 'inProcess' ||
            stores.single.attributes['provider'] != 'bounded-memory' ||
            stores.single.attributes['ownerRef'] != service.id ||
            stores.single.attributes['health'] != 'constructed') {
          reject('architecture.dataDomains.${owned.single.id}.componentRef',
              '内存数据必须绑定该服务拥有的进程内 provider，不能忽略外部来源或生命周期声明。');
        } else {
          _fields(
              'architecture.components.${stores.single.id}',
              stores.single.attributes,
              {'runtime', 'health', 'provider', 'ownerRef'});
        }
      }
    }
  }
}
