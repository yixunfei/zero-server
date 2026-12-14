import 'dart:convert';

import 'service_log_collection_test_java.dart';
import 'service_log_query_test_java.dart';
import 'service_webhdfs_log_archive_test_java.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'service_runtime_test_java.dart';
import 'service_runtime_online_test_java.dart';
import 'service_runtime_tls_test_java.dart';
import 'service_kcp_control_test_java.dart';
import 'service_runtime_remote_test_java.dart';
import 'service_runtime_state_test_java.dart';
import 'service_runtime_state_calls_test_java.dart';
import 'service_typed_state_bindings_java.dart';
import 'service_runtime_tracing_test_java.dart';
import 'service_runtime_discovery_test_java.dart';
import 'service_lease_registry_test_java.dart';
import 'service_nacos_replica_selection_java.dart';
import 'service_direct_call_policy_test_java.dart';
import 'service_runtime_direct_test_java.dart';
import 'service_runtime_calls_test_java.dart';
import 'service_operation_test_java.dart';
import 'service_web_ingress_test_java.dart';
import 'service_message_test_java.dart';
import 'service_kafka_message_test_java.dart';
import 'service_kafka_log_export_test_java.dart';
import 'service_publication_test_java.dart';
import 'service_runtime_cache_access_test_java.dart';
import 'service_redis_cache_test_java.dart';
import 'service_postgresql_repository_test_java.dart';
import 'service_clickhouse_view_test_java.dart';
import 'service_local_actor_test_java.dart';
import 'service_local_periodic_task_test_java.dart';
import 'service_quartz_task_test_java.dart';
import 'service_startup_config_test_java.dart';
import 'service_csv_config_test_java.dart';
import 'service_csv_reload_test_java.dart';
import 'service_nacos_csv_snapshot_test_java.dart';
import 'service_local_log_test_java.dart';
import 'service_local_metrics_test_java.dart';

