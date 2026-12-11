import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'local_cache_module_plan.dart';
import 'project_generation.dart';
import 'service_assembly_plan.dart';
import 'service_configuration.dart';
import 'service_kafka_editing.dart';
import 'service_source_review.dart';

/// 升级预览持有副本和 ID 映射。接受后由调用方另存，原输入不变。
class ModuleMigrationPreview {
  final BlueprintDocument? upgraded;
  final Map<String, String> cacheIds;
  final List<Diagnostic> diagnostics;
  final bool needsKafkaNode;
  final String? addedKafkaNode;

  ModuleMigrationPreview._(
    this.upgraded,
    Map<String, String> ids,
    Iterable<Diagnostic> issues, {
    this.needsKafkaNode = false,
    this.addedKafkaNode,
  })  : cacheIds = Map.unmodifiable(ids),
        diagnostics = List.unmodifiable(issues);
}

class ModuleEditing {
  const ModuleEditing();

  ModuleMigrationPreview previewMigration(BlueprintDocument source,
      {bool addKafkaNode = false}) {
    if (source.schemaVersion == ModuleInstanceSpec.schemaVersion) {
      return ModuleMigrationPreview._(source, const {}, const []);
    }
    final sourcePlan = ServiceAssemblyPlan.resolve(source);
    if (!const {'1.0.0', '1.1.0', '1.2.0'}.contains(source.schemaVersion) ||
        !source.extensions.containsKey(RuntimeBoundary.extensionKey) ||
        source.architecture.moduleInstances.isNotEmpty ||
        source.architecture.ports.isNotEmpty ||
        sourcePlan.services.isEmpty ||
        sourcePlan.services.any((service) => service.features.isNotEmpty) ||
        source.architecture.dataDomains.isNotEmpty) {
      return ModuleMigrationPreview._(null, const {}, [
        _migrationIssue('旧业务能力、状态域或未识别的模块结构需要单独审查。'),
      ]);
    }
    final knownCalls = {
      for (final call in sourcePlan.calls)
        if (call.semantics == ServiceOperationSemantics.readOnly &&
            call.stateDomainRef == null)
          call.id: call,
    };
    final unknown = source.architecture.links
        .where((link) => !knownCalls.containsKey(link.id))
        .map((link) => link.id)
        .toList();
    if (unknown.isNotEmpty) {
      return ModuleMigrationPreview._(null, const {}, [
        _migrationIssue('请选择可审阅的只读调用。旧连线的未知操作、状态及规划语义需单独确认。', unknown),
      ]);
    }
    final unboundKafka = knownCalls.values
        .where((call) => call.transport == ServiceCallTransport.kafka && call.brokerRef == null)
        .map((call) => call.id)
        .toSet();
    if (unboundKafka.isNotEmpty && !addKafkaNode) {
      return ModuleMigrationPreview._(null, const {}, [
        _migrationIssue('旧 Kafka 调用缺少图上的节点。可明确添加一个外部 Kafka 节点，再预览升级。', unboundKafka.toList()),
      ], needsKafkaNode: true);
    }
    var prepared = source;
    String? addedKafkaNode;
    if (unboundKafka.isNotEmpty) {
      prepared = const ServiceKafkaEditing().add(source);
      addedKafkaNode = prepared.architecture.components.last.id;
    }
    final json = prepared.toJson();
    final architecture = json['architecture'] as Map<String, dynamic>;
    if (addedKafkaNode != null) {
      architecture['links'] = source.architecture.links.map((link) =>
          (unboundKafka.contains(link.id)
              ? link.copyWith(
                  refs: [...link.refs, addedKafkaNode!],
                  attributes: {...link.attributes, 'brokerRef': addedKafkaNode})
              : link).toJson()).toList();
    }
    final plan = _migrationPlan(BlueprintDocument.fromJson(json));
    if (!plan.valid) {
      return ModuleMigrationPreview._(null, const {}, plan.diagnostics);
    }
    final occupied = {
      source.project.id,
      ...prepared.architecture.allObjects.map((object) => object.id),
    };
    final ids = <String, String>{};
    final modules = <ModuleInstanceSpec>[];
    for (final service
        in plan.services.where((service) => service.localCache)) {
      final id = '${service.id}.local-cache';
      if (!ModuleInstanceSpec.isValidId(id) || !occupied.add(id)) {
        return ModuleMigrationPreview._(null, ids, [
          _migrationIssue('旧服务派生的缓存 ID 无效或与既有对象冲突。', [service.id, id]),
        ]);
      }
      ids[service.id] = id;
      modules.add(_cache(id, '本地缓存', service.id));
    }
    architecture['roles'] = source.architecture.roles.map((role) {
      final attributes = {...role.attributes}
        ..remove(ServiceDesign.localCacheAttribute);
      return role.copyWith(attributes: attributes).toJson();
    }).toList();
    json['schemaVersion'] = ModuleInstanceSpec.schemaVersion;
    architecture['moduleInstances'] =
        modules.map((spec) => spec.toJson()).toList();
    final upgraded = BlueprintDocument.fromJson(json);
    final result = _migrationPlan(upgraded);
    return ModuleMigrationPreview._(
        result.valid ? upgraded : null, ids, result.diagnostics,
        addedKafkaNode: addedKafkaNode);
  }

