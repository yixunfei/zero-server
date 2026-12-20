import 'dart:convert';
import 'service_operation_java.dart';
import 'service_message_java.dart';
import 'service_kafka_message_java.dart';
import 'service_redis_cache_java.dart' show serviceRedisNamespace;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generated_project_quality.dart';
import 'network_project_pom.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';
import 'service_runtime_java.dart';
import 'service_test_preflight.dart';
import 'service_runtime_state_java.dart' show serviceStateResourceId;
import 'service_scope_migration_java.dart';
import 'service_runtime_discovery_java.dart';
import 'service_runtime_remote_java.dart';
import 'service_runtime_tcp_direct_java.dart'
    show
        serviceTcpFrameVersion,
        serviceTcpRequestFrameId,
        serviceTcpResponseFrameId,
        serviceWebSocketRpcPath;
import 'service_runtime_process_test_java.dart';
import 'snapshot_validation.dart';
import 'service_container_files.dart';

/// 只有一个职责输出器；能力贡献按选择装配，未选择模块不进入源码闭包。
class ServiceProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const ServiceProjectRenderer(this.snapshot);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final assembly = ServiceAssemblyPlan.resolve(blueprint);
    if (!assembly.valid)
      throw ProjectGenerationException(assembly.diagnostics.first.explanation);
    if (ServiceContainerSettings.validate(blueprint, assembly) case final problem?) {
      throw ProjectGenerationException(problem.explanation);
    }
    final containers = ServiceContainerSettings.read(blueprint);
    final webListeners = {
      for (final route in assembly.ingress)
        if (route.transport == 'http') route.service: route.endpoint,
    };
    final webOnly = {
      for (final service in webListeners.keys)
        if (assembly.endpoints[service]!.length == 1) service,
    };
    final publications = <String, List<ServiceMessagePlan>>{};
    for (final route
        in assembly.messages.where((route) => route.subscription)) {
      (publications[route.link.sourcePortRef] ??= []).add(route);
    }
    final refs = <String>{
      ...assembly.contracts.map((c) => c.requirementRef),
      ...assembly.requirementResolution.entries.map((e) => e.requirement.id),
    }.toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = serviceAssemblyProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source,
            requirementRefs: refs);
    final guide = ServiceLaunchGuide(assembly);
    final files = <GeneratedProjectFile>[
      if (guide.testKeys.isNotEmpty)
        file('tools/CheckTestSettings.java', serviceTestPreflight(guide)),
      file('pom.xml', withGeneratedQualityProfile(serviceProjectPom(snapshot))),
      if (assembly.localPeriodicTaskModules.any((task) => task.quartz))
        file('src/main/resources/simplelogger.properties',
            'org.slf4j.simpleLogger.defaultLogLevel=warn\n'
            'org.slf4j.simpleLogger.logFile=System.err\n'),
      file('README.md', _readme(assembly, blueprint.project.id) +
          (containers.active ? '\n## 本地容器\n\n见 [容器交付](deploy/README.md)。\n' : '')),
      for (final entry in serviceContainerFiles(containers, assembly, blueprint.project.id).entries)
        file(entry.key, entry.value, 'service.container-deployment'),
      file('src/main/resources/service-runtime.properties',
          serviceRuntimeProperties(assembly)),
      for (final entry in _grpcDefinitions(assembly).entries)
        file(entry.key, entry.value),
      for (final entry
          in serviceRuntimeJavaFiles(assembly, projectId: blueprint.project.id, containers: containers)
              .entries)
        file(entry.key, entry.value),
      for (final entry in serviceRuntimeTests(assembly).entries)
        file(entry.key, entry.value),
      for (final entry in serviceScopeMigrationJavaFiles(assembly).entries)
        file(entry.key, entry.value),
      if (assembly.scopeMigrations.isNotEmpty)
        file(
          'reports/scope-migrations.json',
          const JsonEncoder.withIndent('  ').convert({
            'mode': 'dryRun',
            'javaPreview': 'group.zn.zero.prototype.ScopeMigrationDryRun.preview',
            'productionReady': false,
            'plans': [
              for (final migration in assembly.scopeMigrations)
                migration.describe(),
            ],
          }),
        ),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/service-assembly.json',
          const JsonEncoder.withIndent('  ').convert({
            'renderer': serviceAssemblyProfileId,
            'productionReady': false,
            if (assembly.kafkaBrokers.isNotEmpty)
              'kafkaClusters': _kafkaClusters(assembly),
            if (assembly.localCacheModules.isNotEmpty)
              'moduleInstances': [
                for (final cache in assembly.localCacheModules)
                  {
                    ...cache.toJson(),
                    'ownerProcess': assembly.processFor(cache.spec.ownerRef),
                    'lifetime': 'service-instance',
                    'externalResources': false,
                  },
              ],
            if (blueprint.architecture.moduleInstances.any((spec) => spec.isOtlpTrace))
              'otlpTraceModules': [
                for (final spec in blueprint.architecture.moduleInstances.where(
                    (spec) => spec.isOtlpTrace))
                  {
                    ...spec.toJson(),
                    'ownerProcess': assembly.processFor(spec.ownerRef),
                    'contractRef': 'contract.serviceTraceOtlp.${spec.ownerRef}',
                    'configurationPrefix': '${spec.ownerRef}.$serviceOtlpParameterPrefix',
                    'lifetime': 'service-instance',
                    'runtimeTarget': 'http://127.0.0.1:<port>/v1/traces',
                  },
              ],
            if (blueprint.architecture.moduleInstances.any((spec) => spec.isNacosDiscovery))
              'nacosDiscoveryModules': [
                for (final spec in blueprint.architecture.moduleInstances.where(
                    (spec) => spec.isNacosDiscovery))
                  {
                    ...spec.toJson(),
                    'ownerProcess': assembly.processFor(spec.ownerRef),
                    'contractRef': 'contract.serviceDiscovery.${spec.ownerRef}',
                    'materialKey': assembly.materialKey(
                        '${spec.ownerRef}.${ServiceMaterialReference.discoveryField}'),
                    'configurationPrefix': '${spec.ownerRef}.$serviceDiscoveryParameterPrefix',
                    if (assembly.nacosPublications[spec.ownerRef] case final publication?)
                      'publication': publication.toJson(),
                    'lifetime': 'service-instance',
                  },
              ],
            if (assembly.redisCacheModules.isNotEmpty)
              'redisCacheModules': [
                for (final cache in assembly.redisCacheModules)
                  {...cache.toJson(), 'namespace': serviceRedisNamespace(blueprint.project.id), 'cacheName': cache.spec.id},
              ],
            if (assembly.postgresqlRepositoryModules.isNotEmpty)
              'postgresqlRepositoryModules': [
                for (final repository in assembly.postgresqlRepositoryModules)
                  repository.toJson(),
              ],
            if (assembly.clickHouseViews.isNotEmpty)
              'clickHouseViews': [
                for (final view in assembly.clickHouseViews)
                  view.toJson(assembly.processFor(view.spec.ownerRef)),
              ],
            if (assembly.mongoRepositoryModules.isNotEmpty)
              'mongoRepositoryModules': [
                for (final repository in assembly.mongoRepositoryModules)
                  repository.toJson(),
              ],
            if (assembly.localCacheAccesses.isNotEmpty)
              'resourceAccesses': [
                for (final access in assembly.localCacheAccesses)
                  {
                    ...access.toJson(),
                    'ownerProcess': assembly.processFor(access.owner),
                    'interface':
                        'group.zn.zero.cache.CacheService<String, String>',
                  },
              ],
            if (assembly.statelessReplicas.isNotEmpty)
              'statelessReplicaGroups':
                  assembly.statelessReplicas.map((replica) => replica.toJson()).toList(),
            if (assembly.nacosDirectDirectories.isNotEmpty)
              'nacosDirectDirectories': {
                for (final entry in assembly.nacosDirectDirectories.entries)
                  entry.key: {
                    ...entry.value.toJson(),
                    'materialKey': NacosDirectDirectoryPlan.materialKey(entry.key),
                  },
              },
            if (assembly.leaseDirectories.isNotEmpty)
              'leaseDirectories': assembly.leaseDirectories.map((directory) => directory.toJson()).toList(),
            if (assembly.localActorModules.isNotEmpty)
              'localActorModules': [
                for (final actor in assembly.localActorModules) actor.toJson(),
              ],
            if (assembly.localPeriodicTaskModules.isNotEmpty)
              'localPeriodicTaskModules': [
                for (final task in assembly.localPeriodicTaskModules)
                  if (task.quartz)
                    {...task.toJson(), 'ownerProcess': assembly.processFor(task.spec.ownerRef)}
                  else
                    task.toJson(),
              ],
            if (assembly.startupConfigModules.isNotEmpty)
              'startupConfigModules': [
                for (final config in assembly.startupConfigModules) config.toJson(),
              ],
            if (assembly.csvConfigModules.isNotEmpty)
              'csvConfigModules': [
                for (final config in assembly.csvConfigModules)
                  if (config.reload)
                    {...config.toJson(), 'ownerProcess': assembly.processFor(config.spec.ownerRef)}
                  else
                    config.toJson(),
              ],
            if (assembly.csvConfigSchema case final schema?)
              'csvConfigSchema': {
                'path': 'config-schema.json',
                'tableRefs': schema.tables.map((table) => table.id).toList(),
              },
            if (assembly.localLogModules.isNotEmpty)
              'localLogModules': [
                for (final log in assembly.localLogModules) log.toJson(),
              ],
            if (assembly.logExports.isNotEmpty)
              'logExports': [
                for (final route in assembly.logExports)
                  route.toJson(assembly.processFor(route.module.ownerRef)),
              ],
            if (assembly.logCollectors.isNotEmpty)
              'logCollectors': [
                for (final route in assembly.logCollectors)
                  route.toJson(assembly.processFor(route.module.ownerRef)),
              ],
            if (assembly.logQueries.isNotEmpty)
              'logQueries': [for (final route in assembly.logQueries) route.toJson(assembly.processFor(route.service))],
            if (assembly.localMetricsModules.isNotEmpty)
              'localMetricsModules': [
                for (final metrics in assembly.localMetricsModules) metrics.toJson(),
              ],
            if (assembly.metricObservations.isNotEmpty)
              'metricObservations': [
                for (final route in assembly.metricObservations)
                  route.toJson(assembly.processFor(route.service)),
              ],
            if (assembly.ingress.isNotEmpty)
              'operationIngress': [
                for (final route in assembly.ingress)
                  {
                    'id': route.link.object.id,
                    'clientRef': route.client,
                    'sourcePortRef': route.link.sourcePortRef,
                    'targetPortRef': route.link.targetPortRef,
                    'ownerService': route.service,
                    if (route.targetModuleRef case final module?)
                      'targetModuleRef': module,
                    'ownerProcess': assembly.processFor(route.service),
                    'listenerRef': route.endpoint.id,
                    'transport': route.transport,
                    'operationContractRef': route.contract.id,
                    'operation': route.contract.wireOperation,
                    'operationJavaClass': serviceOperationClass(route.contract),
                    'execution': 'async',
                    if (route.link.ingressHttp case final http?) ...{
                      'http': http.toJson(),
                      'scheme': ServiceEndpointSecurity.read(route.endpoint) ==
                          ServiceEndpointSecurity.tls ? 'https' : 'http',
                      'hostKey': '${route.service}.http.host',
                      'portKey': '${route.service}.http.port',
                      'identityMaterialKey': assembly.materialKey('${route.service}.credentialsFile'),
                    },
                    'authentication': route.transport == 'kcp'
                        ? 'tls-control-ticket-bound-subject'
                        : 'service-credentials-before-dispatch',
                    if (route.transport == 'kcp') ...{
                      'controlPortKey': '${route.service}.kcp.port',
                      'udpDataPortKey': '${route.service}.kcp.dataPort',
                      'controlProtocolId': 910002,
                      'controlProtocolVersion': 1,
                      'datagramProtection': 'aead',
                    },
                    'actualBudget':
                        '${route.service}.runtime.network.maxInflight',
                    'observationDeadline':
                        '${route.service}.runtime.network.requestTimeoutMillis',
                    (route.transport == 'http' ? 'originalHttpDeadline' : 'originalFrameDeadline'):
                        '${route.service}.runtime.network.totalRequestTimeoutMillis',
                  },
              ],
            if (assembly.messages.any((route) => !route.subscription))
              'oneWayMessages': [
                for (final route
                    in assembly.messages.where((route) => !route.subscription))
                  _messageRouteReport(route, assembly, blueprint.project.id),
              ],
            if (publications.isNotEmpty)
              'publications': [
                for (final entry in publications.entries)
                  {
                    'sourcePortRef': entry.key,
                    'sourceService': entry.value.first.source.id,
                    if (entry.value.first.sourceModuleRef case final module?)
                      'sourceModuleRef': module,
                    'senderCompletion': entry.value.first.broker == null
                        ? 'per-subscription-acceptance' : 'broker-producer-acknowledged',
                    if (entry.value.first.broker == null)
                      'acceptance': ['ACCEPTED', 'REJECTED'],
                    if (entry.value.first.broker != null) ...{
                      'topic': serviceKafkaRouteTopic(blueprint.project.id, entry.value.first),
                      'senderApi': 'publishKafka',
                    },
                    'subscriptions': [
                      for (final route in entry.value)
                        _messageRouteReport(route, assembly, blueprint.project.id),
                    ],
                  },
              ],
            'persistentStateDomains': [
              for (final domain in assembly.stateDomains)
                {
                  'id': domain.id,
                  'name': domain.name,
                  'ownerService': domain.owner,
                  'ownerProcess': assembly.processFor(domain.owner),
                  'generation': domain.generation,
                  if (assembly.stateScopes[domain.id] case final scope?)
                    'dataScope': {
                      'id': scope.id,
                      'kind': scope.kind.name,
                      'namespace': scope.namespace,
                      'persistentResourceId': serviceStateResourceId(
                          blueprint.project.id, scope, domain.id),
                    },
                  'sourceComponent': domain.component,
                  'provider': ServiceStateDomain.provider,
                  'providerLabel': ServiceStateDomain.providerLabel,
                  'configurationPrefix': '${domain.owner}.runtime.state.',
                  'materialFile': assembly
                      .materialKey('${domain.owner}.state.credentialsFile'),
                  'resources':
                      'one-pool-per-service-one-lease-and-renewal-per-domain',
                  'concurrency': 'lease-fence-and-version-CAS',
                  'duplicateSubmission': 'original-intent-and-response',
                  'missingReceipt': 'unobserved-not-proof-of-nonexecution',
                  'routing': 'fixed-service-in-selected-process',
                  'automaticRetry': false,
                  'automaticReacquire': false,
                  'fallback': false,
                  'databaseMigration': 'explicit-user-managed',
                  'persistentRetention': 'no-automatic-pruning',
                },
            ],
            'serviceCalls': [
              for (final call in assembly.calls)
                {
                  'id': call.id,
                  'name': call.name,
                  'source': call.source,
                  'target': call.target,
                  if (assembly.nodeFor(call.source) case final node?)
                    'sourceNodeId': node,
                  if (assembly.nodeFor(call.target) case final node?)
                    'targetNodeId': node,
                  'transport': call.transport.name,
                  'transportLabel': call.transport.label,
                  'operationSemantics': call.semantics.name,
                  'operationSemanticsLabel': call.semantics.label,
                  'operations': call.operations.toList(),
                  if (call.operationContract case final contract?) ...{
                    'sourcePortRef': call.portLink!.sourcePortRef,
                    'targetPortRef': call.portLink!.targetPortRef,
                    if (call.sourceModuleRef case final module?)
                      'sourceModuleRef': module,
                    if (call.targetModuleRef case final module?)
                      'targetModuleRef': module,
                    'execution':
                        call.portLink!.requestBinding!.execution.wireName,
                    'deadlineMillis':
                        call.portLink!.requestBinding!.deadlineMillis,
                    'operationContractRef': contract.id,
                    'operationVersion': contract.version,
                    'operationJavaClass': serviceOperationClass(contract),
                    'requestFields': contract.object.attributes['request'],
                    'responseFields': contract.object.attributes['response'],
                    'declaredErrors': contract.errors,
                    if (assembly.localCallServices.contains(call.source)) ...{
                      'entry': 'executeLocalAsync',
                      'trustedSubject': 'local',
                      'entryDeadlineKey':
                          '${call.source}.runtime.localCall.requestTimeoutMillis',
                      'targetDrainKey':
                          '${call.target}.runtime.localCall.drainMillis',
                      if (call.waitsSynchronously) ...{
                        'clientMethod': 'callAndWait',
                        'waitContext': 'current-managed-local-handler-thread',
                      },
                    },
                  },
                  if (call.returnsDirectly)
                    ServiceCallLink.returnDirectlyField: true,
                  'stateDomain': call.stateDomainRef,
                  'stateOwner':
                      call.stateDomainRef != null ? call.target : null,
                  if (call.typedStateOwner case final binding?)
                    'typedState': {
                      ...binding.toJson(),
                      if (call.targetModuleRef != null)
                        'portHandler': 'authoritative-state-domain',
                      'fence': call.commitsState
                          ? (call.transport == ServiceCallTransport.kafka
                              ? 'signed-exact-owner-fence' : 'captured-before-queue')
                          : 'original-intent-query',
                      'ruleSource': 'explicit-user-binding',
                    },
                  'routing': call.stateDomainRef != null
                      ? (call.transport == ServiceCallTransport.kafka
                          ? (call.commitsState
                              ? 'authoritative-lease-exact-process-incarnation'
                              : 'direct-original-receipt-query')
                          : 'fixed-process-local-state-domain')
                      : call.transport == ServiceCallTransport.kafka
                          ? (call.discoverTarget
                              ? 'nacos-round-robin-instance'
                              : 'declared-stateless-service-consumer-group')
                          : call.leaseDirectoryRef != null
                              ? 'custom-leased-ready-endpoint'
                              : call.nacosDirectoryRef != null
                              ? (assembly.replicasByService[call.target]?.group.effectiveRouting ??
                                  'nacos-ready-ephemeral-endpoint')
                              : call.staticDirectoryKey != null
                              ? (assembly.replicasByService[call.target]?.group.effectiveRouting ??
                                  'static-startup-directory')
                              : call.direct?.routing ??
                                  'fixed-process-local-service',
                  'trace': _callTraceMode(assembly, call),
                  if (call.direct case final route?) ...{
                    'protocol': switch (call.transport) {
                      ServiceCallTransport.http => 'HTTP',
                      ServiceCallTransport.https => 'HTTPS',
                      ServiceCallTransport.grpc => 'gRPC / h2c',
                      ServiceCallTransport.grpcTls => 'gRPC / TLS',
                      ServiceCallTransport.tcp => 'TCP / ZeroBinaryFrame',
                      ServiceCallTransport.websocket =>
                        'WebSocket / ZeroBinaryFrame',
                      _ => throw StateError('invalid direct transport'),
                    },
                    'method': route.method,
                    'path': route.path,
                    'defaultListener':
                        '${route.listenAddress.contains(':') ? '[${route.listenAddress}]' : route.listenAddress}:${route.port}',
                    'portConfiguration':
                        '${call.target}.${assembly.directListenerKind(call.transport)}.port',
                    if (call.nacosDirectoryRef case final node?)
                      'discovery': {
                        'node': node,
                        if (assembly.replicasByService[call.target] case final replica?) ...{
                          'lookup': 'fresh-healthy-declared-members',
                          'identityProof': 'signed-port-member-and-process-incarnation',
                          'members': replica.group.members,
                          'memberConfiguration': replica.memberKey,
                        } else ...{
                          'lookup': 'fresh-healthy-unique',
                          'identityProof': 'signed-port-and-process-incarnation',
                        },
                        'fallback': 'none',
                      },
                    if (call.leaseDirectoryRef case final node?)
                      'discovery': {
                        'node': node,
                        if (assembly.replicasByService[call.target] case final replica?) ...{
                          'lookup': 'signed-live-declared-members',
                          'identityProof': 'signed-port-member-and-process-incarnation',
                          'members': replica.group.members,
                          'memberConfiguration': replica.memberKey,
                        } else ...{
                          'lookup': 'signed-live-lease',
                          'identityProof': 'signed-port-and-process-incarnation',
                        },
                        'fallback': 'none',
                      },
                    if (call.staticDirectoryKey case final key?)
                      'staticDirectory': {
                        'fileKey': key,
                        if (assembly.replicasByService[call.target] case final replica?) ...{
                          'targetKeys': [
                            for (final member in replica.group.members) '${call.target}@$member',
                          ],
                          'memberProof': 'signed-port-and-member',
                          'retry': 'none',
                        } else
                          'targetKey': call.target,
                        'stage': 'source-process-startup',
                        'address': '127.0.0.1:port',
                        'health': 'not-observed',
                      },
                    'timeoutMillis': route.timeoutMillis,
                    if (call.governance case final policy?)
                      'governance': {
                        'ownerRef': call.source,
                        'scope': 'sender-process-link',
                        ...policy.toJson(),
                      },
                    if (call.directReadRetry case final policy?)
                      'readRetry': {
                        'ownerRef': call.source,
                        'scope': 'sender-process-link',
                        ...policy.toJson(),
                      },
                    if (call.transport.frameFamily) ...{
                      'channel': route.path.substring(1),
                      if (call.transport == ServiceCallTransport.websocket)
                        'handshakePath': serviceWebSocketRpcPath,
                      if (call.transport == ServiceCallTransport.websocket)
                        'handshakeDeadline':
                            '${call.target}.runtime.network.initializationTimeoutMillis',
                      if (call.transport == ServiceCallTransport.websocket)
                        'partialMessageDeadline':
                            '${call.target}.runtime.network.partialReadTimeoutMillis',
                      'frame': {
                        'requestId': serviceTcpRequestFrameId,
                        'responseId': serviceTcpResponseFrameId,
                        'version': serviceTcpFrameVersion,
                      },
                      'frameAdmissionDeadline':
                          '${call.target}.runtime.network.totalRequestTimeoutMillis',
                    },
                    if (call.transport.encrypted) ...{
                      'defaultDestination': route.destination,
                      'addressConfiguration':
                          route.addressProperties(call.target),
                      if (assembly.requiresNonLoopback(call))
                        'nonLoopbackAddressKeys':
                            route.addressProperties(call.target).keys.toList(),
                      'tls': 'server-identity-and-target-specific-trust',
                    },
                    'requestBody': call.transport.grpcFamily
                        ? 'protobuf-bytes-value-json'
                        : route.method == 'GET'
                            ? 'none'
                            : 'bounded-json',
                    'responseBody': call.transport.grpcFamily
                        ? 'protobuf-bytes-value-json'
                        : 'bounded-json',
                    'assertion': 'signed-request-and-success-response',
                    'replay': 'bounded-expiry-window-per-listener',
                    'sourceBudget':
                        '${call.source}.runtime.network.maxInflight',
                    'deploymentMaterials': [
                      for (final key in ServiceMaterialReference.callKeys(call))
                        assembly.materialKey(key),
                    ],
                  },
                  if (call.transport == ServiceCallTransport.kafka) ...{
                    'brokerRef': call.brokerRef,
                    'brokerName': assembly.kafkaBrokers[call.source]?.name,
                    'bootstrapConstraint':
                        assembly.kafkaBrokers[call.source]?.bootstrap,
                    'outboundPort': '${call.source}.rpc.out.${call.id}',
                    'inboundPort': '${call.target}.rpc.in.${call.id}',
                    'protocol': 'zero-rpc Kafka / authenticated JSON',
                    'replyTopicLifecycle':
                        'create-exclusive-instance-delete-confirmed-owned-on-close',
                    if (call.discoverTarget) ...{
                      'requestTopicPrefix':
                          '${serviceRemoteNamespace(blueprint.project.id)}.${call.target}.instance.',
                      'requestTopicSuffix': '.request',
                      'targetGroupPrefix':
                          '${serviceRemoteNamespace(blueprint.project.id)}.${call.target}.group.instance.',
                      'instanceSuffix':
                          '32-lowercase-hex-process-startup-incarnation',
                      'discoveryGroup':
                          serviceDiscoveryGroupFor(assembly, blueprint.project.id, call.target),
                      'discoveryEndpoint': '${call.target}.tcp',
                      'discoveryMaterials': [
                        for (final id in [call.source, call.target])
                          assembly.materialKey('$id.discovery.credentialsFile')
                      ],
                      'topicLifecycle':
                          'create-exclusive-instance-delete-confirmed-owned-on-close',
                    } else if (call.stateDomainRef == null) ...{
                      'requestTopic':
                          '${serviceRemoteNamespace(blueprint.project.id)}.${call.target}.request',
                      'targetGroup':
                          '${serviceRemoteNamespace(blueprint.project.id)}.${call.target}.group.business',
                    } else ...{
                      'requestTopicPrefix': serviceOwnerEndpointPrefix(
                          blueprint.project.id,
                          call.target,
                          assembly.processFor(call.target)!,
                          'request'),
                      'targetGroupPrefix': serviceOwnerEndpointPrefix(
                          blueprint.project.id,
                          call.target,
                          assembly.processFor(call.target)!,
                          'group'),
                      'instanceSuffix':
                          '32-lowercase-hex-process-startup-incarnation',
                      'queryMaterial': assembly.materialKey(
                          '${call.source}.stateQuery.${call.target}.credentialsFile'),
                      'queryProvider':
                          'postgresql-select-only-route-and-original-receipt',
                      'queryConfigurationPrefix':
                          '${call.source}.runtime.stateQuery.',
                      'receiptUsesKafka': false,
                      'topicLifecycle':
                          'create-exclusive-instance-delete-confirmed-owned-on-close',
                    },
                    'replyPrefix':
                        '${serviceRemoteNamespace(blueprint.project.id)}.${call.source}.reply.',
                    'deploymentMaterials': [
                      for (final id in [call.source, call.target])
                        assembly.materialKey('$id.rpc.credentialsFile')
                    ],
                  },
                  'processOwner': assembly.processFor(call.target),
                  'actualBudget':
                      assembly.localCallServices.contains(call.target)
                          ? '${call.target}.runtime.localCall.maxInflight'
                          : '${call.target}.runtime.network.maxInflight',
                  'deadline': call.direct == null
                      ? 'original-request-remaining'
                      : 'earliest-original-route-and-target-deadline',
                  'automaticRetry': call.retryReadOnly,
                  if (call.retryReadOnly) ...{
                    'retryPolicy': 'bounded-stateless-read-only',
                    'retryConfigurationPrefix':
                        '${call.source}.runtime.rpc.retry.',
                    'retryLogicalBudget':
                        '${call.source}.runtime.rpc.maxInflight',
                  },
                  'fallback': false,
                  'authentication': call.stateDomainRef != null &&
                          call.transport == ServiceCallTransport.kafka
                      ? 'commit-both-services-receipt-trusted-original-subject-and-full-intent'
                      : 'trusted-subject-must-be-allowed-at-both-services',
                  'responsibility': call.responsibility,
                  'resourceOwner': assembly.localCallServices
                          .contains(call.target)
                      ? 'selected-service-execution-owned-by-local-application'
                      : 'selected-service-execution-owned-by-process',
                },
            ],
            'processes': [
              for (final process in assembly.processes.values)
                {
                  'id': process.id,
                  'name': process.name,
                  if (assembly.processNodes[process.id] case final node?)
                    'nodeId': node,
                  'services': [
                    for (final service in assembly.services)
                      if (assembly.processFor(service.id) == process.id)
                        service.id,
                  ],
                  'selectionRequired': assembly.processes.length > 1,
                  'stateSharedAcrossProcesses': false,
                },
            ],
            'requirementReferenceMeaning':
                'traceability, not proof of free-text implementation or user acceptance',
            'requirementBindings': [
              for (final entry in assembly.requirementResolution.entries)
                entry.toJson(),
            ],
            'acceptancePlan': {
              'execution': 'notRun',
              'source': 'user-declared-plan',
              'cases': [
                for (final entry in blueprint.requirements.acceptanceCases)
                  entry.toJson(),
              ],
            },
            'services': [
              for (final service in assembly.services)
                {
                  'id': service.id,
                  'name': service.name,
                  'businessImplementation': service.features.isEmpty
                      ? 'developer-owned-ServiceBusiness'
                      : 'selected-reference-capabilities-replaceable',
                  'businessRulesImplementedByGenerator': false,
                  'location': service.location.name,
                  'features': service.features.map((f) => f.name).toList(),
                  if (assembly.materialReferences.values.any((reference) =>
                      reference.roleId == service.id &&
                      reference.alias != null))
                    'materialAliases': {
                      for (final reference
                          in assembly.materialReferences.values)
                        if (reference.roleId == service.id &&
                            reference.alias != null)
                          reference.field: reference.externalKey,
                    },
                  if (service.localCache)
                    'localCache': const {
                      'scope': 'service-instance',
                      'owner': 'ServiceResources',
                      'provider': 'zero-cache',
                      'keyBytes': 128,
                      'eviction': 'oldest-written-entry',
                      'expiry': 'time-since-last-put',
                      'externalResources': false,
                    },
                  if (service.nacosDiscovery)
                    'discovery': {
                      'provider': 'nacos',
                      'owner': 'ServiceApplication',
                      'group': serviceDiscoveryGroupFor(assembly, blueprint.project.id, service.id),
                      'materialFile': assembly.materialKey(
                          '${service.id}.discovery.credentialsFile'),
                      'serviceNames': [
                        for (final endpoint in assembly.endpoints[service.id]!)
                          '${service.id}.${endpoint.attributes['transport']}',
                      ],
                      'registration':
                          'ephemeral-concrete-address-after-assembly',
                      'lookup': 'healthy-enabled-no-local-cache',
                      'ownership': 'endpoint-directory-only',
                    },
                  'stateOwner': service.id,
                  'executionOwner':
                      service.remote ? 'selected-service' : 'local-caller',
                  'opensNetworkListener':
                      (assembly.endpoints[service.id] ?? []).isNotEmpty,
                  if (service.remote)
                    'processOwner': assembly.processFor(service.id),
                  if (assembly.nodeFor(service.id) case final node?)
                    'nodeId': node,
                  if (service.remote)
                    'endpoints': [
                      for (final endpoint in assembly.endpoints[service.id]!)
                        {
                          'id': endpoint.id,
                          'transport': endpoint.attributes['transport'],
                          'bind': endpoint.attributes['bind'],
                          'security':
                              ServiceEndpointSecurity.read(endpoint).name,
                          'securityLabel':
                              ServiceEndpointSecurity.read(endpoint).label,
                          'securityDescription':
                              ServiceEndpointSecurity.read(endpoint)
                                  .description,
                          'runtimeOverrideCanChangeSecurity': false,
                          'materialFiles': 'external-runtime-only',
                          'authentication': 'required',
                        },
                    ],
                  'dataDomain': assembly.dataDomains[service.id]?.id,
                  'persistentStateDomains': [
                    for (final domain in assembly.stateDomains)
                      if (domain.owner == service.id) domain.id,
                  ],
                  'configuration': {
                    for (final e
                        in assembly.configurations[service.id]!.values.entries)
                      if (service.localCache ||
                          !LocalCacheModule.fields.containsKey(e.key))
                        e.key: e.value.toJson()
                  },
                  if (service.remote)
                    'networkAdmission': {
                      'maxAdmittedConnections': assembly.configurations[
                          service.id]!['runtime.network.maxConnections'],
                      'maxTemporaryAcceptedPerListener': 1,
                      'listeners': assembly.endpoints[service.id]!.length,
                      'maxAcceptedChannels': assembly.configurations[
                              service.id]!['runtime.network.maxConnections'] +
                          assembly.endpoints[service.id]!.length,
                      'includesHandshakeAndClosing': true,
                      'operatingSystemBacklogIncluded': false,
                    },
                  if (service.remote && !webOnly.contains(service.id))
                    'networkInitialization': {
                      'timeoutMillis': assembly.configurations[service.id]![
                          'runtime.network.initializationTimeoutMillis'],
                      'startsAt': 'parentAccepted',
                      'completesAt': 'firstTrustedAuthentication',
                      'includesWorkerRegistrationAndProtocolUpgrade': true,
                      'activityResetsDeadline': false,
                      'expiryClosesConnection': true,
                      'admissionReleasedAfterActualClose': true,
                    },
                  if (service.remote && !webOnly.contains(service.id))
                    'networkPartialRead': {
                      'timeoutMillis': assembly.configurations[service.id]![
                          'runtime.network.partialReadTimeoutMillis'],
                      'startsAt': 'firstApplicationByte',
                      'completesAt': 'completeFrameOrAggregatedMessage',
                      'fragmentOrControlResetsDeadline': false,
                      'businessExecutionIncluded': false,
                      'tlsScope': 'decryptedApplicationBytesOnly',
                      'expiryClosesConnection': true,
                      'admissionReleasedAfterActualClose': true,
                    },
                  if (service.remote && !webOnly.contains(service.id))
                    'networkRequest': {
                      'totalTimeoutMillis': assembly.configurations[service
                          .id]!['runtime.network.totalRequestTimeoutMillis'],
                      'businessWaitTimeoutMillis': assembly.configurations[
                          service.id]!['runtime.network.requestTimeoutMillis'],
                      'maxInboundFramesPerConnection':
                          assembly.configurations[service.id]![
                              'runtime.network.maxInboundFramesPerConnection'],
                      'maxInboundBytesPerConnection':
                          assembly.configurations[service.id]![
                              'runtime.network.maxInboundBytesPerConnection'],
                      'startsAt': 'completeApplicationFrame',
                      'completesAt': 'allResponseWritesFinished',
                      'queueOrStageResetsDeadline': false,
                      'expiryClosesConnection': true,
                      'actualBusinessPermitReleasedOnTimeout': false,
                      'automaticRetry': false,
                      'startedOperationOutcomeOnTimeout': 'unknown',
                    },
                  if (service.remote && !webOnly.contains(service.id))
                    'networkOutbound': {
                      'timeoutMillis': assembly.configurations[service.id]![
                          'runtime.network.writeTimeoutMillis'],
                      'maxPendingBytesPerConnection':
                          assembly.configurations[service.id]![
                              'runtime.network.maxPendingBytesPerConnection'],
                      'maxPendingBytesTotal': assembly.configurations[
                          service.id]!['runtime.network.maxPendingBytesTotal'],
                      'sharedAcrossSelectedTransports':
                          !webListeners.containsKey(service.id),
                      if (webListeners.containsKey(service.id))
                        'transportScope': 'non-http-listeners',
                      'startsAt': 'outboundBudgetAdmission',
                      'completesAt': 'allWritePromisesAndFlushFinished',
                      'expiryClosesConnection': true,
                      'cancellationReleasesBudget': false,
                      'automaticRetry': false,
                      'remoteOutcomeOnTimeout': 'unknown',
                    },
                  if (webListeners[service.id] case final listener?)
                    'networkHttpRequest': {
                      'listenerRef': listener.id,
                      'completeReadAndIdleTimeoutKey':
                          '${service.id}.runtime.network.totalRequestTimeoutMillis',
                      'totalRequestTimeoutKey':
                          '${service.id}.runtime.network.totalRequestTimeoutMillis',
                      'observationTimeoutKey':
                          '${service.id}.runtime.network.requestTimeoutMillis',
                      'connectionLimitKey':
                          '${service.id}.runtime.network.maxConnections',
                      'actualBusinessLimitKey':
                          '${service.id}.runtime.network.maxInflight',
                      if (ServiceEndpointSecurity.read(listener) ==
                          ServiceEndpointSecurity.tls)
                        'tlsHandshakeTimeoutKey':
                            '${service.id}.runtime.network.initializationTimeoutMillis',
                      'startsAt': 'completeHttpRequest',
                      'completesAt': 'responseWriteFinished',
                      'queueOrStageResetsDeadline': false,
                      'actualBusinessPermitReleasedOnTimeout': false,
                      'frameBudgetsApply': false,
                    },
                  'resources': [
                    if (assembly.configurations[service.id]!.callTracing)
                      'bounded-service-call-tracing',
                    if (assembly.otlpServices.contains(service.id))
                      'bounded-loopback-otlp-http',
                    if (assembly.stateDomains
                        .any((d) => d.owner == service.id)) ...[
                      'bounded-postgresql-pool',
                      'fenced-state-with-original-receipts',
                      'owned-lease-and-renewal',
                    ],
                    if (service.features.contains(OnlineCapability.userData))
                      'private-bounded-memory',
                    if (service.features.any((feature) =>
                        onlineCapabilityContribution(feature)
                            .usesTopicSnapshots))
                      'bounded-topic-snapshots',
                    for (final feature in service.features.where((f) =>
                        f != OnlineCapability.userData &&
                        f != OnlineCapability.statePush))
                      'owned-${feature.name}-state',
                    if (service.remote) ...[
                      if ((assembly.endpoints[service.id] ?? []).isNotEmpty)
                        'authenticated-listeners',
                      'bounded-handler',
                      'owned-executor',
                      if ((assembly.endpoints[service.id] ?? []).isNotEmpty)
                        'owned-io'
                    ]
                  ],
                  'startup': [
                    'validate-all-settings',
                    if ((assembly.endpoints[service.id] ?? []).any((endpoint) =>
                        ServiceEndpointSecurity.read(endpoint) ==
                        ServiceEndpointSecurity.tls))
                      'preflight-selected-tls-material',
                    if (service.remote) 'load-external-identity-material',
                    if (assembly.stateDomains.any((d) => d.owner == service.id))
                      'preflight-selected-state-material',
                    'prepare-selected-rules-and-budgets',
                    if (assembly.stateDomains.any((d) => d.owner == service.id))
                      'open-state-pool-acquire-lease-and-renewal',
                    'construct-selected-state',
                    'create-business',
                    if ((assembly.endpoints[service.id] ?? []).isNotEmpty)
                      'listen'
                  ],
                  'shutdown': [
                    if (assembly.stateDomains.any((d) => d.owner == service.id))
                      'seal-state-admission-and-quiesce-renewal',
                    if (service.remote) ...[
                      'stop-admission',
                      'drain-actual-requests',
                      'close-listeners-and-connections',
                    ],
                    if (assembly.stateDomains.any((d) => d.owner == service.id))
                      'drain-state-release-leases-and-close-pool',
                    if (service.remote) 'close-owned-executor-and-io',
                    'close-selected-state'
                  ],
                }
            ],
            'modules': snapshot.modules.map((m) => m.id).toList(),
            'generatorDependencies': [
              {
                'groupId': 'com.google.code.gson',
                'artifactId': 'gson',
                'version': '2.13.2'
              }
            ],
            'quality': generatedQualityManifest,
          })),
      ...runtimeDesignFiles(blueprint, plan, catalog, requirementRefs: refs),
      for (final source in snapshot.files)
        file(source.path, source.contents, source.sourceRef),
    ];
    appendGeneratedQualityFiles(files, (p, c) => file(p, c));
    files.add(file(
        'reports/file-ownership.json',
        const JsonEncoder.withIndent('  ').convert({
          'schema': 'zero.prototype.file-ownership',
          'schemaVersion': '1.0.0',
          'files': [
            for (final f in files)
              {
                'path': f.path,
                'owner': f.owner.name,
                'sourceRef': f.sourceRef,
                'requirementRefs': f.requirementRefs,
                'conflictPolicy': 'fail'
              }
          ],
        })));
    return GeneratedProject(
        projectId: blueprint.project.id,
        profileId: serviceAssemblyProfileId,
        files: List.unmodifiable(files));
  }

  String _readme(ServiceAssemblyPlan assembly, String projectId) =>
      '''# 按职责装配的独立 Java 工程

Java 21 / Maven；productionReady=false。全部 vendor 源码和构建配置随工程交付，不依赖父 checkout。
${ServiceLaunchGuide(assembly).summary}
${_processReadme(assembly)}
POSIX 使用冒号分隔 classpath。外部启动覆盖使用 UTF-8 Java properties，允许文件开头带 BOM。工程外材料路径可直接包含中文和空格，Windows 路径在值中可使用正斜杠。只允许已生成的配置键。${_materialReadme(assembly)}${assembly.network ? '\n\n进程启动前比较本次选中的固定监听。若有效地址和端口重叠，报出双方的端口键及可覆盖的地址键。并行直连按接收服务和协议共用监听。入口端口 0 由系统分配。实际监听启动失败时查看日志中的服务、传输、有效地址和覆盖键，原因链保留系统错误。' : ''}

${assembly.network ? '每个 TCP/WebSocket 入口按设计固定为回环明文或 TLS 加密，不能通过覆盖配置改变安全模式。TLS入口须提供 <服务ID>.<tcp或websocket>.tls.keyStoreFile 与 .tls.passwordFile 的外部文件路径；PKCS12最大1MiB，密码文件最大1024字节、严格UTF-8单行且至少12字符，允许末尾LF/CRLF。使用JDK TLS1.3/1.2，客户端必须验证证书信任与目标名称，WebSocket使用wss。所有选中服务的材料在业务工厂和线程/监听前预检；未选进程或明文入口不读取TLS材料，不自动降级。材料到期须重新装配，当前不自动轮换。必须先在覆盖文件中填写本次选定进程中每个在线服务的 <服务ID>.credentialsFile。外部文件每行是可信主体、TAB、强随机 token 的 SHA-256（64位小写十六进制）；无默认身份或口令。token 至少使用32字节密码学随机值的base64url编码，原token仅交给对应客户端，材料保存到工程外受保护位置，不提交或打包。未配置或无效材料在监听和线程取得前拒绝。启动输出 SERVICE_READY 及实际端口，回车或EOF关闭。' : (assembly.postgresqlRepositoryModules.isNotEmpty || assembly.mongoRepositoryModules.isNotEmpty || assembly.clickHouseViews.isNotEmpty) ? '本地服务按设计连接选中的外部资源，执行后输出 LOCAL_COMPLETE 并释放客户端。' : assembly.localActorModules.isNotEmpty ? '本地职责装配所选 Actor 执行域，完成后输出 LOCAL_COMPLETE。' : assembly.localPeriodicTaskModules.isNotEmpty ? '本地职责仅启动已绑定的周期维护任务，执行后输出 LOCAL_COMPLETE。' : assembly.redisCacheModules.isEmpty ? (assembly.calls.any((call) => call.targetModuleRef != null) ? '本地模块请求使用受管调用执行域，完成后输出 LOCAL_COMPLETE。不创建监听或认证资源。' : '本地模块装配完成后输出 LOCAL_COMPLETE，随后关闭。不创建网络监听。') : '本地服务通过覆盖文件连接所选 Redis，执行后输出 LOCAL_COMPLETE 并关闭缓存客户端。'}

服务与状态归属、最终配置值、单位、覆盖链和资源清单见 reports/service-assembly.json。
${_stateReadme(assembly)}
${_remoteReadme(assembly, projectId)}${assembly.directCalls.isEmpty ? '' : '\n${_directReadme(assembly)}'}${_nonKafkaTraceReadme(assembly)}${assembly.logExports.isEmpty ? '' : _logExportReadme}${assembly.logCollectors.any((route) => route.storage != null) ? _logCollectionReadme : ''}${assembly.logCollectors.any((route) => route.archive != null) ? _logArchiveReadme : ''}${assembly.logQueries.isEmpty ? '' : _logQueryReadme}
文字需求可关联已选能力；报告中的requirementBindings记录真实服务/契约去向，acceptancePlan保留用户计划。
确认需求仅确认意图，任意描述是否已实现仍未判定，用户案例始终标为尚未执行；文件中的requirementRefs只是追踪关联，不能作为业务已满足的证明。
项目默认可显式允许服务覆盖；运行时覆盖只允许已生成键，所有值在取得资源前校验。
运行值不使用0表示无限/默认${assembly.network ? '；端口0唯一表示操作系统分配临时端口' : ''}。

${assembly.network ? 'runtime.network.maxConnections是同一服务所有TCP/WebSocket入口共享的准入数N，从握手前一直计到实际关闭。每个所选入口另有一个受控接入/拒绝临时槽，总accepted channel上界N+入口数；系统监听backlog不在此计数。超额连接只走关闭，关闭未完成不继续取得拒绝槽。TCP connect成功不等于已通过服务准入；停止接入先封共享预算并关闭listener，已有连接随后按排空契约结束。精确数量见reports/service-assembly.json的networkAdmission。idleTimeoutMillis按已认证请求/推送提交计活动，不是读写进度期限；实际巡检和关闭仍受调度影响。closeMillis目前为单资源关闭额度，不是全进程硬期限。' : ''}

${assembly.network ? 'runtime.network.initializationTimeoutMillis默认10000毫秒（合法范围1–300000），是从服务端parent接受连接到首次通过身份验证的绝对期限，包含worker注册和WebSocket升级；零散字节、无效凭据和排队不会重置。到期请求关闭连接，排队业务在执行前仍检查期限，实际关闭前不释放连接预算。它不是业务请求总期限，也不是强制终止任意阻塞代码的保证。TCP和WebSocket共享同一服务的有效配置；配置与覆盖来源、起止点见reports/service-assembly.json。 runtime.network.partialReadTimeoutMillis默认10000毫秒（1–300000），从应用首字节到完整TCP帧或WebSocket聚合消息，部分字节、分片和控制帧不刷新期限；完整消息后的业务执行不计入。TLS只覆盖已解密应用字节，不代表半TLS记录受此期限保护。未完成初始化时两项期限独立生效，以先到期者关闭；同连接此前提交仍按原收据查询，不能视为全部未执行。' : ''}

${assembly.network ? '消息写完成期限writeTimeoutMillis默认10000毫秒（1–300000），从出站预算准入起算，包含EventLoop排队、编码、实际write和flush。到期请求关闭连接；返回的发送完成信号与字节归还仍等待真实写结束，取消观察不提前释放。EventLoop阻塞时关闭可能迟到，恢复后拒绝过期排队消息，不承诺强制终止阻塞代码。WRITE_TIMEOUT只表示远端结果可能未知；已发送内容可能已提交，业务按自己的幂等键/收据查询，不自动重试。每连接maxPendingBytesPerConnection默认524416字节，服务maxPendingBytesTotal默认8390656字节，两者范围128–268435456且前者不得超过后者；包含输入、编码上界和消息开销，单次超限明确拒绝。TCP/WebSocket显式共享服务总量，不随maxInflight隐式放大；不同服务各自计数。有效值及来源见configuration和networkOutbound，修改后重启。' : ''}

${assembly.network ? '请求全程期限totalRequestTimeoutMillis默认10000毫秒（1–300000），从完整应用消息准入起算，跨鉴权等待、排队、业务到全部响应写完不续期。与业务响应等待requestTimeoutMillis及单次写期限取先到者；业务等待先耗尽时可返回未知响应，总期限耗尽则关闭，不保证再送达错误。尚未开始的委托拒绝执行；已开始的业务不被强制终止，实际业务和写预算分别保持到真实结束，不自动重发。每连接maxInboundFramesPerConnection默认16条（1–65536），maxInboundBytesPerConnection默认262208字节（128–268435456），包含排队、活动业务观察与响应写，字节估算为载荷+扩展+每条128字节，两个上限取先到者；不扩协议单帧边界。TCP/WebSocket均实施，业务maxInflight另限制服务实际在途；期限和预算非法时在取得资源前拒绝。参见configuration和networkRequest，覆盖后重启。' : ''}

${assembly.network ? '关闭先停止新连接和新应用帧，实际业务、已接纳请求的响应写入与已提交推送共用drainMillis（D）的剩余时间。期限耗尽后关闭连接，不重置或重发。closeMillis（C）是每个资源的关闭等待上限：有L个TCP/WebSocket入口时，一个服务的显式等待预算保守合计D+(L+3)×C，包含入口、连接关闭确认、共享IO及业务执行器。多个服务依次关闭，预算相加；任意同步用户回调耗时和系统调度不在此合计内，不能据此保证进程硬退出。失败仍报告并保留原因，超时不代表实际业务已停止。' : ''}

${_capabilityReadme(assembly)}
${assembly.localCacheModules.isEmpty ? '' : '''
## 进程内缓存模块

