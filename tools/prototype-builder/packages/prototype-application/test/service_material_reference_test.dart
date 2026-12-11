import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

import 'service_process_assembly_test.dart' show twoProcesses;

void main() {
  const editing = ServiceDesignEditing();
  const calls = ServiceCallEditing();

  BlueprintDocument link(BlueprintDocument source, String target) =>
      calls.add(source,
          source: 'role.alpha',
          target: target,
          operations: ['lookup'],
          transport: ServiceCallTransport.kafka,
          semantics: ServiceOperationSemantics.readOnly);

  test('材料别名跟随服务用途，删除连线后不装配但保留原选择', () {
    final original = link(twoProcesses(), 'role.beta');
    const key = 'role.alpha.rpc.credentialsFile';
    expect(ServiceAssemblyPlan.resolve(original).materialKey(key), key);
    final design = editing.setMaterialAlias(original,
        roleId: 'role.alpha',
        field: ServiceMaterialReference.rpcField,
        alias: 'caller-kafka');
    final restored = BlueprintDocument.fromJson(jsonDecode(jsonEncode(design)));
    final plan = ServiceAssemblyPlan.resolve(restored);
    expect(plan.diagnostics, isEmpty);
    expect(plan.materialKey(key), 'material.caller-kafka');
    expect(ServiceMaterialReference.callKeys(plan.calls.single), [
      key,
      'role.beta.rpc.credentialsFile',
    ]);
    final unselected = calls.remove(restored, plan.calls.single.id);
    final without = ServiceAssemblyPlan.resolve(unselected);
    expect(without.diagnostics, isEmpty);
    expect(without.materialReferences, isNot(contains(key)));
    expect(unselected.architecture.roles.first.attributes['materialAliases'],
        {'rpc.credentialsFile': 'caller-kafka'});
    expect(
        ServiceAssemblyPlan.resolve(link(unselected, 'role.beta'))
            .materialKey(key),
        'material.caller-kafka');
    final reset = editing.setMaterialAlias(design,
        roleId: 'role.alpha',
        field: ServiceMaterialReference.rpcField,
        alias: null);
    expect(reset.toJson(), original.toJson());
  });

  test('活动材料别名重名与非法导入明确定位，原输入仍保留', () {
    final original = link(twoProcesses(), 'role.beta');
    var design = editing.setMaterialAlias(original,
        roleId: 'role.alpha',
        field: ServiceMaterialReference.rpcField,
        alias: 'shared');
    design = editing.setMaterialAlias(design,
        roleId: 'role.beta',
        field: ServiceMaterialReference.rpcField,
        alias: 'shared');
    final diagnostics = ServiceAssemblyPlan.resolve(design).diagnostics;
    expect(diagnostics.map((issue) => issue.path), [
      'architecture.roles.role.alpha.materialAliases.rpc.credentialsFile',
      'architecture.roles.role.beta.materialAliases.rpc.credentialsFile',
    ]);
    expect(diagnostics.every((issue) => issue.blocking), isTrue);
    for (final invalid in [
      '../path',
      'D:/path',
      'space value',
      'Uppercase',
      'x\n',
      ''
    ]) {
      expect(
          () => editing.setMaterialAlias(original,
              roleId: 'role.alpha',
              field: ServiceMaterialReference.rpcField,
              alias: invalid),
          throwsA(isA<ProjectGenerationException>()));
    }
    final json = jsonDecode(jsonEncode(original)) as Map<String, dynamic>;
    final role = (json['architecture']['roles'] as List).first as Map;
    role['attributes']['materialAliases'] = {'rpc.credentialsFile': null};
    final malformed = BlueprintDocument.fromJson(json);
    final issue = ServiceAssemblyPlan.resolve(malformed).diagnostics.single;
    expect(issue.code, 'SERVICE-MATERIAL-01');
    expect(issue.blocking, isTrue);
    expect(malformed.toJson(), json);
  });

  test('两个不同角色的材料键派生后重合时拒绝装配', () {
    final original =
        jsonEncode(twoProcesses()).replaceAll('role.beta', 'role.alpha.rpc');
    final design = link(
        BlueprintDocument.fromJson(jsonDecode(original)), 'role.alpha.rpc');
    final collisions = ServiceAssemblyPlan.resolve(design)
        .diagnostics
        .where((issue) => issue.code == 'SERVICE-MATERIAL-01');
    expect(collisions.map((issue) => issue.path), [
      'architecture.roles.role.alpha.materialAliases.rpc.credentialsFile',
      'architecture.roles.role.alpha.rpc.materialAliases.credentialsFile',
    ]);
  });
}