  ServiceAssemblyPlan _migrationPlan(BlueprintDocument document) {
    final actual = ServiceAssemblyPlan.resolve(document);
    if (!actual.diagnostics.any((issue) => issue.path == 'bindings')) return actual;
    try {
      // 仅在预检副本移开已识别的旧绑定，保留输出原锁供用户重新审查。
      return ServiceAssemblyPlan.resolve(const ServiceSourceReviewPreparation().unbound(document));
    } on ProjectGenerationException {
      return actual;
    }
  }

  /// 编辑命令在调用方当前的不可变快照上运行。过期编辑整体拒绝。
  BlueprintDocument apply(
    BlueprintDocument current,
    ModuleEdit command, {
    required BlueprintDocument base,
  }) {
    if (!identical(current, base)) {
      throw const FormatException('设计已变化，请重新打开模块编辑。');
    }
    if (current.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      throw const FormatException('请先预览并接受 schema 2.0.0 升级。');
    }
    final modules = [...current.architecture.moduleInstances];
    final index = modules.indexWhere((module) => module.id == command.id);
    if (index >= 0 &&
        modules.lastIndexWhere((module) => module.id == command.id) != index) {
      throw const FormatException('请选择唯一的模块 ID。');
    }
    final ModuleInstanceSpec? changed;
    switch (command) {
      case AddCacheModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = _cache(command.id, command.name, command.ownerRef);
        modules.add(changed);
      case AddNacosDiscoveryModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: ModuleInstanceSpec.nacosDiscoveryDefinitionRef,
          providerRef: ModuleInstanceSpec.nacosDiscoveryProviderRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddClickHouseViewModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: ModuleInstanceSpec.clickHouseViewDefinitionRef,
          providerRef: ModuleInstanceSpec.clickHouseViewProviderRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddRedisCacheModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: RedisCacheModule.definitionRef,
          providerRef: RedisCacheModule.providerRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddPostgresqlRepositoryModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: PostgresqlRepositoryModule.definitionRef,
          providerRef: PostgresqlRepositoryModule.providerRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddMongoRepositoryModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: MongoRepositoryModule.definitionRef,
          providerRef: MongoRepositoryModule.providerRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddLocalActorModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: LocalActorModule.definitionRef,
          providerRef: LocalActorModule.providerRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddLocalPeriodicTaskModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: LocalPeriodicTaskModule.definitionRef,
          providerRef: command.quartz
              ? LocalPeriodicTaskModule.quartzProviderRef
              : LocalPeriodicTaskModule.providerRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddStartupConfigModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: StartupConfigModule.definitionRef,
          providerRef: StartupConfigModule.providerRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddCsvConfigModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: CsvConfigModule.definitionRef,
          providerRef: command.reload ? CsvConfigModule.reloadProviderRef : CsvConfigModule.providerRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddLocalLogModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: LocalLogModule.definitionRef,
          providerRef: LocalLogModule.providerRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddLogCollectorModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: ModuleInstanceSpec.logCollectorDefinitionRef,
          providerRef: ModuleInstanceSpec.logCollectorProviderRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddLocalMetricsModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: LocalMetricsModule.definitionRef,
          providerRef: LocalMetricsModule.providerRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddPlanningModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: ModuleInstanceSpec.planningDefinitionRef,
          providerRef: ModuleInstanceSpec.planningProviderRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case AddRequestPortModule():
        if (index >= 0) throw const FormatException('模块 ID 已存在。');
        changed = ModuleInstanceSpec(
          id: command.id,
          name: command.name.trim(),
          definitionRef: ModuleInstanceSpec.requestPortDefinitionRef,
          providerRef: ModuleInstanceSpec.requestPortProviderRef,
          ownerRef: command.ownerRef,
        );
        modules.add(changed);
      case BindRequestPortModule():
        if (index < 0) throw const FormatException('要绑定的模块已不存在。');
        changed = modules[index].bindRequestPorts();
        modules[index] = changed;
      case BindMessagePortModule():
        if (index < 0) throw const FormatException('要绑定的模块已不存在。');
        changed = modules[index].bindMessagePorts();
        modules[index] = changed;
      case RenamePlanningModule():
        if (index < 0 ||
            !(modules[index].isPlanningOnly || modules[index].isPortModule ||
                modules[index].isLogCollector || modules[index].isClickHouseView)) {
          throw const FormatException('请选择要改名的规划或端口模块。');
        }
        changed = modules[index].withName(command.name.trim());
        modules[index] = changed;
      case ConfigureModule():
        if (index < 0) throw const FormatException('要配置的模块已不存在。');
        if (modules[index].isOtlpTrace || modules[index].isNacosDiscovery) {
          throw const FormatException('该模块使用所属职责的启动参数。');
        }
        if (modules[index].isPlanningOnly || modules[index].isPortModule ||
            modules[index].isLogCollector || modules[index].isClickHouseView) {
          throw const FormatException('该模块没有独立启动参数，请编辑其端口关系。');
        }
        changed = modules[index].withConfiguration(command.values);
        modules[index] = changed;
      case RemoveModule():
        if (index < 0) throw const FormatException('要移除的模块已不存在。');
        if (_referenced(current, command.id)) {
          throw const FormatException('模块仍被架构对象或其他模块引用，请先解除引用。');
        }
        modules.removeAt(index);
        changed = null;
    }
    final json = current.toJson();
    (json['architecture'] as Map<String, dynamic>)['moduleInstances'] =
        modules.map((module) => module.toJson()).toList();
    final next = BlueprintDocument.fromJson(json);
    if (changed != null) _validateEdit(next, changed);
    return next;
  }