在服务工厂中调用 `resources.localCache(moduleId)` 取得本服务的 `CacheService<String, String>`。模块实例各有自己的容量、TTL 和单值字节限制，键最大 128 UTF-8 字节。配置键以模块 ID 开头，有效值和来源见 `reports/service-assembly.json`。读取不续期，组合根关闭缓存，退出后内容丢失。
'''}${assembly.redisCacheModules.isEmpty ? '' : '''
## Redis 缓存模块

业务工厂使用 `resources.redisCache(moduleId)` 借用本服务的缓存，异步调用 `get`、`put` 或 `invalidate`。每个实例有独立键空间、TTL、连接及在途上限。原生连接、借用和读写使用模块配置的各阶段期限。关闭先停止受理并等待该实例的实际操作，再释放连接和执行域。Redis 按 TTL 管理已写入条目。

启动覆盖配置填写 `<模块ID>.redis.credentialsFile`，指向工程外的绝对材料路径。文件使用单行 `uri=redis://用户:密码@127.0.0.1:端口/0`，地址必须与画板声明一致。配置和日志只记录材料键及公开地址。启动先校验材料，再用所选客户端实际 PING。纯本地服务可用 `ServiceApplication --local <覆盖文件>` 启动。测试使用隔离 Redis 并传入 `-Dservice.test.settingsFile=<隔离覆盖文件>`。
'''}${assembly.localCacheServices.isEmpty ? '' : '''
所选服务可在业务工厂借用 `resources.localCache()`，类型为 `CacheService<String, String>`。get、put、invalidate 在本进程完成。未命中返回空值。每服务实例独享，键上限 128 UTF-8 字节，值字节、条目与写入后 TTL 见该服务的 `runtime.cache.local.*`。读不续期，超限输入拒绝，满额插入淘汰最早写入条目。组合根关闭资源，退出后缓存丢失。业务负责选择键与失效时机，持久状态继续由原存储负责。
'''}
${assembly.discoveryServices.isEmpty ? '' : '''
显式选中的服务通过 Nacos 发布当前监听。服务名为 `<服务ID>.tcp` 或 `<服务ID>.websocket`，分组见装配报告，目录缺省为 `${serviceDiscoveryGroup(projectId)}`。受保护的启动覆盖文件填写 `<服务ID>.discovery.credentialsFile`，指向工程外绝对路径。材料填写 `serverAddr`、`namespace`、`username` 和 `passwordFile`。密码文件为工程外绝对路径。选择 TLS 发现时另填 `trustCertificate` 指向用于验证 gRPC 的 PEM，HTTPS 登录由 Java 信任库验证。发现地址使用具体监听 IP 和实际端口。SDK 先验证就绪，业务和监听装配后才发布。发现选中但不可用时启动失败。${assembly.nacosPublications.isEmpty ? '' : '\n已连线的 Nacos 发布模块从装配报告的 publication 查看目标、分组与关系。材料中的 serverAddr 和 namespace 须完全匹配该节点，启动会先核对，再创建监听和发现客户端。'}