/// 每个实际进程执行相同既有资源/能力断言，改变的是启动选择，不跳过所选能力测试。
Map<String, String> serviceRuntimeTests(ServiceAssemblyPlan plan) {
  const prefix = 'src/test/java/group/zn/zero/prototype/';
  final bound = plan.calls.any((call) =>
      call.stateDomainRef != null && call.typedStateOwner == null);
  final typedState =
      plan.calls.where((call) => call.typedStateOwner != null).firstOrNull;
  final nacosDirect = plan.nacosDirectDirectories.isNotEmpty;
  final leased = plan.leaseDirectories.isNotEmpty;
  final discovery = plan.discoveryServices.isNotEmpty || nacosDirect || leased;
  final direct = plan.directCalls.isNotEmpty;
  final kcp = plan.ingress.any((route) => route.transport == 'kcp');
  final kafkaMessages = plan.messages.any((route) => route.broker != null);
  final kafka = kafkaMessages ||
      plan.calls.any((call) => call.transport == ServiceCallTransport.kafka);
  final redisCache = plan.redisCacheModules.isNotEmpty;
  final postgresqlRepository = plan.postgresqlRepositoryModules.isNotEmpty;
  final mongoRepository = plan.mongoRepositoryModules.isNotEmpty;
  final startupConfig = plan.startupConfigModules.isNotEmpty;
  final csvConfig = plan.csvConfigModules.isNotEmpty;
  final nacosCsvOwners = {
    for (final module in plan.csvConfigModules)
      if (module.nacosSource != null) module.spec.ownerRef,
  };
  final onlineCsvOwners = {
    for (final service in plan.services)
      if (service.remote && !nacosCsvOwners.contains(service.id)) service.id,
  };
  final onlineCsvReloads = plan.csvConfigModules
      .where((module) => module.reload && onlineCsvOwners.contains(module.spec.ownerRef))
      .toList();
  final clickHouseView = plan.clickHouseViews.isNotEmpty;
  final observations = plan.metricObservations;
  final externalModules = postgresqlRepository || mongoRepository || startupConfig || csvConfig || clickHouseView;
  final logExports = plan.logExports;
  final logCollectors = plan.logCollectors;
  final selectedMaterials = externalModules || observations.isNotEmpty || logExports.isNotEmpty || logCollectors.isNotEmpty;
  final repositorySupport = startupConfig || csvConfig || clickHouseView || observations.isNotEmpty || logExports.isNotEmpty || logCollectors.isNotEmpty
      ? 'ServiceTestSelectedMaterials'
      : mongoRepository ? 'ServiceTestRepository' : 'ServiceTestPostgresqlRepository';
  final fixedReads = plan.calls.where((call) =>
      call.transport == ServiceCallTransport.kafka &&
      call.stateDomainRef == null &&
      !call.discoverTarget);
  final testedDirectRoutes = <(ServiceCallTransport, bool), ServiceCallLink>{};
  for (final call in plan.directCalls) {
    testedDirectRoutes.putIfAbsent(
        (call.transport, call.operationContract != null), () => call);
  }
  String renderTest(String path, String source) {
    if (path.endsWith('$repositorySupport.java')) return source;
    if (bound && !path.endsWith('ServiceTestBindings.java') &&
        !path.endsWith('ServiceStateCallAssemblyTest.java')) {
      source = source
          .replaceAll('new ServiceApplication(', 'ServiceTestBindings.open(')
          .replaceAll('ServiceApplication.forProcess(', 'ServiceTestBindings.forProcess(')
          .replaceAll('ServiceApplication.forLocal(', 'ServiceTestBindings.forLocal(');
    }
    if (redisCache && !path.endsWith('ServiceTestRedisCache.java')) {
      source = source
          .replaceAll('new ServiceApplication(', 'ServiceTestRedisCache.open(')
          .replaceAll('ServiceApplication.forProcess(', 'ServiceTestRedisCache.forProcess(')
          .replaceAll('ServiceApplication.forLocal(', 'ServiceTestRedisCache.forLocal(')
          .replaceAll('ServiceApplication.main(', 'ServiceTestRedisCache.main(');
    }
    if (selectedMaterials) {
      source = source
          .replaceAll('new ServiceApplication(', '$repositorySupport.open(')
          .replaceAll('ServiceApplication.forProcess(', '$repositorySupport.forProcess(')
          .replaceAll('ServiceApplication.forLocal(', '$repositorySupport.forLocal(');
      if (externalModules) {
        source = source.replaceAll('ServiceApplication.main(', '$repositorySupport.main(');
      }
    }
    if (plan.stateScopes.isNotEmpty &&
        (path.endsWith('ServiceStateAssemblyTest.java') ||
            path.endsWith('ServiceStateCallAssemblyTest.java'))) {
      source = source.replaceAll(
          'new group.zn.zero.ownership.OwnershipResource("service-state", domain.id(), domain.generation())',
          'domain.resource()');
    }
    return source;
  }

  Map<String, String> complete(Map<String, String> files) => {
        for (final entry in files.entries) entry.key: renderTest(entry.key, entry.value),
      };
  final moduleTests = _processModuleTests(plan, kafka: kafka, discovery: discovery);
  Map<String, String> moduleFiles(String name) => {
    for (final entry in moduleTests.entries)
      if (entry.key.startsWith(name)) '$prefix${entry.key}.java': entry.value,
  };
  final shared = <String, String>{
    if (ServiceLaunchGuide(plan).cacheProbe)
      '${prefix}LocalCacheProbeTest.java': r'''package group.zn.zero.prototype;

import org.junit.jupiter.api.Test;

/** 用实际工厂、容量和关闭行为验证双缓存。 */
class LocalCacheProbeTest {
    @Test void isolatesSelectedCachesAndClosesBoth() throws Exception {
        LocalCacheProbe.main(new String[0]);
    }
}
''',
    ...moduleFiles('ServiceLocalActorAssembly'),
    if (plan.localPeriodicTaskModules.any((task) => !task.quartz))
      '${prefix}ServiceLocalPeriodicTaskAssemblyTest.java':
          plan.localPeriodicTaskModules.any((task) => task.quartz)
              ? serviceLocalPeriodicTaskAssemblyTestJava.replaceFirst(
                  'prepare(ServiceApplication.SERVICES, original).getFirst()',
                  'prepare(ServiceApplication.SERVICES, original).stream().filter(item -> item.cron() == null).findFirst().orElseThrow()')
              : serviceLocalPeriodicTaskAssemblyTestJava,
    if (plan.localPeriodicTaskModules.any((task) => task.quartz))
      '${prefix}ServiceQuartzTaskTest.java': serviceQuartzTaskTestJava,
    if (redisCache) ...{
      '${prefix}ServiceTestRedisCache.java': serviceRedisCacheTestSupportJava(plan.redisCacheModules),
      '${prefix}ServiceRedisCacheAssemblyTest.java': serviceRedisCacheAssemblyTestJava(plan.redisCacheModules),
    },
    if (selectedMaterials)
      '$prefix$repositorySupport.java': serviceExternalModuleTestSupportJava(
          repositorySupport, startupConfig || csvConfig ? 'Selected resource' : mongoRepository ? 'Repository' : 'PostgreSQL repository', {
        for (final module in plan.postgresqlRepositoryModules) module.materialKey: module.spec.ownerRef,
        for (final module in plan.mongoRepositoryModules) module.materialKey: module.spec.ownerRef,
        for (final module in plan.clickHouseViews) module.materialKey: module.spec.ownerRef,
        for (final module in plan.startupConfigModules) module.materialKey: module.spec.ownerRef,
        for (final module in plan.csvConfigModules) module.materialKey: module.spec.ownerRef,
        for (final route in logExports) route.materialKey: route.module.ownerRef,
        for (final route in logCollectors) ...{
          route.kafkaMaterialKey: route.module.ownerRef,
          if (route.storage != null) route.clickhouseMaterialKey: route.module.ownerRef,
          if (route.archive != null) route.hadoopMaterialKey: route.module.ownerRef,
        },
        for (final route in plan.logQueries) route.materialKey: route.service,
      }, observations: observations),
    if (postgresqlRepository)
      '${prefix}ServicePostgresqlRepositoryAssemblyTest.java': servicePostgresqlRepositoryAssemblyTestJava
          .replaceAll('ServiceTestPostgresqlRepository', repositorySupport),
    if (mongoRepository)
      '${prefix}ServiceMongoRepositoryAssemblyTest.java': serviceMongoRepositoryAssemblyTestJava(repositorySupport),
    if (clickHouseView)
      '${prefix}ServiceClickHouseViewTest.java': serviceClickHouseViewTestJava(plan.clickHouseViews),
    ...moduleFiles('ServiceStartupConfigAssembly'),
    if (plan.csvConfigSchema case final schema?) ...{
      if (plan.csvConfigModules.any((module) =>
          module.nacosSource == null && plan.processFor(module.spec.ownerRef) == null))
      '${prefix}ServiceCsvConfigAssemblyTest.java':
          serviceCsvConfigAssemblyTestJava(schema,
              plan.csvConfigModules.where((module) =>
                  module.nacosSource == null && plan.processFor(module.spec.ownerRef) == null).toList(),
              reload: plan.csvConfigModules.any((module) => module.reload)),
      if (onlineCsvReloads.isNotEmpty)
        '${prefix}ServiceCsvReloadStartupTest.java':
            serviceCsvReloadStartupTestJava(schema, onlineCsvReloads),
      if (plan.csvConfigModules.any((module) => module.reload))
        '${prefix}ServiceCsvReloadTest.java': plan.csvConfigModules.any((module) => module.nacosSource != null)
            ? serviceCsvReloadTestJava(schema).replaceFirst(
                'new ServiceCsvConfigRuntime.Source("owner", root, POLICY, 2000, initial)',
                'new ServiceCsvConfigRuntime.Source("owner", 2000, initial, () -> GameConfig.loadOnManagedIo(root, POLICY))')
            : serviceCsvReloadTestJava(schema),
      if (plan.csvConfigModules.where((module) => module.nacosSource != null).firstOrNull case final selected?)
        '${prefix}ServiceNacosCsvSnapshotTest.java': serviceNacosCsvSnapshotTestJava(selected),
    },
    ...moduleFiles('ServiceLocalLogAssembly'),
    if (logExports.isNotEmpty)
      '${prefix}ServiceKafkaLogExportTest.java': serviceKafkaLogExportTestJava,
    if (logCollectors.isNotEmpty)
      '${prefix}ServiceLogCollectionTest.java': logCollectors.any((route) => route.archive != null)
          ? serviceLogCollectionTestJava.replaceFirst('2, 1000);', '2, 1000, null);')
              .replaceFirst('spec, Map.of(), ACCESS);', 'spec, Map.of(), ACCESS, null);')
          : serviceLogCollectionTestJava,
    if (logCollectors.where((route) => route.archive != null).firstOrNull case final archive?)
      '${prefix}ServiceWebHdfsLogArchiveTest.java': serviceWebHdfsLogArchiveTestJava(archive),
    if (plan.logQueries.isNotEmpty)
      '${prefix}ServiceLogQueryTest.java': serviceLogQueryTestJava,
    ...moduleFiles('ServiceLocalMetricsAssembly'),
    if (observations.isNotEmpty)
      '${prefix}ServiceMetricObservationTest.java':
          serviceMetricObservationTestJava(observations.toList()),
    ...moduleFiles('ServiceTestModuleProcess'),
    if (plan.localCacheAccesses.isNotEmpty)
      '${prefix}ServiceCacheAccessTest.java':
          serviceCacheAccessTestJava(plan.localCacheAccesses),
    for (final entry
        in serviceOperationTestFiles(plan.calls, ingress: plan.ingress).entries)
      '$prefix${entry.key}': entry.value,
    if (plan.ingress.isNotEmpty)
      '${prefix}ServiceOperationIngressTest.java':
          serviceOperationIngressTestJava(plan.ingress),
    if (plan.ingress.any((route) => route.transport == 'http'))
      '${prefix}ServiceWebIngressTest.java': serviceWebIngressTestJava(
          plan.ingress.where((route) => route.transport == 'http').toList()),
    if (plan.messages.any((route) => !route.subscription && route.broker == null))
      '${prefix}ServiceMessageAssemblyTest.java':
          serviceMessageAssemblyTestJava(plan.messages.where((route) => route.broker == null).toList()),
    if (plan.messages.any((route) => route.subscription && route.broker == null))
      '${prefix}ServicePublicationAssemblyTest.java':
          servicePublicationAssemblyTestJava(plan.messages.where((route) => route.broker == null).toList()),
    if (kafkaMessages)
      '${prefix}ServiceKafkaMessageAssemblyTest.java': serviceKafkaMessageTestJava(plan),
    if (plan.calls
            .where((call) => plan.localCallServices.contains(call.source))
            .firstOrNull
        case final local?)
      '${prefix}ServiceLocalOperationAssemblyTest.java':
          serviceLocalOperationTestJava(local),
    if (plan.calls.where((call) => call.waitsSynchronously).firstOrNull
        case final synchronous?)
      '${prefix}ServiceLocalWaitAssemblyTest.java':
          serviceLocalWaitTestJava(synchronous),
    if (plan.calls.where((call) => call.returnsDirectly).firstOrNull
        case final call?)
      '${prefix}ServiceCallReturnBoundaryTest.java':
          serviceCallReturnBoundaryTestJava(plan, call),
    if (discovery)
      '${prefix}ServiceTestDiscovery.java': serviceDiscoveryTestSupportJava(direct: nacosDirect, leased: leased),
    if (leased)
      '${prefix}ServiceLeaseRegistryContractTest.java':
          serviceLeaseRegistryTestJava(replicated: plan.leaseReplicas.isNotEmpty),
    if (plan.nacosReplicas.isNotEmpty)
      '${prefix}ServiceNacosReplicaSelectionTest.java': serviceNacosReplicaSelectionTestJava(plan),
    if (plan.directCalls.any((call) => call.governance != null))
      '${prefix}ServiceDirectCallPolicyTest.java': serviceDirectCallPolicyTestJava,
    if (plan.tracedServices.firstOrNull case final traced?)
      '${prefix}ServiceTracingTest.java': serviceTracingTestJava(traced),
    if (bound) ...{
      '${prefix}ServiceTestBindings.java': serviceTestBindingsJava,
      '${prefix}ServiceStateCallAssemblyTest.java':
          serviceStateCallAssemblyTestJava(plan),
    },
    if (typedState != null)
      '${prefix}ServiceTypedStateBindingsTest.java':
          serviceTypedStateBindingsTestJava(typedState),
    if (plan.network && !plan.collectorOnly)
      '${prefix}ServiceTestTls.java': serviceTlsTestSupportJava
          .replaceAll('@DIRECT_FIXTURE@',
              direct ? '\n        ServiceTestDirect.configure(values, temporary);' : '')
          .replaceAll('@KCP_PORT@', kcp
              ? '\n                if (prefix.endsWith(".kcp")) values.put(prefix + ".dataPort", "0");' : ''),
    if (kcp) '${prefix}ServiceKcpControlTest.java': serviceKcpControlTestJava,
    if (direct)
      '${prefix}ServiceTestDirect.java': serviceDirectTestSupportJava(plan),
    for (final route in testedDirectRoutes.entries)
      '$prefix${serviceDirectTestClass(route.key.$1, typed: route.key.$2)}.java':
          serviceDirectAssemblyTestJava(plan, route.value),
    if (plan.stateDomains.isNotEmpty) ...{
      '${prefix}ServiceTestState.java': serviceStateTestSupportJava.replaceAll(
          '@LINKED_CONFIGURATION@',
          bound ? serviceLinkedStateConfigurationJava : ''),
      '${prefix}ServiceStateAssemblyTest.java': serviceStateAssemblyTestJava
          .replaceAll(
              '@REMOTE_TEST_CONFIGURATION@',
              kafkaMessages || plan.calls.any((c) => c.transport == ServiceCallTransport.kafka)
                  ? 'ServiceTestRemote.configure(values, selected);'
                  : '')
          .replaceAll('@DISCOVERY_TEST_CONFIGURATION@',
              discoveryTestSetup(discovery, 'selected')),
    },
    if (kafkaMessages || plan.calls.any((c) => c.transport == ServiceCallTransport.kafka))
      '${prefix}ServiceTestRemote.java': serviceRemoteTestSupportJava,
    if (plan.calls.any((c) => c.transport == ServiceCallTransport.kafka)) ...{
      '${prefix}ServiceRemoteAssemblyTest.java': serviceRemoteAssemblyTestJava(
          discovery: discovery,
          discoveredCalls: plan.discoveredCallTargets.isNotEmpty,
          ordinaryCalls:
              fixedReads.any((call) => call.operationContract == null),
          typedCall: fixedReads
              .where((call) => call.operationContract != null)
              .firstOrNull),
    },
  };
  if (plan.processes.length <= 1) {
    return complete({
      ...shared,
      '${prefix}ServiceRuntimeContractTest.java': serviceRuntimeTestJava(plan),
      '${prefix}ServiceOnlineAssemblyTest.java':
          serviceRuntimeOnlineTestJava(plan),
    });
  }
  final files = <String, String>{...shared};
  void addScope(
      String suffix, List<ServiceDesign> services, String? processId) {
    final selection = processId == null
        ? 'ServiceProcesses.localServices()'
        : 'ServiceProcesses.services(${jsonEncode(processId)})';
    final factory = processId == null
        ? 'ServiceApplication.forLocal('
        : 'ServiceApplication.forProcess(${jsonEncode(processId)}, ';
    final sources = {
      'ServiceRuntimeContractTest':
          serviceRuntimeTestJava(plan, selectedServices: services),
      'ServiceOnlineAssemblyTest':
          serviceRuntimeOnlineTestJava(plan, selectedServices: services),
    };
    for (final entry in sources.entries) {
      final name = entry.key.replaceFirst(RegExp(r'Test$'), '${suffix}Test');
      var source = entry.value
          .replaceAll(entry.key, name)
          .replaceAll('ServiceApplication.SERVICES', selection)
          .replaceAll('new ServiceApplication(', factory);
      if (processId == null) {
        source = source.replaceAll('ServiceApplication.main(new String[0])',
            'ServiceApplication.main(new String[]{"--local"})');
      }
      files['$prefix$name.java'] = source;
    }
  }

  var index = 0;
  for (final processId in plan.processes.keys) {
    addScope(
        'Process${index++}',
        plan.services.where((s) => plan.processFor(s.id) == processId).toList(),
        processId);
  }
  final local = plan.services.where((s) => !s.remote).toList();
  if (local.isNotEmpty) addScope('Local', local, null);
  files['${prefix}ServiceProcessSelectionTest.java'] = _selectionTest;
  return complete(files);
}

