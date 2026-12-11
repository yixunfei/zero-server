import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

/// 通过导出的来源绑定和真实写盘，验证四个合法形状之间的全部迁移。
void main() {
  final features = [
    for (final config in [false, true])
      for (final monitoring in [false, true])
        AccountRoomFeatures(config: config, monitoring: monitoring)
  ];
  for (final from in features) {
    for (final to in features) {
      test('reconfigure on disk: ' + from.profileId + ' -> ' + to.profileId,
          () async {
        final output = await Directory.systemTemp.createTemp('zero-assembly-');
        addTearDown(() => output.delete(recursive: true));
        const useCase = AccountRoomCompositionRequirementUseCase();
        final base = const AccountAccessRequirementUseCase().addTo(
            const RoomLifecycleRequirementUseCase().addTo(
                const BlueprintDocument(
                    project: ProjectSpec(id: 'assembly', name: 'Assembly'))));
        await _generate(
            output,
            useCase.apply(base,
                config: from.config, monitoring: from.monitoring));
        final extension = File(output.path + '/user-extension.txt');
        await extension.writeAsString('preserve user-owned work');
        final imported = const BlueprintCodec().decode(
            await File(output.path + '/plans/blueprint.json').readAsString());
        final changed = useCase.configure(imported,
            config: to.config, monitoring: to.monitoring);
        await _generate(output, changed);
        final state = jsonDecode(
            await File(output.path + '/.prototype-builder/ownership.json')
                .readAsString()) as Map;
        expect(state['profileId'], to.profileId);
        expect(await File(output.path + '/config/roomrules.csv').exists(),
            to.config);
        expect(await File(output.path + '/monitor-schema.json').exists(),
            to.monitoring);
        expect(
            await File(output.path +
                    '/src/main/java/group/zn/zero/prototype/monitor/GameMonitor.java')
                .exists(),
            to.monitoring);
        expect(await extension.readAsString(), 'preserve user-owned work');
        final regenerated = const BlueprintCodec().decode(
            await File(output.path + '/plans/blueprint.json').readAsString());
        expect(
            AccountRoomCompositionPlan.resolve(regenerated).blockers, isEmpty);
      }, timeout: const Timeout(Duration(minutes: 2)));
    }
  }
}

/// 直接使用产品统一入口，不绕过来源读取、绑定审查或 ownership 规则。
Future<void> _generate(Directory output, BlueprintDocument blueprint) async {
  await RepositoryGenerationService().generate(
      repositoryRoot: Directory('../../../..').absolute.path,
      outputDirectory: output.path,
      blueprint: blueprint,
      catalog: builtInCatalog());
}