选中 Nacos 的工程执行原 quality 时需额外传入 `-Dservice.test.settingsFile=<受保护覆盖文件路径>`，其中包含所选服务的发现材料键。使用隔离 Nacos 命名空间，测试取得并撤销自己的临时监听注册。

业务可借用 `resources.discovery()` 查询同工程已发布入口的健康、启用快照。查询可能执行阻塞网络 I/O，应从可等待的受管业务域调用。端点快照不赋予业务身份或状态归属。关闭时停止新接入并撤销本次注册，按原期限排空，再关闭客户端。发现预算控制 Naming 请求和适配器等待，SDK 初始化、内部重连及同步清理各有实现边界。
'''}

${_postgresqlRepositoryReadme(assembly)}${_mongoRepositoryReadme(assembly)}${assembly.clickHouseViews.isEmpty ? '' : _clickHouseViewReadme}${_localActorReadme(assembly)}${_localPeriodicTaskReadme(assembly)}${_startupConfigReadme(assembly)}${_csvConfigReadme(assembly)}${_localLogReadme(assembly)}${_localMetricsReadme(assembly)}${assembly.network ? '''继续开发：新增自己的包/入口。单进程可使用 `new ServiceApplication(settings, serviceId -> resources -> new MyBusiness(resources))`；多个进程使用上面的forProcess选择入口。
服务可不选择任何附加能力：仍生成可运行的配置、生命周期与ServiceBusiness扩展入口；在线服务保留认证及有界网络，${(assembly.postgresqlRepositoryModules.isNotEmpty || assembly.mongoRepositoryModules.isNotEmpty || assembly.clickHouseViews.isNotEmpty) ? '外部资源模块各自持有连接及执行预算。' : assembly.redisCacheModules.isEmpty ? '本地模块不取得网络/后台资源。' : 'Redis 模块使用独立的受管客户端和连接预算。'}
主要玩法选择服务器执行时，同样通过ServiceBusiness提供自己的业务规则和权威状态处理；框架不会要求先实现完整玩法才允许生成，也不会因此自动引入房间。
无附加能力时默认业务返回OPERATION_NOT_SELECTED，不代表你的业务已实现。将自己的规则放在非受管包中并注入，正常再生成保留这些文件；不要编辑受管DefaultServiceBusiness。
ServiceBusiness 接收已验证主体和JSON请求，借用框架创建的私有数据/主题资源，业务无需重复连接或创建线程池。
${assembly.calls.isEmpty ? '' : '''已选服务调用通过ServiceBusiness.asynchronous((subject, request, context) -> context.call(链路ID, 业务请求))接入；链路/操作清单见reports/service-assembly.json的serviceCalls。固定目标仍持有自己的状态，复制有界请求/响应，不共用可变JSON。上下文显式携带原请求期限和可信身份，可传入异步续段；不包含token，不可改变调用服务。写入及普通调用身份须同时被两端允许；跨进程状态receipt查询核对调用方可信主体和原意图，不联系目标重新执行当前业务授权。原实际阶段终态后不能继续使用上下文发起调用。
当前同进程链路借用目标服务的受管执行器，由组合根统一关闭；监听只是按需借用执行资源。仅被其他服务调用的目标可不选择TCP/WebSocket，不取得Netty IO、网络定时任务或端口；原受保护凭据文件仍提供两端允许的主体名单，内部调用不传递token、不执行登录。内部调用与目标外部请求共用目标runtime.network.maxInflight实际预算。跨进程声明按实际传输装配；未知操作和可继续嵌套的调用循环阻断，不轮询其他状态owner；不重试、不回退。响应超时/观察取消不释放实际预算，不证明写入未执行；业务须提供原操作查询/恢复责任。所有服务先停止准入，内部调用和网络排空共用各服务同一起点的drainMillis，不逐阶段续期；随后关闭服务执行器和状态。
声明链路只接通框架调用，具体业务操作仍由用户Service实现；未选择链路不会生成ServiceCallRuntime或创建调用资源。'''}
${assembly.calls.any((call) => call.returnsDirectly) ? '''
报告中 returnDirectly=true 表示接收方处理后直接返回。使用这次请求的上下文继续发起服务调用会立即得到 SERVICE_CALL_NESTED_FORBIDDEN，尝试不占用下游名额。两个服务仍可从各自的入口独立发起请求。
''' : ''}
异步远端Service可通过ServiceBusiness.asynchronous((subject, request) -> actualStage)注入同一工厂；网络观察executeAsync返回的实际工作阶段，不需要业务阻塞join。阶段必须表示实际业务结束，不能用仅表示观察超时/取消的阶段替代；框架不会取消阶段或自动重试。响应等待超时仍占实际maxInflight名额，完成后释放；异步异常、取消或空阶段明确返回SERVICE_UNAVAILABLE_RESULT_UNKNOWN，并给出原操作查询责任，异常正文不外泄。已有同步lambda继续有效。纯本地executeLocal仍同步，调用异步适配器会明确拒绝，不隐式新建后台线程。ServiceNetwork.activeRequests()可查看实际在途数量。
可用三参构造的最后一个按服务工厂返回 ServiceRules，替换已选择能力的频道、权限、Boss定义/验证器等规则。
${assembly.calls.any((call) => call.operationContract != null) ? '''
自定义操作的 Java 类型与绑定见 service-assembly.json。调用方在异步业务上下文使用生成类的 call(context, linkId, request)。接收方在自己的服务工厂使用该类的 bind(handler, fallback)，处理已验证的主体和强类型请求，返回实际完成阶段中的 Response 或已声明的 Failure。默认实现返回未接线异常。普通网络入口不能绕过所选端口关系直接调用该操作。
关系期限以调用时刻与毫秒配置计算，与原请求期限取较早值。超时只结束观察，目标实际工作继续占用预算直至完成，无自动重试。运行请求与响应的字段、类型和错误码按对应版本校验。
''' : ''}${assembly.calls.any((call) => call.needsUserPortHandler) ? '''
模块提供端口使用同一操作类的 bindPort(resources, portId, handler)。在目标职责工厂中按报告的 targetPortRef 注册，工厂完成后关闭注册。同一契约的不同提供端口分别绑定。未注册端口的请求返回不可用。
''' : ''}规则配置先于全部资源/监听捕获一次并校验；没有选择的能力不会调用其规则getter。策略借用且必须线程安全，不得自行启动框架线程。
规则不能把凭据中不存在的主体变成可信用户，好友目标也须属于已知主体；默认只是最小参考规则，业务应按自身权限替换。
业务实例需线程安全，远端运行于受管业务域；只关闭自己新建的业务资源，借用资源由组合根关闭。
所选职责变化后先审查旧数据域/入口/来源；取消功能不会静默删除输入。再次生成保留新增用户文件，受管修改明确拒绝。