  void _validateEdit(BlueprintDocument next, ModuleInstanceSpec changed) {
    final roles = next.architecture.roles
        .where((role) => role.id == changed.ownerRef)
        .toList();
    final service = roles.length == 1 ? ServiceDesign.read(roles.single) : null;
    final (startupFields, label) = switch ((changed.definitionRef, changed.providerRef)) {
      (RedisCacheModule.definitionRef, RedisCacheModule.providerRef) => (RedisCacheModule.fields, 'Redis 缓存'),
      (PostgresqlRepositoryModule.definitionRef, PostgresqlRepositoryModule.providerRef) =>
        (PostgresqlRepositoryModule.fields, 'PostgreSQL Repository'),
      (MongoRepositoryModule.definitionRef, MongoRepositoryModule.providerRef) => (MongoRepositoryModule.fields, 'MongoDB Repository'),
      (LocalActorModule.definitionRef, LocalActorModule.providerRef) => (LocalActorModule.fields, '本地 Actor'),
      (LocalPeriodicTaskModule.definitionRef, LocalPeriodicTaskModule.providerRef) =>
        (LocalPeriodicTaskModule.fields, '周期维护任务'),
      (LocalPeriodicTaskModule.definitionRef, LocalPeriodicTaskModule.quartzProviderRef) =>
        (LocalPeriodicTaskModule.quartzFields, 'Quartz 调度'),
      (StartupConfigModule.definitionRef, StartupConfigModule.providerRef) => (StartupConfigModule.fields, '启动配置'),
      (CsvConfigModule.definitionRef, CsvConfigModule.providerRef) => (CsvConfigModule.fields, 'CSV 启动表'),
      (CsvConfigModule.definitionRef, CsvConfigModule.reloadProviderRef) =>
        (CsvConfigModule.reloadFields, 'CSV 热重载'),
      (LocalLogModule.definitionRef, LocalLogModule.providerRef) => (LocalLogModule.fields, '本地日志'),
      (LocalMetricsModule.definitionRef, LocalMetricsModule.providerRef) => (LocalMetricsModule.fields, '本地指标'),
      _ => (null, changed.isNacosDiscovery ? 'Nacos 发现' : changed.isMessagePortModule ? '消息端口' :
          changed.isRequestPortModule ? '请求端口' : changed.isClickHouseView ? 'ClickHouse 只读视图' : '规划'),
    };
    if (changed.isPlanningOnly || changed.isPortModule || changed.isLogCollector ||
        changed.isNacosDiscovery || changed.isClickHouseView || startupFields != null) {
      final graph = next.architecture;
      final otherIds = [
        next.project.id,
        ...graph.allObjects.map((object) => object.id),
        ...graph.ports.map((port) => port.id),
        ...next.requirements.nodes.map((node) => node.id),
        ...next.requirements.acceptanceCases.map((item) => item.id),
      ];
      if (otherIds.contains(changed.id)) {
        throw const FormatException('模块 ID 与既有对象冲突。');
      }
      if (service == null ||
          otherIds.where((id) => id == changed.ownerRef).length != 1 ||
          graph.moduleInstances
              .any((module) => module.id == changed.ownerRef)) {
        throw FormatException('${label}模块需要唯一、已声明职责的服务作为 owner。');
      }
      if (changed.definitionRef == CsvConfigModule.definitionRef &&
          changed.providerRef == CsvConfigModule.providerRef && service.remote) {
        throw const FormatException('CSV 启动表模块需要本地职责。');
      }
      if (changed.isLogCollector && !service.remote) {
        throw const FormatException('日志采集模块需要在线职责。');
      }
      if (changed.isNacosDiscovery && (!service.remote ||
          service.role.attributes.containsKey(ServiceDesign.discoveryAttribute) ||
          graph.moduleInstances.any((module) => module.id != changed.id &&
              module.ownerRef == changed.ownerRef && module.isNacosDiscovery))) {
        throw const FormatException('Nacos 发现需要在线职责，且每个职责只能使用一个发现模块或旧声明。');
      }
      if (startupFields == null && changed.configuration.isNotEmpty) {
        throw const FormatException('该模块没有可生效的启动参数。');
      }
      if (startupFields != null) {
        for (final entry in changed.configuration.entries) {
          final field = startupFields[entry.key];
          if (field == null) {
            throw FormatException('未知 ${label}模块参数。');
          }
          if (!field.accepts(entry.value)) {
            throw FormatException('${field.label}需要${field.valueDescription}。');
          }
          if (next.configuration.any((value) => value.path == entry.key && !value.allowOverride &&
              (value.scope == ScopeKind.project || (value.scope == ScopeKind.role && value.scopeRef == changed.ownerRef)))) {
            throw FormatException('${field.label}的上级配置禁止覆盖。');
          }
        }
      }
      return;
    }
    final inherited = service == null
        ? null
        : const ServiceConfigurationResolver().resolve(next, service);
    final issues = <Diagnostic>[];
    LocalCacheModulePlan.resolve(next, changed, inherited, issues);
    if (issues.isNotEmpty) throw FormatException(issues.first.explanation);
  }
}

