import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';
import 'package:prototype_infrastructure/src/service_runtime_remote_java.dart';

class _Capture implements ProjectWriterPort {
  GeneratedProject? project;
  int calls = 0;
  @override
  Future<ProjectWriteReport> write(
      String output, GeneratedProject project) async {
    calls++;
    this.project = project;
    return ProjectWriteReport(outputDirectory: output);
  }

  Map<String, String> get files => {
        for (final file in project!.files) file.path: file.contents,
      };
}

BlueprintDocument _design() {
  var b = BlueprintDocument(
      project: const ProjectSpec(id: 'state', name: '状态框架'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
            .copyWith(
                gameplay: GameplayLocation.none, state: StateBoundary.remote)
            .toJson()
      });
  const editor = ServiceDesignEditing();
  b = editor.save(
      b,
      ServiceDesign(
          role: const BlueprintObject(
              id: 'service.custom',
              kind: 'role',
              name: '自定义服务',
              scope: ScopeKind.role),
          location: ServiceRuntimeLocation.server,
          features: []));
  b = editor.placeInProcess(b,
      roleId: 'service.custom', processId: 'process.main');
  b = editor.configureEndpoint(b,
      roleId: 'service.custom', transport: 'tcp', enabled: true);
  return const ServiceStateEditing()
      .add(b, owner: 'service.custom', name: '共享记录');
}