同一进程中每个服务拥有独立预算和状态；关闭先停止准入并等待实际任务，再关闭连接、执行资源及主题。
取消等待不能证明真实操作结束；关闭失败保留异常和实际终止状态，不强杀代码、不静默回退provider。
协议v2使用zero二进制帧910001/version2，大端8字节请求ID+严格UTF8 JSON；文本131072字节、完整帧131104字节为互通上限。
输入拒绝孤立Unicode代理字符。响应无法编码时保留请求ID并返回RESPONSE_NOT_REPRESENTABLE_RESULT_UNKNOWN；业务可能已提交，先按原操作键查询，不能当成未执行或自动重发。
请求外层是token与request，request.operation只能调用所选能力的操作；不存在任意客户端publish、直接上报伤害扣血或客户端写排行分数。
这是必要框架参考业务，未实现完整客户端/反作弊/完整社交，也未代表完整本轮验收。''' : '''## 本地业务扩展

在自己的 Java 包中实现 `ServiceBusiness`，通过 `ServiceApplication.forLocal(settings, serviceId -> resources -> new MyBusiness(resources))` 注入。`activeServices()` 返回实际创建的本地职责。

业务在调用 `executeLocal(serviceId, request)` 的线程同步执行，主体为 `local`。业务工厂借用所选资源，应用负责它们的关闭。使用 try-with-resources 管理应用生命周期。'''}

$runtimeDesignReadme${!assembly.messages.any((route) => !route.subscription && route.broker == null) ? '' : '''
## 同进程单向消息

报告的 `oneWayMessages` 列出发起服务、接收职责、载荷版本及实际预算。发起职责用生成契约类的 `send(context, linkId, payload)` 提交。返回的阶段在目标执行器受理后完成。接收职责用 `bind(handler, fallback)` 安装处理器，处理器的阶段决定实际名额何时释放。

交付为至多一次，目标容量用尽、关闭、主体无权或载荷不匹配时拒绝发送。总期限取本次发起上下文和关系期限中较早的一项。已受理工作过期、处理失败或缺少 handler 时记录关系 ID 和固定诊断码。处理进行中即使到期也继续占用名额，关闭按目标排空预算等待。
'''}${!assembly.messages.any((route) => route.broker != null && !route.subscription) ? '' : '''
## Kafka 单向消息

报告的 `oneWayMessages` 给出每条关系的固定主题和消费组。部署者先创建主题，为发起方提供该主题的 Describe/Write 权限，为接收方提供该主题的 Describe/Read 和指定消费组的 Read 权限。启动校验主题和接收方的分区分配。消息关系不需要回复主题或创建及删除主题的权限。

两个职责都提供 `<服务ID>.rpc.credentialsFile`。该路径指向工程外受保护的 Java properties 文件，包含 `bootstrap`、`username`、`password`、`trustCertificate`、`hmacKeyFile`、`expiresAt`。证书和 32 字节 HMAC 文件使用绝对路径，期限为 UTC 且距离当前时间最多 24 小时。两端使用共同的签名信任域，业务主体须同时出现在两端的服务身份材料中。

`send(context, linkId, payload)` 的成功表示生产者取得 Broker 确认。接收方用 `bind(handler, fallback)` 安装处理器，实际阶段结束才释放目标名额。已终止的业务处理、过期或拒绝记录可提交偏移。重平衡、进程中断或提交失败会让未提交记录再次交付，业务副作用可能重复。发送超时可能已写入 Broker，骨架没有业务自动重试、死信、收据或持久去重。
'''}${assembly.messages.any((route) => route.targetModuleRef != null) ? '''
模块接收端口在所属职责工厂中用生成消息类的 `bindPort(resources, portId, handler)` 注册。端口 ID 使用报告中的 `targetPortRef`。不同模块的提供端口分别注册，工厂完成后封闭注册。

''' : ''}${!assembly.messages.any((route) => route.subscription && route.broker == null) ? '' : '''
## 同进程发布订阅

通过生成载荷类的 `publish(context, sourcePortId, payload)` 按发布端口提交。返回结果按稳定订阅关系 ID 列出 `ACCEPTED` 或 `REJECTED`。每条关系的期限从同一次发布起算，并受原上下文约束。目标独立受理，局部拒绝保留其他目标已受理的工作。

接收职责使用生成载荷类的 `subscribe(linkId, handler, fallback)` 安装指定关系的处理器。报告的 `publications` 列出版本化载荷和每个订阅方的实际预算。容量由接收方的实际阶段释放，过期、处理失败或未绑定处理器通过固定诊断码和订阅关系 ID 记录。
'''}${!assembly.messages.any((route) => route.subscription && route.broker != null) ? '' : '''
## Kafka 发布订阅

报告的 `publications` 按发布端口列出一个共享主题，每条订阅列出独立消费组。部署者预建主题并授予发起方 Describe/Write，给订阅方授予主题 Describe/Read 和其组的 Read。各职责提供工程外的 `<服务ID>.rpc.credentialsFile`，使用 `bootstrap`、`username`、`password`、`trustCertificate`、`hmacKeyFile`、`expiresAt` 六键。证书和 32 字节 HMAC 使用绝对路径，材料期限为 UTC 且最多 24 小时。

`publishKafka(context, portId, payload)` 的阶段等待一条记录的 Broker 确认。接收方使用 `subscribe(linkId, handler, fallback)`。各组独立处理、提交和重投，各自占用目标实际预算。发布确认与订阅处理结果分别观察。使用 `mvn -Pquality verify -Dservice.test.settingsFile=<隔离覆盖文件>` 进行真实 Kafka 验收。
'''}${assembly.ingress.isEmpty ? '' : '''
## 类型化客户端入口

