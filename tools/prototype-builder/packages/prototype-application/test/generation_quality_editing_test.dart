import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

import 'service_process_assembly_test.dart' show twoProcesses;

const _trace = serviceTraceEnabledPath;
const _sample = 'runtime.rpc.trace.samplePerMille';
const _ttl = '${RedisCacheModule.prefix}ttlMillis';
const _editing = ServiceOperationLinkEditing();
const _codec = BlueprintCodec();

void main() {
  test('本地 Compose 只发布所选安全应用入口并预检冲突', () {
    const editing = ServiceDesignEditing();
    final baseline = twoProcesses();
    final design = editing.configureEndpoint(baseline,
        roleId: 'role.alpha',
        transport: 'tcp',
        enabled: true,
        host: '0.0.0.0',
        port: 19470,
        security: ServiceEndpointSecurity.tls);
    final plan = ServiceAssemblyPlan.resolve(design);
    final listener = ServiceContainerSettings.publishable(plan).entries.single;
    expect(listener.value.role, 'role.alpha');
    expect(listener.value.port, 19470);
    final options = ServiceContainerSettings(
        processes: ['process.alpha'], hostIngress: {listener.key: 29470});
    final saved = options.install(design);
    expect(ServiceContainerSettings.validate(saved, plan), isNull);
    expect(ServiceContainerSettings.read(saved).hostIngress,
        {listener.key: 29470});
    final conflict = ServiceContainerSettings(
        processes: ['process.beta'],
        hostIngress: {listener.key: 29470}).install(design);
    expect(ServiceContainerSettings.validate(conflict, plan)?.relatedIds,
        [listener.key]);
  });
  test('方案随蓝图冻结来源，显式 false 保留，恢复继承回到目录', () {
    final scheme = GenerationDefaultScheme.fromOverrides({
      _ttl: 120000,
      _trace: false,
      _sample: 0,
    });
    final blueprint =
        _codec.decode(_codec.encode(scheme.install(twoProcesses())));
    final expected = GenerationDefaultScheme.read(blueprint)!;
    expect(expected.overrides, {_ttl: 120000, _trace: false, _sample: 0});
    expect(expected.values[_sample]!.source,
        GenerationDefaultScheme.workbenchSource);
    expect(expected.values[_trace]!.source,
        GenerationDefaultScheme.workbenchSource);
    expect(GenerationDefaultScheme.fromOverrides({}).values[_trace]!.source,
        'catalog.default');
    expect(() => GenerationDefaultScheme.fromOverrides({_ttl: 0}),
        throwsFormatException);
    expect(
        () => GenerationDefaultScheme.fromOverrides(
            {'role.alpha.rpc.credentialsFile': 'file'}),
        throwsFormatException);
  });

  test('显式项目锁定保留，缺省 Redis 值改变，预览不能应用到另一草稿', () {
    const modules = ModuleEditing();
    var base = modules.previewMigration(twoProcesses()).upgraded!;
    base = modules.apply(
        base,
        const AddRedisCacheModule('module.alpha.cache',
            ownerRef: 'role.alpha', name: '缓存'),
        base: base);
    final scheme = GenerationDefaultScheme.fromOverrides({_ttl: 120000});
    final preview = const GenerationDefaultEditing().preview(base, scheme);
    expect(preview.affected.single.targetId, 'module.alpha.cache');
    expect(preview.affected.single.processId, 'process.alpha');
    expect(preview.affected.single.before.value, 60000);
    expect(preview.affected.single.after.value, 120000);
    expect(() => preview.apply(_codec.decode(_codec.encode(base))),
        throwsFormatException);
    final applied = preview.apply(base);
    expect(GenerationDefaultScheme.read(applied)!.overrides, {_ttl: 120000});
    expect(GenerationDefaultScheme.read(base), isNull);

    final locked = BlueprintDocument.fromJson({
      ...base.toJson(),
      'configuration': [
        const ConfigValue(
                path: _ttl,
                scope: ScopeKind.project,
                value: 95000,
                type: 'int',
                unit: '毫秒',
                source: 'user',
                allowOverride: false,
                changeMode: 'startup')
            .toJson(),
      ]
    });
    final lockPreview =
        const GenerationDefaultEditing().preview(locked, scheme);
    expect(lockPreview.affected, isEmpty);
    expect(lockPreview.preserved.single.after.value, 95000);
    expect(lockPreview.preserved.single.after.allowsOverride, isFalse);
  });

  test('从同一服务选择两个真实提供端口，按操作生成独立类型化关系', () {
    var base = const ModuleEditing().previewMigration(twoProcesses()).upgraded!;
    for (final operation in ['lookup', 'snapshot']) {
      base = _editing
          .declare(
              base,
              'role.beta',
              SaveOperationContract(BlueprintObject(
                id: 'protocol.$operation',
                name: operation,
                kind: 'protocol',
                scope: ScopeKind.project,
                attributes: {
                  'kind': OperationContract.kind,
                  'version': 2,
                  'operation': operation,
                  'semantics': 'readOnly',
                  'request': [],
                  'response': [],
                  'errors': []
                },
              )))
          .blueprint;
    }
    final options = _editing.choices(base,
        source: 'role.alpha',
        target: 'role.beta',
        transport: ServiceCallTransport.kafka);
    expect(
        options.map((item) => item.contract.operation), ['lookup', 'snapshot']);
    expect(
        _editing.choices(base,
            source: 'role.alpha',
            target: 'role.beta',
            transport: ServiceCallTransport.inProcess),
        isEmpty);
    final ids = options.map((option) => option.port.id).toSet();
    expect(
        () => _editing.connect(base,
            source: 'role.alpha',
            target: 'role.beta',
            transport: ServiceCallTransport.kafka,
            providePortIds: {...ids, 'port.removed'}),
        throwsFormatException);
    final connected = _editing.connect(base,
        source: 'role.alpha',
        target: 'role.beta',
        transport: ServiceCallTransport.kafka,
        providePortIds: ids);
    final reopened = _codec.decode(_codec.encode(connected));
    final assembled = ServiceAssemblyPlan.resolve(reopened);
    expect(assembled.calls.map((call) => call.operations.single),
        ['protocol.lookup:2:lookup', 'protocol.snapshot:2:snapshot']);
    expect(assembled.calls.map((item) => item.brokerRef).toSet(), hasLength(1));
    expect(base.architecture.links, isEmpty);
  });
}