Map<String, String> _processModuleTests(ServiceAssemblyPlan plan,
    {required bool kafka, required bool discovery}) {
  final files = <String, String>{};
  final state = plan.stateDomains.isNotEmpty;
  var requiresProcessFixture = false;

  void addTests<T>(
    String baseName,
    List<T> modules,
    ModuleInstanceSpec Function(T) spec,
    String Function(List<T>) render, {
    bool hasTempDirectory = false,
  }) {
    if (modules.isEmpty) return;
    final byProcess = <String?, List<T>>{};
    for (final module in modules) {
      final process = plan.processFor(spec(module).ownerRef);
      (byProcess[process] ??= []).add(module);
    }
    if (byProcess.length == 1 && byProcess.containsKey(null)) {
      files[baseName] = render(modules);
      return;
    }
    requiresProcessFixture = true;
    if (byProcess[null] case final local?) {
      files[baseName] = render(local).replaceAll(
          'ServiceApplication.SERVICES', 'ServiceProcesses.localServices()');
    }
    var index = 0;
    for (final process in plan.processes.keys) {
      final selected = byProcess[process];
      final suffix = 'Process${index++}Test';
      if (selected == null) continue;
      final name = baseName.replaceFirst(RegExp(r'Test$'), suffix);
      final processLiteral = jsonEncode(process);
      final fixtureFields = [
        if (!hasTempDirectory)
          '    @org.junit.jupiter.api.io.TempDir java.nio.file.Path directory;',
        if (state) serviceStateTestFieldsJava.trimRight(),
      ].join('\n');
      files[name] = render(selected)
          .replaceFirst('class $baseName {', 'class $name {\n$fixtureFields')
          .replaceAll('ServiceApplication.SERVICES', 'ServiceProcesses.services($processLiteral)')
          .replaceAll('ServiceApplication.forLocal(',
              'ServiceTestModuleProcess.open($processLiteral, directory, ${state ? 'stateTests, ' : ''}')
          .replaceFirst('private static ServiceApplication open(', 'private ServiceApplication open(')
          .replaceFirst('private static void reject(', 'private void reject(')
          .replaceFirst('throws IOException {', 'throws Exception {');
    }
  }

  addTests('ServiceLocalActorAssemblyTest', plan.localActorModules,
      (module) => module.spec, (_) => serviceLocalActorAssemblyTestJava);
  addTests('ServiceStartupConfigAssemblyTest', plan.startupConfigModules,
      (module) => module.spec, serviceStartupConfigAssemblyTestJava,
      hasTempDirectory: true);
  addTests('ServiceLocalLogAssemblyTest', plan.localLogModules,
      (module) => module.spec, (modules) => serviceLocalLogAssemblyTestJava(
          modules, kafkaExport: plan.logExports.isNotEmpty));
  addTests('ServiceLocalMetricsAssemblyTest', plan.localMetricsModules,
      (module) => module.spec, serviceLocalMetricsAssemblyTestJava);
  if (requiresProcessFixture) {
    files['ServiceTestModuleProcess'] = _moduleProcessFixture
        .replaceFirst('ServiceTestTls.configure(values, directory, selected);',
            plan.collectorOnly ? '' : 'ServiceTestTls.configure(values, directory, selected);')
        .replaceFirst('@STATE_PARAMETER@', state ? 'final ServiceTestState stateTests, ' : '')
        .replaceFirst('@STATE_MATERIALS@', state ? '\n        stateTests.configure(values, selected);' : '')
        .replaceFirst('@KAFKA_MATERIALS@', kafka ? '''

        if (selected.stream().anyMatch(spec -> values.containsKey(spec.id() + ".rpc.credentialsFile"))) {
            ServiceTestRemote.configure(values, selected);
        }''' : '')
        .replaceFirst('@DISCOVERY_MATERIALS@', discoveryTestSetup(discovery, 'selected'));
  }
  return files;
}