装配报告的 `operationIngress` 列出两端端口、实际监听、职责和操作版本。业务工厂使用对应契约类的 `bind(handler, fallback)`。客户端用 `encodeRequest(request)` 生成外层 `request` 对象，按选定监听发送现有二进制帧及认证令牌。成功载荷或声明错误使用 `decodeResult`，含 `errorCode` 的帧表示入口或框架错误。WebSocket 使用 `/services`。

框架认证后校验职责、实际监听和操作版本，检查请求及响应字段。沿用 `runtime.network.totalRequestTimeoutMillis` 的原帧期限、`requestTimeoutMillis` 的响应观察期限，以及 `maxInflight` 的实际工作预算。观察到期后，实际任务仍占名额直至完成。骨架会为尚未接入的 handler 返回 `OPERATION_NOT_IMPLEMENTED`。
'''}${assembly.ingress.any((route) => route.transport == 'http') ? '''

### 外部 HTTP/HTTPS

`SERVICE_READY` 的 `httpIngress` 是外部 Web 入口的实际端口。使用装配报告 `operationIngress` 中的 `scheme`、`http.method` 和 `http.path`。`Authorization` 提供 `Bearer <token>`，身份来自工程外的职责凭据。GET 不携带正文。POST 使用 `Content-Type: application/json`，正文是请求参数对象。成功返回类型化 `payload`，声明的错误通过契约解码。默认业务未绑定的操作返回 HTTP 501。`ServiceApplication.webPort(serviceId)` 可查询实际端口。

HTTPS 使用 `<服务ID>.http.tls.keyStoreFile` 和 `<服务ID>.http.tls.passwordFile` 指向外部 PKCS12 和口令文件。若使用材料别名，覆盖文件使用上面列出的外部键。客户端校验证书信任和名称。回环 HTTP 使用相同的 Bearer 身份。Web 与同职责的 TCP、WebSocket、KCP 共用连接和实际业务预算。外部 Web 入口在工程中独立于服务间签名 HTTP 和 Nacos 的 TCP/WebSocket 发布。

`networkHttpRequest` 单独列出 HTTP 生效的期限及预算键。HTTP 的完整读取和空闲期消费 `totalRequestTimeoutMillis`，完整请求聚合后进入同一键设定的响应总期限。Netty HTTP 串行派发，等待队列有独立的条数及正文字节边界。TCP、WebSocket 和 KCP 的帧预算仅用于各自的接线。
''' : ''}${assembly.ingress.any((route) => route.transport == 'kcp') ? '''

## KCP 客户端入口

使用具体可达 IP 配置监听地址。KCP 的 `<服务ID>.kcp.port` 是 TLS TCP 控制端口，`<服务ID>.kcp.dataPort` 是 UDP 数据端口；两个空间独立，0 分别交由系统分配。控制端的 `.kcp.tls.keyStoreFile` 与 `.kcp.tls.passwordFile` 接受工程外 PKCS12 和口令文件。职责凭据文件仍使用原令牌摘要格式。

客户端用 `ServiceKcpControl.open(host, port, trust, token, timeout)` 验证证书并取连接描述。将 `connectInfo()` 交给框架 `KcpClient`，整个会话持有该控制连接。用生成契约的 `encodeRequest` 和 `ServiceKcpControl.request` 构造数据帧，响应按同一关联号及操作结果解码。数据帧不重复携带令牌。模块端口用 `bindPort(resources, portId, handler)` 注册。对端使用签发的 AEAD 策略。票据最长 30 分钟，控制连接关闭或材料期限到达后须重新认证取得新票据。
''' : ''}${assembly.localCallServices.isEmpty ? '' : '''
## 本地异步调用

为参与同进程自定义调用的本地职责使用 `executeLocalAsync(serviceId, request)`，业务工厂通过生成的请求和 handler 适配接入所选端口关系。入口主体固定为 `local`。非参与职责可继续调用 `executeLocal`。在途、入口期限与排空预算由 `runtime.localCall.*` 配置并在装配报告中解释。到期或取消观察不释放实际名额。关闭先封入口和排空，若排空失败，借用资源延后到实际完成时关闭。
'''}${!assembly.network && assembly.calls.any((call) => call.targetModuleRef != null) ? '''
## 模块提供端口

在目标职责工厂调用生成契约类的 `bindPort(resources, portId, handler)`。装配报告列出 `targetPortRef`。同一契约的多个模块端口分别注册，工厂返回后关闭注册。模块关系缺少处理器时明确失败，按本地调用预算完成排空。

''' : ''}${assembly.calls.any((call) => call.waitsSynchronously) ? '''
## 受控同步等待

报告标记 `execution=sync` 的本地关系通过生成契约类的 `callAndWait(context, linkId, request)` 调用。它只能在持有本次上下文的受管本地 handler 线程使用。期限和中断结束调用方等待，目标继续持有实际执行名额。异步关系使用原 `call` 方法。
''' : ''}${assembly.localCacheAccesses.isEmpty ? '' : '''
## 按资源关系借用缓存

在职责业务工厂中使用 `resources.localCacheForLink(linkId)`。稳定关系 ID、两端端口、目标缓存实例及其启动键见 `reports/service-assembly.json` 的 `resourceAccesses`。借用结果与按目标模块 ID 取得的是同一个 `CacheService<String, String>`。由组合根管理其生命周期。
'''}
''';
}

List<Map<String, Object>> _kafkaClusters(ServiceAssemblyPlan assembly) {
  final clusters = <String, List<Map<String, Object>>>{};
  for (final entry in assembly.kafkaBrokers.entries) {
    final role = entry.key;
    (clusters[entry.value.id] ??= []).add({
      'service': role,
      if (assembly.processFor(role) case final process?) 'process': process,
      if (entry.value.environmentRef case final environment?) 'environment': environment,
      if (entry.value.bootstrap case final bootstrap?) 'bootstrap': bootstrap,
      'addressSource': entry.value.hasEnvironmentOverride
          ? 'environment:${entry.value.environmentRef}'
          : entry.value.bootstrap == null ? 'deployment-material' : 'resource',
      'materialKey': assembly.materialKey('$role.rpc.credentialsFile'),
      'clientRoles': [
        if (assembly.calls.any((call) => call.brokerRef == entry.value.id && (call.source == role || call.target == role))) 'request-response',
        if (assembly.messages.any((route) => route.broker?.id == entry.value.id && (route.source.id == role || route.target.id == role))) 'message',
      ],
    });
  }
  return [
    for (final entry in clusters.entries)
      {
        'id': entry.key,
        if (assembly.kafkaBrokers.values
                .firstWhere((broker) => broker.id == entry.key)
                .expectedClusterId case final id?)
          'expectedClusterId': id,
        'participants': entry.value,
      },
  ];
}

Map<String, Object?> _messageRouteReport(ServiceMessagePlan route,
    ServiceAssemblyPlan plan, String projectId) {
  final budget =
      '${route.target.id}.runtime.${route.target.remote ? 'network' : 'localCall'}';
  return {
    'id': route.id,
    'sourceService': route.source.id,
    'targetService': route.target.id,
    'sourcePortRef': route.link.sourcePortRef,
    'targetPortRef': route.link.targetPortRef,
    if (route.sourceModuleRef case final module?) 'sourceModuleRef': module,
    if (route.targetModuleRef case final module?) 'targetModuleRef': module,
    if (route.broker == null) 'ownerProcess': route.process,
    if (route.broker case final broker?) ...{
      'sourceProcess': plan.processFor(route.source.id),
      'targetProcess': plan.processFor(route.target.id),
      'brokerRef': broker.id,
      'brokerName': broker.name,
      'requiredBootstrap': plan.kafkaBrokers[route.source.id]?.bootstrap,
      if (plan.kafkaBrokers[route.source.id]?.bootstrap != plan.kafkaBrokers[route.target.id]?.bootstrap)
        'targetRequiredBootstrap': plan.kafkaBrokers[route.target.id]?.bootstrap,
      'topic': serviceKafkaRouteTopic(projectId, route),
      'group': serviceKafkaRouteGroup(projectId, route),
      'sourceMaterialKey': plan.materialKey('${route.source.id}.rpc.credentialsFile'),
      'targetMaterialKey': plan.materialKey('${route.target.id}.rpc.credentialsFile'),
      'senderBudget': '${route.source.id}.runtime.rpc.maxInflight',
      'senderDeadline': '${route.source.id}.runtime.rpc.requestTimeoutMillis',
      if (plan.tracedServices.contains(route.source.id) || plan.tracedServices.contains(route.target.id))
        'trace': {
          'producer': plan.tracedServices.contains(route.source.id),
          'consumer': plan.tracedServices.contains(route.target.id),
          'parent': 'signed-kafka-envelope',
        },
      'commitAfter': 'terminal-record-disposition',
      'beforeCommit': 'possible-broker-redelivery',
      'replyTopicUsed': false,
      'durableDeduplication': false,
    },
    'runtimeLocation': route.target.remote ? 'online' : 'local',
    ...route.link.messageBinding!.toJson(),
    'messageContractRef': route.contract.id,
    'version': route.contract.version,
    'selector': 'message:${route.contract.wireMessage}',
    'messageJavaClass': serviceMessageClass(route.contract),
    'payload': [
      for (final field in route.contract.payload)
        {'name': field.name, 'type': field.type.name},
    ],
    'senderCompletion': route.broker == null ? 'target-executor-accepted' : 'broker-producer-acknowledged',
    'receiverOutcome': 'actual-handler-stage',
    'receiverFailureDiagnostics': route.broker == null
        ? ['SERVICE_MESSAGE_DEADLINE_EXCEEDED', 'SERVICE_MESSAGE_HANDLER_FAILED', 'SERVICE_MESSAGE_HANDLER_UNBOUND']
        : ['KAFKA_MESSAGE_REQUEST_REJECTED', 'KAFKA_MESSAGE_HANDLER_FAILED', 'KAFKA_MESSAGE_CONSUMER_RESTARTING'],
    'actualBudget': '$budget.maxInflight',
    'drainDeadline': '$budget.drainMillis',
  };
}

const _logCollectionReadme = '''

### Kafka 日志采集与 ClickHouse

采集进程使用蓝图选择的 Kafka 主题与消费组。为该模块的
`<module>.collector.kafka.credentialsFile` 提供外部 UTF-8 属性文件，包含
`bootstrap`、`username`、`password` 和绝对路径 `trustCertificate`，并授予该账号读取主题及消费组权限。
为 `<module>.collector.clickhouse.credentialsFile` 提供外部 UTF-8 属性文件，包含
`username` 和 `password`，并为该账号授予目标表的 INSERT 权限。
使用蓝图中的数据库与表名预建下列表结构。HTTPS 使用 JVM 信任库，回环 HTTP 用于本机测试。

```sql
CREATE TABLE log_db.log_events (
  topic String, partition UInt32, offset UInt64, record String
) ENGINE = MergeTree ORDER BY (topic, partition, offset)
SETTINGS non_replicated_deduplication_window = 64;
```

每个 Kafka 坐标写入一行。整批写入均得到 ClickHouse 同步确认后，采集器才提交消费偏移。
存储失败时重新加入消费组，从已提交的偏移重投。存储确认与 Kafka 提交之间的重启也可能产生重投，
部署可通过表的去重配置和 Kafka 坐标处理重复记录。消费组初次启动从最早可用偏移读取。
无效日志使该模块停止消费并保留偏移，修正来源后重新启动。`LOG_COLLECTOR` 日志报告状态和提交计数。
''';

const _logArchiveReadme = '''

### Hadoop 日志归档

采集模块的 `<module>.collector.kafka.credentialsFile` 提供 `bootstrap`、`username`、`password`
和绝对路径 `trustCertificate`，账号需具备所选主题及消费组的读取权限。
配置 Hadoop 下游时，使用预建的专用目录，为采集账号授予读取、创建和重命名权限。
部署覆盖 `<module>.collector.hadoop.credentialsFile` 指向工程外 UTF-8 属性文件，包含绝对路径
`delegationTokenFile` 和 `trustCertificate`。委托令牌由 Kerberos HDFS 部署提供，更新材料后重启采集进程。
NameNode 与允许的 DataNode 使用 HTTPS 和部署指定的信任证书。DataNode 使用 NameNode 返回的可解析主机名及端口。记录按 Kafka 主题、分区与偏移命名；超过 HDFS 默认文件名长度时使用带下划线前缀的主题摘要。
同名记录需要逐字节一致。配置多个下游时，每个下游均确认整批写入后才提交 Kafka 偏移。
未完成的临时文件以 `.pending-` 开头，部署可在采集进程停止后核对并清理。
quality 使用隔离 HDFS 材料和预建测试目录，通过 `-Dservice.test.settingsFile` 和
`-Dservice.test.hadoop.directory` 指定。测试会在该目录写入合成记录。
''';

const _logQueryReadme = '''

### 已采集日志读取

在关系选择的 TLS TCP 入口使用服务协议 v2。请求外层使用职责的认证 token，内层字段为
`operation=readCollectedLogsV1`、`relation`、`partition`、`offset`、`limit`，数值字段使用十进制字符串。
按分区从包含式偏移读取，成功返回 `records` 与 `nextOffset`，无后续项时游标为 null。
请求只访问该关系选择的主题和存储表。只有蓝图列出的认证主体可读取。部署为
`<relation>.logQuery.credentialsFile` 提供独立的 `username`、`password` UTF-8 属性文件，账号只授予该表 SELECT。
同一坐标的相同载荷归并，异内容返回冲突。达到页面或查询预算时返回明确错误，可按原游标缩小页长后重新读取。
''';

const _logExportReadme = '''

### Kafka 日志出口

为每个所选日志模块预建 `reports/service-assembly.json` 中的主题，授予发送账号该主题的 Describe 和 Write 权限。工程外启动覆盖填写 `<模块ID>.log.kafka.credentialsFile`，指向绝对路径。该 UTF-8 properties 文件只包含 `bootstrap`、`username`、`password`、`trustCertificate`，其中证书为绝对路径的 PEM 信任文件。Broker 地址须符合设计中的公开约束，连接使用 SASL_SSL 并验证服务端名称。仓库外质量验证在隔离 Broker 上使用 `-Dservice.test.settingsFile=<受保护覆盖文件绝对路径>`。

业务继续调用所属模块的 `append`。安全校验通过的记录保留在本地有界历史，并尽力排队发送版本化 UTF-8 JSON。队列容量包含一个实际在途记录。`exportSnapshot` 提供确认、拒绝、失败及关闭丢弃计数。发送失败保持本地记录，关闭到期时在途结果可能未知。出口无需业务请求签名材料。
''';