ModuleInstanceSpec _cache(String id, String name, String ownerRef) =>
    ModuleInstanceSpec(
      id: id,
      name: name,
      definitionRef: LocalCacheModule.definitionRef,
      providerRef: LocalCacheModule.providerRef,
      ownerRef: ownerRef,
    );

Diagnostic _migrationIssue(String message, [List<String> ids = const []]) =>
    Diagnostic(
      code: 'MODULE-MIGRATION-01',
      severity: DiagnosticSeverity.error,
      path: 'architecture.moduleInstances',
      relatedIds: ids,
      explanation: message,
      blocking: true,
    );

bool _referenced(BlueprintDocument current, String id) {
  bool contains(Object? value) => switch (value) {
        List() => value.any(contains),
        Map() => value.values.any(contains),
        _ => value == id,
      };
  return current.architecture.ports.any((port) => port.ownerRef == id) ||
      current.architecture.allObjects.any((object) =>
          object.refs.contains(id) ||
          object.scopeRef == id ||
          contains(object.attributes)) ||
      current.architecture.moduleInstances.any((module) =>
          module.id != id &&
          (module.ownerRef == id || module.portRefs.contains(id))) ||
      current.configuration.any((value) => value.scopeRef == id);
}

sealed class ModuleEdit {
  final String id;
  const ModuleEdit(this.id);
}

class AddCacheModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddCacheModule(super.id, {required this.ownerRef, required this.name});
}

class AddNacosDiscoveryModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddNacosDiscoveryModule(super.id, {required this.ownerRef, required this.name});
}

class AddClickHouseViewModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddClickHouseViewModule(super.id, {required this.ownerRef, required this.name});
}

class AddRedisCacheModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddRedisCacheModule(super.id, {required this.ownerRef, required this.name});
}

class AddPostgresqlRepositoryModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddPostgresqlRepositoryModule(super.id,
      {required this.ownerRef, required this.name});
}

class AddMongoRepositoryModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddMongoRepositoryModule(super.id,
      {required this.ownerRef, required this.name});
}

class AddLocalActorModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddLocalActorModule(super.id, {required this.ownerRef, required this.name});
}

class AddLocalPeriodicTaskModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  final bool quartz;
  const AddLocalPeriodicTaskModule(super.id,
      {required this.ownerRef, required this.name, this.quartz = false});
}

class AddStartupConfigModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddStartupConfigModule(super.id, {required this.ownerRef, required this.name});
}

class AddCsvConfigModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  final bool reload;
  const AddCsvConfigModule(super.id,
      {required this.ownerRef, required this.name, this.reload = false});
}

class AddLocalLogModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddLocalLogModule(super.id, {required this.ownerRef, required this.name});
}

class AddLogCollectorModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddLogCollectorModule(super.id, {required this.ownerRef, required this.name});
}

class AddLocalMetricsModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddLocalMetricsModule(super.id, {required this.ownerRef, required this.name});
}

/// 添加由指定服务拥有、尚未绑定运行实现的内部模块。
class AddPlanningModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddPlanningModule(super.id,
      {required this.ownerRef, required this.name});
}

/// 添加可显式接通类型化请求关系的内部模块。
class AddRequestPortModule extends ModuleEdit {
  final String ownerRef;
  final String name;
  const AddRequestPortModule(super.id,
      {required this.ownerRef, required this.name});
}

/// 为现有规划模块绑定类型化请求实现。
class BindRequestPortModule extends ModuleEdit {
  const BindRequestPortModule(super.id);
}

/// 为现有规划模块绑定类型化消息实现。
class BindMessagePortModule extends ModuleEdit {
  const BindMessagePortModule(super.id);
}

/// 仅修改规划或请求端口模块的显示名称，保留稳定 ID 及端口引用。
class RenamePlanningModule extends ModuleEdit {
  final String name;
  const RenamePlanningModule(super.id, {required this.name});
}

/// 全量覆盖替换。遗漏字段恢复继承，非法输入不会留下部分配置。
class ConfigureModule extends ModuleEdit {
  final Map<String, int> values;
  ConfigureModule(super.id, Map<String, int> values)
      : values = Map.unmodifiable(values);
}

class RemoveModule extends ModuleEdit {
  const RemoveModule(super.id);
}