const _moduleProcessFixture = r'''package group.zn.zero.prototype;

import java.nio.file.Files;
import java.nio.file.Path;
import java.security.SecureRandom;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.function.Function;

/** Supplies synthetic credentials and selects the declared process for module tests. @author zn */
final class ServiceTestModuleProcess {
    private ServiceTestModuleProcess() { }

    static ServiceApplication open(final String process, final Path directory,
            @STATE_PARAMETER@final ServiceSettings input,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories) throws Exception {
        var selected = ServiceProcesses.services(process);
        var values = new LinkedHashMap<>(input.snapshot());
        var credentials = Files.createTempFile(directory, "module-subjects-", ".txt");
        var fingerprint = new byte[32];
        new SecureRandom().nextBytes(fingerprint);
        Files.writeString(credentials, "alice\t" + HexFormat.of().formatHex(fingerprint) + "\n");
        for (var spec : selected) values.put(spec.id() + ".credentialsFile", credentials.toString());
        ServiceTestTls.configure(values, directory, selected);@KAFKA_MATERIALS@@STATE_MATERIALS@@DISCOVERY_MATERIALS@
        return ServiceApplication.forProcess(process, ServiceSettings.checked(values), factories);
    }
}
''';

const _selectionTest = r'''package group.zn.zero.prototype;

import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 多进程不能默认全部启动；无效选择在工厂、身份与资源之前拒绝。 @author zn */
class ServiceProcessSelectionTest {
    @Test void requiresExplicitProcessAndRejectsUnknownWithoutOpeningCredentials() throws Exception {
        var settings = ServiceSettings.load(null);
        assertThrows(IllegalArgumentException.class, () -> new ServiceApplication(settings));
        var calls = new java.util.concurrent.atomic.AtomicInteger();
        assertThrows(IllegalArgumentException.class, () -> ServiceApplication.forProcess("missing", settings,
            id -> { calls.incrementAndGet(); throw new AssertionError("unselected factory called"); }));
        assertEquals(0, calls.get());
        assertThrows(IllegalArgumentException.class, () -> ServiceApplication.main(new String[]{"--process"}));
        assertThrows(IllegalArgumentException.class, () -> ServiceApplication.main(new String[]{"--process", "missing"}));
    }
    @Test void assignmentsAreImmutableAndDoNotRepeatServiceOwners() {
        var owners = new java.util.HashSet<String>();
        for (var entry : ServiceProcesses.ASSIGNMENTS.entrySet()) {
            assertTrue(!entry.getValue().isEmpty());
            for (var spec : ServiceProcesses.services(entry.getKey())) {
                assertTrue(spec.remote());
                assertTrue(owners.add(spec.id()));
            }
            assertThrows(UnsupportedOperationException.class, () -> entry.getValue().add("extra"));
        }
        assertEquals(ServiceApplication.SERVICES.stream().filter(ServiceSpec::remote).count(), (long) owners.size());
        assertThrows(UnsupportedOperationException.class, () -> ServiceProcesses.ASSIGNMENTS.clear());
    }
}
''';