String _stateReadme(ServiceAssemblyPlan plan) => plan.stateDomains.isEmpty
    ? ''
    : '''
已选持久服务状态：${plan.stateDomains.map((d) => '${d.name}（${d.id}）由${d.owner}负责，代际${d.generation}').join('；')}。
它独立于参考用户数据/聊天等内存能力，不会把这些参考能力自动改成数据库存储，也不隐式选用房间、Kafka或分布式集群。

运行前在外部覆盖配置填写每个状态负责服务的 <服务ID>.state.credentialsFile，指向工程外受保护的Java properties文件。文件严格四键：jdbcUrl、username、password、tablePrefix；使用真实PostgreSQL连接及本项目自有表前缀（字母开头，后接字母/数字/下划线，总长1..40）。禁止将秘密放入蓝图、源码或命令行。首次启动会创建本表族的schema对象，账号需有相应权限；既有数据和收据不会被删除或自动迁移。
每服务一个有界连接池，每个状态域一个权威租约和受管续约任务；所选进程的材料在资源与业务工厂之前统一预检，未选服务不读取材料。重复启动同一域/代际会明确拒绝竞争owner，不任意接管。租约失效停止写入，不自动重新取得或切换到内存；收据查询仍明确返回历史结果、未观察到或存储错误。
runtime.state.* 的有效值、单位和覆盖来源见configuration；maxInflight在提交和收据查询间共享，无等待队列，超量返回ZERO-OWNERSHIP-OVERLOADED，停止后返回ZERO-OWNERSHIP-CLOSED。maxConnections限制池，databaseTimeoutMillis限制数据库阶段，且须小于leaseMillis；多次SQL不拥有一个新的完整请求期限。inputBytes/stateBytes/responseBytes按UTF-8计算，超限拒绝，不能靠调整参数放宽协议互通上限。默认值与合法范围来自工具共享配置元数据。

storageRecords、receiptRecords、storageBytes限制同一PostgreSQL表族跨数据域/代际的持久状态记录、收据记录和逻辑载荷总量；载荷包括状态以及收据中的请求/结果（重复存储也计入），不是物理磁盘配额，不包含索引、WAL、备份。数据库触发器在同一提交事务中执行预算；满额返回ZERO-OWNERSHIP-STORAGE-CAPACITY并拒绝该事务，已有查询/原结果回放继续，不自动淘汰收据。多个服务共用表族时须使用相同上限；调整预算先停止所有有效owner，不能降到已有使用量以下。首次升级需要建立预算表/函数/触发器的权限并计算旧数据，材料和数据保持；建议先备份并停止旧写入进程。预算不足时按容量计划扩额，不改请求ID重发或删除历史来掩盖未知结果。

业务只需借用 resources.state("<状态域ID>").bind(Set.of("replace"), (intent, current) -> new OwnedStateService.Change(intent.input(), "accepted"))，在业务工厂注册所选域，返回值也可作为本服务的直接入口。${plan.calls.any((call) => call.typedStateOwner != null) ? '类型化关系在规则未注册时拒绝调用，旧式状态关系缺少绑定在启动发布前拒绝' : '每个被调用域必须注册一次，缺少绑定在启动发布前拒绝'}；任意ServiceBusiness不能替代持久幂等变更。示例仅说明扩展接口；业务决定操作权限和状态规则。Mutation必须线程安全且无IO/外部副作用；并发时可能重新计算，只有CAS提交和原收据具备原子性，不承诺任意业务副作用恰好一次。不要关闭借用资源或自行创建池/租约/线程。
${plan.calls.any((call) => call.stateDomainRef != null && call.typedStateOwner == null) ? '默认入口使用DefaultServiceCalls注册replace参考规则，认证主体共享一条记录：把input保存为新状态，原响应为stored。调用方请求为 {"operation":"call","link":"<已选链路ID>","request":{"operation":"commit","action":"replace","requestId":"<稳定请求ID>","expectedVersion":"0","input":"示例"}}；置于原token/request认证信封中。查询使用允许receipt的链路和完整原意图。该共享记录仅用于验证脚手架，不是业务权限规则；生产业务请用自有工厂替换。未选调用不生成此入口，自定义工厂不隐式混入参考规则。' : ''}
${plan.calls.any((call) => call.typedStateOwner != null) ? '类型化权威状态关系使用所选操作的生成请求和响应类型。提交捕获排队前的权威栅栏，查询核对完整原意图。\n' : ''}${plan.calls.any((call) => call.typedStateOwner != null && call.targetModuleRef != null) ? '报告中的权威状态模块提供端口由选定状态域处理。目标职责通过 resources.state(domainId).bind 注册变更规则。\n' : ''}该适配器请求严格五字段：operation（commit或receipt）、action、requestId、expectedVersion（十进制字符串）、input（文本）。可信主体来自框架认证；细粒度业务权限由Mutation验证。COMMITTED表示已提交，REPLAYED返回同一原响应；同requestId改变原意图会冲突，版本冲突不会自动重算重发。超时或连接失败可能已提交，保存完整原主体/操作/请求ID/版本/输入，以receipt查询；UNOBSERVED仅代表查询时尚未观察到，不能解释成未执行。原始execute/lookup接口同样受状态预算及原请求剩余期限约束，仅在受管业务IO域调用。
状态使用OwnedStatePayloadCodec v1，不能把旧String codec表族直接复用。改名保留稳定ID；修改负责服务、代际或来源只改变装配声明，不自动移动数据库或丢弃旧数据。当前无自动收据清理，部署须管理独立测试/业务表族的持久空间；不宣称无限保留容量或自动HA。关闭封准入/停续约，等待真实操作后释放租约和池，再关服务执行域；超期明确报告，不强杀用户代码。

本工程测试实际使用PostgreSQL，必须提供专用测试数据库材料：
`mvn -B -Pquality clean verify "-Dservice.test.settingsFile=<受保护测试覆盖配置路径>"`
测试配置包含同名state.credentialsFile路径；凭据须允许创建隔离测试表族，不能指向生产数据库。测试在原材料同一受保护目录创建自有临时材料（需目录写权限），每次使用独立gtest_UUID表族，finally清理临时材料，数据库测试表族保留。缺少前置会失败，不skip、不回退内存。与Kafka调用组合时同一配置还须提供所选RPC测试材料。原网络组件断言仍验证其所选组件，ServiceStateAssemblyTest验证完整根和真实PG；所选状态调用另由ServiceStateCallAssemblyTest验证原意图、原结果查询、授权、并发版本与缺少绑定回滚。组件测试不能替代独立JVM验收或生产容量证明。
''';

String _startupConfigReadme(ServiceAssemblyPlan plan) {
  if (plan.startupConfigModules.isEmpty) return '';
  return '''
## 本地启动配置

业务工厂以 `resources.configuration(moduleId)` 取得本职责的不可变 `ZeroConfig` 快照。使用 `get`、`require` 或 `origin` 读取，文件键的来源为 `FILE`。快照随本次启动冻结，修改源文件后在下次启动读取新值。

在启动覆盖文件中为 `<模块ID>.config.propertiesFile` 提供工程外的绝对文件路径。实际文件采用 UTF-8 Java properties，拒绝重复键和非法编码。每模块限制读取字节及条目数，全部选中快照加载后才执行业务工厂。生成模板只记录路径键与预算。`mvn -Pquality -Dservice.test.settingsFile=<测试覆盖文件> verify` 使用隔离的本地测试配置。

''';
}


String _csvConfigReadme(ServiceAssemblyPlan plan) {
  if (plan.csvConfigModules.isEmpty) return '';
  final modules = plan.csvConfigModules
      .map((module) => '${module.spec.id}（${module.spec.ownerRef}）')
      .join('、');
  final nacos = plan.csvConfigModules.any((module) => module.nacosSource != null);
  final directoryInstructions = nacos
      ? '以目录为来源的实例使用 `<模块ID>.config.csvDirectory`，指向工程外含 UTF-8 CSV 的绝对目录。'
      : '为每个实例在启动覆盖文件中填写 `<模块ID>.config.csvDirectory`，指向工程外的绝对目录。各目录提供表定义声明的 UTF-8 CSV。';
  return '''

CSV 启动表模块为 $modules。表定义和字段类型见 `config-schema.json`。${directoryInstructions}全部选中实例通过表头、类型、主键、引用和预算校验后，业务工厂可通过 `resources.csvConfiguration(moduleId)` 借用本职责的只读 `GameConfig`。
'''+ (plan.csvConfigModules.any((module) => module.reload) ? '''

选用 CSV 热重载的职责可通过 `resources.csvReload(moduleId)` 借用版本化接口。
`current()` 返回当前完整快照，`refresh(expectedRevision)` 在受管 IO 中重读${nacos ? '选定来源' : '固定目录'}。
请在读取期间保持源文件集合静止。新快照通过整包校验后发布，坏包保持旧版本。
同一模块只接受一个在途刷新。关闭后保留已借出的快照，未发布的在途候选不会替换它。
热重载模块通过 `csvConfiguration` 取得启动快照，通过 `csvReload` 读取当前版本。
''' : '') + (nacos ? '''

选用 Nacos 的模块在 `reports/service-assembly.json` 的 `csvConfigModules` 列出端点、命名空间、配置组、dataId、期限和令牌文件键。部署者授予所选配置的读取权限，并将外部令牌文件路径填入 `<模块ID>.config.nacosTokenFile`。每次读取重新载入令牌文件。连接使用 HTTPS 和 JVM 信任配置，隔离环境可用回环 HTTP。

Nacos 3 配置的内容为含 `schemaHash` 和 `tables` 的 JSON 对象。摘要使用 `GameConfig.schemaHash()`，`tables` 从生成的 schema 中列出的每个文件名映射到完整 UTF-8 CSV 文本。发布整项配置后用既有版本化刷新接口读取，原子发布全部表并验证表间引用。无授权、获取失败或完整内容校验失败保留现有快照，首次加载不成功时在业务工厂前退出。用 `-Dservice.test.settingsFile=<工程外覆盖文件>` 运行 Maven quality 的选定来源测试。
''' : '');
}


String _localLogReadme(ServiceAssemblyPlan plan) {
  if (plan.localLogModules.isEmpty) return '';
  final modules = plan.localLogModules
      .map((module) => '${module.spec.id}（${module.spec.ownerRef}）')
      .join('、');
  return '''

本地日志模块为 $modules。业务工厂通过 resources.logs(moduleId) 借用本职责的 ServiceLocalLog。日志来源使用职责 ID 和模块 ID。所有记录经过框架的敏感内容拒绝及标识脱敏，再写入该实例的有界历史。records() 返回只读快照，droppedRecords() 返回容量淘汰数。
''';
}


String _localMetricsReadme(ServiceAssemblyPlan plan) {
  if (plan.localMetricsModules.isEmpty) return '';
  final modules = plan.localMetricsModules
      .map((module) => '${module.spec.id}（${module.spec.ownerRef}）')
      .join('、');
  final observation = plan.metricObservations.isEmpty
      ? '该模块不启动线程或导出监听。'
      : '已选观察关系使用所属职责的执行器，通过本机回环 HTTP 提供只读快照。'
          '覆盖文件中的指标模块 tokenFile 指向工程外绝对路径，内容为 43–128 个 URL 安全字符。'
          '使用该模块的 Bearer 令牌访问 /metrics，实际端口见 METRICS_READY 或 metricObservationPort(moduleId)。'
          '运行时关闭会释放监听。';
  return '''

本地指标模块为 $modules。业务工厂通过 resources.metrics(moduleId) 借用本职责的 MetricRegistry，显式注册定义并记录样本。每个实例独立保留有界历史，满时淘汰最早样本。启动时创建空注册表。$observation
''';
}

String _localPeriodicTaskReadme(ServiceAssemblyPlan plan) {
  if (plan.localPeriodicTaskModules.isEmpty) return '';
  if (plan.localPeriodicTaskModules.any((task) => task.quartz)) {
    return '''

### 周期维护与 Quartz 调度

在业务工厂用 `resources.periodicTask(moduleId).bind(action)` 为所属模块绑定动作。
实际动作返回 `CompletionStage`，同一模块最多运行一个阶段，关闭等待已开始的阶段。
Quartz 按 UTC 时、分、秒触发，−1 匹配该单位的每个值。至少固定一个字段。
调度采用 RAMJobStore，错过或任务忙时的触发跳过。固定延迟模块继续使用其触发间隔。
未绑定模块保持空闲。各模块的有效值、来源和部署键见装配报告。
''';
  }
  return '''
## 本地周期维护任务

在业务工厂中调用 `resources.periodicTask(moduleId).bind(action)` 绑定一次。`action` 返回业务实际完成的 `CompletionStage`。所有工厂及已选资源就绪后开始触发，未绑定的模块保持空闲。

触发间隔与关闭排空期限按模块配置。前一动作仍在运行时跳过重叠触发。失败计入 `failureCount()`，后续触发继续。关闭先停止新触发，再等待已开始动作。超过排空预算会报告失败，实际阶段结束后释放本模块资源。

''';
}

String _localActorReadme(ServiceAssemblyPlan plan) {
  if (plan.localActorModules.isEmpty) return '';
  return '''
## 本地 Actor 执行域

业务工厂使用 `resources.actor(moduleId)` 借用本职责的 `ActorScheduler`。用业务自己的消息类型和 `ActorHandler` 注册处理器，再以 `ActorMessage` 选择 `LaneKey` 投递。同一 Lane 顺序推进实际阶段，不同 Lane 可以独立工作。每个执行域有自己的线程、邮箱预算及关闭期限，生效值与来源见装配报告。

执行观察超时会隔离该 Lane。已开始的实际阶段继续占用名额至结束。关闭停止受理并拒绝排队消息，等待已开始的处理。排空超时会报告失败，实际阶段结束时释放该模块的线程和计时器。生命周期由组合根线程管理。

''';
}

const _clickHouseViewReadme = '''

### ClickHouse 只读视图

在 `reports/service-assembly.json` 的 `clickHouseViews` 核对所选职责、关联进程、视图、投影、等值匹配列、行数、期限和并发上限。部署者预建视图，并为查询账号授予该视图的 SELECT。生产连接使用 HTTPS 及 JVM 信任库。回环 HTTP 可用于隔离开发环境。

将 `<模块ID>.clickhouseView.credentialsFile` 指向工程外 UTF-8 属性文件，填写 `username` 和 `password`。构造应用时校验本次选中职责的材料。业务通过 `resources.clickHouseView(moduleId).query(key)` 异步查询。String 键最长 256 个 UTF-8 字节，UInt64 使用无符号十进制。项目使用 ClickHouse 查询参数绑定键值，行数或字节越界及未预期的投影字段会报错。应用关闭时取消查询并释放 HTTP 客户端。

运行 Maven quality 时使用 `-Dservice.test.settingsFile=<外部覆盖文件>` 提供所选模块的测试凭据。

''';

String _postgresqlRepositoryReadme(ServiceAssemblyPlan plan) {
  if (plan.postgresqlRepositoryModules.isEmpty) return '';
  return '''
## PostgreSQL Repository 模块

业务工厂用 `resources.repository(moduleId)` 借用本服务选中的工厂。用 `RepositoryDefinition` 声明业务自己的版本化实体及 codec，获得异步 `CrudRepository`。各实例具有独立连接池与工作队列，连接配置是各驱动阶段的上限。关闭停止受理，等待实际存储操作后释放连接。写入失败可能留下未知结果，工程没有自动重试。

首批目标为同机回环，使用画板指定的数据库及 `public` 中的现有表。部署者在该数据库预建信封表并只授权应用角色连接、使用 schema 以及对该表执行 SELECT、INSERT、UPDATE、DELETE。将示例表名替换为设计中声明的实际表名。

```sql
CREATE TABLE public.repository_records (
  namespace varchar(128) NOT NULL,
  collection varchar(128) NOT NULL,
  id varchar(512) NOT NULL,
  version bigint NOT NULL,
  schema_version integer NOT NULL,
  codec_version integer NOT NULL,
  updated_at_epoch_millis bigint NOT NULL,
  payload bytea NOT NULL,
  PRIMARY KEY (namespace, collection, id)
);
```

在覆盖文件中将 `<模块ID>.postgresql.credentialsFile` 指向工程外受保护的绝对文件路径。材料严格使用 `username=角色名` 和 `password=密码` 两行 UTF-8。角色名使用小写字母、数字、下划线，密码使用 12 至 256 个 base64url 字符。实际启动先对选中实例读取列结构并检查读权限，业务工厂随后运行。测试使用隔离数据库、独立账号及预建表，执行 `mvn -Pquality -Dservice.test.settingsFile=<覆盖文件> verify`。

''';
}