void main() {
  test('正式状态调用保留精确域和部署；同进程输出撤去Kafka与只读查询资源', () async {
    var design = _design();
    design = BlueprintDocument.fromJson({
      ...design.toJson(),
      'extensions': {
        ...design.extensions,
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
            .copyWith(
                gameplay: GameplayLocation.none,
                state: StateBoundary.remote,
                deployment: ServerDeployment.singleMachine)
            .toJson(),
      },
    });
    const services = ServiceDesignEditing();
    design = services.save(
        design,
        ServiceDesign(
            role: const BlueprintObject(
                id: 'service.caller',
                kind: 'role',
                name: '调用方',
                scope: ScopeKind.role),
            location: ServiceRuntimeLocation.server,
            features: []));
    design = services.placeInProcess(design,
        roleId: 'service.caller', processId: 'process.caller');
    design = services.configureEndpoint(design,
        roleId: 'service.caller', transport: 'tcp', enabled: true);
    design = const ServiceCallEditing().add(design,
        source: 'service.caller',
        target: 'service.custom',
        operations: ['commit', 'receipt'],
        transport: ServiceCallTransport.kafka,
        semantics: ServiceOperationSemantics.idempotentWrite,
        stateDomainRef: 'data.state1');
    final writer = _Capture();
    final generator = RepositoryGenerationService(writer: writer);
    final repository = Directory('../../../..').absolute.path;
    final catalog = builtInCatalog();
    await generator.generate(
        repositoryRoot: repository,
        outputDirectory: 'capture-only',
        blueprint: design,
        catalog: catalog);
    final bound =
        const BlueprintCodec().decode(writer.files['blueprint.json']!);
    final report =
        jsonDecode(writer.files['reports/service-assembly.json']!) as Map;
    final call = (report['serviceCalls'] as List).single as Map;
    expect(call['stateDomain'], 'data.state1');
    expect(call['stateOwner'], 'service.custom');
    expect(call['routing'], 'authoritative-lease-exact-process-incarnation');
    expect(call.containsKey('requestTopic'), isFalse);
    expect(call['receiptUsesKafka'], isFalse);
    expect(call['queryMaterial'],
        'service.caller.stateQuery.service.custom.credentialsFile');
    // 固定跨语言向量，对照Java StaticOwnerRpcRoutes规则，部署ACL不能截断服务/进程ID。
    expect(
        serviceOwnerEndpointPrefix('owned-service-route', 'service.authority',
            'process.authority', 'request'),
        'zero.service.bebd33944cf7b680.owner.request.1fff70ecaf2b11fdcf70840af47efe9ca500778740843ac8d9975821e403859f.');
    var local = services.placeInProcess(bound,
        roleId: 'service.caller', processId: 'process.main');
    local = services.removeEmptyProcess(local, processId: 'process.caller');
    local = const ServiceCallEditing().update(local, call['id'] as String,
        source: 'service.caller',
        target: 'service.custom',
        operations: ['commit', 'receipt'],
        transport: ServiceCallTransport.inProcess);
    final review = await generator.reviewServiceSource(
        repositoryRoot: repository, blueprint: local, catalog: catalog);
    expect(review.modules, isNot(contains('zero-rpc-kafka')));
    await generator.generate(
        repositoryRoot: repository,
        outputDirectory: 'capture-only',
        blueprint: review.apply(local),
        catalog: catalog);
    expect(
        writer.files.keys.any((key) =>
            key.endsWith('ServiceRemoteRuntime.java') ||
            key.endsWith('ServiceStateQueries.java') ||
            key.contains('vendor/zero-rpc-kafka/')),
        isFalse);
    expect(writer.files['src/main/resources/service-runtime.properties'],
        isNot(contains('.stateQuery.')));
    final localReport =
        jsonDecode(writer.files['reports/service-assembly.json']!) as Map;
    expect((localReport['serviceCalls'] as List).single['routing'],
        'fixed-process-local-state-domain');
  });

  test('状态通过正式准入/来源闭包；移除需重审并撤销受管贡献', () async {
    final writer = _Capture();
    final generator = RepositoryGenerationService(writer: writer);
    final repository = Directory('../../../..').absolute.path;
    final catalog = builtInCatalog();
    await generator.generate(
        repositoryRoot: repository,
        outputDirectory: 'capture-only',
        blueprint: _design(),
        catalog: catalog);
    final files = writer.files;
    final bound = const BlueprintCodec().decode(files['blueprint.json']!);
    final report = jsonDecode(files['reports/service-assembly.json']!) as Map;
    final state = (report['persistentStateDomains'] as List).single as Map;
    expect(state['ownerService'], 'service.custom');
    expect(state['ownerProcess'], 'process.main');
    expect(state['sourceComponent'], bound.architecture.components.single.id);
    expect(state['automaticRetry'], isFalse);
    expect(state['fallback'], isFalse);
    final assembly = ServiceAssemblyPlan.resolve(bound);
    expect(assembly.valid, isTrue);
    expect(assembly.requiredModules, contains('zero-ownership-postgresql'));
    expect(assembly.requiredModules, isNot(contains('zero-rpc-kafka')));
    expect(assembly.requiredModules, isNot(contains('zero-room')));
    const runtime = 'src/main/java/group/zn/zero/prototype/ServiceState.java';
    expect(files, contains(runtime));
    expect(files['src/main/resources/service-runtime.properties'],
        contains('service.custom.runtime.state.maxConnections=8'));
    final edited =
        const ServiceStateEditing().remove(bound, state['id'] as String);
    await expectLater(
        generator.generate(
            repositoryRoot: repository,
            outputDirectory: 'capture-only',
            blueprint: edited,
            catalog: catalog),
        throwsA(isA<ProjectGenerationException>()));
    expect(writer.calls, 1);
    final review = await generator.reviewServiceSource(
        repositoryRoot: repository, blueprint: edited, catalog: catalog);
    expect(
        review.removedContracts, contains('contract.serviceState.data.state1'));
    expect(review.modules, isNot(contains('zero-ownership-postgresql')));
    await generator.generate(
        repositoryRoot: repository,
        outputDirectory: 'capture-only',
        blueprint: review.apply(edited),
        catalog: catalog);
    expect(writer.calls, 2);
    expect(writer.files, isNot(contains(runtime)));
    expect(writer.files['src/main/resources/service-runtime.properties'],
        isNot(contains('runtime.state.')));
    expect(writer.files.keys.any((p) => p.contains('PostgresFencedStateStore')),
        isFalse);
    expect(
        jsonDecode(writer.files['reports/service-assembly.json']!)[
            'persistentStateDomains'],
        isEmpty);
  });
}