String _mongoRepositoryReadme(ServiceAssemblyPlan plan) {
  if (plan.mongoRepositoryModules.isEmpty) return '';
  return '''
## MongoDB Repository 模块

业务工厂用 `resources.repository(moduleId)` 借用本服务的 `RepositoryFactory`。用业务自己的 `RepositoryDefinition` 取得异步 `CrudRepository`。MongoDB 将逻辑命名空间和集合映射为独立的物理集合，按现有驱动契约确认写入并校验版本。移除或替换模块后请由部署者处理原数据迁移。

首个切片直接连接画板声明的回环端点及业务数据库。部署者在该库配置具有集合名称查询和业务读写权限的独立身份。覆盖文件 `<模块ID>.mongo.credentialsFile` 指向工程外受保护的绝对路径，文件严格使用 `username=角色名` 和 `password=密码` 两行 UTF-8。角色名使用小写字母、数字、下划线，密码使用 12 至 256 个 base64url 字符。

所选客户端启动时执行有界的集合名称查询，成功后才调用业务工厂。每实例独享业务池和工作队列，驱动监控连接独立。关闭等待已进入存储的操作，驱动不会自动重试业务读写。测试在隔离库及专用身份上执行 `mvn -Pquality -Dservice.test.settingsFile=<覆盖文件> verify`。

''';
}

String _remoteReadme(ServiceAssemblyPlan plan, String projectId) {
  final calls =
      plan.calls.where((c) => c.transport == ServiceCallTransport.kafka);
  if (calls.isEmpty) return '';
  final namespace = serviceRemoteNamespace(projectId);
  final services = {
    for (final call in calls) ...[call.source, call.target]
  };
  final discovered = calls.any((call) => call.discoverTarget);
  return '''
所选跨进程调用使用Kafka，命名空间为 $namespace（来自项目稳定ID摘要）。主题/固定目标/操作在reports/service-assembly.json中，不允许运行时覆盖到其他目标。未绑定状态域的目标是无权威状态的只读服务，消费组只分配无状态处理；绑定状态域的调用按权威租约定位精确服务/物理进程/启动代际，不能轮询其他实例或自动接管。业务Service须遵守声明，状态写入使用已注册纯Mutation和持久原意图记录，不把任意副作用包装成幂等。

先在受保护配置文件中提供${services.map((id) => plan.materialKey('$id.rpc.credentialsFile')).join('、')}，各自指向外部部署材料。材料严格六键：bootstrap、username、password、trustCertificate、hmacKeyFile、expiresAt；证书与32字节HMAC密钥均为绝对文件路径，期限为UTC且不超过当前时间24小时。使用Java properties语法，Windows路径采用正斜杠。两端可信委托域共享签名密钥，业务身份仍须被两端.credentialsFile允许；不要把token、密码、密钥写进蓝图、命令行或工程。

固定组连线由管理员预建 request 主题（至少 1 分区，max.message.bytes 至少 262144）。调用端对目标主题需要 Write/Describe，接收端需要 Read/Describe 和目标 group.business 的 Read/Describe。每端需要自身 reply 前缀的 Create/Delete/Read/Describe/DescribeConfigs 和自身 group 前缀的 Read/Describe。接收端需要调用端 reply 前缀的 Write/Describe。每次启动生成独立的回复主题名，消息保留参数为 10 分钟。退出时先关闭 adapter，再释放本次确认创建的回复主题。共享 request 主题由部署方管理。认证使用 SASL_SSL 和主机名核验。

${discovered ? '''按发现轮询的目标可按同一部署 ID 启动多个独立进程，每份运行配置使用可分别绑定的 TCP 端口。实际分区分配后才发布带实例协议标记的 TCP 记录。提供两端的 Nacos 材料。调用方在报告中的 requestTopicPrefix 需要 Write/Describe。目标在同一前缀需要 Create/Delete/Read/Describe/DescribeConfigs，在报告中的 targetGroupPrefix 需要 Read/Describe。无须预建此策略的共享 request 主题。调用方查当前健康目录，按照设计部署和启动代际推导实例主题。目录失联或无候选时明确失败。每次逻辑调用使用一个目标，安全重试继续使用它。关闭时撤销发布、排空并归还该实例的主题。''' : ''}

${calls.any((c) => c.stateDomainRef != null) ? '''状态绑定的实例主题采用报告中的 requestTopicPrefix 与 targetGroupPrefix，再拼接本次物理进程的 32 位启动代际。为状态目标在其精确 request 前缀授 Create/Delete/Read/Describe/DescribeConfigs，调用方在同一前缀授 Write/Describe。目标在自身 group 前缀需要 Read/Describe。只有确认创建的主题归本实例管理。创建结果未知时报告启动失败，按精确实例名复核。

每个跨进程状态调用方另外提供 <调用服务ID>.stateQuery.<目标服务ID>.credentialsFile，四键与state材料一致：jdbcUrl、username、password、tablePrefix。必须指向同一状态表族的独立SELECT-only账号（lease/route/request表），不能给调用方写入/取得租约权限；查询资源每目标一个有界池，由调用服务关闭。测试需在新gtest表族上给该独立查询角色授SELECT，角色名为简单字母开头标识；测试账号不用于生产。

commit携带完整签名的原租约，仅向当时的精确实例提交；目标验证资源/进程/启动代际/epoch和原期限。receipt直接查询原主体与完整意图的持久收据，不依赖Kafka或在线owner。查询失败不返回旧值或成功，UNOBSERVED不证明未执行。同进程固定域调用捕获目标原租约后入队，不取得查询池或Kafka连接。两种方式均无自动重发、内存回退或自动HA。''' : ''}

每服务runtime.rpc.*预算共用配置元数据，来源与最终值见报告。请求期限取上游剩余时间与RPC请求预算的较小值。目标实际业务名额与监听入口共享runtime.network.maxInflight，RPC验证/排队另受runtime.rpc.maxInflight约束；取消观察不提前释放真实执行。停止先封闭所有准入，按共同起点取较早的服务/RPC排空截止，再释放注册、adapter与借用执行域。closeMillis是单资源关闭额度。

调用方名额用尽时，context.call 的失败阶段包含 ZeroException，errorCode() 为 ServiceCallContext.AdmissionFailure.OUTBOUND_CAPACITY_EXCEEDED。它仅确认本次连线未进入运输。业务可按整个请求已执行的动作决定如何回应。未处理的异步失败仍保守返回 SERVICE_UNAVAILABLE_RESULT_UNKNOWN，并保留原操作查询责任。

${plan.readRetryServices.isEmpty ? '所选链路均按单次调用。' : '''只有显式启用的无状态 Kafka 只读连线允许安全重试。调用方 runtime.rpc.retry.* 控制总尝试数、每次期限、指数退避上限和抖动，退避时间计入原请求总期限并占用来源服务的逻辑调用名额。仅对请求超时或明确的暂时运输失败重试。每次尝试重新签名并使用独立关联 ID，保持目标、主体、业务输入与逻辑父上下文。状态调用与其他连线按单次处理。关闭停止安排新的尝试，已开始的提交动作保留至返回。'''}

本工程所选真实Kafka测试需要明确前置：mvn -Pquality verify -Dservice.test.settingsFile=<受保护的运行配置路径>。此文件填写各服务rpc.credentialsFile路径；选择状态时还需state.credentialsFile及调用方stateQuery.<目标服务ID>.credentialsFile，测试身份随机生成。缺少材料或外部通信失败会使测试失败，不跳过或改用内存。测试进程内经过真实Kafka的组合验证与另行执行的双JVM验收必须区分。

Kafka 参与服务可以在蓝图选择 runtime.rpc.trace.enabled，默认 false。只将 zero-log 和内存观察 owner 装配到已选设计，外部覆盖可停用该服务。从未选择的服务须先编辑蓝图并重审来源。samplePerMille 为 0 时保留父上下文传播，停止保存记录。活跃、实际导出和保留数各自有界。已认证调用使用不可变上下文，显式通过 ServiceCallContext.propagate 包装业务异步任务。选择的进程可用 ServiceApplication.traceSnapshot 查有限内存记录与关闭计数。记录按实际路径区分原收据查询、owner 定位、消息传输和目标处理。观察出口在真实业务排空后关闭，记录保留于本进程内存。
${plan.otlpServices.isEmpty ? '' : '''
所选服务可向本机 Collector 的 http://127.0.0.1:<端口>/v1/traces 导出已采样记录，保留原有界内存快照。调整该服务的 runtime.rpc.trace.otlp.port 或 exportTimeoutMillis，或用 enabled=false 仅保留内存观察。出口发送固定框架字段和 W3C 标识，Collector 失败计入 traceSnapshot 的导出失败，业务响应仍按原路径返回。出站准入沿用追踪预算，应用层没有重试队列。组合根在业务排空后关闭出口。
'''}''';
}

String _nonKafkaTraceReadme(ServiceAssemblyPlan plan) {
  if (plan.tracedServices.every(plan.kafkaBrokers.containsKey)) return '';
  return '''

## 调用链追踪

在服务配置中选择 `runtime.rpc.trace.enabled`。运行覆盖可以停用已选服务，新增服务需重新审查来源。调用使用原期限和原认证上下文。直连签名信封携带 W3C 父上下文，同进程调用沿用当前上下文。采样、活跃观察和保留记录均受对应职责的预算约束。用 `ServiceApplication.traceSnapshot` 查看实际记录和关闭计数。
${plan.otlpServices.isEmpty ? '' : '''
已选择本机 OTLP 的服务可通过 `runtime.rpc.trace.otlp.port` 和 `exportTimeoutMillis` 向本机 Collector 导出采样记录。出口失败在追踪快照中计数，业务响应仍沿原链路返回。
'''}''';
}

String _callTraceMode(ServiceAssemblyPlan plan, ServiceCallLink call) {
  if (call.transport == ServiceCallTransport.inProcess)
    return 'explicit-call-context';
  final source = plan.configurations[call.source]!.callTracing;
  final target = plan.configurations[call.target]!.callTracing;
  if (call.stateDomainRef != null && !call.commitsState) {
    return source ? 'local-receipt-observation' : 'correlation-context-only';
  }
  return switch ((source, target)) {
    (true, true) => 'signed-parent-and-bounded-observation',
    (true, false) => 'signed-parent-source-observation',
    (false, true) => 'target-local-observation',
    (false, false) => 'correlation-context-only',
  };
}

String _directReadme(ServiceAssemblyPlan plan) {
  if (plan.directCalls.isEmpty) return '';
  return [
    '## 服务直连',
    '可信业务使用 `context.call(关系 ID, 请求)`。两端业务身份文件都须允许该主体。默认示例可向操作为 `inspect` 的关系发送仅含 operation 的请求。',
    if (plan.httpCalls.isNotEmpty) 'HTTP 关系使用固定方法和路径。GET 只传操作，POST 可传有界 JSON。',
    if (plan.grpcCalls.isNotEmpty)
      'gRPC 关系使用一元调用及 Protobuf BytesValue，value 为有界 UTF-8 JSON。服务定义位于 reports/grpc/。',
    if (plan.directCalls.any((call) =>
        call.transport == ServiceCallTransport.http ||
        call.transport == ServiceCallTransport.grpc))
      '明文 HTTP 和 gRPC（h2c）固定使用 127.0.0.1。',
    if (plan.directCalls
        .any((call) => call.transport == ServiceCallTransport.tcp))
      '服务间 TCP 固定使用 127.0.0.1 的独立监听。接收端的 `tcpRpc.port` 与客户端入口的 `tcp.port` 分别配置。'
          '从发起职责用生成契约类的 `call(context, linkId, request)` 调用。'
          '固定帧通道和原帧准入期限见装配报告。每次调用借用受管执行器，使用一个在调用结束后释放的连接。',
    if (plan.directCalls
        .any((call) => call.transport == ServiceCallTransport.websocket))
      '服务间 WebSocket 固定使用 127.0.0.1 的独立监听，握手路径为 `$serviceWebSocketRpcPath`。'
          '接收端的 `websocketRpc.port` 与客户端入口的 `websocket.port` 分别配置。'
          '用生成契约类的 `call(context, linkId, request)` 发起有界的签名二进制交换。',
    if (plan.directCalls.any((call) => call.transport.encrypted))
      'HTTPS 和 gRPC TLS 默认使用 127.0.0.1。跨节点时，在接收端配置监听 IP，在两端配置相同的目标主机名或 IP 及端口。IPv6 填裸地址，端口单独填写。展开与缩写在启动时统一。接收端提供单身份 PKCS12 与口令文件，调用端按目标提供 PEM 信任证书。证书须覆盖目标名称或 IP。保持节点 UTC 时钟同步，保证原始签名和期限校验。',
    if (plan.nonLoopbackDirectAddresses.isNotEmpty)
      '跨节点关系共用的接收设置要求使用非回环地址。`reports/service-assembly.json` 的 `nonLoopbackAddressKeys` 列出受约束的覆盖键。启动会在读材料和绑定端口前核对这些键。',
    if (plan.directCalls.any((call) => call.staticDirectoryKey != null))
      '静态目录由调用进程启动时加载。`reports/service-assembly.json` 的 `staticDirectory.fileKey` 指定工程外 UTF-8 properties 文件的绝对路径，每个${plan.staticReplicas.isEmpty ? '' : '无副本组的'}已选目标使用 `目标职责ID=127.0.0.1:端口`。端口与实际接收端 `tcpRpc.port` 一致。目录随重启更新，地址可达性由每次请求结果观察。'
          '${plan.staticReplicas.isNotEmpty ? '副本组按报告中的 `targetKeys` 为每个 `目标职责ID@成员ID` 提供不同端口。每个接收进程在覆盖文件中使用自己的 `memberConfiguration` 和 `tcpRpc.port`。调用方每次只尝试一个成员。' : ''}',
    if (plan.nacosDirectDirectories.isNotEmpty)
      'Nacos 目录独立于 TCP 关系的数据通道。各职责的 `nacosDirect.credentialsFile` 指向工程外的材料文件，填写 `serverAddr`、`namespace`、`username` 和 `passwordFile`。选择 TLS 时填写 PEM 证书的绝对路径 `trustCertificate`，HTTPS 登录由 Java 信任库验证。材料须匹配所选公开节点。调用过程${plan.nacosReplicas.isEmpty ? '只使用唯一健康启用的记录' : '按声明顺序轮询当前健康启用的副本，未声明副本的关系使用唯一健康启用记录'}，并在签名中绑定当前进程代际和监听端口。接收端就绪后发布，关闭时摘除。仓库外 quality 使用 `-Dservice.test.settingsFile=受保护的覆盖文件绝对路径` 提供实际 Nacos 材料。',
    if (plan.nacosReplicas.isNotEmpty)
      '每个 Nacos 副本进程按报告的 `memberConfiguration` 设置自己的成员 ID，并设置不同的 `tcpRpc.port`。请求签名同时绑定成员和进程代际。发现重复成员或地址时拒绝该快照。',
    if (plan.directCalls.any((call) => call.directReadRetry != null))
      '标有 `readRetry` 的类型化 TCP 关系由调用进程在原总期限内限次重试。退避和发送共用关系实际名额。静态副本可在下一次尝试时轮询下一成员。',
    if (plan.leaseDirectories.isNotEmpty)
      '租约目录从生成工程以 `group.zn.zero.prototype.ServiceLeaseRegistry <节点ID> <外部配置路径>` 启动。每个参与职责和目录提供同一对匹配的 32 字节签名材料，查询与发布使用独立密钥。目录组装报告列出节点地址、租期、心跳、请求期限和实际配置键。接收方在监听和准入就绪后注册，并以原租约续租。目录重启后主动重新注册，关闭时撤下。运行 quality 前启动此目录，并以 `-Dservice.test.settingsFile` 提供已选职责材料。',
    if (plan.leaseReplicas.isNotEmpty)
      '租约副本进程使用报告中的 `memberConfiguration` 和不同的 `tcpRpc.port`。目录只接受声明的稳定成员，每个成员独立续租。调用方按声明的顺序和权重在当前有效成员中选择一个，签名绑定成员、监听端口与进程代际。选用目录观察时，副本快照通过 `members()` 返回当前有效成员，单接收职责通过 `endpoint()` 返回其端点。',
    for (final call in plan.directCalls)
      '- `${call.id}` · `${call.source}` → `${call.target}` · ${call.transport.label} `${call.direct!.method} ${call.direct!.path}` · 操作 `${call.direct!.operation}` · ${call.direct!.timeoutMillis} ms。端口键 `${call.target}.${plan.directListenerKind(call.transport)}.port`。${call.direct!.addressProperties(call.target).entries.map((entry) => '`${entry.key}=${entry.value}`。').join()}材料文件键 ${ServiceMaterialReference.callKeys(call).map((key) => '`${plan.materialKey(key)}`').join('、')}。',
    '每条关系的两端各提供指向同一随机 32 字节签名密钥的绝对文件路径。材料和覆盖文件放在受保护目录。'
        '${plan.directCalls.any((call) => call.staticDirectoryKey != null || call.nacosDirectoryRef != null || call.leaseDirectoryRef != null) ? '固定目标关系覆盖端口时，调用进程和接收进程使用相同端口值。' : '若覆盖端口，调用进程和接收进程使用相同端口值。'}'
        '期限取原请求、关系和目标服务上限中的最早截止。请求和成功响应都验签，重放窗口到期前拒绝同一请求，客户端${plan.directCalls.any((call) => call.directReadRetry != null) ? '只对显式启用的只读关系执行有限重试' : '没有应用层重试'}。关闭会封接入，并在服务排空期限内等待已开始的工作和响应。',
  ].join('\n\n');
}

Map<String, String> _grpcDefinitions(ServiceAssemblyPlan plan) {
  final groups = <(String, String), Map<String, List<String>>>{};
  for (final call in plan.grpcCalls) {
    final route = call.direct!;
    final parts = route.path.split('/')[1].split('.');
    final service = parts.removeLast();
    final services =
        groups.putIfAbsent((call.target, parts.join('.')), () => {});
    final methods = services[service] ??= [];
    if (!methods.contains(route.method)) methods.add(route.method);
  }
  return {
    for (final entry in groups.entries)
      'reports/grpc/${entry.key.$1}/${entry.key.$2.isEmpty ? 'unqualified.proto' : 'package/${entry.key.$2}.proto'}':
          [
        'syntax = "proto3";',
        if (entry.key.$2.isNotEmpty) 'package ${entry.key.$2};',
        'import "google/protobuf/wrappers.proto";',
        for (final service in entry.value.entries) ...[
          '',
          'service ${service.key} {',
          for (final method in service.value)
            '  rpc $method (.google.protobuf.BytesValue) returns (.google.protobuf.BytesValue);',
          '}',
        ],
        '',
      ].join('\n'),
  };
}

String _processReadme(ServiceAssemblyPlan plan) {
  const main = ServiceLaunchGuide.main;
  final guide = ServiceLaunchGuide(plan);
  if (!plan.network) {
    return '本地运行使用 `${guide.commands.first}`。';
  }
  final lines = <String>[
    if (plan.processes.length <= 1) '默认运行：`$main${guide.overrideArgument}`。',
    if (plan.processes.isNotEmpty) ...[
      '每个进程可单独运行以下命令，替换外部配置路径；多个进程必须显式选择，省略选择会在取得资源前拒绝：',
      if (plan.processNodes.isNotEmpty)
        '按标注的部署节点启动对应进程。节点标识用于划分监听范围，实际监听地址与调用目标读取各接口配置。',
      for (final process in plan.processes.values)
        '- ${process.name}${plan.processNodes[process.id] == null ? '' : '（部署节点 `${plan.processNodes[process.id]}`）'}：`$main --process ${process.id}${guide.overrideArgument}`。负责：${plan.services.where((s) => plan.processFor(s.id) == process.id).map((s) => s.name).join('、')}。',
      '每个进程只读取自己服务的身份材料、调用自己的规则/业务工厂、启动自己的监听和资源。配置键仍全量校验；未选进程的身份文件不会打开。进程内存不共享，不提供隐式跨进程调用、负载均衡或故障接管。',
      '用户自有入口使用 `ServiceApplication.forProcess(processId, settings, serviceId -> resources -> new MyBusiness(resources))`；可追加规则工厂参数。`activeServices()` 为当前实例的职责；静态 `SERVICES` 和 `ServiceProcesses.ASSIGNMENTS` 是完整设计的只读清单。',
    ],
    if (plan.services.any((s) => !s.remote))
      '只运行本地模块：`$main --local [外部配置路径]`，或 `ServiceApplication.forLocal(settings, factories)`；不会启动远端进程。',
  ];
  return lines.join('\n\n');
}

/// 输出最终有效值，保留输入来源于报告；properties不携带秘密。
String serviceRuntimeProperties(ServiceAssemblyPlan plan) {
  final lines = <String>[
    '# Effective startup settings; provenance: reports/service-assembly.json'
  ];
  final directSettings = {
    for (final call in plan.directCalls) ...{
      (call.target, '${call.target}.${plan.directListenerKind(call.transport)}.port'):
          call.direct!.port,
      for (final address in call.direct!.addressProperties(call.target).entries)
        (call.target, address.key): address.value,
    },
  };
  for (final service in plan.services) {
    for (final entry in plan.configurations[service.id]!.values.entries) {
      if (!service.localCache &&
          LocalCacheModule.fields.containsKey(entry.key)) {
        continue;
      }
      if (RedisCacheModule.fields.containsKey(entry.key) ||
          PostgresqlRepositoryModule.fields.containsKey(entry.key) ||
          MongoRepositoryModule.fields.containsKey(entry.key) ||
          LocalActorModule.fields.containsKey(entry.key) ||
          LocalPeriodicTaskModule.fields.containsKey(entry.key) ||
          LocalPeriodicTaskModule.quartzFields.containsKey(entry.key) ||
          StartupConfigModule.fields.containsKey(entry.key) ||
          LocalMetricsModule.fields.containsKey(entry.key) ||
          LocalLogModule.fields.containsKey(entry.key) ||
          CsvConfigModule.reloadFields.containsKey(entry.key)) continue;
      lines.add('${service.id}.${entry.key}=${entry.value.value}');
    }
    if (service.remote) {
      for (final entry in directSettings.entries
          .where((entry) => entry.key.$1 == service.id)) {
        lines.add('${entry.key.$2}=${entry.value}');
      }
      for (final reference in plan.materialReferences.values.where(
          (reference) => reference.roleId == service.id && !reference.tls)) {
        lines.add('${reference.externalKey}=');
      }
      for (final endpoint in plan.endpoints[service.id]!) {
        final transport = endpoint.attributes['transport'];
        final bind = endpoint.attributes['bind'] as Map;
        lines.add('${service.id}.$transport.host=${bind['address']}');
        lines.add('${service.id}.$transport.port=${bind['port']}');
        if (transport == 'kcp') {
          lines.add('${service.id}.kcp.dataPort=${bind['dataPort'] ?? 0}');
        }
        if (ServiceEndpointSecurity.read(endpoint) ==
            ServiceEndpointSecurity.tls) {
          final store =
              plan.materialKey('${service.id}.$transport.tls.keyStoreFile');
          final password =
              plan.materialKey('${service.id}.$transport.tls.passwordFile');
          lines.add('$store=');
          lines.add('$password=');
        }
      }
    }
  }
  for (final key in plan.directCalls.map((call) => call.staticDirectoryKey)
      .whereType<String>().toSet()) {
    lines.add('$key=');
  }
  for (final replica in plan.statelessReplicas) {
    lines.add('${replica.memberKey}=');
  }
  for (final service in plan.nacosDirectDirectories.keys) {
    lines.add('${NacosDirectDirectoryPlan.materialKey(service)}=');
  }
  for (final directory in plan.leaseDirectories) {
    for (final service in [directory.call.source, directory.call.target]) {
      lines.add('${directory.clientKey(service)}=');
      lines.add('${directory.serverKey(service)}=');
    }
  }
  for (final cache in plan.localCacheModules) {
    for (final entry in cache.configuration.entries) {
      lines.add('${cache.propertyKey(entry.key)}=${entry.value.value}');
    }
  }
  for (final cache in plan.redisCacheModules) {
    lines.add('${cache.materialKey}=');
    for (final entry in cache.configuration.entries) {
      lines.add('${cache.propertyKey(entry.key)}=${entry.value.value}');
    }
  }
  for (final actor in plan.localActorModules) {
    for (final entry in actor.configuration.entries) {
      lines.add('${actor.propertyKey(entry.key)}=${entry.value.value}');
    }
  }
  for (final task in plan.localPeriodicTaskModules) {
    for (final entry in task.configuration.entries) {
      lines.add('${task.propertyKey(entry.key)}=${entry.value.value}');
    }
  }
  for (final config in plan.startupConfigModules) {
    lines.add('${config.materialKey}=');
    for (final entry in config.configuration.entries) {
      lines.add('${config.propertyKey(entry.key)}=${entry.value.value}');
    }
  }
  for (final module in plan.csvConfigModules) {
    lines.add('${module.materialKey}=');
    for (final entry in module.configuration.entries) {
      lines.add('${module.propertyKey(entry.key)}=${entry.value.value}');
    }
  }
  for (final module in plan.localLogModules) {
    final key = module.propertyKey(LocalLogModule.capacityPath);
    lines.add('$key=${module.recordCapacity.value}');
    if (module.logExport case final route?) lines.add('${route.materialKey}=');
  }
  for (final collector in plan.logCollectors) {
    lines.addAll([
      '${collector.kafkaMaterialKey}=',
      if (collector.storage != null) '${collector.clickhouseMaterialKey}=',
      if (collector.archive != null) '${collector.hadoopMaterialKey}=',
    ]);
  }
  for (final query in plan.logQueries) {
    lines.add('${query.materialKey}=');
  }
  for (final view in plan.clickHouseViews) {
    lines.add('${view.materialKey}=');
  }
  for (final module in plan.localMetricsModules) {
    final key = module.propertyKey(LocalMetricsModule.capacityPath);
    lines.add('$key=${module.sampleCapacity.value}');
    if (module.observation case final route?) {
      lines.add('${route.portKey}=${route.port}');
      lines.add('${route.tokenFileKey}=');
    }
  }
  for (final repository in plan.postgresqlRepositoryModules) {
    lines.add('${repository.materialKey}=');
    for (final entry in repository.configuration.entries) {
      lines.add('${repository.propertyKey(entry.key)}=${entry.value.value}');
    }
  }
  for (final repository in plan.mongoRepositoryModules) {
    lines.add('${repository.materialKey}=');
    for (final entry in repository.configuration.entries) {
      lines.add('${repository.propertyKey(entry.key)}=${entry.value.value}');
    }
  }
  return '${lines.join('\n')}\n';
}

String _materialReadme(ServiceAssemblyPlan plan) {
  final aliases = plan.materialReferences.values
      .where((reference) => reference.alias != null);
  if (aliases.isEmpty) return '';
  return [
    '',
    '',
    '下面列出本设计的材料别名。外部覆盖与验收配置填写右侧实际键，应用内部仍使用左侧稳定键。文件路径在受保护配置中单独提供。',
    for (final reference in aliases)
      '- `${reference.key}` → `${reference.externalKey}`',
  ].join('\n');
}

/// 运行工程与显式装配验证共用相同Java依赖，不能用测试替身覆盖实际来源。
String serviceProjectPom(RepositorySourceSnapshot snapshot) {
  final gson = snapshot.externalDependencies
      .where((d) => d.group == 'com.google.code.gson' && d.artifact == 'gson');
  if (gson.any((d) => d.version != '2.13.2')) {
    throw const ProjectGenerationException('运行协议与来源的JSON依赖版本冲突。');
  }
  // 只有所选模块没有引入 Gson 时，应用的 JSON 协议才需要补充直接依赖。
  return networkProjectPom(snapshot,
      hasHandler: true,
      artifactId: 'service-project',
      applicationDependencies: gson.isEmpty
          ? '<dependency><groupId>com.google.code.gson</groupId><artifactId>gson</artifactId><version>2.13.2</version></dependency>'
          : '');
}

String _capabilityReadme(ServiceAssemblyPlan plan) {
  final selected = plan.services.expand((service) => service.features).toSet();
  return [
    if (selected.contains(OnlineCapability.userData))
      '用户数据：userData委托私有文档请求；按可信主体隔离，单文档CAS，删除保留墓碑。仅最后操作回放，无历史收据或跨文档事务；容量包含墓碑。写超时/WRITE_UNKNOWN可能已执行，不自动重发，先以同主体/key查询。',
    if (selected.contains(OnlineCapability.statePush))
      plan.network
          ? '本人状态：snapshot读取自己的主题，subscribe（仅operation字段）订阅自己的快照；权威发布由可信业务调用resources.topics().publish完成。通知和数据写入不是隐式事务。'
          : '`snapshot` 读取本地快照。业务调用 `resources.topics().publish` 更新本地主题。',
    if (selected.contains(OnlineCapability.chat))
      '聊天：默认global频道，可通过ServiceRules.chatChannels/chatAccess调整。chatSend接收channel、operationId、text，成功表示服务端提交，通知计数不表示已送达；不可表示的单消息在本次提交前返回MESSAGE_RESPONSE_TOO_LARGE，既有操作仍按原键查询。chatHistory接收channel、afterSequence、limit，按条数和JSON字节分页，返回窗口水位/gap及nextAfterSequence、hasMore；按该游标继续，不能用条数小于limit判断结束。chatReceipt用channel、epoch、operationId查原提交。频道不需要房间。',
    if (selected.contains(OnlineCapability.friends))
      '好友：friendsRequest/friendsAccept/friendsRemove接收target、expectedVersion、operationId；对称关系由同一owner原子更新，只允许被邀请方接受。friendsList接收afterTarget、limit，按条数和JSON字节分页，使用nextCursor继续；friendsReceipt接收epoch、operationId。当前权限、容量、墓碑及原收据均有界，不静默驱逐或回退。',
    if (selected.contains(OnlineCapability.ranking))
      '排行：参考榜单r、赛季s在启动时以序号1开放。rankingTop接收rankingId、seasonId、limit；响应超限明确返回READ_RESPONSE_TOO_LARGE_REDUCE_LIMIT和maximumFittingLimit，可显式发起较小只读查询，不返回截断的成功榜单；rankingSelf只读已认证主体；rankingReceipt携原epoch、赛季/评分序号、operationId查本人原提交。可信业务借用resources.ranking()评分/换季；普通客户端没有写分口。',
    if (selected.contains(OnlineCapability.worldBoss))
      '世界Boss：默认world，HP100000，quota-action-v1参考动作规则。bossSnapshot/bossIssue接收bossId；bossSubmit携epoch、attemptId、operationId、expectedVersion和actions。动作含sequence、actionId、elapsedMillis；所有数值字段用规范十进制字符串。许可中的攻击属性、额度和规则来自服务端；验证参考动作间隔/消耗、身份、当前权限、版本、重复与并发后才提交HP。通过ServiceRules替换Boss定义、授权和BossResultValidator；此规则不能证明真实游玩或完整反作弊。bossReceipt携原epoch、operationId查询，不以当前HP代替原收据。',
    if (plan.network &&
        selected.any((f) => onlineCapabilityContribution(f).usesTopicSnapshots))
      '主题与连接会话、频道、房间分别建模；每连接一个订阅，重连重新认证并取得完整版本快照。聊天订阅为operation=subscribe、kind=chat、channel；Boss订阅为operation=subscribe、kind=boss、bossId（仅对应能力已选时可用）。后续投递在业务域重新授权，拒绝或失败关闭订阅；慢端明确断开。runtime.topics.maxSubscriptions还限制实际授权/投递任务，阻塞任务不会因断线而提前释放名额。',
    if (selected.isNotEmpty)
      plan.network
          ? '上述参考能力的状态为进程内存；退出后清空，聊天/好友/排行/Boss新owner使用新epoch。它们与单独选择的持久服务状态互不自动转换。旧epoch结果未知不能当作未执行，NOT_RECORDED仅表示该查询时点未记录。没有隐式业务重试或跨能力原子事务。'
          : '所选本地参考能力的状态保存在应用内存中，关闭应用后清空。',
  ].join('\n\n');
}
